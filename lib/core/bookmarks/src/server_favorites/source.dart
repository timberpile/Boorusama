import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../boorus/e621/favorites/providers.dart';
import '../../../../boorus/gelbooru_v2/favorites/providers.dart';
import '../../../../boorus/gelbooru_v2/gelbooru_v2_provider.dart';
import '../../../../boorus/pixiv/configs/extra_data.dart';
import '../../../../boorus/registry.dart';
import '../../../boorus/engine/types.dart';
import '../../../configs/config/types.dart';
import '../../../posts/post/providers.dart';
import '../../../posts/post/types.dart';
import 'fetch_runner.dart';
import 'target_settings.dart';

/// Sources use the app's ordinary clients and request coordination. Engines
/// without a verified account-favorites query are explicitly unsupported.
abstract interface class ServerFavoriteSource {
  Future<ServerFavoritePage<Post>> fetchPage(
    int page, {
    ServerFavoriteCancellation? cancellation,
  });
  Future<Post?> getPost(int postId);
}

/// Legacy Post listing queries. Pixiv uses its artwork cursor source.
String serverFavoriteQuery(
  BooruConfigAuth auth,
  FavoritesSyncAdapter? adapter,
) {
  if (adapter == null || adapter == FavoritesSyncAdapter.pixivWorks) {
    throw const ServerFavoriteException(ServerFavoriteProblem.unsupported);
  }
  final login = auth.login;
  final hasApiKey = auth.apiKey?.trim().isNotEmpty ?? false;
  final gelbooruV2 =
      adapter == FavoritesSyncAdapter.gelbooruV2Posts ||
      adapter == FavoritesSyncAdapter.realbooruPosts;
  final hasCookie = gelbooruV2 && (auth.passHash?.trim().isNotEmpty ?? false);
  if (login == null || login.trim().isEmpty || (!hasApiKey && !hasCookie)) {
    throw const ServerFavoriteException(ServerFavoriteProblem.signedOut);
  }
  final username = login.replaceAll(' ', '_');
  return switch (adapter) {
    FavoritesSyncAdapter.danbooruPosts => 'ordfav:$username',
    // The dedicated endpoint preserves favorite order for the signed-in account.
    FavoritesSyncAdapter.e621Posts => '',
    FavoritesSyncAdapter.moebooruPosts => 'vote:3:$username order:vote',
    FavoritesSyncAdapter.gelbooruPosts when int.tryParse(login) != null =>
      'fav:$login',
    // Gelbooru V2 uses its dedicated account-favorites endpoint, not tag search.
    FavoritesSyncAdapter.gelbooruV2Posts ||
    FavoritesSyncAdapter.realbooruPosts when int.tryParse(login) != null => '',
    FavoritesSyncAdapter.gelbooruPosts ||
    FavoritesSyncAdapter.gelbooruV2Posts ||
    FavoritesSyncAdapter.realbooruPosts => throw const ServerFavoriteException(
      ServerFavoriteProblem.signedOut,
    ),
    // The authenticated-account token avoids wildcard or query injection in usernames.
    FavoritesSyncAdapter.szurubooruPosts => 'special:fav',
    FavoritesSyncAdapter.pixivWorks => throw const ServerFavoriteException(
      ServerFavoriteProblem.unsupported,
    ),
  };
}

/// Local capability metadata only; availability never starts a network request.
final serverFavoriteAvailabilityProvider =
    Provider.family<ServerFavoriteProblem?, BooruConfigAuth>((ref, auth) {
      try {
        final adapter = ref
            .watch(booruFavoritesCapabilityProvider(auth))
            .sync
            .adapter;
        if (adapter == FavoritesSyncAdapter.pixivWorks) {
          return pixivAuthenticatedUserId(auth) == null
              ? ServerFavoriteProblem.signedOut
              : null;
        }
        serverFavoriteQuery(auth, adapter);
        return null;
      } on ServerFavoriteException catch (error) {
        return error.problem;
      }
    });

BooruConfigSearch _rawSearch(BooruConfigAuth auth) => BooruConfigSearch(
  auth: auth,
  filter: const BooruConfigSearchFilter(
    ratingFilter: BooruConfigRatingFilter.none,
    granularRatingFilters: null,
    alwaysIncludeTags: null,
    deletedItemBehavior: BooruConfigDeletedItemBehavior.show,
    bannedPostVisibility: BooruConfigBannedPostVisibility.show,
    blacklistConfigs: null,
  ),
);

/// Direct projections need post lookup, independently of favorites-list support.
final serverFavoritePostLoaderProvider =
    Provider.family<Future<Post?> Function(int), BooruConfig>((ref, config) {
      final repository = OriginAwarePostRepository.fromConfig(
        delegate: ref.watch(postRepoProvider(_rawSearch(config.auth))),
        config: config,
      );
      return RepositoryServerFavoriteSource(repository, '').getPost;
    });

final serverFavoriteSourceProvider =
    Provider.family<ServerFavoriteSource, BooruConfig>((ref, config) {
      final auth = config.auth;
      final problem = ref.watch(serverFavoriteAvailabilityProvider(auth));
      if (problem != null) throw ServerFavoriteException(problem);
      final adapter = ref
          .watch(booruFavoritesCapabilityProvider(auth))
          .sync
          .adapter;
      final query = serverFavoriteQuery(auth, adapter);
      // Never apply the profile's browsing filters, automatic tags, blacklist,
      // or rating filter to an account-favorites download.
      final search = _rawSearch(auth);
      final repository = OriginAwarePostRepository(
        delegate: switch (adapter) {
          FavoritesSyncAdapter.realbooruPosts => ref.watch(
            realbooruFavoritesListingRepoProvider((search, auth.login!.trim())),
          ),
          FavoritesSyncAdapter.gelbooruV2Posts => ref.watch(
            gelbooruV2FavoritesPostRepoProvider((
              search,
              auth.login!.trim(),
            )),
          ),
          FavoritesSyncAdapter.e621Posts => ref.watch(
            e621FavoritesPostRepoProvider(search),
          ),
          FavoritesSyncAdapter.danbooruPosts ||
          FavoritesSyncAdapter.moebooruPosts ||
          FavoritesSyncAdapter.gelbooruPosts ||
          FavoritesSyncAdapter.szurubooruPosts => ref.watch(
            postRepoProvider(search),
          ),
          FavoritesSyncAdapter.pixivWorks ||
          null => throw const ServerFavoriteException(
            ServerFavoriteProblem.unsupported,
          ),
        },
        origin: postOriginFromConfig(config),
      );
      return RepositoryServerFavoriteSource(
        repository,
        query,
        resolvePosts:
            adapter == FavoritesSyncAdapter.gelbooruV2Posts &&
            (ref
                    .watch(gelbooruV2Provider)
                    .getCapabilitiesForSite(auth.url)
                    ?.posts
                    ?.thumbnailOnly ??
                false),
      );
    });

class RepositoryServerFavoriteSource implements ServerFavoriteSource {
  const RepositoryServerFavoriteSource(
    this.repository,
    this.query, {
    this.resolvePosts = false,
  });

  final PostRepository<Post> repository;
  final String query;
  final bool resolvePosts;

  @override
  Future<ServerFavoritePage<Post>> fetchPage(
    int page, {
    ServerFavoriteCancellation? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    final result = await repository
        .getPosts(
          query,
          page,
          limit: 100,
          options: PostFetchOptions.raw,
        )
        .run();
    final data = result.fold(
      (_) => throw const ServerFavoriteException(
        ServerFavoriteProblem.remoteFailure,
      ),
      (data) => data,
    );
    // A search-depth cap is a partial result, never an end marker.
    if (data.maxPage case final cap?
        when page > cap && (data.hasMore ?? true)) {
      throw const ServerFavoriteException(
        ServerFavoriteProblem.paginationStalled,
      );
    }
    if (!resolvePosts) {
      return ServerFavoritePage(data.posts, hasMore: data.hasMore);
    }
    final posts = <Post>[];
    for (final listed in data.posts) {
      cancellation?.throwIfCancelled();
      final lookup = getPost(listed.id);
      final post = cancellation == null
          ? await lookup
          : await cancellation.wait(lookup);
      cancellation?.throwIfCancelled();
      if (post == null || post.id != listed.id) {
        throw const ServerFavoriteException(
          ServerFavoriteProblem.missingPostIdentity,
        );
      }
      posts.add(post);
    }
    return ServerFavoritePage(posts, hasMore: data.hasMore);
  }

  @override
  Future<Post?> getPost(int postId) async {
    final result = await repository
        .getPost(
          NumericPostId(postId),
          options: PostFetchOptions.raw,
        )
        .run();
    return result.fold(
      (_) => throw const ServerFavoriteException(
        ServerFavoriteProblem.remoteFailure,
      ),
      (post) => post,
    );
  }
}
