// Dart imports:
import 'dart:async';

// Flutter imports:
import 'package:flutter/widgets.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';

// Project imports:
import '../../../../../core/configs/config/types.dart';
import '../../../../../core/downloads/urls/types.dart';
import '../../../../../core/posts/favorites/providers.dart';
import '../../../../../core/posts/favorites/src/types/favorite_interruption.dart';
import '../../../../../core/http/client/coordination.dart';
import '../../../../../core/posts/post/providers.dart';
import '../../../../../core/posts/post/types.dart';
import '../../../../../core/settings/providers.dart';
import '../../../../../core/settings/src/types/utils.dart';
import '../../../../../foundation/loggers/providers.dart';
import '../../../../../foundation/platform.dart';
import '../../../api_read_authority.dart';
import '../../../blacklist/providers.dart';
import '../../../client_provider.dart';
import '../../../configs/providers.dart';
import '../../../constants.dart';
import '../../../tags/_shared/tag_list_notifier.dart';
import '../../../tags/tag/providers.dart';
import '../../../users/user/providers.dart';
import '../../favorites/src/types/favorite.dart';
import '../../votes/providers.dart';
import 'converter.dart';
import 'danbooru_post.dart' show kCensoredTags;
import 'danbooru_post_data.dart';

/// Browse can defer account enrichment once its blacklist policy allows it.
final class DanbooruBrowseFetchOptions extends PostFetchOptions {
  const DanbooruBrowseFetchOptions({required this.isCurrent});

  final bool Function() isCurrent;
}

/// Marks a Favorites page read whose owning profile must still be active.
final class DanbooruOwnFavoritesFetchOptions extends PostFetchOptions {
  const DanbooruOwnFavoritesFetchOptions({
    required this.owner,
    required this.isCurrent,
    this.retrySelfProof = false,
    this.onVerification,
  });

  final String owner;
  final bool Function() isCurrent;
  final bool retrySelfProof;
  final void Function(List<int> ids, FavoriteVerification? status)?
  onVerification;
}

final danbooruPostRepoProvider =
    Provider.family<PostRepository<Post>, BooruConfigSearch>((
      ref,
      config,
    ) {
      final client = ref.watch(danbooruClientProvider(config.auth));
      final tagComposer = ref.watch(danbooruTagQueryComposerProvider(config));
      var disposed = false;
      ref.onDispose(() => disposed = true);

      return PostRepositoryBuilder(
        onConsumePreparedPosts: (posts) async {
          await transformPosts(
            ref,
            PostResult(posts: posts, total: null),
            config,
          );
        },
        tagComposer: tagComposer,
        fetchSingle: (id, {options}) async {
          final numericId = id as NumericPostId?;

          if (numericId == null) return Future.value();

          final post = await client.getPost(numericId.value);

          return post != null ? postDtoToPost(post, null) : null;
        },
        fetch: (tags, page, {limit, options}) async {
          final pageSize = limit == null
              ? null
              : effectivePostsPerPage(config.auth.booruType, limit);
          // XHR cannot verify the listing, so Web retains ordinary lookups.
          final observeOwnFavorites =
              isNotWeb() &&
                  options is DanbooruOwnFavoritesFetchOptions &&
                  options.owner == config.auth.login &&
                  config.auth.anonymousReadScope == null &&
                  ref
                      .read(danbooruLoginDetailsProvider(config.auth))
                      .hasLogin() &&
                  _hasExactFavoritesOwner(tags, options.owner)
              ? _beginOwnFavoritesRead(ref, config.auth, options)
              : null;
          final fetched = observeOwnFavorites == null
              ? (
                  value: await client.getPosts(
                    page: page,
                    tags: tags,
                    limit: pageSize,
                  ),
                  verified: false,
                )
              : await readDanbooruWithAuthority(
                  config.auth,
                  '/posts.json',
                  query: {
                    if (tags.isNotEmpty) 'tags': tags.join(' '),
                    'page': page,
                    'limit': ?pageSize,
                  },
                  fetch: (receive) => client.getPosts(
                    page: page,
                    tags: tags,
                    limit: pageSize,
                    onResponse: receive,
                  ),
                );
          final metadata = PostMetadata(
            page: page,
            search: tags.join(' '),
            limit: pageSize,
          );
          final posts = fetched.value
              .map((post) => postDtoToPost(post, metadata))
              .toList();

          int? total;
          bool? hasMore;
          final rawUniquePostCount = posts
              .map((post) => post.id)
              .toSet()
              .length;
          if (!(options?.prepareGroupRows ?? false) &&
              tags.any(danbooruParentSearchTerm.hasMatch)) {
            // Preserve the existing exact-completeness contract for ordinary
            // Search. Groups additionally need raw progress before filtering.
            final count = await client.countPosts(
              tags: [
                ...tags,
                if (Uri.tryParse(config.auth.url)?.host.toLowerCase() ==
                    Uri.parse(kDanbooruSafeUrl).host)
                  'rating:g',
              ],
              estimateCount: false,
              skipCache: true,
            );
            if (count != null && count >= rawUniquePostCount && count >= 0) {
              total = count;
              if (page == 1 && rawUniquePostCount == count) hasMore = false;
            }
          }
          final result = posts.toResult(
            total: total,
            pageSize: pageSize,
            hasMore: hasMore,
            rawPostCount: posts.length,
            rawUniquePostCount: rawUniquePostCount,
            exactResultCount:
                page == 1 &&
                    rawUniquePostCount == posts.length &&
                    (total == posts.length || (total == null && posts.isEmpty))
                ? posts.length
                : null,
          );
          return (options?.cascadeRequest ?? true)
              ? transformPosts(
                  ref,
                  result,
                  config,
                  browseIsCurrent: options is DanbooruBrowseFetchOptions
                      ? () => !disposed && options.isCurrent()
                      : null,
                  retryIdentity:
                      observeOwnFavorites != null &&
                      options is DanbooruOwnFavoritesFetchOptions &&
                      options.retrySelfProof &&
                      options.isCurrent(),
                  observeOwnFavorites: observeOwnFavorites == null
                      ? null
                      : (posts) {
                          unawaited(
                            observeOwnFavorites(posts, fetched.verified),
                          );
                        },
                )
              : result;
        },
        getSettings: () async =>
            ref.read(listingSettingsForAuthProvider(config.auth)),
      );
    });

bool _hasExactFavoritesOwner(List<String> tags, String owner) {
  final terms = tags.join(' ').toLowerCase().split(RegExp(r'\s+'));
  return terms.where((term) => term.startsWith('ordfav:')).singleOrNull ==
      buildFavoriteQuery(owner).toLowerCase();
}

Future<void> Function(List<Post>, bool) _beginOwnFavoritesRead(
  Ref ref,
  BooruConfigAuth auth,
  DanbooruOwnFavoritesFetchOptions options,
) {
  final request = ApiRequestContext.current();
  final favorites = ref.read(favoritesProvider(auth).notifier);
  final read = favorites.beginRead();
  bool admitted() =>
      !(request.cancelToken?.isCancelled ?? false) &&
      (request.canStart?.call() ?? true) &&
      (request.canAdmit?.call() ?? true);

  return (posts, listingVerified) async {
    if (!admitted()) return;
    final ids = posts.map((post) => post.id).where((id) => id > 0).toList();
    // A retained destination can display an old response after A → B → A.
    // Explain why it is untrusted without granting it any cache authority.
    if (ids.isEmpty || !listingVerified || !options.isCurrent()) {
      options.onVerification?.call(ids, FavoriteVerification.failed);
      return;
    }
    options.onVerification?.call(ids, FavoriteVerification.checking);
    final verified = await ref
        .read(danbooruFavoritesSelfProvider(auth))
        .verify(retryUnverified: options.retrySelfProof);
    if (!admitted() || !verified || !options.isCurrent()) {
      options.onVerification?.call(ids, FavoriteVerification.failed);
      return;
    }
    favorites.observeOwnFavorites(ids, read, owner: options.owner);
    options.onVerification?.call(ids, null);
  };
}

typedef PostFetchTransformer = Future<PostResult<Post>> Function(
  PostResult<Post> posts,
);

Future<PostResult<Post>> transformPosts(
  Ref ref,
  PostResult<Post> r,
  BooruConfigSearch config, {
  void Function(List<Post>)? observeOwnFavorites,
  bool retryIdentity = false,
  bool Function()? browseIsCurrent,
}) async {
  final posts = filterDanbooruPosts(
    r.posts,
    config.filter.bannedPostVisibility.isHidden,
  );

  final inherited = ApiRequestContext.current();
  bool canApply() =>
      (browseIsCurrent?.call() ?? true) &&
      !(inherited.cancelToken?.isCancelled ?? false) &&
      (inherited.canStart?.call() ?? true) &&
      (inherited.canAdmit?.call() ?? true);

  final result = r.copyWith(
    posts: posts,
    exactResultCount: () => r.exactResultCount == null ? null : posts.length,
  );
  final deferAccount =
      browseIsCurrent != null &&
      (config.filter.blacklistConfigs?.replacesOtherBlacklists ?? false);
  if (deferAccount && !canApply()) return result;

  final userProvider = danbooruCurrentUserProvider(config.auth).future;
  // The account future is shared across queries. A replaced page revokes its
  // own enrichment without cancelling an account read other consumers need.
  final currentUser = retryIdentity
      ? ref.read(danbooruRetryCurrentUserProvider(config.auth))()
      : browseIsCurrent == null
      ? ref.read(userProvider)
      : runWithApiRequestContext(
          ApiRequestContext(
            requestClass: deferAccount
                ? ApiRequestClass.automatic
                : inherited.requestClass,
          ),
          () => ref.read(userProvider),
        );

  if (browseIsCurrent != null) {
    final logger = ref.read(loggerProvider);
    final tagsBeforeEnrichment = deferAccount
        ? ref.read(danbooruTagListProvider(config.auth))
        : null;
    // Merge's required blacklist owns the account error, not the Posts read.
    if (!deferAccount && await currentUser.onError((_, _) => null) == null) {
      return result;
    }
    unawaited(() async {
      try {
        if ((deferAccount && await currentUser == null) || !canApply()) return;
        final eligible =
            posts.any((post) => post.tags.any(kCensoredTags.contains))
            ? eligibleBrowsePosts(
                posts,
                ref.read(danbooruBrowseMandatoryTagsProvider(config.auth)),
              )
            : posts;
        if (eligible.isEmpty) return;
        await _preloadPostState(
          ref,
          config.auth,
          eligible,
          inherited,
          canApply: canApply,
          tagsBeforeEnrichment: tagsBeforeEnrichment,
        );
      } catch (error) {
        if (canApply() && !isFavoriteRequestInterruption(error)) {
          logger.warn('Danbooru Browse', 'Account enrichment failed');
        }
      }
    }());
    return result;
  }

  observeOwnFavorites?.call(r.posts);
  final user = observeOwnFavorites == null
      ? await currentUser
      : await currentUser.onError((_, _) => null);

  if (user != null) {
    unawaited(
      _preloadPostState(
        ref,
        config.auth,
        posts,
        inherited,
        preloadFavorites: observeOwnFavorites == null,
      ),
    );
  }

  return result;
}

Future<void> _preloadPostState(
  Ref ref,
  BooruConfigAuth auth,
  List<Post> posts,
  ApiRequestContext inherited, {
  bool preloadFavorites = true,
  bool Function()? canApply,
  IMap<int, Post>? tagsBeforeEnrichment,
}) async {
  final ids = posts.map((post) => post.id).toList();
  final preloadContext = ApiRequestContext(
    requestClass: ApiRequestClass.preload,
    admissionBehavior: ApiAdmissionBehavior.dropIfUnavailable,
    cancelToken: inherited.cancelToken,
    canStart: canApply ?? inherited.canStart,
    allowCooldownRetry: false,
  );
  Future<void> runPreload(Future<void> Function() load) async {
    try {
      await runWithApiRequestContext(preloadContext, load);
    } catch (error) {
      if (!isFavoriteRequestInterruption(error)) rethrow;
    }
  }

  final loads = [
    if (preloadFavorites)
      runPreload(
        () => ref
            .read(favoritesProvider(auth).notifier)
            .checkFavorites(ids, canApply: canApply),
      ),
    runPreload(
      () => ref
          .read(danbooruPostVotesProvider(auth).notifier)
          .getVotes(posts, canApply: canApply),
    ),
  ];
  ref
      .read(danbooruTagListProvider(auth).notifier)
      .removeTags(ids, unchangedSince: tagsBeforeEnrichment);
  await Future.wait(loads);
}

List<Post> filterDanbooruPosts(List<Post> source, bool hideBannedPosts) {
  final posts = List<Post>.of(source);
  posts.removeWhere(
    (e) =>
        (hideBannedPosts && e.isBanned) ||
        (e.format == 'swf' || e.format == '.swf') ||
        e.metaTags.contains('flash'),
  );

  return posts;
}

final class DanbooruDownloadSource implements DownloadSourceProvider {
  const DanbooruDownloadSource();

  @override
  List<DownloadSource> getDownloadSources(BuildContext context, Post post) {
    return [
      if (post.thumbnailImageUrl.isNotEmpty)
        DownloadSource(
          url: post.thumbnailImageUrl,
          quality: 'preview',
          name: context.t.settings.download.qualities.preview,
        ),
      if (post case final Post danPost when danPost.url180x180.isNotEmpty)
        DownloadSource(
          url: danPost.url180x180,
          quality: '180x180',
          name: '180x180',
        ),
      if (post case final Post danPost when danPost.url360x360.isNotEmpty)
        DownloadSource(
          url: danPost.url360x360,
          quality: '360x360',
          name: '360x360',
        ),
      if (post case final Post danPost when danPost.url720x720.isNotEmpty)
        DownloadSource(
          url: danPost.url720x720,
          quality: '720x720',
          name: '720x720',
        ),
      if (post.sampleImageUrl.isNotEmpty)
        DownloadSource(
          url: post.sampleImageUrl,
          quality: 'sample',
          name: context.t.settings.download.qualities.sample,
        ),
      if (post.originalImageUrl.isNotEmpty)
        DownloadSource(
          url: post.originalImageUrl,
          quality: 'original',
          name: context.t.settings.download.qualities.original,
        ),
    ];
  }
}
