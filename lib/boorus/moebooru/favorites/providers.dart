// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../core/configs/config/providers.dart';
import '../../../core/posts/favorites/src/data/providers.dart';
import '../../../core/posts/favorites/providers.dart';
import '../../../core/posts/favorites/types.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/boorus/booru/types.dart';
import '../../registry.dart';
import '../client_provider.dart';
import '../configs/providers.dart';

final moebooruCanFavoriteProvider = Provider.family<bool, BooruConfigAuth>(
  (ref, auth) =>
      auth.booruType == BooruType.moebooru &&
      ref.watch(booruFavoritesCapabilityProvider(auth)).actions.adapter !=
          null &&
      ref.watch(moebooruLoginDetailsProvider(auth)).hasLogin(),
);

final moebooruFavoritesProvider =
    NotifierProvider.family<MoebooruFavoritesNotifier, Set<String>?, int>(
      MoebooruFavoritesNotifier.new,
      dependencies: [currentReadOnlyBooruConfigAuthProvider],
    );

class MoebooruFavoritesNotifier extends FamilyNotifier<Set<String>?, int> {
  late BooruConfigAuth _config;
  late CancelToken _scope;
  Future<void>? _loading;
  var _writing = false;

  @override
  Set<String>? build(int arg) {
    _config = ref.watchConfigAuth;
    final scope = _scope = CancelToken();
    _loading = null;
    _writing = false;
    ref.onDispose(() => scope.cancel());
    return null;
  }

  Future<void> loadFavoriteUsers() {
    if (state != null || !ref.read(moebooruCanFavoriteProvider(_config))) {
      return Future.value();
    }
    final scope = _scope;
    return _loading ??= _load(scope).whenComplete(() {
      if (!scope.isCancelled) _loading = null;
    });
  }

  Future<void> _load(CancelToken scope) async {
    try {
      final client = ref.read(moebooruClientProvider(_config));
      final users = await client.getFavoriteUsers(
        postId: arg,
        cancelToken: scope,
      );
      // A transport can finish even after the watched account changed.
      if (!scope.isCancelled) state = users;
    } catch (_) {
      // Keep unknown status retryable.
    }
  }

  // Preview and full toolbars can both be mounted for the same post.
  Future<void> setFavorite(FavoriteRepository repository, bool favorite) async {
    final scope = _scope;
    if (_writing || scope.isCancelled || state == null) return;
    _writing = true;
    try {
      final confirmed = favorite
          ? (await repository.addToFavorites(arg)).confirmed
          : await repository.removeFromFavorites(arg);
      if (!confirmed) throw FavoriteActionFailure.unconfirmed;
      if (scope.isCancelled) return;
      state = null;
      await loadFavoriteUsers();
    } finally {
      if (!scope.isCancelled) _writing = false;
    }
  }
}

/// Moebooru's vote-based toolbar bypasses the general favorites notifier, but
/// uses the same confirmed-result projection and originating profile contract.
final moebooruConfirmedFavoriteRepoProvider =
    Provider.family<FavoriteRepository, BooruConfig>((ref, profile) {
      if (!ref.watch(moebooruCanFavoriteProvider(profile.auth))) {
        return EmptyFavoriteRepository();
      }
      final client = ref.watch(moebooruClientProvider(profile.auth));
      return createConfirmedFavoriteRepository(
        ref,
        profile.auth,
        FavoriteRepositoryBuilder<Post>(
          add: (id) async {
            await client.favoritePost(postId: id);
            return AddFavoriteStatus.success;
          },
          remove: (id) async {
            await client.unfavoritePost(postId: id);
            return true;
          },
          canFavorite: () => true,
        ),
        profileId: profile.id,
      );
    });
