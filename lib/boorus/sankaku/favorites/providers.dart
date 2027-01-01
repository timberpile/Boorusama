// Package imports:
import 'package:booru_clients/sankaku.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../core/configs/config/types.dart';
import '../../../core/posts/favorites/src/types/favorite_mutation_tracker.dart';
import '../../../core/posts/favorites/types.dart';
import '../../../foundation/loggers.dart';
import '../../registry.dart';
import '../client_provider.dart';

final sankakuFavoritesProvider =
    NotifierProvider.family<
      SankakuFavoritesNotifier,
      IMap<SankakuId, bool>,
      BooruConfigAuth
    >(SankakuFavoritesNotifier.new);

final sankakuFavoriteProvider = Provider.autoDispose
    .family<bool, (BooruConfigAuth, SankakuId)>(
      (ref, params) {
        final (config, postId) = params;
        return ref.watch(sankakuFavoritesProvider(config))[postId] ?? false;
      },
    );

final sankakuCanFavoriteProvider = Provider.family<bool, BooruConfigAuth>((
  ref,
  config,
) {
  if (ref.watch(booruFavoritesCapabilityProvider(config)).actions.adapter ==
      null) {
    return false;
  }

  return hasSankakuCredentials(config);
});

bool hasSankakuCredentials(BooruConfigAuth config) =>
    (config.login?.trim().isNotEmpty ?? false) &&
    (config.apiKey?.trim().isNotEmpty ?? false);

class SankakuFavoritesNotifier
    extends FamilyNotifier<IMap<SankakuId, bool>, BooruConfigAuth> {
  @override
  IMap<SankakuId, bool> build(BooruConfigAuth arg) {
    _mutations = FavoriteMutationTracker<SankakuId>();
    _lastChange.clear();
    _lifetime = Object();
    ref.onDispose(() => _lifetime = null);
    return <SankakuId, bool>{}.lock;
  }

  Object? _lifetime;
  late FavoriteMutationTracker<SankakuId> _mutations;
  final _lastChange = <SankakuId, int>{};
  var _sequence = 0;

  // Capture before dispatch. A response can arrive during an update, or
  // after a newer read or mutation completed for just one of its posts.
  void Function(Iterable<PostDto>) beginRead({bool ownFavorites = false}) {
    final lifetime = _lifetime;
    final sequence = ++_sequence;
    return (posts) {
      if (_lifetime == null ||
          lifetime != _lifetime ||
          !ref.read(sankakuCanFavoriteProvider(arg))) {
        return;
      }
      final changed = <SankakuId, bool>{};
      for (final post in posts) {
        final id = post.id;
        // The display record defaults an omitted flag to false. Only the
        // raw account response or membership on our own page is evidence.
        final favorite = post.isFavorited ?? (ownFavorites ? true : null);
        if (id == null ||
            favorite == null ||
            _mutations.isPending(id) ||
            (_lastChange[id] ?? 0) > sequence) {
          continue;
        }
        _lastChange[id] = sequence;
        if (state[id] != favorite) changed[id] = favorite;
      }
      if (changed.isNotEmpty) state = state.addMap(changed);
    };
  }

  Future<void> add(SankakuId id) => _update(id, true);
  Future<void> remove(SankakuId id) => _update(id, false);

  Future<void> _update(SankakuId id, bool favorite) async {
    final lifetime = _lifetime;
    if (lifetime == null ||
        _mutations.isPending(id) ||
        !ref.read(sankakuCanFavoriteProvider(arg))) {
      throw FavoriteActionFailure.unconfirmed;
    }
    if (state[id] == favorite) return;
    final client = ref.read(sankakuClientProvider(arg));
    final logger = ref.read(loggerProvider);
    _lastChange[id] = ++_sequence;
    final operation = _mutations.start(id, state[id], favorite);
    state = state.add(id, favorite);
    var acknowledged = false;
    try {
      acknowledged = favorite
          ? await client.addToFavorites(postId: id)
          : await client.removeFromFavorites(postId: id);
      if (!acknowledged) throw FavoriteActionFailure.unconfirmed;
    } catch (error) {
      logger.handledError(
        'Sankaku',
        favorite ? 'favorite.add' : 'favorite.remove',
        error: error,
        outcome: 'unconfirmed',
      );
      if (error is SankakuAuthenticationException) {
        throw FavoriteActionFailure.unconfirmed;
      }
      rethrow;
    } finally {
      if (lifetime == _lifetime) {
        _lastChange[id] = ++_sequence;
        final result = _mutations.finish(
          id,
          operation,
          acknowledged: acknowledged,
        );
        if (result != null) {
          final prior = result.favorite;
          state = prior == null ? state.remove(id) : state.add(id, prior);
        }
      }
    }
  }
}
