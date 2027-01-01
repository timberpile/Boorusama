enum FavoritesSupport { supported, unsupported, unverified }

/// A positive decision identifies the existing implementation. Other decisions
/// record the obstacle so adding a site cannot silently inherit support.
final class FavoritesFeature<T> {
  const FavoritesFeature.supported(T this.adapter)
    : support = FavoritesSupport.supported,
      reason = null;

  const FavoritesFeature.unsupported(String this.reason)
    : support = FavoritesSupport.unsupported,
      adapter = null;

  const FavoritesFeature.unverified(String this.reason)
    : support = FavoritesSupport.unverified,
      adapter = null;

  final FavoritesSupport support;
  final T? adapter;
  final String? reason;
}

enum FavoritesIdentity { post, gallery, work }

enum FavoritesAccountGate {
  engineLogin,
  pixivAccount,
  nhentaiAccount,
  rule34VideoSession,
  sankakuLogin,
  animePicturesSession,
  eshuushuuAccount,
  shimmieExtension,
  hydrusRatingService,
}

enum FavoritesActionAdapter { postRepository, engine }

enum FavoritesSyncAdapter {
  danbooruPosts,
  e621Posts,
  moebooruPosts,
  gelbooruPosts,
  gelbooruV2Posts,
  realbooruPosts,
  szurubooruPosts,
  pixivWorks,
}

/// Describes what an adapter can establish. Even a qualifying adapter must
/// prove completion for the particular authenticated run before any removal.
enum FavoritesSnapshotCompleteness {
  unavailable,
  unverified,
  verifiesExhaustion,
}

final class BooruFavoritesCapability {
  const BooruFavoritesCapability({
    required this.identity,
    required this.read,
    required this.actions,
    required this.sync,
    required this.completeness,
    required this.completenessReason,
    this.projectsPostActions = false,
  });

  BooruFavoritesCapability.unsupported(String reason)
    : identity = FavoritesIdentity.post,
      read = FavoritesFeature.unsupported(reason),
      actions = FavoritesFeature.unsupported(reason),
      sync = FavoritesFeature.unsupported(reason),
      completeness = FavoritesSnapshotCompleteness.unavailable,
      projectsPostActions = false,
      completenessReason = reason;

  BooruFavoritesCapability.unverified(String reason)
    : identity = FavoritesIdentity.post,
      read = FavoritesFeature.unverified(reason),
      actions = FavoritesFeature.unverified(reason),
      sync = FavoritesFeature.unverified(reason),
      completeness = FavoritesSnapshotCompleteness.unavailable,
      projectsPostActions = false,
      completenessReason = reason;

  BooruFavoritesCapability.additivePosts({
    required FavoritesSyncAdapter adapter,
    required this.completenessReason,
    FavoritesActionAdapter actionAdapter =
        FavoritesActionAdapter.postRepository,
  }) : identity = FavoritesIdentity.post,
       read = const FavoritesFeature.supported(
         FavoritesAccountGate.engineLogin,
       ),
       actions = FavoritesFeature.supported(actionAdapter),
       sync = FavoritesFeature.supported(adapter),
       projectsPostActions = true,
       completeness = FavoritesSnapshotCompleteness.unverified;

  BooruFavoritesCapability.accountOnly({
    this.identity = FavoritesIdentity.post,
    required FavoritesAccountGate gate,
    required this.actions,
    required String syncReason,
  }) : read = FavoritesFeature.supported(gate),
       sync = FavoritesFeature.unverified(syncReason),
       projectsPostActions = false,
       completeness = FavoritesSnapshotCompleteness.unavailable,
       completenessReason = syncReason;

  final FavoritesIdentity identity;
  final FavoritesFeature<FavoritesAccountGate> read;
  final FavoritesFeature<FavoritesActionAdapter> actions;
  final FavoritesFeature<FavoritesSyncAdapter> sync;
  final FavoritesSnapshotCompleteness completeness;
  final String completenessReason;

  final bool projectsPostActions;
}

/// The site decisions live with each engine's existing factory. A new catalog
/// host must be added explicitly even when it shares an existing implementation.
final class BooruFavoritesRegistration {
  const BooruFavoritesRegistration({
    required this.engine,
    this.sites = const {},
    this.selfHosted = false,
  });

  final BooruFavoritesCapability engine;
  final Map<String, BooruFavoritesCapability> sites;
  final bool selfHosted;

  static final unregistered = BooruFavoritesCapability.unverified(
    'No Favorites integration has been verified for this profile URL.',
  );

  BooruFavoritesCapability forUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return unregistered;
    }
    // Self-hosted protocols use the profile's explicitly configured endpoint.
    // Public catalog integrations are qualified only at their declared origin.
    if (selfHosted) return engine;
    if (uri.scheme != 'https' ||
        uri.hasPort ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return unregistered;
    }
    return sites[uri.host] ?? unregistered;
  }
}
