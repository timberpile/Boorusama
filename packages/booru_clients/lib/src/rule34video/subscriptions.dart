import 'filters.dart';
import 'urls.dart';

const rule34VideoSubscriptionsPath = '/my/subscriptions/';
const rule34VideoSubscriptionsBlock =
    'list_videos_videos_from_my_subscriptions';

// The account page uses signed IDs within each field. Browse has a different
// contract for exclusions and type selections.
Map<String, String> rule34VideoSubscriptionParameters(
  String query,
  Rule34VideoFilters filters,
) {
  String group(Set<int> include, Set<int> exclude, Rule34VideoMatchMode match) {
    if (include.length > 20 || exclude.length > 20) {
      throw const FormatException('Too many Rule34Video subscription filters');
    }
    return [
      if (include.isNotEmpty && match == Rule34VideoMatchMode.all) 'all',
      ...include,
      for (final id in exclude) -id,
    ].join(',');
  }

  final fields = {
    'q': query.trim(),
    'tag_ids': group(
      filters.includeTags,
      filters.excludeTags,
      filters.tagMatch,
    ),
    'category_ids': group(
      filters.includeCategories,
      filters.excludeCategories,
      filters.categoryMatch,
    ),
    'model_ids': group(
      filters.includeArtists,
      filters.excludeArtists,
      filters.artistMatch,
    ),
    'groups': filters.typeIds.join(','),
  }..removeWhere((_, value) => value.isEmpty);
  return fields;
}

Uri rule34VideoSubscriptionsUri({
  required int page,
  required String query,
  required Rule34VideoFilters filters,
}) {
  if (page < 1) throw ArgumentError.value(page, 'page');
  final params = {
    ...rule34VideoSubscriptionParameters(query, filters),
    if (page > 1) ...{
      'mode': 'async',
      'function': 'get_block',
      'block_id': rule34VideoSubscriptionsBlock,
      'sort_by': '',
      'from': '$page',
    },
  };
  return rule34VideoSite
      .resolve(rule34VideoSubscriptionsPath)
      .replace(
        queryParameters: params.isEmpty ? null : params,
      );
}

bool rule34VideoAllowsSubscriptions(Uri uri) {
  if (!isRule34VideoOrigin(uri) || uri.path != rule34VideoSubscriptionsPath) {
    return false;
  }
  final params = uri.queryParametersAll;
  if (params.values.any((values) => values.length != 1)) return false;
  final query = uri.queryParameters;
  final page = int.tryParse(query['from'] ?? '');
  final continuation =
      page != null &&
      page > 1 &&
      query['mode'] == 'async' &&
      query['function'] == 'get_block' &&
      query['block_id'] == rule34VideoSubscriptionsBlock &&
      query['sort_by'] == '';
  final fields = Map.of(query);
  if (continuation) {
    fields.removeWhere(
      (key, _) => const {
        'mode',
        'function',
        'block_id',
        'sort_by',
        'from',
      }.contains(key),
    );
  }
  return fields.entries.every(
    (field) => switch (field.key) {
      'q' => field.value.isNotEmpty,
      'groups' => _groupIds.hasMatch(field.value),
      'tag_ids' ||
      'category_ids' ||
      'model_ids' => _signedIds.hasMatch(field.value),
      _ => false,
    },
  );
}

final _groupIds = RegExp(r'^[1-9][0-9]*(?:,[1-9][0-9]*)*$');
final _signedIds = RegExp(r'^(?:all,)?-?[1-9][0-9]*(?:,-?[1-9][0-9]*)*$');
