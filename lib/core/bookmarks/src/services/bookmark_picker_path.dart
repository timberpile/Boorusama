import 'dart:convert';

import '../../../cache/misc_data_store.dart';

const _pathKey = 'bookmarkPickerLastGroupPath';

List<String> readBookmarkPickerPath(MiscDataStore store) {
  try {
    final stored = store.get(_pathKey);
    if (stored == null) return const [];
    final path = jsonDecode(stored);
    if (path is List && path.every((id) => id is String && id.isNotEmpty)) {
      return path.cast<String>();
    }
  } catch (_) {
    // An unreadable location opens at Home.
  }
  return const [];
}

Future<void> saveBookmarkPickerPath(
  MiscDataStore store,
  List<String> path,
) async {
  try {
    await store.put(_pathKey, jsonEncode(path));
  } catch (_) {
    // Navigation and committed moves still succeed if storage is unavailable.
  }
}
