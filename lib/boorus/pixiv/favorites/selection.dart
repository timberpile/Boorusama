import 'package:booru_clients/pixiv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/configs/config/types.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/posts/favorites/src/types/native_favorite_selection.dart';
import '../posts/types.dart';
import '../works/work_mapper.dart';
import 'favorite_state.dart';

NativeFavoriteSelectionTarget? pixivFavoriteSelection(
  WidgetRef ref,
  NativeFavoriteSelectionSource source,
) {
  final config = source.config;
  final access =
      source.access ?? ref.watch(contentProfileAccessProvider(config.id));
  if (access == null || access.config != config) return null;
  final group = source.group;
  final post = source.post;
  final artwork = post?.pixivData;
  final id = group == null
      ? artwork?.illustId
      : access.accepts(group.reference)
      ? pixivWorkIllustId(group.reference)
      : null;
  if (id == null || id <= 0 || (artwork?.isRestricted ?? false)) return null;

  // Discovery filters govern the listing, not a deliberate account action.
  final provider = pixivFavoriteStateProvider(config.id);
  final state = ref.watch(provider);
  final actor = state.actor;
  if (actor == null ||
      actor.auth != config.auth ||
      actor.authEpoch != access.key.authEpoch) {
    return null;
  }

  final container = ProviderScope.containerOf(ref.context, listen: false);
  bool current() =>
      (container
              .read(contentAccessContextProvider(access.key))
              ?.hasSameAuthorization(access) ??
          false) &&
      container.read(provider).actor == actor;

  PixivFavoriteEntry entry() => container.read(provider).entry(id);
  final snapshot = state.entry(id);
  return NativeFavoriteSelectionTarget(
    identity: (access.key, id),
    unit: NativeFavoriteUnit.work,
    id: id,
    favorited: snapshot.detail?.isBookmarked,
    warning: _warning(snapshot),
    alreadyFavorite: _alreadyFavorite(snapshot.detail?.visibility),
    isCurrent: current,
    actorDependencies: [contentAccessContextProvider(access.key), provider],
    apply: (intent, canStart, cancellation) async {
      final notifier = container.read(provider.notifier);
      final checkOnly = intent == NativeFavoriteIntent.checkVisibility;
      final addVisibility = switch (intent) {
        NativeFavoriteIntent.remove ||
        NativeFavoriteIntent.checkVisibility => null,
        NativeFavoriteIntent.addPrivate => PixivBookmarkVisibility.private,
        NativeFavoriteIntent.addPublic => PixivBookmarkVisibility.public,
        NativeFavoriteIntent.add => throw ArgumentError.value(
          intent,
          'intent',
          'A Pixiv Work requires an explicit visibility choice.',
        ),
      };
      final adding = addVisibility != null;
      final prior = entry();
      if (prior.pending || prior.checkingStatus || !canStart()) {
        return _warning(prior) ?? NativeFavoriteOutcome.failed;
      }
      var wrote = false;
      try {
        if (checkOnly) {
          await notifier.lookup(
            actor,
            id,
            isCurrent: canStart,
            retry: true,
            cancellation: cancellation,
          );
        } else {
          // Explicit set operations already perform a guarded status read.
          // Reuse it even on retry so a confirmed write is never replayed.
          await notifier.setFavorite(
            actor,
            id,
            addVisibility: addVisibility,
            retry: prior.lookupFailed,
            isCurrent: canStart,
            cancellation: cancellation,
            onWriteAttempted: () => wrote = true,
          );
        }
      } catch (_) {
        // A verification failure can still identify a real, public Favorite.
        if (!current()) return NativeFavoriteOutcome.failed;
        return _warning(entry()) ?? NativeFavoriteOutcome.failed;
      }

      if (!current()) return NativeFavoriteOutcome.failed;
      final after = entry();
      final warning = _warning(after);
      if (warning != null) return warning;
      final detail = after.detail;
      if (after.pending ||
          after.checkingStatus ||
          after.lookupFailed ||
          detail == null ||
          cancellation.isCancelled) {
        return NativeFavoriteOutcome.failed;
      }
      // A retry can verify an uncertain write without performing another.
      if (checkOnly ||
          (adding &&
              !wrote &&
              detail.isBookmarked &&
              prior.requestedVisibility == addVisibility)) {
        if (!detail.isBookmarked) return NativeFavoriteOutcome.verifiedAbsent;
        return switch (detail.visibility) {
          PixivBookmarkVisibility.public =>
            NativeFavoriteOutcome.verifiedPublic,
          PixivBookmarkVisibility.private =>
            NativeFavoriteOutcome.verifiedPrivate,
          null => NativeFavoriteOutcome.failed,
        };
      }
      if (detail.isBookmarked != adding) return NativeFavoriteOutcome.failed;
      if (!adding) {
        return wrote
            ? NativeFavoriteOutcome.removed
            : NativeFavoriteOutcome.alreadyAbsent;
      }
      if (!wrote) return _alreadyFavorite(detail.visibility);
      return switch (detail.visibility) {
        PixivBookmarkVisibility.public => NativeFavoriteOutcome.addedPublic,
        PixivBookmarkVisibility.private => NativeFavoriteOutcome.addedPrivate,
        null => NativeFavoriteOutcome.alreadyUnknownVisibility,
      };
    },
  );
}

NativeFavoriteOutcome _alreadyFavorite(PixivBookmarkVisibility? visibility) =>
    switch (visibility) {
      PixivBookmarkVisibility.public => NativeFavoriteOutcome.alreadyPublic,
      PixivBookmarkVisibility.private => NativeFavoriteOutcome.alreadyPrivate,
      null => NativeFavoriteOutcome.alreadyUnknownVisibility,
    };

NativeFavoriteVisibilityWarning? _warning(PixivFavoriteEntry entry) {
  final requested = entry.requestedVisibility;
  if (requested == null ||
      !(entry.detail?.isBookmarked ?? entry.lastKnownFavorite ?? false)) {
    return null;
  }
  NativeFavoriteVisibility visibility(PixivBookmarkVisibility value) =>
      value == PixivBookmarkVisibility.private
      ? NativeFavoriteVisibility.private
      : NativeFavoriteVisibility.public;
  final actual = entry.lookupFailed ? null : entry.detail?.visibility;
  return NativeFavoriteVisibilityWarning(
    visibility(requested),
    actual == null ? null : visibility(actual),
  );
}
