import 'query.dart';

import 'package:booru_clients/rule34video.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/configs/config/types.dart';
import '../../../core/search/options/search_option.dart';

final rule34VideoTypesProvider =
    StateProvider.family<List<Rule34VideoType>, BooruConfigAuth>(
      (ref, _) => const [],
    );

List<SearchOption> rule34VideoSearchOptions(List<Rule34VideoType> types) => [
  if (types.isNotEmpty) Rule34VideoTypesOption(types),
  const Rule34VideoDateOption(),
  const Rule34VideoDurationOption(),
  const SearchOption(
    kind: SearchOptionKind.metadata,
    key: 'quality',
    input: SearchOptionInput.choice,
    labelKey: 'rule34video_quality',
    choices: [
      SearchOptionChoice('rule34video_any', 'any'),
      SearchOptionChoice('rule34video_hd', 'hd'),
      SearchOptionChoice('rule34video_full_hd', 'fullHd'),
      SearchOptionChoice('rule34video_ultra_hd', 'ultraHd'),
    ],
  ),
  const SearchOption(
    kind: SearchOptionKind.metadata,
    key: 'uploaders',
    input: SearchOptionInput.choice,
    labelKey: 'rule34video_uploaders',
    choices: [
      SearchOptionChoice('rule34video_all', 'all'),
      SearchOptionChoice('rule34video_verified', 'verified'),
      SearchOptionChoice('rule34video_unverified', 'unverified'),
    ],
  ),
  const SearchOption(
    kind: SearchOptionKind.sort,
    key: 'sort',
    input: SearchOptionInput.choice,
    choices: [
      SearchOptionChoice('rule34video_relevant', 'mostRelevant'),
      SearchOptionChoice('newest', 'newest'),
      SearchOptionChoice('rule34video_most_viewed', 'mostViewed'),
      SearchOptionChoice('rule34video_top_rated', 'topRated'),
      SearchOptionChoice('rule34video_longest', 'longest'),
      SearchOptionChoice('rule34video_random', 'random'),
    ],
  ),
  for (final (key, label) in const [
    ('tag-match', 'rule34video_tags_match'),
    ('category-match', 'rule34video_categories_match'),
    ('artist-match', 'rule34video_artists_match'),
  ])
    SearchOption(
      kind: SearchOptionKind.metadata,
      key: key,
      input: SearchOptionInput.choice,
      labelKey: label,
      choices: const [
        SearchOptionChoice('rule34video_match_all', 'all'),
        SearchOptionChoice('rule34video_match_any', 'any'),
      ],
    ),
];

final class Rule34VideoDateOption extends SearchOption {
  const Rule34VideoDateOption()
    : super(
        kind: SearchOptionKind.uploaded,
        key: 'date',
        input: SearchOptionInput.date,
        allowRange: true,
        labelKey: 'rule34video_date',
        choices: const [
          SearchOptionChoice('rule34video_any_time', 'any'),
          SearchOptionChoice('rule34video_past_day', 'past24Hours'),
          SearchOptionChoice('rule34video_past_two_days', 'past2Days'),
          SearchOptionChoice('rule34video_past_week', 'pastWeek'),
          SearchOptionChoice('rule34video_past_month', 'pastMonth'),
          SearchOptionChoice('rule34video_past_three_months', 'past3Months'),
          SearchOptionChoice('rule34video_past_year', 'pastYear'),
        ],
      );

  @override
  bool accepts(String value) =>
      super.accepts(value) && rule34VideoAcceptsDate(value);
}

final class Rule34VideoDurationOption extends SearchOption {
  const Rule34VideoDurationOption()
    : super(
        kind: SearchOptionKind.metadata,
        key: 'duration',
        input: SearchOptionInput.number,
        allowRange: true,
        allowNegative: false,
        labelKey: 'rule34video_duration',
        choices: const [
          SearchOptionChoice('rule34video_any', 'any'),
          SearchOptionChoice('rule34video_under_minute', '..60'),
          SearchOptionChoice('rule34video_one_to_five', '60..300'),
          SearchOptionChoice('rule34video_five_to_twenty', '300..1200'),
          SearchOptionChoice('rule34video_over_twenty', '1200..'),
        ],
      );

  @override
  List<String> get comparisons => const ['<=', '>='];

  @override
  List<String> get units => const ['s', 'min', 'h'];

  @override
  bool accepts(String value) {
    final seconds = _asSeconds(value);
    return seconds != null &&
        super.accepts(seconds) &&
        rule34VideoAcceptsDuration(seconds);
  }

  @override
  String? compose(String value, {bool exclude = false}) {
    final seconds = _asSeconds(value);
    return seconds == null || !rule34VideoAcceptsDuration(seconds)
        ? null
        : super.compose(seconds, exclude: exclude);
  }

  static String? _asSeconds(String value) {
    if (value == 'any') return value;
    final match = RegExp(r'^(>=|<=)?(.*)$').firstMatch(value);
    if (match == null) return null;
    final parts = match[2]!.split('..');
    final output = <String>[];
    for (final part in parts) {
      if (part.isEmpty) {
        output.add('');
        continue;
      }
      final number = RegExp(r'^([0-9]+)(s|min|h)?$').firstMatch(part);
      final amount = int.tryParse(number?[1] ?? '');
      if (amount == null) return null;
      final factor = switch (number?[2]) {
        'min' => 60,
        'h' => 3600,
        _ => 1,
      };
      if (amount > 9007199254740991 ~/ factor) return null;
      output.add((amount * factor).toString());
    }
    return (match[1] ?? '') + output.join('..');
  }

  @override
  String editorValue(String value) =>
      value.isEmpty || int.tryParse(value) != null ? '>=$value' : value;
}

final class Rule34VideoTypesOption extends SearchOption {
  Rule34VideoTypesOption(List<Rule34VideoType> types)
    : super(
        kind: SearchOptionKind.metadata,
        key: 'type',
        input: SearchOptionInput.choice,
        labelKey: 'rule34video_type',
        choices: [
          const SearchOptionChoice('rule34video_all', 'all'),
          for (final type in types)
            SearchOptionChoice(type.label, type.id.toString(), literal: true),
        ],
      );

  @override
  bool accepts(String value) {
    if (value == 'all') return true;
    final ids = value.split(',');
    return ids.toSet().length == ids.length &&
        ids.every(
          (id) => id != 'all' && choices.any((choice) => choice.value == id),
        );
  }
}
