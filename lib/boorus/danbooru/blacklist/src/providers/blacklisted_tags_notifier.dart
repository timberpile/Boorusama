// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../core/blacklists/types.dart';
import '../../../../../core/configs/config/types.dart';
import '../../../client_provider.dart';
import '../../../danbooru.dart';
import '../../../posts/post/types.dart';
import '../../../users/user/providers.dart';

final danbooruBlacklistedTagsProvider =
    AsyncNotifierProvider.family<
      BlacklistedTagsNotifier,
      List<String>?,
      BooruConfigAuth
    >(BlacklistedTagsNotifier.new);

class BlacklistedTagsNotifier
    extends FamilyAsyncNotifier<List<String>?, BooruConfigAuth> {
  @override
  Future<List<String>?> build(BooruConfigAuth arg) async {
    final user = await ref.watch(danbooruCurrentUserProvider(arg).future);

    if (user == null) return null;

    return user.blacklistedTags.toList();
  }

  Future<void> add({
    required Set<String> tagSet,
    void Function(List<String> tags)? onSuccess,
    void Function(Object e)? onFailure,
  }) async {
    final user = await ref.read(danbooruCurrentUserProvider(arg).future);
    final currentTags = state.value;

    if (currentTags == null || user == null) {
      onFailure?.call('Not logged in or no blacklisted tags found');

      return;
    }

    // Duplicate tags are not allowed
    final tags = [...currentTags, ...tagSet];

    try {
      await ref
          .read(danbooruClientProvider(arg))
          .setBlacklistedTags(
            id: user.id,
            blacklistedTags: tags,
          );

      onSuccess?.call(tags);

      state = AsyncValue.data(tags);
    } catch (e) {
      onFailure?.call(e);
    }
  }

  // remove a tag
  Future<void> remove({
    required String tag,
    void Function(List<String> tags)? onSuccess,
    void Function()? onFailure,
  }) async {
    final user = await ref.read(danbooruCurrentUserProvider(arg).future);
    final currentTags = state.value;

    if (currentTags == null || user == null) {
      onFailure?.call();

      return;
    }

    final tags = [...currentTags]..remove(tag);

    try {
      await ref
          .read(danbooruClientProvider(arg))
          .setBlacklistedTags(id: user.id, blacklistedTags: tags);

      onSuccess?.call(tags);

      state = AsyncValue.data(tags);
    } catch (e) {
      onFailure?.call();
    }
  }

  // replace a tag
  Future<void> replace({
    required String oldTag,
    required String newTag,
    void Function(List<String> tags)? onSuccess,
    void Function(String message)? onFailure,
  }) async {
    final user = await ref.read(danbooruCurrentUserProvider(arg).future);
    final currentTags = state.value;

    if (currentTags == null || user == null) {
      onFailure?.call('Fail to replace tag');

      return;
    }

    final tags = [
      ...[...currentTags]..remove(oldTag),
      newTag,
    ];

    try {
      await ref
          .read(danbooruClientProvider(arg))
          .setBlacklistedTags(id: user.id, blacklistedTags: tags);

      onSuccess?.call(tags);

      state = AsyncValue.data(tags);
    } catch (e) {
      onFailure?.call('Fail to replace tag');
    }
  }
}

class DanbooruBlacklistTagRepository implements BlacklistTagRefRepository {
  const DanbooruBlacklistTagRepository();

  @override
  ({Set<String> personal, Set<String> mandatory}) getBlacklistedTags(
    Ref ref,
    BooruConfigAuth config,
  ) {
    // Server preferences enrich local filtering; they are not permission to
    // read an already cached image. Never hold the local library behind a
    // pending/failed current-user request. Watching the AsyncValue still updates
    // the policy when server data arrives, and retains known data on refresh.
    final currentUser = ref
        .watch(danbooruCurrentUserProvider(config))
        .valueOrNull;

    if (currentUser == null) {
      return (personal: <String>{}, mandatory: <String>{});
    }

    final danbooruBlacklistedTags =
        ref.watch(danbooruBlacklistedTagsProvider(config)).valueOrNull ??
        currentUser.blacklistedTags.toList();
    final isUnverified = config.isUnverified();
    final booru = ref.watch(danbooruProvider);
    final censoredTagsBanned = booru.hasCensoredTagsBanned(config.url);

    return (
      personal: danbooruBlacklistedTags.toSet(),
      mandatory: <String>{
        if (!isUnverified &&
            censoredTagsBanned &&
            !currentUser.level.isGoldPlus)
          ...kCensoredTags,
      },
    );
  }
}
