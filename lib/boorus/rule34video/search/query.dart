import 'dart:convert';

import 'package:booru_clients/rule34video.dart';

String normalizeRule34VideoTag(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'[\s_]+'), '_');

final _tokens = RegExp(r'(?:[^\s"\\]|\\.|"(?:[^"\\]|\\.)*(?:"|$))+');
final _qualified = RegExp(r'^(-?)(tag|character|category|artist):([\s\S]*)$');
String rule34VideoUploaderQuery(int id) => 'uploader:#$id';

int? rule34VideoUploaderQueryId(String query) {
  final match = RegExp(r'^uploader:#([1-9][0-9]*)$').firstMatch(query.trim());
  final id = int.tryParse(match?[1] ?? '');
  return id != null && id <= 9007199254740991 ? id : null;
}

Iterable<(String, Rule34VideoTermKind?)> splitRule34VideoSubscriptionInput(
  String input,
) sync* {
  var start = 0;
  for (final match in _tokens.allMatches(input)) {
    final source = match[0]!;
    final term =
        Rule34VideoSearchTerm.parse(source) ??
        Rule34VideoQuery._subscriptionTag(source);
    if (term == null && !isRule34VideoSubscriptionOption(source)) continue;
    final literal = input.substring(start, match.start).trim();
    if (literal.isNotEmpty) yield (literal, null);
    if (term == null) {
      yield (source, null);
    } else {
      final qualified =
          '${term.excluded ? '-' : ''}${term.kind.name}:${term.value}';
      yield (qualified, term.kind);
    }
    start = match.end;
  }
  final tail = input.substring(start).trim();
  if (tail.isNotEmpty) yield (tail, null);
}

String rule34VideoTrackingQuery(String query) {
  final output = StringBuffer();
  var start = 0;
  for (final term in _tokens.allMatches(query)) {
    if (!term[0]!.startsWith('sort:')) continue;
    output.write(query.substring(start, term.start));
    output.write('sort:newest');
    start = term.end;
  }
  output.write(query.substring(start));
  final retained = output.toString().trim();
  return start > 0 || retained.isEmpty
      ? (retained.isEmpty ? 'sort:newest' : retained)
      : '$retained sort:newest';
}

bool sameRule34VideoFollowQuery(String leftQuery, String rightQuery) {
  final left = leftQuery.trim();
  final right = rightQuery.trim();
  if (left == right) return true;
  final leftTokens = _tokens.allMatches(left).toList();
  final rightTokens = _tokens.allMatches(right).toList();
  if (leftTokens.length != rightTokens.length) return false;
  var leftEnd = 0;
  var rightEnd = 0;
  for (final (index, match) in leftTokens.indexed) {
    final other = rightTokens[index];
    if (left.substring(leftEnd, match.start) !=
        right.substring(rightEnd, other.start)) {
      return false;
    }
    leftEnd = match.end;
    rightEnd = other.end;
    if (match[0] == other[0]) continue;
    final a = Rule34VideoSearchTerm.parse(match[0]!);
    final b = Rule34VideoSearchTerm.parse(other[0]!);
    if (a == null ||
        b == null ||
        a.kind != b.kind ||
        a.excluded != b.excluded) {
      return false;
    }
    if (a.id != null && b.id != null) {
      if (a.id != b.id) return false;
    } else if (a.displayName == null ||
        a.displayName!.toLowerCase() != b.displayName?.toLowerCase()) {
      return false;
    }
  }
  return left.substring(leftEnd) == right.substring(rightEnd);
}

bool rule34VideoRequiresNameLookup(String query) => _tokens
    .allMatches(query)
    .any(
      (match) => switch (Rule34VideoSearchTerm.parse(match[0]!)) {
        final term? => term.id == null,
        _ => false,
      },
    );

bool isEligibleRule34VideoSuggestion(
  ({String before, String operator, Rule34VideoTermKind? kind, String prefix})?
  term,
) =>
    term != null &&
    !term.prefix.startsWith('#') &&
    term.prefix.length >= 3 &&
    term.prefix.length <= 60;

bool rule34VideoAcceptsDuration(String value) {
  try {
    _duration(value);
    return true;
  } on Rule34VideoQueryException {
    return false;
  }
}

bool rule34VideoAcceptsDate(String value) {
  try {
    _date(value);
    return true;
  } on Rule34VideoQueryException {
    return false;
  }
}

final _identity = RegExp(r'^#?([1-9][0-9]*)(?:=("[\s\S]*"))?$');

String rule34VideoEntityToken(
  Rule34VideoTermKind kind,
  int id, {
  String? name,
}) => '${kind.name}:#$id${name == null ? '' : '=${jsonEncode(name)}'}';

String rule34VideoSuggestionCategory(Rule34VideoTermKind kind) =>
    switch (kind) {
      Rule34VideoTermKind.tag => 'general',
      Rule34VideoTermKind.character => 'character',
      Rule34VideoTermKind.category => 'copyright',
      Rule34VideoTermKind.artist => 'artist',
    };

final class Rule34VideoSearchTerm {
  const Rule34VideoSearchTerm._(this.kind, this.excluded, this.value);

  static Rule34VideoSearchTerm? parse(String token) {
    final match = _qualified.firstMatch(token);
    if (match == null) return null;
    return Rule34VideoSearchTerm._(
      Rule34VideoTermKind.values.byName(match[2]!),
      match[1]!.isNotEmpty,
      match[3]!,
    );
  }

  final Rule34VideoTermKind kind;
  final bool excluded;
  final String value;

  int? get id {
    final match = _identity.firstMatch(value);
    final id = int.tryParse(match?[1] ?? '');
    return id != null && id <= 9007199254740991 ? id : null;
  }

  String? get displayName => id == null
      ? _readName(value)
      : _readName(_identity.firstMatch(value)?[2] ?? '');
}

String? _readName(String value) {
  if (value.isEmpty || value.startsWith('#')) return null;
  if (!value.startsWith('"')) return value;
  try {
    final decoded = jsonDecode(value);
    return decoded is String && decoded.trim().isNotEmpty ? decoded : null;
  } on FormatException {
    return null;
  }
}

({String before, String operator, Rule34VideoTermKind? kind, String prefix})?
rule34VideoTrailingTerm(String text) {
  final match = _tokens.allMatches(text).lastOrNull;
  if (match == null || match.end != text.length) return null;
  final raw = match[0]!;
  final term = Rule34VideoSearchTerm.parse(raw);
  final signed = raw.startsWith('-') || raw.startsWith('+');
  final prefix = term?.value ?? (signed ? raw.substring(1) : raw);
  final unquoted = prefix.startsWith('"') ? prefix.substring(1) : prefix;
  return (
    before: text.substring(0, match.start),
    operator: raw.startsWith('-') ? '-' : '',
    kind: term?.kind,
    prefix: unquoted
        .replaceFirst(RegExp(r'"$'), '')
        .replaceAllMapped(
          RegExp(r'\\(["\\])'),
          (m) => m[1]!,
        ),
  );
}

enum Rule34VideoQueryProblem { unresolved, ambiguous, invalidFilter, tooMany }

final class Rule34VideoQueryException implements Exception {
  const Rule34VideoQueryException(this.problem);

  final Rule34VideoQueryProblem problem;

  @override
  String toString() => switch (problem) {
    Rule34VideoQueryProblem.unresolved =>
      'Choose a suggestion to resolve this tag.',
    Rule34VideoQueryProblem.ambiguous =>
      'More than one tag matches. Choose a suggestion.',
    Rule34VideoQueryProblem.invalidFilter =>
      'Check the Rule34Video search filters.',
    Rule34VideoQueryProblem.tooMany =>
      'Use at most 20 included items per filter group.',
  };
}

bool isRule34VideoSubscriptionOption(String value) {
  final separator = value.indexOf(':');
  return separator > 0 &&
      _subscriptionOptions.contains(value.substring(0, separator));
}

const _subscriptionOptions = {
  'type',
  'tag-match',
  'category-match',
  'artist-match',
};

const rule34VideoOptionKeys = {
  'type',
  'date',
  'duration',
  'quality',
  'uploaders',
  'sort',
  'tag-match',
  'category-match',
  'artist-match',
};

typedef Rule34VideoNameLookup = Future<List<Rule34VideoSuggestion>> Function(
  Rule34VideoTermKind kind,
  String name,
);

final class Rule34VideoQuery {
  const Rule34VideoQuery(this.text, this.filters);

  final String text;
  final Rule34VideoFilters filters;

  static Future<String> resolveNames(
    String query,
    Rule34VideoNameLookup lookup,
  ) async {
    final resolved = <(Rule34VideoTermKind, String), int>{};
    final output = StringBuffer();
    var start = 0;
    for (final match in _tokens.allMatches(query)) {
      final term = Rule34VideoSearchTerm.parse(match[0]!);
      if (term == null || term.id != null) continue;
      final id = await _resolve(term, lookup, resolved);
      output.write(query.substring(start, match.start));
      if (term.excluded) output.write('-');
      output.write(
        rule34VideoEntityToken(term.kind, id, name: term.displayName),
      );
      start = match.end;
    }
    output.write(query.substring(start));
    return output.toString();
  }

  static Future<Rule34VideoQuery> compile(
    Iterable<String> items, {
    required Rule34VideoNameLookup lookup,
    bool subscriptions = false,
  }) async {
    final resolved = <(Rule34VideoTermKind, String), int>{};
    final text = <String>[];
    final include = <Rule34VideoTermKind, Set<int>>{};
    final exclude = <Rule34VideoTermKind, Set<int>>{};
    final options = <String, String>{};
    final optionKeys = subscriptions
        ? _subscriptionOptions
        : rule34VideoOptionKeys;
    for (final item in items) {
      var start = 0;
      for (final match in _tokens.allMatches(item)) {
        final token = match[0]!;
        final term =
            Rule34VideoSearchTerm.parse(token) ??
            (subscriptions ? _subscriptionTag(token) : null);
        final separator = token.indexOf(':');
        final key = separator > 0 ? token.substring(0, separator) : '';
        if (term == null && !optionKeys.contains(key)) continue;
        final literal = item.substring(start, match.start).trim();
        if (literal.isNotEmpty) text.add(literal);
        start = match.end;
        if (term == null) {
          final value = token.substring(separator + 1);
          if (options[key] case final prior?
              when key == 'type' && value != 'all' && prior != 'all') {
            options[key] = '$prior,$value';
          } else {
            options[key] = value;
          }
          continue;
        }
        final id = term.id ?? await _resolve(term, lookup, resolved);
        final wireKind = term.kind == Rule34VideoTermKind.character
            ? Rule34VideoTermKind.tag
            : term.kind;
        final chosen = term.excluded ? exclude : include;
        final other = term.excluded ? include : exclude;
        other[wireKind]?.remove(id);
        chosen.putIfAbsent(wireKind, () => <int>{}).add(id);
      }
      final literal = item.substring(start).trim();
      if (literal.isNotEmpty) text.add(literal);
    }
    if (include.values.any((ids) => ids.length > 20) ||
        (subscriptions && exclude.values.any((ids) => ids.length > 20))) {
      throw const Rule34VideoQueryException(Rule34VideoQueryProblem.tooMany);
    }
    final date = _date(options['date']);
    final duration = _duration(options['duration']);
    return Rule34VideoQuery(
      text.join(' '),
      Rule34VideoFilters(
        includeTags: include[Rule34VideoTermKind.tag] ?? const {},
        excludeTags: exclude[Rule34VideoTermKind.tag] ?? const {},
        includeCategories: include[Rule34VideoTermKind.category] ?? const {},
        excludeCategories: exclude[Rule34VideoTermKind.category] ?? const {},
        includeArtists: include[Rule34VideoTermKind.artist] ?? const {},
        excludeArtists: exclude[Rule34VideoTermKind.artist] ?? const {},
        tagMatch: _match(options['tag-match'], Rule34VideoMatchMode.all),
        categoryMatch: _match(
          options['category-match'],
          Rule34VideoMatchMode.all,
        ),
        artistMatch: _match(options['artist-match'], Rule34VideoMatchMode.any),
        typeIds: _typeIds(options['type']),
        date: date.preset,
        dateFrom: date.from,
        dateTo: date.to,
        durationFrom: duration.$1,
        durationTo: duration.$2,
        quality:
            _choice(options['quality'], Rule34VideoQuality.values) ??
            Rule34VideoQuality.any,
        uploaders:
            _choice(options['uploaders'], Rule34VideoUploaderFilter.values) ??
            Rule34VideoUploaderFilter.all,
        sort: _choice(options['sort'], Rule34VideoSort.values),
      ),
    );
  }

  static Rule34VideoSearchTerm? _subscriptionTag(String token) {
    if (token.length < 2 ||
        !const {'+', '-'}.contains(token[0]) ||
        token[1].contains(RegExp(r'[^\p{L}\p{N}_"]', unicode: true))) {
      return null;
    }
    return Rule34VideoSearchTerm._(
      Rule34VideoTermKind.tag,
      token[0] == '-',
      token.substring(1),
    );
  }

  static Future<int> _resolve(
    Rule34VideoSearchTerm term,
    Rule34VideoNameLookup lookup,
    Map<(Rule34VideoTermKind, String), int> resolved,
  ) async {
    final name = term.displayName?.trim();
    if (name == null || name.isEmpty) {
      throw const Rule34VideoQueryException(Rule34VideoQueryProblem.unresolved);
    }
    final key = (term.kind, name);
    if (resolved[key] case final id?) return id;
    final ids = {
      for (final suggestion in await lookup(term.kind, name))
        if (suggestion.kind == term.kind &&
            suggestion.name.toLowerCase() == name.toLowerCase())
          suggestion.id,
    };
    if (ids.length == 1) return resolved[key] = ids.single;
    throw Rule34VideoQueryException(
      ids.isEmpty
          ? Rule34VideoQueryProblem.unresolved
          : Rule34VideoQueryProblem.ambiguous,
    );
  }
}

Never _invalidFilter() => throw const Rule34VideoQueryException(
  Rule34VideoQueryProblem.invalidFilter,
);

T? _choice<T extends Enum>(String? value, List<T> values) {
  if (value == null) return null;
  return values.where((candidate) => candidate.name == value).firstOrNull ??
      _invalidFilter();
}

Rule34VideoMatchMode _match(String? value, Rule34VideoMatchMode fallback) =>
    _choice(value, Rule34VideoMatchMode.values) ?? fallback;

Set<int> _typeIds(String? value) {
  if (value == null || value == 'all') return const {};
  return {
    for (final id in value.split(','))
      if (int.tryParse(id) case final number?
          when number > 0 && number <= 9007199254740991)
        number
      else
        _invalidFilter(),
  };
}

({Rule34VideoDatePreset preset, DateTime? from, DateTime? to}) _date(
  String? value,
) {
  if (value == null) {
    return (preset: Rule34VideoDatePreset.any, from: null, to: null);
  }
  if (!value.contains('..')) {
    final preset = Rule34VideoDatePreset.values
        .where((candidate) => candidate.name == value)
        .firstOrNull;
    if (preset != null && preset != Rule34VideoDatePreset.custom) {
      return (preset: preset, from: null, to: null);
    }
    final comparison = RegExp(r'^(>=|<=|>|<)?(.+)$').firstMatch(value);
    if (comparison == null) _invalidFilter();
    final date = _calendarDate(comparison[2]!)!;
    final bounds = switch (comparison[1]) {
      '<' => (null, DateTime(date.year, date.month, date.day - 1)),
      '<=' => (null, date),
      '>' => (DateTime(date.year, date.month, date.day + 1), null),
      '>=' => (date, null),
      _ => (date, date),
    };
    if ([bounds.$1, bounds.$2].nonNulls.any((date) => !_supportedYear(date))) {
      _invalidFilter();
    }
    return (
      preset: Rule34VideoDatePreset.custom,
      from: bounds.$1,
      to: bounds.$2,
    );
  }
  final bounds = _bounds(value);
  final from = _calendarDate(bounds.$1);
  final to = _calendarDate(bounds.$2);
  if (from != null && to != null && from.isAfter(to)) _invalidFilter();
  return (preset: Rule34VideoDatePreset.custom, from: from, to: to);
}

DateTime? _calendarDate(String value) {
  if (value.isEmpty) return null;
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) _invalidFilter();
  final date = DateTime.tryParse(value);
  if (date == null ||
      !_supportedYear(date) ||
      !date.toIso8601String().startsWith(value)) {
    _invalidFilter();
  }
  return date;
}

bool _supportedYear(DateTime date) => date.year >= 1970 && date.year <= 2100;

(int?, int?) _duration(String? value) {
  if (value == null || value == 'any') return (null, null);
  if (!value.contains('..')) {
    final comparison = RegExp(r'^(>=|<=|>|<)?([1-9][0-9]*)$').firstMatch(value);
    if (comparison == null) _invalidFilter();
    final seconds = _seconds(comparison[2]!)!;
    return switch (comparison[1]) {
      '<' when seconds > 1 => (null, seconds - 1),
      '<=' => (null, seconds),
      '>' when seconds < 999999 => (seconds + 1, null),
      '>=' || null => (seconds, null),
      _ => _invalidFilter(),
    };
  }
  final (first, last) = _bounds(value);
  final from = _seconds(first);
  final to = _seconds(last);
  if (from != null && to != null && from >= to) _invalidFilter();
  return (from, to);
}

(String, String) _bounds(String value) {
  final parts = value.split('..');
  if (parts.length != 2 || parts.every((part) => part.isEmpty)) {
    _invalidFilter();
  }
  return (parts.first, parts.last);
}

int? _seconds(String value) {
  if (value.isEmpty) return null;
  final seconds = int.tryParse(value);
  if (seconds == null || seconds < 1 || seconds > 999999) _invalidFilter();
  return seconds;
}
