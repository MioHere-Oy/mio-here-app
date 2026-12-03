part of 'miohere.dart';

enum FeedScope { all, subscribed, unread }

extension FeedBrowsing on MioHere {
  String feedCategory(String id) => feedCategories[id] ?? 'Uncategorized';
  Future<void> loadFeedCategories() async {
    final saved = await store.getString('feed-categories');
    if (saved != null) {
      feedCategories.addAll(Map<String, String>.from(jsonDecode(saved) as Map));
    }
  }

  Future<void> setFeedCategory(String id, String category) async {
    final value = category.trim();
    if (value.isEmpty || value.length > 32) {
      throw const FormatException('Enter a category of 1–32 characters');
    }
    feedCategories[id] = value;
    await store.setString('feed-categories', jsonEncode(feedCategories));
    notifyInboxState();
  }

  /// Directory categories help browsing; they do not certify an identity.
  Future<void> importFeedCategories(
    String source,
    Iterable<Institution> entries,
  ) async {
    final document = jsonDecode(source);
    if (document is! Map || document['categories'] is! Map) return;
    final known = entries.map((e) => e.id).toSet();
    final categories = document['categories'] as Map;
    for (final entry in categories.entries) {
      if (known.contains(entry.key) &&
          entry.value is String &&
          (entry.value as String).trim().isNotEmpty &&
          (entry.value as String).length <= 32) {
        feedCategories.putIfAbsent(
          entry.key as String,
          () => (entry.value as String).trim(),
        );
      }
    }
    await store.setString('feed-categories', jsonEncode(feedCategories));
    notifyInboxState();
  }

  Future<void> refreshKnownInstitutions(Iterable<Institution> entries) async {
    var changed = false;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final entry in entries) {
      final previous = trusted[entry.id];
      if (previous == null ||
          previous.root != entry.root ||
          !entry.identity.validAt(now)) {
        continue;
      }
      if (previous.identity.proof == IdentityProof.miohere &&
          entry.identity.proof != IdentityProof.miohere) {
        continue;
      }
      if (previous.identity.label == 'MioHere verified' &&
          entry.identity.label != 'MioHere verified') {
        continue;
      }
      if (jsonEncode(previous.json) == jsonEncode(entry.json)) continue;
      trusted[entry.id] = entry;
      changed = true;
    }
    if (changed) await _saveTrust();
  }

  bool matchesFeed(
    Institution institution, {
    String query = '',
    String? category,
    FeedScope scope = FeedScope.all,
  }) {
    if (category != null && feedCategory(institution.id) != category) {
      return false;
    }
    if (scope == FeedScope.subscribed && !followed.contains(institution.id)) {
      return false;
    }
    if (scope == FeedScope.unread &&
        !bulletins.any(
          (item) =>
              item.institution == institution.id &&
              item.root == institution.root &&
              followed.contains(item.institution) &&
              bulletinUnread(item),
        )) {
      return false;
    }
    final words = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty);
    final searchable = [
      institution.name,
      institution.description,
      institution.identity.website,
      feedCategory(institution.id),
      for (final item in bulletins)
        if (item.institution == institution.id && item.root == institution.root)
          item.message.text,
    ].join(' ').toLowerCase();
    return words.every(searchable.contains);
  }

  bool matchesBulletin(
    Bulletin item, {
    String query = '',
    String? category,
    FeedScope scope = FeedScope.all,
  }) {
    final institution = trusted[item.institution];
    if (institution == null ||
        institution.root != item.root ||
        !followed.contains(item.institution)) {
      return false;
    }
    if (category != null && feedCategory(item.institution) != category) {
      return false;
    }
    if (scope == FeedScope.unread && !bulletinUnread(item)) return false;
    final searchable =
        '${institution.name} ${feedCategory(item.institution)} ${item.message.text}'
            .toLowerCase();
    return query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .every(searchable.contains);
  }
}
