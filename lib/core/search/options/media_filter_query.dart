import '../../../boorus/rule34video/search/query.dart';
import '../../boorus/booru/types.dart';
import '../../configs/config/types.dart';
import '../../posts/filter/src/types/post_media_filter.dart';
import '../selected_tags/types.dart';
import 'catalog/philomena.dart';
import 'search_option.dart';

/// Returns only predicates the active endpoint can combine with this query.
List<String> nativeMediaFilterTerms(
  BooruConfigSearch config,
  PostMediaFilter filter,
  String query,
) {
  if (!filter.isActive) return const [];
  final auth = config.auth;
  final host = Uri.tryParse(auth.url)?.host;
  final configuredQuery = [
    ...?config.filter.alwaysIncludeTags?.tags,
    query,
  ].join(' ');
  // Leave raw expressions and user-supplied duration predicates intact.
  if (RegExp(
    r'[(){}|&!"\x27]|\b(?:or|and)\b|(?:^|[\s,])[-~]?duration(?:\.[a-z]+)?\s*:',
    caseSensitive: false,
  ).hasMatch(configuredQuery)) {
    return const [];
  }

  final min = filter.minimumSeconds;
  final max = filter.maximumSeconds;
  final value = switch ((min, max)) {
    (final min?, final max?) => '${_seconds(min)}..${_seconds(max)}',
    (final min?, null) => '>=${_seconds(min)}',
    (null, final max?) => '<=${_seconds(max)}',
    _ => null,
  };
  if (value == null || value.contains('e')) return const [];
  return switch (auth.booruType) {
    BooruType.danbooru when host == 'danbooru.donmai.us' => ['duration:$value'],
    // e621/e926 count duration: against the server's tag budget.
    BooruType.philomena
        when host == 'derpibooru.org' && min != null && min > 0 =>
      [
        const PhilomenaComparisonOption(
          key: 'duration',
          input: SearchOptionInput.decimal,
          labelKey: 'duration',
          descriptionKey: 'seconds',
        ).compose(value)!,
      ],
    BooruType.rule34video
        when host == 'rule34video.com' &&
            rule34VideoUploaderQueryId(query) == null &&
            rule34VideoUploaderQueryId(configuredQuery) == null &&
            rule34VideoAcceptsDuration(value) =>
      ['duration:$value'],
    _ => const [],
  };
}

String _seconds(double value) =>
    value.toString().replaceFirst(RegExp(r'\.0$'), '');

SearchTagSet withMediaFilterTerms(SearchTagSet tags, List<String> terms) =>
    terms.isEmpty ? tags : tags.clone()
      ..addTags(terms.map((term) => TagSearchItem.raw(tag: term)).toList());

String appendMediaFilterTerms(String query, List<String> terms) =>
    terms.isEmpty ? query : [if (query.isNotEmpty) query, ...terms].join(' ');
