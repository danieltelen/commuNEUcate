import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class ImageTaggingService {
  ImageTaggingService._();

  static Future<List<String>> suggestTags(
    Uint8List imageBytes, {
    required String mimeType,
  }) async {
    final response = await Supabase.instance.client.functions.invoke(
      'suggest-image-tags',
      body: {
        'imageBase64': base64Encode(imageBytes),
        'mimeType': mimeType,
      },
    );

    final data = response.data;
    if (data is! Map) return const [];

    final rawTags = data['tags'];
    if (rawTags is! List) return const [];

    final tags = <String>[];
    final seen = <String>{};
    for (final rawTag in rawTags) {
      if (rawTag is! String) continue;
      final tag = rawTag.trim();
      final key = tag.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
      if (tag.isEmpty || key.isEmpty || !seen.add(key)) continue;
      tags.add(tag);
    }
    return tags;
  }
}
