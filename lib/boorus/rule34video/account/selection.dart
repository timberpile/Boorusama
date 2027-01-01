import 'package:booru_clients/rule34video.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/configs/manage/providers.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/posts/favorites/src/types/native_favorite_selection.dart';
import '../posts.dart';
import 'actions.dart';
import 'automatic_sign_in.dart';
import 'client_provider.dart';
import 'favorites.dart';
import 'session.dart';

NativeFavoriteSelectionTarget? rule34VideoFavoriteSelection(
  WidgetRef ref,
  NativeFavoriteSelectionSource source,
) {
  final profile = source.config;
  final post = source.post;
  final data = post?.booruData;
  if (post == null ||
      data is! Rule34VideoPostData ||
      rule34VideoIdFromPath(data.detailPath) != post.id) {
    return null;
  }

  final sessionProvider = rule34VideoSessionProvider(profile.id);
  final accountProvider = rule34VideoCredentialAccountProvider(profile.id);
  final session = ref.watch(sessionProvider).asData?.value;
  final account = ref.watch(accountProvider).asData?.value;
  if (session == null ||
      account != session.accountId ||
      ref.watch(rule34VideoAccountClientProvider(profile.id)) == null) {
    return null;
  }

  final container = ProviderScope.containerOf(ref.context, listen: false);
  final access = source.access;
  bool current() =>
      identical(container.read(sessionProvider).asData?.value, session) &&
      container.read(accountProvider).asData?.value == account &&
      container.read(booruConfigProvider).contains(profile) &&
      (access == null ||
          (container
                  .read(contentAccessContextProvider(access.key))
                  ?.hasSameAuthorization(access) ??
              false));
  final owner = (profileId: profile.id, generation: session.generation);
  final favorites = rule34VideoFavoritesStateProvider(owner);
  final known = ref.watch(
    favorites.select((state) => state.confirmed[post.id]),
  );
  return NativeFavoriteSelectionTarget(
    id: post.id,
    unit: NativeFavoriteUnit.video,
    identity: (owner, post.id),
    favorited: source.ownFavorites ? true : known,
    isCurrent: current,
    actorDependencies: [
      sessionProvider,
      accountProvider,
      booruConfigProvider,
      if (access != null) contentAccessContextProvider(access.key),
    ],
    apply: (intent, canStart, cancellation) async {
      if (!canStart()) return NativeFavoriteOutcome.failed;
      if (intent == NativeFavoriteIntent.checkVisibility) {
        return NativeFavoriteOutcome.failed;
      }
      final actions = rule34VideoActionsProvider(
        Rule34VideoActionTarget(
          profile: profile,
          generation: session.generation,
          postId: post.id,
          path: data.detailPath,
          cancellation: cancellation,
          canStart: canStart,
          hasUserDemand: () => true,
        ),
      );
      final lease = container.listen(actions, (_, _) {});
      try {
        final wantsFavorite = intent != NativeFavoriteIntent.remove;
        await container.read(actions.future);
        if (!canStart()) return NativeFavoriteOutcome.failed;
        final controller = container.read(actions.notifier);
        final state = container.read(actions).asData?.value;
        if (!canStart() ||
            state == null ||
            state.favoriteBusy ||
            state.pendingFavorite != null) {
          return NativeFavoriteOutcome.failed;
        }
        if (state.confirmed?.favorite == wantsFavorite) {
          container
              .read(favorites.notifier)
              .confirm(
                post.id,
                wantsFavorite,
                refreshList: source.ownFavorites && !wantsFavorite,
              );
          return wantsFavorite
              ? NativeFavoriteOutcome.alreadyFavorite
              : NativeFavoriteOutcome.alreadyAbsent;
        }
        final result = await controller.setFavorite(
          wantsFavorite,
          canStart: canStart,
        );
        if (!current() || result.outcome != Rule34VideoActionOutcome.success) {
          return NativeFavoriteOutcome.failed;
        }
        return wantsFavorite
            ? NativeFavoriteOutcome.added
            : NativeFavoriteOutcome.removed;
      } finally {
        lease.close();
      }
    },
  );
}
