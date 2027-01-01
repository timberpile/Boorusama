import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../navigation/destination_activity.dart';
import '../../../../navigation/destination_profile_scope.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../content/content_access.dart';
import '../../../../content/content_access_provider.dart';
import '../../../../content/content_media_access.dart';
import '../../../../bookmarks/src/types/bookmark_identity.dart';
import '../../../../configs/config/types.dart';
import '../../../post/types.dart';

/// Captured before opening a menu/dialog. Execution never reads grid indices.
class PostActionSnapshot {
  PostActionSnapshot(
    Iterable<Post> posts,
    Iterable<BooruConfig> profiles, {
    this.accessRequired = false,
    this.access,
    this.isDestinationActive,
    this.isOwnerForeground,
  }) : _profiles = List.unmodifiable(profiles),
       posts = List.unmodifiable(uniquePosts(posts)) {
    targets = List.unmodifiable([
      for (final post in this.posts)
        (
          post: post,
          config: configFor(post),
        ),
    ]);
  }

  factory PostActionSnapshot.watch(WidgetRef ref, Iterable<Post> posts) {
    final required = ref.watch(contentAccessRequiredProvider);
    final key = ref.watch(currentContentAccessKeyProvider);
    final access = key == null
        ? null
        : ref.watch(contentAccessContextProvider(key));
    return PostActionSnapshot(
      posts,
      ref.watch(booruConfigProvider),
      accessRequired: required,
      isDestinationActive: DestinationScope.captureActivity(ref.context),
      isOwnerForeground: NavigationActivity.captureForeground(ref.context),
      access: access,
    );
  }

  static BooruConfig? _resolveConfig(
    PostOrigin origin,
    Iterable<BooruConfig> profiles,
  ) => switch (const PostOriginResolver().resolve(
    origin,
    profiles,
    allowProfileHintFallback: false,
  )) {
    ResolvedPostOrigin(:final config) => config,
    _ => null,
  };

  static BooruConfig? _boundConfig(Post post, ContentAccessContext? access) {
    if (access == null ||
        access.key.profileId == null ||
        post.origin.booruType != access.key.engine ||
        post.origin.sourceHost != access.key.siteNamespace ||
        (post.origin.profileIdHint != null &&
            post.origin.profileIdHint != access.key.profileId)) {
      return null;
    }
    return access.config;
  }

  final bool accessRequired;
  final bool Function()? isDestinationActive;
  final bool Function()? isOwnerForeground;
  final ContentAccessContext? access;

  /// Bulk actions target content once even when several memberships are selected.
  static List<T> uniquePosts<T extends Post>(Iterable<T> posts) {
    final seen = <Object>{};
    final result = <T>[];
    for (final post in posts) {
      final identity = BookmarkIdentity.tryFromPost(post);
      if (identity == null || seen.add((post.origin.booruType, identity))) {
        result.add(post);
      }
    }
    return result;
  }

  final List<Post> posts;
  late final List<({Post post, BooruConfig? config})> targets;
  final List<BooruConfig> _profiles;
  final _configsByOrigin = <PostOrigin, BooruConfig?>{};

  BooruConfig? configFor(Post post) => _configsByOrigin.putIfAbsent(
    post.origin,
    () => accessRequired
        ? _boundConfig(post, access)
        : _resolveConfig(post.origin, _profiles),
  );

  bool get isSingle => posts.length == 1;
  bool get hasTargets => posts.isNotEmpty;
  bool get allResolved => hasTargets && targets.every((t) => t.config != null);
  bool get canBookmark =>
      hasTargets && posts.every((p) => BookmarkIdentity.tryFromPost(p) != null);
  BooruConfig? get commonConfig =>
      allResolved && targets.every((t) => t.config == targets.first.config)
      ? targets.first.config
      : null;

  /// Subscribe while building controls and recheck at dispatch. A reader
  /// that has not been initialized yet cannot grant transfer permission.
  bool canTransfer(ProviderContainer container, {WidgetRef? ref}) {
    final read = ref?.watch ?? container.read;
    for (final target in targets) {
      final config = target.config;
      if (config == null) return false;
      final key = accessRequired
          ? access?.key
          : read(contentProfileAccessProvider(config.id))?.key;
      if (key == null ||
          !(read(
                contentPostVisibilityProvider((
                  access: key,
                  post: target.post,
                )),
              ).asData?.value ??
              false)) {
        return false;
      }
    }
    return true;
  }

  /// Check the captured account and permission through the action owner's container.
  bool isCurrent(ProviderContainer container) {
    if (!accountsMatch(container.read(booruConfigProvider))) return false;
    if (!accessRequired) return true;
    final captured = access;
    return captured != null &&
        identical(
          container.read(contentAccessContextProvider(captured.key)),
          captured,
        );
  }

  /// A changed/deleted account must not silently redirect a queued action.
  bool accountsMatch(Iterable<BooruConfig> profiles) {
    if (accessRequired) {
      final captured = access;
      return captured != null &&
          (captured.key.profileId == null ||
              captured.matchesProfiles(profiles));
    }
    return _configsByOrigin.entries.every(
      (entry) => _resolveConfig(entry.key, profiles) == entry.value,
    );
  }
}
