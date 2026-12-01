const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const maxImageBytes = 4_500_000;
const allowedMimeTypes = new Set(["image/jpeg", "image/png", "image/webp"]);
const ignoredTags = new Set([
  "background", "photo", "image", "picture", "object", "thing", "item",
  "stuff", "product", "visible", "unknown", "unidentified", "indoors", "outdoors",
]);
const aliases: Record<string, string> = {
  "cell phone": "smartphone",
  "mobile phone": "smartphone",
  "cellphone": "smartphone",
  "phone": "smartphone",
  "ear buds": "earbuds",
  "ear bud": "earbuds",
  "earphones": "earbuds",
  "air pods": "airpods",
  "air pod": "airpods",
  "key chain": "keychain",
  "key ring": "keychain",
  "keyring": "keychain",
  "back pack": "backpack",
  "sun glasses": "sunglasses",
};

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function cleanTags(rawTags: unknown, confident: boolean): string[] {
  if (!confident || !Array.isArray(rawTags)) return [];

  const seen = new Set<string>();
  const tags: string[] = [];
  for (const entry of rawTags) {
    if (!entry || typeof entry !== "object") continue;
    const candidate = entry as { tag?: unknown; confidence?: unknown };
    if (typeof candidate.tag !== "string" || typeof candidate.confidence !== "number") continue;
    if (!Number.isFinite(candidate.confidence) || candidate.confidence < 0.68 || candidate.confidence > 1) continue;

    const tag = candidate.tag
      .trim()
      .replace(/^#+/, "")
      .replace(/[^\p{L}\p{N} -]/gu, "")
      .replace(/\s+/g, " ")
      .toLowerCase();
    const words = tag.split(" ").filter(Boolean);
    if (tag.length < 3 || tag.length > 32 || words.length > 3 || ignoredTags.has(tag)) continue;

    const canonical = aliases[tag] ?? tag;
    if (seen.has(canonical)) continue;
    seen.add(canonical);
    tags.push(canonical);
    if (tags.length === 6) break;
  }
  return tags;
}

function cleanText(value: unknown, maxLength: number): string {
  if (typeof value !== "string") return "";
  return value
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, maxLength);
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return jsonResponse({ error: "Method not allowed" }, 405);
  const authorization = request.headers.get("Authorization");
  const projectUrl = Deno.env.get("SUPABASE_URL");
  const publicApiKey = request.headers.get("apikey");
  if (!authorization?.startsWith("Bearer ") || !projectUrl || !publicApiKey) {
    return jsonResponse({ error: "Sign in to analyze an image." }, 401);
  }

  try {
    const userResponse = await fetch(`${projectUrl}/auth/v1/user`, {
      headers: { Authorization: authorization, apikey: publicApiKey },
    });
    if (!userResponse.ok) return jsonResponse({ error: "Sign in to analyze an image." }, 401);
    const user = await userResponse.json();

    const profileResponse = await fetch(
      `${projectUrl}/rest/v1/profiles?id=eq.${encodeURIComponent(user.id)}&select=role,account_status&limit=1`,
      { headers: { Authorization: authorization, apikey: publicApiKey } },
    );
    if (!profileResponse.ok) return jsonResponse({ error: "Your account cannot analyze images right now." }, 403);
    const profiles = await profileResponse.json();
    const profile = Array.isArray(profiles) ? profiles[0] : null;
    if (!profile || (profile.role !== "admin" && profile.account_status !== "approved")) {
      return jsonResponse({ error: "An approved account is required to analyze images." }, 403);
    }
  } catch (error) {
    console.error("Could not verify image-tagging access:", error);
    return jsonResponse({ error: "Image suggestions are temporarily unavailable." }, 503);
  }

  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!apiKey) return jsonResponse({ error: "Image tag suggestions are not configured." }, 503);

  let body: { imageBase64?: unknown; mimeType?: unknown };
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: "Invalid request." }, 400);
  }

  const imageBase64 = body.imageBase64;
  const mimeType = body.mimeType;
  if (typeof imageBase64 !== "string" || typeof mimeType !== "string" || !allowedMimeTypes.has(mimeType)) {
    return jsonResponse({ error: "Choose a JPEG, PNG, or WebP image." }, 400);
  }
  const base64 = imageBase64.replace(/^data:image\/[a-zA-Z0-9.+-]+;base64,/, "");
  if (!base64 || base64.length > Math.ceil(maxImageBytes * 4 / 3) || !/^[A-Za-z0-9+/]*={0,2}$/.test(base64)) {
    return jsonResponse({ error: "The image is too large or could not be read." }, 413);
  }

  const configuredModel = Deno.env.get("GEMINI_MODEL")?.trim();
  const candidateModels = Array.from(
    new Set(
      [
        configuredModel,
        "gemini-3.8-flash",
        "gemini-3.5-flash",
        "gemini-3.5-flash-lite",
        "gemini-3-flash-preview",
      ].filter((value): value is string => Boolean(value)),
    ),
  );
  const schema = {
    type: "object",
    properties: {
      canIdentify: { type: "boolean" },
      confidence: { type: "number" },
      itemName: { type: "string" },
      description: { type: "string" },
      tags: {
        type: "array",
        items: {
          type: "object",
          properties: {
            tag: { type: "string" },
            confidence: { type: "number" },
          },
          required: ["tag", "confidence"],
        },
      },
    },
    required: ["canIdentify", "confidence", "itemName", "description", "tags"],
  };

  try {
    let modelResponse: Response | null = null;
    for (const model of candidateModels) {
      let response: Response;
      try {
        response = await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": apiKey,
            "Api-Revision": "2026-05-20",
          },
          signal: AbortSignal.timeout(8000),
          body: JSON.stringify({
            model,
            store: false,
            input: [
              {
                type: "text",
                text: "You analyze photos of lost and found belongings on a university campus. Inspect only clearly visible details. If you can identify a belonging with confidence of at least 0.68, return: (1) itemName, a short natural item name with its most distinctive visible color when useful, like 'Black wallet'; (2) description, one concise sentence about visible physical details such as material, shape, pattern, or closure; and (3) up to six short search tags, with the object first followed by useful attributes. Do not guess a brand, model, contents, owner, or purpose. Never transcribe personal names, addresses, phone numbers, student IDs, serial numbers, or other private text. Ignore backgrounds, people, and scene details. Do not return generic labels such as item, object, or thing. If the belonging is unclear or confidence is below 0.68, set canIdentify to false, confidence to 0, itemName and description to empty strings, and tags to an empty array. Rate confidence conservatively.",
              },
              { type: "image", data: base64, mime_type: mimeType },
            ],
            response_format: { type: "text", mime_type: "application/json", schema },
          }),
        });
      } catch (err) {
        console.error(`Gemini image tagging error (${model}):`, err);
        continue;
      }

      if (response.ok) {
        modelResponse = response;
        break;
      }

      const errorText = await response.text();
      console.error(`Gemini image tagging failed (${model}):`, response.status, errorText);
      if (response.status !== 503 && response.status !== 429 && response.status !== 404) {
        return jsonResponse({ error: "Image suggestions are temporarily unavailable." }, 502);
      }
    }

    if (!modelResponse) {
      return jsonResponse({ error: "Image suggestions are temporarily unavailable." }, 502);
    }

    const result = await modelResponse.json();
    const outputText = typeof result?.output_text === "string"
      ? result.output_text
      : Array.isArray(result?.steps)
      ? result.steps
        .filter((step: { type?: string }) => step.type === "model_output")
        .flatMap((step: { content?: Array<{ type?: string; text?: string }> }) => step.content ?? [])
        .filter((part: { type?: string; text?: string }) => part.type === "text" && typeof part.text === "string")
        .map((part: { text?: string }) => part.text)
        .join("")
      : null;
    if (typeof outputText !== "string") return jsonResponse({ tags: [], confident: false });

    const analysis = JSON.parse(outputText);
    const isConfident = analysis.canIdentify === true &&
      typeof analysis.confidence === "number" &&
      Number.isFinite(analysis.confidence) &&
      analysis.confidence >= 0.68 &&
      analysis.confidence <= 1;
    const itemName = isConfident ? cleanText(analysis.itemName, 60) : "";
    const description = isConfident ? cleanText(analysis.description, 200) : "";
    const tags = cleanTags(analysis.tags, isConfident);
    return jsonResponse({
      itemName,
      description,
      tags,
      confident: Boolean(itemName || description || tags.length),
    });
  } catch (error) {
    console.error("Could not analyze uploaded image:", error);
    return jsonResponse({ error: "Image suggestions are temporarily unavailable." }, 502);
  }
});
