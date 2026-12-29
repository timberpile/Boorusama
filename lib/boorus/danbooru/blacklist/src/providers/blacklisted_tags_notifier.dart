// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../core/blacklists/providers.dart';
import '../../../../../core/blacklists/types.dart';
import '../../../../../core/configs/config/types.dart';
import '../../../client_provider.dart';
import '../../../configs/providers.dart';
import '../../../danbooru.dart';
import '../../../posts/post/types.dart';
import '../../../users/user/providers.dart';
import '../../../users/user/types.dart';

// A cached UID alone does not establish access to restricted posts. Keep
// this policy local to remote Browse so cached library reads remain offline.
final danbooruBrowseMandatoryTagsProvider = Provider.autoDispose
    .family<Set<String>, BooruConfigAuth>((ref, auth) {
      if (auth.anonymousReadScope != null ||
          auth.isUnverified() ||
          !ref.watch(danbooruLoginDetailsProvider(auth)).hasLogin() ||
          !ref.watch(danbooruProvider).hasCensoredTagsBanned(auth.url)) {
        return const {};
      }
      final user = ref.watch(danbooruCurrentUserProvider(auth)).asData?.value;
      if (hasVerifiedDanbooruServerBlacklist(auth, user) &&
          user!.level.isGoldPlus) {
        return const {};
      }
      return kCensoredTags.toSet();
    });

List<Post> eligibleBrowsePosts(List<Post> posts, Set<String> mandatory) =>
    mandatory.isEmpty
    ? posts
    : posts.where((post) => !post.tags.any(mandatory.contains)).toList();

/// Remote Browse must have confirmed account rules before publishing tiles.
/// Other consumers keep using the normal combined blacklist projection.
final danbooruBrowseBlacklistProvider = FutureProvider.autoDispose
    .family<Set<String>, BooruConfigFilter>((ref, filter) async {
      if (filter.blacklistConfigs?.replacesOtherBlacklists ?? false) {
        // Replace has no dependency on either personal blacklist store.
        return {
          ...ref.watch(danbooruBrowseMandatoryTagsProvider(filter.auth)),
          for (final entry in combineBlacklistEntries(
            {},
            filter.blacklistConfigs,
          ))
            entry.tag,
        };
      }
      var disposed = false;
      ref.onDispose(() => disposed = true);
      // Transport failures must not expose request details to the grid logger
      // or bypass the same fail-closed recovery as an incomplete response.
      final user = await ref
          .watch(
            danbooruCurrentUserProvider(filter.auth).future,
          )
          .onError((_, _) => null);
      if (disposed || !hasVerifiedDanbooruServerBlacklist(filter.auth, user)) {
        throw const FormatException('Danbooru server blacklist is unavailable');
      }
      // The combined policy also watches the editable server list. Let that
      // provider replace any retained fallback before reading the projection.
      final serverTags = await ref.watch(
        danbooruBlacklistedTagsProvider(filter.auth).future,
      );
      if (disposed || serverTags == null) {
        throw const FormatException('Danbooru server blacklist is unavailable');
      }
      return ref.watch(blacklistTagsProvider(filter).future);
    });

bool hasVerifiedDanbooruServerBlacklist(BooruConfigAuth auth, UserSelf? user) {
  if (user == null || user.id <= 0 || !user.hasServerBlacklist) return false;
  String normalize(String name) => name.replaceAll(' ', '_').toLowerCase();
  final login = auth.login;
  return login != null && normalize(login) == normalize(user.name);
}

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
