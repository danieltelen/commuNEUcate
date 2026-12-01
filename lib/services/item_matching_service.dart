class ItemMatch {
  final Map<String, dynamic> item;
  final int score;
  final List<String> reasons;

  const ItemMatch({required this.item, required this.score, required this.reasons});
}

/// Ranks found reports using the lost item's details. This runs on-device and
/// never sends a user's description to a third-party model.
class ItemMatchingService {
  static const _synonyms = <String, Set<String>>{
    'phone': {'mobile', 'cellphone', 'smartphone', 'iphone', 'android'},
    'wallet': {'purse', 'billfold'},
    'bag': {'backpack', 'rucksack', 'handbag', 'slingbag'},
    'keys': {'key', 'keychain', 'keyring'},
    'card': {'id', 'identification', 'studentid', 'atmcard'},
    'earbuds': {'earphones', 'headphones', 'airpods'},
    'laptop': {'notebook', 'computer'},
    'bottle': {'tumbler', 'flask', 'waterbottle'},
  };

  static List<ItemMatch> rank({
    required List<dynamic> items,
    required String name,
    String tags = '',
    String location = '',
    DateTime? date,
    String category = '',
  }) {
    final queryName = _tokens(name);
    final queryTags = _tokens(tags);
    final queryLocation = _tokens(location);
    final queryCategory = _tokens(category);
    if (queryName.isEmpty) return const [];

    final matches = <ItemMatch>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final itemName = _tokens('${item['item_name'] ?? ''}');
      final itemTags = _tokens('${item['tags'] ?? ''}');
      final itemDescription = _tokens('${item['description'] ?? ''}');
      final itemLocation = _tokens('${item['location_found'] ?? ''}');
      final itemCategory = _tokens('${item['category'] ?? ''}');

      var score = 48 * _similarity(queryName, itemName);
      score += 15 * _similarity(queryName, itemTags);
      score += 10 * _similarity(queryName, itemDescription);
      score += 12 * _similarity(queryTags, itemName.union(itemTags).union(itemDescription));
      score += 10 * _similarity(queryLocation, itemLocation);
      if (queryCategory.isNotEmpty) score += 5 * _similarity(queryCategory, itemCategory);

      final reasons = <String>[];
      if (_similarity(queryName, itemName) >= .35) reasons.add('Item name is similar');
      if (_similarity(queryName, itemTags.union(itemDescription)) >= .25 ||
          _similarity(queryTags, itemName.union(itemTags).union(itemDescription)) >= .25) {
        reasons.add('Details or tags overlap');
      }
      if (queryLocation.isNotEmpty && _similarity(queryLocation, itemLocation) >= .25) {
        score += 3;
        reasons.add('Location is similar');
      }
      final foundDate = DateTime.tryParse('${item['date_found'] ?? ''}');
      if (date != null && foundDate != null) {
        final days = DateTime(date.year, date.month, date.day)
            .difference(DateTime(foundDate.year, foundDate.month, foundDate.day))
            .inDays
            .abs();
        if (days <= 2) {
          score += 7;
          reasons.add('Found within 2 days of your date');
        } else if (days <= 7) {
          score += 5;
          reasons.add('Found within a week of your date');
        } else if (days <= 30) {
          score += 2;
        }
      }
      final boundedScore = score.round().clamp(0, 100);
      if (boundedScore >= 12) {
        if (reasons.isEmpty) reasons.add('Some item details overlap');
        matches.add(ItemMatch(item: item, score: boundedScore, reasons: reasons));
      }
    }
    matches.sort((a, b) => b.score.compareTo(a.score));
    return matches;
  }

  static Set<String> _tokens(String value) {
    final result = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((word) => word.length > 1)
        .toSet();
    for (final word in result.toList()) {
      for (final entry in _synonyms.entries) {
        if (word == entry.key || entry.value.contains(word)) {
          result.add(entry.key);
          result.addAll(entry.value);
        }
      }
    }
    return result;
  }

  static double _similarity(Set<String> query, Set<String> candidate) {
    if (query.isEmpty || candidate.isEmpty) return 0;
    final overlap = query.intersection(candidate).length;
    return overlap / query.length;
  }
}
