import '../../../boorus/rule34video/search/query.dart';
import '../../boorus/booru/types.dart';
import '../../configs/config/types.dart';
import '../../posts/filter/src/types/post_media_filter.dart';
import '../queries/tag_query_composer.dart';
import '../selected_tags/types.dart';
import 'catalog/philomena.dart';
import 'media_format_catalog.dart';
import 'search_option.dart';

final _compoundQuery = RegExp(
  r'[(){}|&!"\x27]|\b(?:or|and)\b',
  caseSensitive: false,
);
final _durationInQuery = RegExp(
  r'(?:^|[\s,])[-~]?duration(?:\.[a-z]+)?\s*:',
  caseSensitive: false,
);
final _formatInQuery = RegExp(
  r'(?:^|[\s,])[-~]?(?:filetype|type|original_format|mime_type)\s*:',
  caseSensitive: false,
);

/// Each condition uses native filtering only when the endpoint can express
/// the whole condition alongside the user's query and profile conditions.
MediaFilterPlan resolveMediaFilter(
  BooruConfigSearch config,
  PostMediaFilter filter,
  String query,
) {
  final configuredQuery = [
    ...?config.filter.alwaysIncludeTags?.tags,
    query,
  ].join(' ');
  final dialect = _nativeDialect(config.auth);
  if (!filter.isActive ||
      dialect == null ||
      _compoundQuery.hasMatch(configuredQuery)) {
    return (nativeTerms: const [], localFilter: filter);
  }

  final duration =
      filter.filtersDuration && !_durationInQuery.hasMatch(configuredQuery)
      ? _durationTerm(dialect, filter, query, configuredQuery)
      : null;
  final format =
      filter.formats.isNotEmpty && !_formatInQuery.hasMatch(configuredQuery)
      ? _formatTerm(dialect, config, filter.formats, query)
      : null;
  return (
    nativeTerms: [?duration, ?format],
    localFilter: PostMediaFilter(
      minimumSeconds: duration == null ? filter.minimumSeconds : null,
      maximumSeconds: duration == null ? filter.maximumSeconds : null,
      formats: format == null ? filter.formats : const {},
      mediaType: filter.mediaType,
    ),
  );
}

BooruType? _nativeDialect(BooruConfigAuth auth) {
  final host = Uri.tryParse(auth.url)?.host;
  return switch (auth.booruType) {
    BooruType.danbooru when host == 'danbooru.donmai.us' => BooruType.danbooru,
    BooruType.e621 when const {'e621.net', 'e926.net'}.contains(host) =>
      BooruType.e621,
    BooruType.philomena when host == 'derpibooru.org' => BooruType.philomena,
    BooruType.rule34video when host == 'rule34video.com' =>
      BooruType.rule34video,
    _ => null,
  };
}

String? _durationTerm(
  BooruType dialect,
  PostMediaFilter filter,
  String query,
  String configuredQuery,
) {
  final min = filter.minimumSeconds;
  final max = filter.maximumSeconds;
  final value = switch ((min, max)) {
    (final min?, final max?) => '${_seconds(min)}..${_seconds(max)}',
    (final min?, null) => '>=${_seconds(min)}',
    (null, final max?) => '<=${_seconds(max)}',
    _ => null,
  };
  if (value == null || value.contains('e')) return null;
  return switch (dialect) {
    BooruType.danbooru => 'duration:$value',
    // e621/e926 count duration: against the server's tag budget.
    BooruType.philomena when min != null && min > 0 =>
      const PhilomenaComparisonOption(
        key: 'duration',
        input: SearchOptionInput.decimal,
        labelKey: 'duration',
        descriptionKey: 'seconds',
      ).compose(value),
    BooruType.rule34video
        when rule34VideoUploaderQueryId(query) == null &&
            rule34VideoUploaderQueryId(configuredQuery) == null &&
            rule34VideoAcceptsDuration(value) =>
      'duration:$value',
    _ => null,
  };
}

String? _formatTerm(
  BooruType dialect,
  BooruConfigSearch config,
  Set<OriginalMediaFormat> formats,
  String query,
) {
  final names = [
    for (final format in OriginalMediaFormat.values)
      if (formats.contains(format)) format.name,
  ];
  return switch (dialect) {
    BooruType.danbooru when mediaFormatsFor(dialect).containsAll(formats) =>
      'filetype:${names.join(',')}',
    BooruType.e621
        when mediaFormatsFor(dialect).containsAll(formats) &&
            _e621FormatsFitTagLimit(config, query, names.length) =>
      names.length == 1
          ? 'filetype:${names.single}'
          : '( ${names.map((name) => '~filetype:$name').join(' ')} )',
    BooruType.philomena when mediaFormatsFor(dialect).containsAll(formats) =>
      names.length == 1
          ? 'original_format:${names.single}'
          : '(${names.map((name) => 'original_format:$name').join(' OR ')})',
    _ => null,
  };
}

bool _e621FormatsFitTagLimit(
  BooruConfigSearch config,
  String query,
  int formatCount,
) {
  // Each member of a format OR group costs one tag slot. Count the profile's
  // query terms too, including rating filters. Counting free terms is safe.
  const tagLimit = 40;
  final terms = LegacyTagQueryComposer(config: config).compose([query]);
  return RegExp(r'\S+').allMatches(terms.join(' ')).length + formatCount <=
      tagLimit;
}

String _seconds(double value) =>
    value.toString().replaceFirst(RegExp(r'\.0$'), '');

SearchTagSet withMediaFilterTerms(SearchTagSet tags, List<String> terms) =>
    terms.isEmpty ? tags : tags.clone()
      ..addTags(terms.map((term) => TagSearchItem.raw(tag: term)).toList());

String appendMediaFilterTerms(String query, List<String> terms) =>
    terms.isEmpty ? query : [if (query.isNotEmpty) query, ...terms].join(' ');
