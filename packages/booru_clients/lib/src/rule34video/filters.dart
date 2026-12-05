enum Rule34VideoTermKind { tag, character, category, artist }

enum Rule34VideoMatchMode { all, any }

enum Rule34VideoDatePreset {
  any,
  past24Hours,
  past2Days,
  pastWeek,
  pastMonth,
  past3Months,
  pastYear,
  custom,
}

enum Rule34VideoQuality { any, hd, fullHd, ultraHd }

enum Rule34VideoUploaderFilter { all, verified, unverified }

enum Rule34VideoSort {
  newest,
  mostViewed,
  topRated,
  longest,
  random,
  mostRelevant,
}

final class Rule34VideoType {
  const Rule34VideoType({required this.id, required this.label});

  final int id;
  final String label;
}

final class Rule34VideoSuggestion {
  const Rule34VideoSuggestion({
    required this.kind,
    required this.id,
    required this.name,
    this.count,
  });

  final Rule34VideoTermKind kind;
  final int id;
  final String name;
  final int? count;
}

final class Rule34VideoFilters {
  const Rule34VideoFilters({
    this.includeTags = const {},
    this.excludeTags = const {},
    this.includeCategories = const {},
    this.excludeCategories = const {},
    this.includeArtists = const {},
    this.excludeArtists = const {},
    this.tagMatch = Rule34VideoMatchMode.all,
    this.categoryMatch = Rule34VideoMatchMode.all,
    this.artistMatch = Rule34VideoMatchMode.any,
    this.typeIds = const {},
    this.date = Rule34VideoDatePreset.any,
    this.dateFrom,
    this.dateTo,
    this.durationFrom,
    this.durationTo,
    this.quality = Rule34VideoQuality.any,
    this.uploaders = Rule34VideoUploaderFilter.all,
    this.sort,
  });

  /// Tags and characters use the same video-filter IDs and inclusion budget.
  final Set<int> includeTags;
  final Set<int> excludeTags;
  final Set<int> includeCategories;
  final Set<int> excludeCategories;
  final Set<int> includeArtists;
  final Set<int> excludeArtists;
  final Rule34VideoMatchMode tagMatch;
  final Rule34VideoMatchMode categoryMatch;
  final Rule34VideoMatchMode artistMatch;
  final Set<int> typeIds;
  final Rule34VideoDatePreset date;
  final DateTime? dateFrom;
  final DateTime? dateTo;
  final int? durationFrom;
  final int? durationTo;
  final Rule34VideoQuality quality;
  final Rule34VideoUploaderFilter uploaders;
  final Rule34VideoSort? sort;
}

String rule34VideoSortParameter(Rule34VideoSort sort) => switch (sort) {
  Rule34VideoSort.newest => 'post_date',
  Rule34VideoSort.mostViewed => 'video_viewed',
  Rule34VideoSort.topRated => 'rating',
  Rule34VideoSort.longest => 'duration',
  Rule34VideoSort.random => 'pseudo_rand',
  Rule34VideoSort.mostRelevant => '',
};

Map<String, String> rule34VideoFilterParameters(Rule34VideoFilters filters) {
  final groups = [
    filters.includeTags,
    filters.includeCategories,
    filters.includeArtists,
  ];
  if (groups.any((ids) => ids.length > 20)) {
    throw const FormatException('Rule34Video allows 20 inclusions per group');
  }
  if ([
    ...groups,
    filters.excludeTags,
    filters.excludeCategories,
    filters.excludeArtists,
    filters.typeIds,
  ].any((ids) => ids.any((id) => id <= 0 || id > 9007199254740991))) {
    throw const FormatException('Invalid Rule34Video filter ID');
  }
  final minDuration = filters.durationFrom ?? 0;
  final maxDuration = filters.durationTo;
  if (minDuration < 0 ||
      minDuration > 999999 ||
      (maxDuration != null &&
          (maxDuration > 999999 || minDuration >= maxDuration))) {
    throw const FormatException('Invalid Rule34Video duration range');
  }
  final start = _dateParameter(filters.dateFrom);
  final end = _dateParameter(filters.dateTo);
  final custom = filters.date == Rule34VideoDatePreset.custom;
  if (custom
      ? (start == null && end == null) ||
            (start != null && end != null && start.compareTo(end) > 0)
      : start != null || end != null) {
    throw const FormatException('Invalid Rule34Video date range');
  }
  final date = switch (filters.date) {
    Rule34VideoDatePreset.any => null,
    Rule34VideoDatePreset.past24Hours => '1',
    Rule34VideoDatePreset.past2Days => '2',
    Rule34VideoDatePreset.pastWeek => '3',
    Rule34VideoDatePreset.pastMonth => '4',
    Rule34VideoDatePreset.past3Months => '5',
    Rule34VideoDatePreset.pastYear => '6',
    Rule34VideoDatePreset.custom => start,
  };
  final exclusions = [
    for (final id in filters.excludeTags) 'tag:$id',
    for (final id in filters.excludeCategories) 'cat:$id',
    for (final id in filters.excludeArtists) 'model:$id',
  ];
  return {
    if (filters.includeTags.isNotEmpty)
      'tag_ids': _group(filters.includeTags, filters.tagMatch),
    if (filters.includeCategories.isNotEmpty)
      'category_ids': _group(filters.includeCategories, filters.categoryMatch),
    if (filters.includeArtists.isNotEmpty)
      'model_ids': _group(filters.includeArtists, filters.artistMatch),
    if (exclusions.isNotEmpty) 'temp_skip_items': exclusions.join(','),
    if (filters.typeIds.isNotEmpty) ...{
      'flag1': filters.typeIds.join(','),
      'rd_flag1': '1',
    },
    'post_date_from': ?date,
    'post_date_to': ?end,
    if (minDuration > 0) 'duration_from': '$minDuration',
    if (maxDuration != null) 'duration_to': '$maxDuration',
    if (filters.quality != Rule34VideoQuality.any)
      'is_hd': switch (filters.quality) {
        Rule34VideoQuality.any => '',
        Rule34VideoQuality.hd => '1',
        Rule34VideoQuality.fullHd => '2',
        Rule34VideoQuality.ultraHd => '3',
      },
    if (filters.uploaders != Rule34VideoUploaderFilter.all)
      'flag2': switch (filters.uploaders) {
        Rule34VideoUploaderFilter.all => '',
        Rule34VideoUploaderFilter.verified => '1',
        Rule34VideoUploaderFilter.unverified => '2',
      },
  };
}

String _group(Set<int> ids, Rule34VideoMatchMode match) =>
    '${match == Rule34VideoMatchMode.all ? 'all,' : ''}${ids.join(',')}';

String? _dateParameter(DateTime? value) {
  if (value == null) return null;
  if (value.year < 1970 || value.year > 2100) {
    throw const FormatException('Invalid Rule34Video calendar date');
  }
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '${value.year}-$month-$day';
}
