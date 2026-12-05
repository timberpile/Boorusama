import 'dart:convert';

import 'filters.dart';
import 'urls.dart';

const _tagLookup = '/tags_json.php';
const _characterLookup = '/tag_wiki.php';
const _categoryLookup = '/categories_json.php';
const _artistLookup = '/models_json.php';

const _characterParameters = {
  'action': 'tags',
  'view': 'search',
  'g': 'characters',
};

Uri rule34VideoSuggestionUri(Rule34VideoTermKind kind, String query) {
  final (path, parameters) = switch (kind) {
    Rule34VideoTermKind.tag => (_tagLookup, const {'id': 'true'}),
    Rule34VideoTermKind.character => (_characterLookup, _characterParameters),
    Rule34VideoTermKind.category => (_categoryLookup, const <String, String>{}),
    Rule34VideoTermKind.artist => (_artistLookup, const <String, String>{}),
  };
  return rule34VideoSite
      .resolve(path)
      .replace(
        queryParameters: {'q': query, ...parameters},
      );
}

bool rule34VideoAllowsSuggestions(Uri uri) {
  if (!isRule34VideoOrigin(uri)) return false;
  final kind = switch (uri.path) {
    _tagLookup => Rule34VideoTermKind.tag,
    _characterLookup => Rule34VideoTermKind.character,
    _categoryLookup => Rule34VideoTermKind.category,
    _artistLookup => Rule34VideoTermKind.artist,
    _ => null,
  };
  final params = uri.queryParametersAll;
  final query = uri.queryParameters['q'];
  if (kind == null || query == null || query.trim().isEmpty) return false;
  final expected = rule34VideoSuggestionUri(kind, query).queryParameters;
  return params.length == expected.length &&
      expected.entries.every(
        (entry) => params[entry.key]?.singleOrNull == entry.value,
      );
}

List<Rule34VideoSuggestion> parseRule34VideoSuggestions(
  String body,
  Rule34VideoTermKind kind,
) {
  final value = jsonDecode(body);
  if (value is! Map<String, Object?>) {
    throw const FormatException('Rule34Video suggestion response missing');
  }
  final character = kind == Rule34VideoTermKind.character;
  final names = character ? value['names'] : value;
  if (names is! Map<String, Object?> ||
      (character && value['status'] != 'ok')) {
    throw const FormatException('Rule34Video suggestion results missing');
  }
  final rawItems = names['items'];
  // KVS uses an empty string for zero tag/category/artist results.
  if (!character && rawItems == '' && _number(names['total_count']) == 0) {
    return const [];
  }
  if (rawItems is! List) {
    throw const FormatException('Invalid Rule34Video suggestion results');
  }
  final alternateId = switch (kind) {
    Rule34VideoTermKind.tag => 'tag_id',
    Rule34VideoTermKind.character => 'oid',
    Rule34VideoTermKind.category => 'category_id',
    Rule34VideoTermKind.artist => 'model_id',
  };
  final suggestions = <int, Rule34VideoSuggestion>{};
  for (final item in rawItems) {
    if (item is! Map<String, Object?>) {
      throw const FormatException('Invalid Rule34Video suggestion');
    }
    if (character && item['g'] != 'character') continue;
    final rawId = character ? item['oid'] : item['id'] ?? item[alternateId];
    final id = _number(rawId);
    if (character && (rawId == null || rawId == '' || id == 0)) continue;
    final title = character
        ? item['n']
        : item['title'] ?? item['tag'] ?? item['name'];
    final name = title is String ? title.trim() : '';
    if (id == null || id == 0 || name.isEmpty) {
      throw const FormatException('Invalid Rule34Video suggestion');
    }
    suggestions.putIfAbsent(
      id,
      () => Rule34VideoSuggestion(
        kind: kind,
        id: id,
        name: name,
        count: _number(item[character ? 'v' : 'total']),
      ),
    );
  }
  return List.unmodifiable(suggestions.values);
}

int? _number(Object? value) {
  final number = switch (value) {
    final int id => id,
    final String id when RegExp(r'^[0-9]+$').hasMatch(id) => int.tryParse(id),
    _ => null,
  };
  return number != null && number >= 0 && number <= 9007199254740991
      ? number
      : null;
}
