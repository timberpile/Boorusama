import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/content/content_access_provider.dart';
import '../../../core/posts/favorites/src/types/native_favorite_selection.dart';
import '../posts/data.dart';
import 'cache.dart';
import 'control.dart';

NativeFavoriteSelectionTarget? nhentaiFavoriteSelection(
  WidgetRef ref,
  NativeFavoriteSelectionSource source,
) {
  final config = source.config;
  final access =
      source.access ?? ref.watch(contentProfileAccessProvider(config.id));
  if (access == null ||
      access.config != config ||
      access.key.profileId == null) {
    return null;
  }
  final reference = source.group?.reference;
  final data = source.post?.booruData;
  final int? candidate;
  if (reference != null &&
      access.accepts(reference) &&
      reference.sourceKey.startsWith('gallery:')) {
    candidate = int.tryParse(reference.sourceKey.substring('gallery:'.length));
  } else {
    candidate = data is NhentaiPostData ? data.galleryId : null;
  }
  final id = candidate;
  if (id == null || id <= 0) return null;

  final writer = ref.watch(nhentaiFavoriteWriterProvider(access.key));
  if (writer == null) return null;
  final provider = nhentaiFavoriteCacheProvider(nhentaiFavoriteOwner(access));
  final state = ref.watch(provider);
  final container = ProviderScope.containerOf(ref.context, listen: false);
  bool current() =>
      (container
              .read(contentAccessContextProvider(access.key))
              ?.hasSameAuthorization(access) ??
          false) &&
      identical(
        writer,
        container.read(nhentaiFavoriteWriterProvider(access.key)),
      );

  return NativeFavoriteSelectionTarget(
    id: id,
    unit: NativeFavoriteUnit.gallery,
    identity: (access.key, id),
    favorited: state.status(id),
    isCurrent: current,
    actorDependencies: [
      contentAccessContextProvider(access.key),
      nhentaiFavoriteWriterProvider(access.key),
    ],
    apply: (intent, canStart, cancellation) async {
      if (intent == NativeFavoriteIntent.checkVisibility) {
        return NativeFavoriteOutcome.failed;
      }
      final add = intent != NativeFavoriteIntent.remove;
      final before = container.read(provider).status(id);
      final confirmed = await writer(
        container.read(provider.notifier),
        id,
        add,
        canStart: canStart,
        cancellation: cancellation,
      );
      if (!confirmed) return NativeFavoriteOutcome.failed;
      // The response confirms membership, but cannot establish a prior state.
      if (before == null) {
        return add
            ? NativeFavoriteOutcome.nowFavorite
            : NativeFavoriteOutcome.nowAbsent;
      }
      if (before == add) {
        return add
            ? NativeFavoriteOutcome.alreadyFavorite
            : NativeFavoriteOutcome.alreadyAbsent;
      }
      return add ? NativeFavoriteOutcome.added : NativeFavoriteOutcome.removed;
    },
  );
}
