import '../blacklists/session.dart';

import 'package:cache_manager/cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../blacklists/providers.dart';
import '../configs/config/types.dart';
import '../posts/cross_profile_lookup/src/data/post_lookup_visibility.dart';
import '../posts/filter/types.dart';
import '../posts/post/types.dart';
import 'content_access.dart';
import 'content_access_provider.dart';

/// Legacy unbound media keeps its existing behavior. Source-bound viewers and
/// cards explicitly require a current key, including during loading/revocation.
final currentContentAccessKeyProvider = Provider<ContentAccessKey?>(
  (ref) => null,
);
final contentAccessRequiredProvider = Provider<bool>((ref) => false);
final currentContentBookmarkIdProvider = Provider<int?>((ref) => null);

/// Override only on the current grid tile or viewer occurrence. Actions such
/// as sharing and saving must never opt into temporary display exceptions.
final currentContentDisplayExceptionsProvider =
    Provider<Set<String> Function(ContentAccessKey, Post)>(
      (ref) {
        final session = ref.watch(blacklistSessionProvider);
        return (key, post) => session[key]?.forPost(key, post) ?? const {};
      },
    );

typedef ContentMediaAccess = ({
  bool allowed,
  ContentAccessKey? key,
  ContentAccessContext? context,
});

ContentMediaAccess watchContentMediaAccess(
  WidgetRef ref,
  BooruConfigAuth config, {
  ContentAccessKey? key,
  Post? post,
  bool displayOnly = false,
}) {
  final access =
      key ??
      config.anonymousReadScope?.key ??
      ref.watch(currentContentAccessKeyProvider);
  final required =
      key != null ||
      config.anonymousReadScope != null ||
      ref.watch(contentAccessRequiredProvider);
  if (access == null) return (allowed: !required, key: null, context: null);
  if (access.engine != config.booruType ||
      access.siteNamespace != normalizePostSourceHost(config.url)) {
    return (allowed: false, key: access, context: null);
  }
  final context = ref.watch(contentAccessContextProvider(access));
  // Check Post facts only for explicitly bound content. Ordinary Browse keeps
  // its established filter controls and revealable blur overlays.
  final visible =
      post == null ||
      switch (ref.watch(
        displayOnly
            ? contentDisplayVisibilityProvider((
                access: access,
                post: post,
                disabled: ref.watch(currentContentDisplayExceptionsProvider)(
                  access,
                  post,
                ),
              ))
            : contentPostVisibilityProvider((access: access, post: post)),
      )) {
        AsyncData(:final value) => value,
        _ => false,
      };
  return (
    allowed:
        visible &&
        context != null &&
        context.config?.auth == config &&
        (context.config?.anonymousReadScope?.isCurrent ?? true),
    key: access,
    context: context,
  );
}

/// Explain a denial only when the current reader's effective rules prove
/// a match. Missing access, loading and rating restrictions stay generic.
bool isDisplayBlacklisted(
  T Function<T>(ProviderListenable<T>) read,
  ContentAccessKey? key,
  BooruConfigAuth auth,
  Post post, {
  bool displayOnly = false,
}) {
  if (key == null) return false;
  final config = read(contentAccessContextProvider(key))?.config;
  if (config == null ||
      config.auth != auth ||
      !(config.anonymousReadScope?.isCurrent ?? true) ||
      !isExactLookupPostVisible(post, config, const {})) {
    return false;
  }
  final disabled = displayOnly
      ? read(currentContentDisplayExceptionsProvider)(key, post)
      : const <String>{};
  final profileId = key.profileId;
  if (profileId == null) {
    final global = read(globalBlacklistedTagsProvider);
    if (global.isLoading || global.asData == null) return false;
    return filterTags(
      [post],
      {
        for (final tag in global.requireValue)
          if (!disabled.contains(blacklistRuleKey(tag.name))) tag.name,
      },
    ).isEmpty;
  }
  final tags = read(contentEffectiveBlacklistProvider(profileId));
  if (tags.isLoading || tags.asData == null) return false;
  if (disabled.isEmpty) return filterTags([post], tags.requireValue).isEmpty;
  final entries = read(blacklistTagEntriesProvider(config.filter));
  if (entries.isLoading || entries.asData == null) return false;
  return filterTags(
    [post],
    effectiveBlacklistTags(tags.requireValue, entries.requireValue, disabled),
  ).isEmpty;
}

/// The cache keeps ordinary URL/custom keys across navigation and restarts.
/// Presentation and transport validate current access independently of disk keys.
/// The shared manager owns its quota, leases and lifecycle.
final contentMediaCacheManagerProvider = Provider.autoDispose
    .family<
      ImageCacheManager,
      ({ImageCacheManager manager, ContentAccessKey access})
    >((ref, request) => request.manager);
