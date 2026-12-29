import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/boorus/defaults/types.dart';
import '../../core/comments/types.dart';
import '../../core/configs/config/types.dart';
import '../../core/configs/create/create.dart';
import '../../core/downloads/filename/types.dart';
import '../../core/downloads/urls/types.dart';
import '../../core/http/client/coordination.dart';
import '../../core/posts/post/providers.dart';
import '../../core/posts/post/types.dart';
import '../../core/posts/rating/types.dart';
import '../../core/search/queries/types.dart';
import '../../core/search/following_topics/src/refresh/search_refresh_query_adapter.dart';
import '../../core/settings/providers.dart';
import '../../core/tags/autocompletes/types.dart';
import 'client_provider.dart';
import 'downloads/downloads.dart';
import 'posts.dart';
import 'viewer/comments.dart';
import 'search/query.dart';
import 'search/options.dart';

final class Rule34VideoRepository extends BooruRepositoryDefault {
  const Rule34VideoRepository({required this.ref});

  @override
  final Ref ref;

  @override
  BooruPostDataCodec<Rule34VideoPostData> get postDataCodec =>
      const Rule34VideoPostCodec();

  @override
  Dio dio(BooruConfigAuth config) => ref.watch(rule34VideoDioProvider(config));

  @override
  BooruSiteValidator siteValidator(BooruConfigAuth config) =>
      () async => isRule34VideoProfile(config);

  @override
  BooruLoginDetails loginDetails(BooruConfigAuth config) =>
      DefaultBooruLoginDetails(login: null, apiKey: null, url: config.url);

  @override
  AutocompleteRepository autocomplete(BooruConfigAuth config) =>
      AutocompleteRepositoryBuilder(
        autocomplete: (query) async {
          final term = rule34VideoTrailingTerm(query.text);
          if (!isEligibleRule34VideoSuggestion(term) ||
              !rule34VideoCanSuggest(config, query.searchProfile)) {
            return const [];
          }
          final kind =
              term!.kind ??
              Rule34VideoTermKind.values.asNameMap()[query.category] ??
              Rule34VideoTermKind.tag;
          final token = query.cancelToken;
          final matches = await runWithApiRequestContext(
            ApiRequestContext(
              replaySafety: ApiReplaySafety.safeRead,
              allowCooldownRetry: false,
              cancelToken: token,
              canStart: () => !(token?.isCancelled ?? false),
            ),
            () => ref
                .read(rule34VideoClientProvider(config))
                .suggest(
                  kind: kind,
                  query: term.prefix,
                  cancelToken: token,
                ),
          );
          return matches
              .map(
                (match) => AutocompleteData(
                  label: match.name,
                  value: rule34VideoEntityToken(
                    match.kind,
                    match.id,
                    name: match.name,
                  ),
                  type: AutocompleteData.tag,
                  category: rule34VideoSuggestionCategory(match.kind),
                  postCount: match.count,
                ),
              )
              .toList();
        },
      );

  @override
  SearchRefreshQueryAdapter searchRefreshQueryAdapter(BooruConfigAuth config) =>
      isRule34VideoProfile(config)
      ? const _Rule34VideoRefreshQueryAdapter()
      : const UnsupportedSearchRefreshQueryAdapter();

  @override
  Set<Rating> getGranularRatingOptions(BooruConfigAuth config) => {
    Rating.explicit,
  };

  @override
  PostLinkGenerator<Post> postLinkGenerator(BooruConfigAuth config) =>
      const Rule34VideoPostLinkGenerator();

  @override
  TagQueryComposer tagComposer(BooruConfigSearch config) =>
      _Rule34VideoQueryComposer(config.filter.alwaysIncludeTags);

  @override
  PostRepository<Post> post(BooruConfigSearch config) {
    final composer = tagComposer(config);
    (List<String>, Rule34VideoQuery)? previous;

    Future<PostResult<Post>> fetch(List<String> tags, int page) async {
      if (!rule34VideoAllowsExplicit(config.filter)) {
        return <Post>[].toResult(
          maxPage: 1,
          hasMore: false,
          exactResultCount: 0,
        );
      }
      final client = ref.read(rule34VideoClientProvider(config.auth));
      final token = ApiRequestContext.current().cancelToken;
      if (tags
              .map((tag) => tag.trim())
              .where((tag) => tag.isNotEmpty)
              .singleOrNull
          case final term?) {
        if (rule34VideoUploaderQueryId(term) case final id?) {
          final result = await client.memberVideos(
            id,
            page: page,
            cancelToken: token,
          );
          return [
            for (final item in result.items)
              rule34VideoPostFromItem(item, profileId: config.profileId),
          ].toResult(
            total: result.total,
            exactResultCount: _completeListingCount(result, page),
            maxPage: page + (result.hasMore ? 1 : 0),
            hasMore: result.hasMore,
          );
        }
      }
      final cached = previous;
      if (page == 1) previous = null;
      final query = page > 1 && cached != null && listEquals(cached.$1, tags)
          ? cached.$2
          : await Rule34VideoQuery.compile(
              tags,
              lookup: (kind, name) =>
                  client.suggest(kind: kind, query: name, cancelToken: token),
            );
      final result = await client.list(
        page: page,
        query: query.text,
        filters: query.filters,
        cancelToken: token,
      );
      if (page == 1 &&
          !(token?.isCancelled ?? false) &&
          tags.any(rule34VideoRequiresNameLookup)) {
        previous = (List.of(tags), query);
      }
      if (!(token?.isCancelled ?? false) && result.videoTypes.isNotEmpty) {
        final types = ref.read(rule34VideoTypesProvider(config.auth).notifier);
        final old = types.state;
        if (old.length != result.videoTypes.length ||
            result.videoTypes.indexed.any(
              (entry) =>
                  old[entry.$1].id != entry.$2.id ||
                  old[entry.$1].label != entry.$2.label,
            )) {
          types.state = result.videoTypes;
        }
      }
      return [
        for (final item in result.items)
          rule34VideoPostFromItem(item, profileId: config.profileId),
      ].toResult(
        total: result.total,
        exactResultCount: _completeListingCount(result, page),
        pageSize: result.items.isEmpty ? null : result.items.length,
        maxPage: page + (result.hasMore ? 1 : 0),
        hasMore: result.hasMore,
      );
    }

    return PostRepositoryBuilder(
      tagComposer: composer,
      splitQuery: (query) => [query],
      getSettings: () async =>
          ref.read(listingSettingsForAuthProvider(config.auth)),
      fetch: (tags, page, {limit, options}) => fetch(tags, page),
      // Use the original chip text so word spaces reach the site's search.
      fetchFromController: (controller, page, {limit, options}) =>
          fetch(composer.compose(controller.list), page),
      fetchSingle: (id, {options}) async {
        if (id is! NumericPostId ||
            id.value <= 0 ||
            !rule34VideoAllowsExplicit(config.filter)) {
          return null;
        }
        final detail = await ref
            .read(rule34VideoClientProvider(config.auth))
            .detail(
              id.value,
              cancelToken: ApiRequestContext.current().cancelToken,
            );
        return rule34VideoPostFromItem(
          detail.item,
          profileId: config.profileId,
          tags: detail.tags,
        );
      },
    );
  }

  @override
  CommentRepository<SimpleComment> comment(BooruConfigAuth config) =>
      Rule34VideoCommentRepository(ref.read(rule34VideoClientProvider(config)));

  @override
  DownloadSourceProvider downloadSource(BooruConfigAuth config) =>
      const Rule34VideoDownloadSource();

  @override
  DownloadFileUrlExtractor downloadFileUrlExtractor(BooruConfigAuth config) =>
      Rule34VideoDownloadExtractor(config);

  @override
  DownloadFilenameGenerator<Post> downloadFilenameBuilder(
    BooruConfigAuth config,
  ) => DownloadFileNameBuilder<Post>(
    defaultFileNameFormat: '{id}.{extension}',
    defaultBulkDownloadFileNameFormat: '{id}.{extension}',
    sampleData: kDanbooruPostSamples,
    hasMd5: false,
    tokenHandlers: const [],
  );
}

bool rule34VideoCanSuggest(BooruConfigAuth auth, BooruConfigSearch? profile) =>
    profile != null &&
    profile.profileId != null &&
    profile.auth == auth &&
    isRule34VideoProfile(auth) &&
    rule34VideoAllowsExplicit(profile.filter);

bool rule34VideoAllowsExplicit(BooruConfigSearchFilter filter) =>
    switch (filter.ratingFilter) {
      BooruConfigRatingFilter.none => true,
      BooruConfigRatingFilter.hideNSFW ||
      BooruConfigRatingFilter.hideExplicit => false,
      BooruConfigRatingFilter.custom =>
        !(filter.granularRatingFilters?.ratings.contains(Rating.explicit) ??
            false),
    };

final class _Rule34VideoQueryComposer implements TagQueryComposer {
  const _Rule34VideoQueryComposer(this.alwaysInclude);

  final AlwaysIncludedTags? alwaysInclude;

  @override
  List<String> compose(List<String> tags) {
    if (tags.length == 1 && rule34VideoUploaderQueryId(tags.single) != null) {
      return tags;
    }
    return [...?alwaysInclude?.tags, ...tags];
  }
}

final class _Rule34VideoRefreshQueryAdapter
    implements SearchRefreshQueryAdapter {
  const _Rule34VideoRefreshQueryAdapter();

  @override
  bool get isSupported => true;

  @override
  SearchRefreshQueryPlan plan(String query, {required DateTime? after}) =>
      SupportedSearchRefreshQueryPlan(
        query: rule34VideoUploaderQueryId(query) == null
            ? rule34VideoTrackingQuery(query)
            : query,
        orderedWindow: true,
      );
}

// The HTML total counts source cards, including cards the parser may reject.
int? _completeListingCount(Rule34VideoPage result, int page) =>
    page == 1 && !result.hasMore && result.total == result.items.length
    ? result.total
    : null;
