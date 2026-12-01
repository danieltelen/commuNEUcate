import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class ImageAnalysisSuggestions {
  const ImageAnalysisSuggestions({
    this.itemName = '',
    this.description = '',
    this.tags = const [],
  });

  final String itemName;
  final String description;
  final List<String> tags;
}

class ImageTaggingService {
  ImageTaggingService._();

  static Future<ImageAnalysisSuggestions> analyzeImage(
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
    if (data is! Map) return const ImageAnalysisSuggestions();

    final rawTags = data['tags'];
    if (rawTags is! List) return const ImageAnalysisSuggestions();

    final tags = <String>[];
    final seen = <String>{};
    for (final rawTag in rawTags) {
      if (rawTag is! String) continue;
      final tag = rawTag.trim();
      final key = tag.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
      if (tag.isEmpty || key.isEmpty || !seen.add(key)) continue;
      tags.add(tag);
    }
    return ImageAnalysisSuggestions(
      itemName: data['itemName'] is String ? (data['itemName'] as String).trim() : '',
      description: data['description'] is String ? (data['description'] as String).trim() : '',
      tags: tags,
    );
  }
}
