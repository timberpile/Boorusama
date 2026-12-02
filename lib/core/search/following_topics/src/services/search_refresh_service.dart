import '../../../../../boorus/rule34video/search/query.dart';
import '../../../../boorus/booru/types.dart';

// Package imports:
import 'package:clock/clock.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../../configs/config/types.dart';
import '../../../../bookmarks/src/types/pool_bookmark_capability.dart';
import '../types/feed_series_membership.dart';
import 'feed_series_enrichment.dart';
import '../../../../errors/types.dart';
import '../../../../http/client/coordination.dart';
import '../../../../http/client/types.dart';
import '../../../../posts/post/types.dart';
import '../refresh/chronological_search_scanner.dart';
import '../refresh/gallery_topic_refresh_source.dart';
import '../refresh/search_refresh_query_adapter.dart';
import '../refresh/search_refresh_fetch_policy.dart';
import '../types/search_post_preview.dart';
import '../types/topic_feed.dart';
import '../types/search_refresh.dart';
import '../types/following_topic.dart';
import '../types/following_topic_repository.dart';

typedef SearchPostRepositoryResolver = PostRepository<Post> Function(
  BooruConfig config,
);
typedef SearchPostDataCodecResolver = BooruPostDataCodec? Function(
  BooruConfig config,
);
typedef SearchRefreshQueryAdapterResolver = SearchRefreshQueryAdapter Function(
  BooruConfigAuth config,
);

class SearchRefreshService {
  SearchRefreshService({
    required this.repository,
    required this.resolvePostRepository,
    required this.resolveQueryAdapter,
    required this.scanner,
    this.resolvePostDataCodec,
    this.resolveRule34VideoNames,
    this.resolveSeriesCapability,
    this.resolveGallerySource,
    Clock clock = const Clock(),
  }) : _clock = clock;

  final FollowingTopicRepository repository;
  final SearchPostRepositoryResolver resolvePostRepository;
  final SearchPostDataCodecResolver? resolvePostDataCodec;
  final Future<String> Function(BooruConfig, String)? resolveRule34VideoNames;
  final PoolBookmarkCapability? Function(BooruConfig)? resolveSeriesCapability;
  final SearchRefreshQueryAdapterResolver resolveQueryAdapter;
  final GalleryTopicRefreshSource? Function(BooruConfigAuth)?
  resolveGallerySource;
  final ChronologicalSearchScanner scanner;
  final Clock _clock;

  Future<SearchRefreshOutcome> refresh(
    FollowingTopic topic,
    BooruConfig config, {
    bool Function()? automatic,
    bool requireFullSnapshot = false,
    int snapshotPostLimit = 1000,
  }) async {
    if (!_requestCurrent()) return const SearchRefreshDiscarded();
    if (resolveGallerySource?.call(config.auth) case final fetch?) {
      return _refreshGallery(topic, config, fetch, automatic: automatic);
    }
    final store = repository;
    final feeds = store is FollowingRefreshPublicationStore
        ? (await (store as FollowingRefreshPublicationStore)
                  .readRefreshPublication(topic.id, includeFeeds: true))
              .feeds
        : (await store.getFeeds())
              .where((feed) => feed.sourceIds.contains(topic.id))
              .toList();
    if (!_requestCurrent()) return const SearchRefreshDiscarded();
    final feedGenerations = {
      for (final feed in feeds) feed.id: feed.cacheGeneration,
    };
    final startedAt = _clock.now().toUtc();
    final checkpoint = topic.lastSuccessfulCheckAt;
    final baseline = checkpoint == null;
    SearchScanResult scan;
    var delta = false;
    var initialPosts = const <Post>[];
    String? resolvedQuery;
    try {
      if (config.auth.booruType == BooruType.rule34video &&
          rule34VideoRequiresNameLookup(topic.query)) {
        final resolve = resolveRule34VideoNames;
        if (ApiRequestContext.current().isPassive || resolve == null) {
          return const SearchRefreshFailed(SearchRefreshErrorKind.query);
        }
        resolvedQuery = await resolve(config, topic.query);
        if (!_requestCurrent()) return const SearchRefreshDiscarded();
      }
      final plan = resolveQueryAdapter(config.auth).plan(
        resolvedQuery ?? topic.query,
        after: null,
      );
      switch (plan) {
        case UnsupportedSearchRefreshQueryPlan():
          scan = const FailedSearchScan(SearchRefreshErrorKind.unsupported);
        case SupportedSearchRefreshQueryPlan(:final query):
          final fetchPlan = planSearchRefreshFetch(
            booruType: config.auth.booruType,
            siteUrl: config.url,
            query: query,
            afterPostId: topic.highestSeenPostId,
            requireFullSnapshot: baseline,
          );
          delta = fetchPlan.delta;
          final posts = resolvePostRepository(config);
          var cursor = topic.highestSeenPostId;
          Future<Either<SearchRefreshErrorKind, PostResult<Post>>> fetchPage(
            int page,
            int limit,
          ) async {
            final request = delta
                ? planSearchRefreshFetch(
                    booruType: config.auth.booruType,
                    siteUrl: config.url,
                    query: query,
                    afterPostId: cursor,
                  )
                : fetchPlan;
            final result =
                (await posts
                        .getPosts(
                          request.query,
                          delta ? 1 : page,
                          limit: limit,
                          options: PostFetchOptions.raw,
                        )
                        .run())
                    .mapLeft((error) {
                      if (error is RateLimitedError ||
                          error is RequestCancelledError) {
                        throw error;
                      }
                      return _mapError(error);
                    });
            if (!delta) return result;
            // Keyset pagination always requests page one above the last ID.
            // Reject a server that ignores the filter/order before advancing
            // the durable checkpoint. Offset pagination can skip deletions.
            return result.flatMap((page) {
              var previous = cursor!;
              for (final post in page.posts) {
                if (post.id <= previous) {
                  return Either.left(SearchRefreshErrorKind.unsupported);
                }
                previous = post.id;
              }
              cursor = previous;
              return Either.right(page);
            });
          }
          scan = plan.orderedWindow
              ? await scanner.scanOrderedWindow(
                  fetchPage: fetchPage,
                  previous: topic.orderedPostWindow,
                  snapshotLimit: requireFullSnapshot ? snapshotPostLimit : null,
                )
              : await scanner.scanSnapshot(
                  fetchPage: fetchPage,
                  requestLimit: fetchPlan.limit,
                  maxPages: delta
                      ? (1000 / fetchPlan.limit).ceil()
                      : requireFullSnapshot
                      ? (snapshotPostLimit / fetchPlan.limit).ceil()
                      : 1,
                );
          if (requireFullSnapshot && delta && scan is LoadedSearchSnapshot) {
            final snapshotPlan = planSearchRefreshFetch(
              booruType: config.auth.booruType,
              siteUrl: config.url,
              query: query,
              requireFullSnapshot: true,
            );
            final snapshot = await scanner.scanSnapshot(
              requestLimit: snapshotPlan.limit,
              maxPages: (snapshotPostLimit / snapshotPlan.limit).ceil(),
              fetchPage: (page, limit) async =>
                  (await posts
                          .getPosts(
                            snapshotPlan.query,
                            page,
                            limit: limit,
                            options: PostFetchOptions.raw,
                          )
                          .run())
                      .mapLeft((error) {
                        if (error is RateLimitedError ||
                            error is RequestCancelledError) {
                          throw error;
                        }
                        return _mapError(error);
                      }),
            );
            switch (snapshot) {
              case LoadedSearchSnapshot(:final posts):
                initialPosts = posts;
              case FailedSearchScan():
                scan = snapshot;
            }
          }
      }
    } catch (error) {
      if (error is RateLimitedError) {
        return SearchRefreshDeferred(error.retryAt);
      }
      if (error is RequestCancelledError ||
          (ApiRequestContext.current().cancelToken?.isCancelled ?? false)) {
        return const SearchRefreshDiscarded();
      }
      scan = FailedSearchScan(_mapError(error));
    }

    if ((ApiRequestContext.current().cancelToken?.isCancelled ?? false) ||
        !(ApiRequestContext.current().canStart?.call() ?? true)) {
      return const SearchRefreshDiscarded();
    }
    switch (scan) {
      case FailedSearchScan(:final kind):
        return _fail(topic, startedAt, kind);
      case LoadedSearchSnapshot(
        :final posts,
        :final truncated,
        :final orderedWindow,
      ):
        final needsBaseline = orderedWindow == null
            ? baseline
            : topic.orderedPostWindow == null;
        final previews = <SearchPostPreview>[];
        for (final post in posts) {
          if (post.createdAt == null && orderedWindow == null) {
            return _fail(topic, startedAt, SearchRefreshErrorKind.unsupported);
          }
          previews.add(
            SearchPostPreview(
              postId: post.id,
              postCreatedAt: post.createdAt?.toUtc(),
              thumbnailUrl: post.thumbnailImageUrl,
              sampleUrl: post.sampleImageUrl,
              discoveredAt: startedAt,
            ),
          );
        }
        final origin = PostOrigin.fromSource(
          booruType: config.auth.booruType,
          booruId: config.booruId,
          source: config.url,
          profileIdHint: config.anonymousReadScope == null ? config.id : null,
        );
        final incoming = [
          for (final post in [...initialPosts, ...posts])
            post.copyWith(origin: origin),
        ];
        final memberships = await _seriesForRefresh(
          topic,
          config,
          incoming,
          feeds,
        );
        if (!_requestCurrent()) return const SearchRefreshDiscarded();
        final committed = await repository.commitRefresh(
          SearchRefreshCommit(
            topicId: topic.id,
            expectedFeedGenerations: feedGenerations,
            canCommit: _commitGuard(),
            automaticResolver: automatic,
            feedSeriesMemberships: memberships,
            feedPosts: [
              for (final post in incoming)
                feedPostSnapshotFromPost(
                  post,
                  dataCodec: resolvePostDataCodec?.call(config),
                ),
            ],
            expectedCreatedAt: topic.createdAt,
            expectedRevision: topic.runtimeRevision,
            expectedCheckpoint: checkpoint,
            startedAt: startedAt,
            identityRetentionBoundary: startedAt.subtract(
              const Duration(minutes: 5),
            ),
            baseline: needsBaseline,
            delta: delta,
            truncated: truncated,
            orderedWindow: orderedWindow,
            resolvedQuery: resolvedQuery,
            discoveredPosts: previews,
          ),
        );
        if (committed == null) return const SearchRefreshDiscarded();
        return SearchRefreshSucceeded(
          topic: committed,
          detectedNewPosts: orderedWindow != null
              ? orderedWindow.newCount > 0
              : switch (topic.highestSeenPostId) {
                  final previousId? when !baseline => previews.any(
                    (post) => post.postId > previousId,
                  ),
                  _ => false,
                },
          baseline: needsBaseline,
        );
    }
  }

  bool _requestCurrent() =>
      !(ApiRequestContext.current().cancelToken?.isCancelled ?? false) &&
      (ApiRequestContext.current().canStart?.call() ?? true);

  Future<SearchRefreshOutcome> _refreshGallery(
    FollowingTopic topic,
    BooruConfig config,
    GalleryTopicRefreshSource fetch, {
    required bool Function()? automatic,
  }) async {
    final query = topic.query;
    final startedAt = _clock.now().toUtc();
    if (query.trim().isEmpty) {
      return _fail(topic, startedAt, SearchRefreshErrorKind.unsupported);
    }
    final result = await tryFetchRemoteData(fetcher: () => fetch(config, query))
        .run();
    if (!_requestCurrent()) return const SearchRefreshDiscarded();
    return result.fold<Future<SearchRefreshOutcome>>(
      (error) => switch (error) {
        RateLimitedError(:final retryAt) => Future.value(
          SearchRefreshDeferred(retryAt),
        ),
        RequestCancelledError() => Future.value(const SearchRefreshDiscarded()),
        _ => _fail(topic, startedAt, _mapError(error)),
      },
      (page) async {
        final ids = page.ids;
        if (ids.length > GalleryTopicRefreshPage.maxResults ||
            ids.isEmpty && page.hasMore) {
          return _fail(topic, startedAt, SearchRefreshErrorKind.pagination);
        }
        int? previous;
        for (final id in ids) {
          if (id <= 0 || previous != null && id >= previous) {
            return _fail(topic, startedAt, SearchRefreshErrorKind.pagination);
          }
          previous = id;
        }
        final baseline = topic.lastSuccessfulCheckAt == null;
        final previousId = topic.highestSeenPostId ?? -1;
        final foundNew = !baseline && ids.isNotEmpty && ids.first > previousId;
        final committed = await repository.commitRefresh(
          SearchRefreshCommit(
            topicId: topic.id,
            expectedCreatedAt: topic.createdAt,
            expectedRevision: topic.runtimeRevision,
            expectedCheckpoint: topic.lastSuccessfulCheckAt,
            startedAt: startedAt,
            identityRetentionBoundary: startedAt,
            baseline: baseline,
            truncated: foundNew && page.hasMore && ids.last > previousId,
            automaticResolver: automatic,
            canCommit: _commitGuard(),
            matchedGalleryIds: ids,
            discoveredPosts: [
              for (final id in ids)
                if (page.coverUrls[id] case final cover?)
                  SearchPostPreview(
                    postId: id,
                    postCreatedAt: null,
                    thumbnailUrl: cover.toString(),
                    sampleUrl: null,
                    discoveredAt: startedAt,
                  ),
            ],
          ),
        );
        if (committed == null) return const SearchRefreshDiscarded();
        return SearchRefreshSucceeded(
          topic: committed,
          detectedNewPosts: foundNew,
          baseline: baseline,
        );
      },
    );
  }

  Future<Map<String, FeedSeriesMembership>> _seriesForRefresh(
    FollowingTopic topic,
    BooruConfig config,
    List<Post> incoming,
    List<TopicFeed> feeds,
  ) async {
    final resolve = resolveSeriesCapability;
    if (resolve == null || feeds.isEmpty || !_requestCurrent()) return {};
    try {
      final candidates = <Post>[...incoming];
      for (final feed in feeds) {
        for (final snapshot in feed.posts) {
          final origin = PostOrigin.fromSnapshot(snapshot.origin);
          if (!feedSeriesMatchesConfig(origin, config)) continue;
          final cached =
              feed.seriesMemberships[feedSeriesPostKey(
                origin,
                feedPostId(snapshot),
              )];
          if (cached == null ||
              (cached.sourceId == topic.id &&
                  cached.sourceRevision != topic.runtimeRevision)) {
            candidates.add(
              decodeFeedPost(
                snapshot,
                dataCodec: resolvePostDataCodec?.call(config),
              ),
            );
          }
        }
      }
      return await enrichFeedSeries(
        config: config,
        source: topic,
        posts: candidates,
        capability: resolve(config),
        isCurrent: _requestCurrent,
      );
    } on Object {
      // Optional enrichment never discards a successful Post refresh.
      return {};
    }
  }

  Future<SearchRefreshOutcome> _fail(
    FollowingTopic topic,
    DateTime startedAt,
    SearchRefreshErrorKind kind,
  ) async {
    final saved = await repository.recordRefreshFailure(
      topic.id,
      expectedCreatedAt: topic.createdAt,
      expectedRevision: topic.runtimeRevision,
      attemptedAt: startedAt,
      kind: kind,
      canCommit: _commitGuard(),
    );
    return saved == null
        ? const SearchRefreshDiscarded()
        : SearchRefreshFailed(kind);
  }

  bool Function() _commitGuard() {
    final context = ApiRequestContext.current();
    return () =>
        !(context.cancelToken?.isCancelled ?? false) &&
        (context.canStart?.call() ?? true);
  }

  SearchRefreshErrorKind _mapError(Object error) => switch (error) {
    AppError(type: AppErrorType.loadDataFromServerFailed) =>
      SearchRefreshErrorKind.parsing,
    AppError() => SearchRefreshErrorKind.network,
    ServerError(httpStatusCode: 401 || 403) =>
      SearchRefreshErrorKind.authentication,
    Rule34VideoQueryException() => SearchRefreshErrorKind.query,
    ServerError(httpStatusCode: 400) => SearchRefreshErrorKind.query,
    ServerError(httpStatusCode: 422) => SearchRefreshErrorKind.tagLimit,
    ServerError(httpStatusCode: 410) => SearchRefreshErrorKind.pagination,
    ServerError(httpStatusCode: 429) => SearchRefreshErrorKind.rateLimited,
    ServerError(:final httpStatusCode)
        when httpStatusCode != null && httpStatusCode >= 500 =>
      SearchRefreshErrorKind.network,
    UnknownError(:final error) => _mapError(error),
    FormatException() || TypeError() => SearchRefreshErrorKind.parsing,
    _ => SearchRefreshErrorKind.other,
  };
}
