// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../../configs/config/types.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../http/client/coordination.dart';
import '../../../post/types.dart';
import '../data/providers.dart';
import '../types/types.dart';
import '../types/favorite_interruption.dart';
import '../types/favorite_mutation_tracker.dart';

final favoritesProvider =
    NotifierProvider.family<
      FavoritesNotifier,
      IMap<int, bool>,
      BooruConfigAuth
    >(
      FavoritesNotifier.new,
    );

final favoriteProvider = Provider.autoDispose
    .family<bool, (BooruConfigAuth, int)>(
      (ref, params) {
        final (config, postId) = params;
        return ref.watch(favoritesProvider(config))[postId] ?? false;
      },
    );

final favoriteStatusProvider = Provider.autoDispose
    .family<bool?, (BooruConfigAuth, int)>(
      (ref, params) {
        final (config, postId) = params;
        return ref.watch(favoritesProvider(config))[postId];
      },
    );

enum FavoriteVerification { checking, failed }

/// Unresolved rows belong to a mounted list, never to the durable favorite
/// cache. Separate owners allow two retained lists to clean up independently.
final favoriteListChecksProvider = StateProvider.autoDispose
    .family<Map<Object, Map<int, FavoriteVerification>>, BooruConfigAuth>(
      (_, _) => const {},
    );

final favoriteVerificationProvider = Provider.autoDispose
    .family<FavoriteVerification?, (BooruConfigAuth, int)>((ref, params) {
      final (auth, id) = params;
      final checks = ref.watch(favoriteListChecksProvider(auth));
      for (final list in checks.values) {
        if (list[id] case final check?) return check;
      }
      return null;
    });

/// Read-only eligibility for callbacks that can outlive a menu or selection.
/// Unlike the selection loader, this never dispatches a lookup.
final favoriteWriteBlockProvider = Provider.autoDispose
    .family<FavoriteVerification?, (BooruConfigAuth, int)>((ref, params) {
      final check = ref.watch(favoriteVerificationProvider(params));
      if (check != null) return check;
      if (ref.watch(favoriteRepoProvider(params.$1)).requiresKnownStatus &&
          ref.watch(favoriteStatusProvider(params)) == null) {
        return FavoriteVerification.failed;
      }
      return null;
    });

final _favoriteStatusLoaderProvider = FutureProvider.autoDispose
    .family<void, (BooruConfigAuth, IList<int>)>(
      (ref, params) {
        final (auth, ids) = params;
        ref.watch(favoriteRepoProvider(auth));
        var listening = true;
        ref.onCancel(() => listening = false);
        ref.onResume(() => listening = true);
        ref.onDispose(() => listening = false);
        return ref
            .watch(favoritesProvider(auth).notifier)
            .checkFavorites(
              ids,
              retryWhile: () =>
                  listening &&
                  ref
                      .read(booruConfigProvider)
                      .any((profile) => profile.auth == auth),
            );
      },
    );

final favoriteSelectionStatusProvider = Provider.autoDispose
    .family<({bool allFavorited, bool pending}), (BooruConfigAuth, IList<int>)>(
      (ref, params) {
        final (auth, ids) = params;
        final checks = ref.watch(favoriteListChecksProvider(auth));
        if (checks.values.any((list) => ids.any(list.containsKey))) {
          return (allFavorited: false, pending: true);
        }
        final cache = ref.watch(favoritesProvider(auth));
        final missing = <int>[];
        var allFavorited = ids.isNotEmpty;
        for (final id in ids) {
          final status = cache[id];
          if (status == null) missing.add(id);
          if (status != true) allFavorited = false;
        }
        final pending =
            missing.isNotEmpty &&
            ref.watch(favoriteRepoProvider(auth)).supportsFavoriteLookup &&
            ref
                .watch(_favoriteStatusLoaderProvider((auth, missing.lock)))
                .isLoading;
        return (
          allFavorited: allFavorited,
          pending:
              pending ||
              (missing.isNotEmpty &&
                  ref.watch(favoriteRepoProvider(auth)).requiresKnownStatus),
        );
      },
    );

final favoriteLookupPendingProvider = Provider.autoDispose
    .family<bool, (BooruConfigAuth, int)>((ref, params) {
      return ref
          .watch(
            favoriteSelectionStatusProvider((params.$1, IList([params.$2]))),
          )
          .pending;
    });

final canFavoriteProvider = Provider.family<bool, BooruConfigAuth>((
  ref,
  config,
) {
  return ref.watch(favoriteRepoProvider(config)).canFavorite();
});

final favoriteNeedsWebsiteLoginProvider =
    Provider.family<bool, BooruConfigAuth>(
      (ref, config) =>
          ref.watch(favoriteRepoProvider(config)).needsWebsiteLogin,
    );

final class FavoriteRead {
  const FavoriteRead._(this._lifetime, this._mutationRevision, this._sequence);

  final Object? _lifetime;
  final int _mutationRevision;
  final int _sequence;
}

final class _FavoriteLookup {
  _FavoriteLookup(Set<int> ids, bool Function()? canApply)
    : isGuardedPreload =
          canApply != null && ApiRequestContext.current().isPassive,
      _guards = {
        if (canApply != null)
          for (final id in ids) id: [canApply],
      };

  final bool isGuardedPreload;
  final Map<int, List<bool Function()>> _guards;
  late final Future<void> done;

  // Only the IDs a caller asked for gain that caller's admission.
  void join(int id, bool Function()? canApply) {
    if (canApply == null) {
      _guards.remove(id);
    } else {
      _guards[id]?.add(canApply);
    }
  }

  Iterable<int> admittedIds(Set<int> ids) sync* {
    if (_guards.isEmpty) {
      yield* ids;
      return;
    }
    final admissions = Map<bool Function(), bool>.identity();
    for (final id in ids) {
      final guards = _guards[id];
      if (guards == null ||
          guards.any((guard) => admissions.putIfAbsent(guard, guard))) {
        yield id;
      }
    }
  }
}

class FavoritesNotifier
    extends FamilyNotifier<IMap<int, bool>, BooruConfigAuth> {
  @override
  IMap<int, bool> build(BooruConfigAuth arg) {
    _lifetime = Object();
    _mutations = FavoriteMutationTracker<int>();
    _pendingLookups = {};
    _observedAt.clear();
    _mutatedAt.clear();
    ref.onDispose(() => _lifetime = null);
    return <int, bool>{}.lock;
  }

  Object? _lifetime;
  late FavoriteMutationTracker<int> _mutations;
  late Map<int, _FavoriteLookup> _pendingLookups;
  final _observedAt = <int, int>{};
  final _mutatedAt = <int, int>{};
  var _mutationRevision = 0;
  var _readSequence = 0;

  FavoriteRepository get repo => ref.read(favoriteRepoProvider(arg));

  bool hasStatus(int postId) => state.containsKey(postId);

  /// Observe a batch without admitting a stale result or starting a tile read.
  Future<void>? pendingLookup(int postId) => _pendingLookups[postId]?.done;

  /// Capture immediately before dispatching an authenticated source read.
  FavoriteRead beginRead() =>
      FavoriteRead._(_lifetime, _mutationRevision, ++_readSequence);

  void observeOwnFavorites(
    Iterable<int> postIds,
    FavoriteRead read, {
    required String owner,
    String? Function(BooruConfigAuth)? accountFromAuth,
  }) {
    if (!_accepts(read) || owner.isEmpty) return;
    final account = accountFromAuth == null ? arg.login : accountFromAuth(arg);
    if (owner != account) return;
    observeFavorites({for (final id in postIds) id: true}, read);
  }

  void observePostFavorites(Iterable<Post> posts, FavoriteRead read) {
    if (!_accepts(read)) return;
    final repository = repo;
    observeFavorites({
      for (final post in posts) post.id: ?repository.isPostFavorited(post),
    }, read);
  }

  /// Evidence from an account-specific response. Missing IDs stay unknown.
  void observeFavorites(Map<int, bool> observations, FavoriteRead read) {
    if (!_accepts(read)) return;

    final changed = <int, bool>{};
    for (final MapEntry(key: id, value: favorited) in observations.entries) {
      if (_mutations.isPending(id) ||
          (_mutatedAt[id] ?? 0) > read._mutationRevision ||
          (_observedAt[id] ?? 0) > read._sequence) {
        continue;
      }
      _observedAt[id] = read._sequence;
      if (state[id] != favorited) changed[id] = favorited;
    }
    if (changed.isNotEmpty) state = state.addMap(changed);
  }

  bool _accepts(FavoriteRead read) =>
      _lifetime != null &&
      identical(_lifetime, read._lifetime) &&
      arg.anonymousReadScope == null;

  /// A foreground caller can recover once from an interrupted preload it joined.
  Future<void> checkFavorites(
    Iterable<int> postIds, {
    bool Function()? canApply,
    bool Function()? retryWhile,
  }) async {
    final repository = repo;
    if (!repository.supportsFavoriteLookup || arg.anonymousReadScope != null) {
      return;
    }
    // A changed selection and visible hearts can need the same in-flight read.
    final lookups = _pendingLookups;
    final missing = <int>{};
    final pending = <Future<void>>{};
    final joinedPreloads = <_FavoriteLookup, Set<int>>{};
    final lifetime = _lifetime;
    final mutationRevision = _mutationRevision;
    for (final id in postIds) {
      if (state.containsKey(id) || _mutations.isPending(id)) continue;
      final lookup = lookups[id];
      if (lookup == null) {
        missing.add(id);
      } else {
        lookup.join(id, canApply);
        if (retryWhile != null && lookup.isGuardedPreload) {
          joinedPreloads.putIfAbsent(lookup, () => {}).add(id);
        } else {
          pending.add(lookup.done);
        }
      }
    }
    if (missing.isNotEmpty) {
      final lookup = _FavoriteLookup(missing, canApply);
      lookup.done = _lookupFavorites(repository, missing, lookup).whenComplete(
        () {
          for (final id in missing) {
            if (identical(lookups[id], lookup)) lookups.remove(id);
          }
        },
      );
      for (final id in missing) {
        lookups[id] = lookup;
      }
      pending.add(lookup.done);
    }
    final interrupted = <int>{};
    for (final entry in joinedPreloads.entries) {
      pending.add(
        entry.key.done.onError<Object>((error, stackTrace) {
          final cooldown =
              error is DioException && error.error is ApiCooldownException;
          if (cooldown || !isFavoriteRequestInterruption(error)) {
            Error.throwWithStackTrace(error, stackTrace);
          }
          interrupted.addAll(entry.value);
        }),
      );
    }
    await Future.wait(pending);
    if (interrupted.isEmpty || retryWhile == null) return;

    final caller = ApiRequestContext.current();
    bool isCurrent() =>
        lifetime != null &&
        identical(_lifetime, lifetime) &&
        arg.anonymousReadScope == null &&
        !(caller.cancelToken?.isCancelled ?? false) &&
        (caller.canStart?.call() ?? true) &&
        (caller.canAdmit?.call() ?? true) &&
        (canApply?.call() ?? true) &&
        retryWhile();
    if (!isCurrent()) return;

    final unresolved = [
      for (final id in interrupted)
        if (!state.containsKey(id) &&
            !_mutations.isPending(id) &&
            (_mutatedAt[id] ?? 0) <= mutationRevision)
          id,
    ];
    if (unresolved.isEmpty) return;

    // The old batch may have failed between server slices. Retry once from
    // the waiting consumer's context, with only the IDs it still needs.
    await runWithApiRequestContext(
      ApiRequestContext(
        requestClass: ApiRequestClass.userInitiated,
        replaySafety: ApiReplaySafety.safeRead,
        cancelToken: caller.cancelToken,
        canStart: isCurrent,
        allowCooldownRetry: false,
      ),
      () => checkFavorites(unresolved, canApply: isCurrent),
    );
  }

  Future<void> _lookupFavorites(
    FavoriteRepository repository,
    Set<int> ids,
    _FavoriteLookup lookup,
  ) async {
    final read = beginRead();
    final favoritedPosts = await repository.filterFavoritedPosts(
      ids.toList(),
    );
    if (favoritedPosts == null || !_accepts(read)) return;
    final favoritedIds = favoritedPosts.toSet();
    if (!ids.containsAll(favoritedIds)) return;
    observeFavorites({
      for (final id in lookup.admittedIds(ids)) id: favoritedIds.contains(id),
    }, read);
  }

  Future<bool> setFavorite(
    int postId, {
    required bool favorited,
    String? profileId,
  }) async => favorited
      ? (await add(postId, profileId: profileId)).confirmed
      : remove(postId, profileId: profileId);

  Future<AddFavoriteStatus> add(int postId, {String? profileId}) async {
    final repository = _mutationRepo(profileId);
    if (repository.needsWebsiteLogin) {
      throw FavoriteActionFailure.websiteLoginRequired;
    }
    // Do not let an opposite command overtake a request already on the wire.
    if (!repository.canFavorite() || _mutations.isPending(postId)) {
      return AddFavoriteStatus.failure;
    }
    if (state[postId] ?? false) return AddFavoriteStatus.alreadyExists;
    final lifetime = _lifetime;
    _mutatedAt[postId] = ++_mutationRevision;
    final operation = _mutations.start(postId, state[postId], true);
    state = state.add(postId, true);
    var acknowledged = false;
    try {
      final status = await repository.addToFavorites(postId);
      acknowledged = status.confirmed;
      return status;
    } on FavoriteCompletedWithInterruption catch (error) {
      acknowledged = true;
      if (reportCompletedFavoriteInterruption(error)) {
        return AddFavoriteStatus.success;
      }
      rethrow;
    } finally {
      _finish(postId, operation, lifetime, acknowledged: acknowledged);
    }
  }

  Future<bool> remove(int postId, {String? profileId}) async {
    final repository = _mutationRepo(profileId);
    if (repository.needsWebsiteLogin) {
      throw FavoriteActionFailure.websiteLoginRequired;
    }
    if (!repository.canFavorite() || _mutations.isPending(postId)) return false;
    if (state[postId] == false) return true;
    final lifetime = _lifetime;
    _mutatedAt[postId] = ++_mutationRevision;
    final operation = _mutations.start(postId, state[postId], false);
    state = state.add(postId, false);
    var acknowledged = false;
    try {
      return acknowledged = await repository.removeFromFavorites(postId);
    } on FavoriteCompletedWithInterruption catch (error) {
      acknowledged = true;
      if (reportCompletedFavoriteInterruption(error)) return true;
      rethrow;
    } finally {
      _finish(postId, operation, lifetime, acknowledged: acknowledged);
    }
  }

  FavoriteRepository _mutationRepo(String? profileId) => profileId == null
      ? repo
      : ref.read(profileFavoriteRepoProvider((arg, profileId)));

  void _finish(
    int postId,
    int operation,
    Object? lifetime, {
    required bool acknowledged,
  }) {
    if (_lifetime == null || !identical(lifetime, _lifetime)) return;
    // A read can also start while the server mutation is pending.
    _mutatedAt[postId] = ++_mutationRevision;
    _pendingLookups.remove(postId);
    final result = _mutations.finish(
      postId,
      operation,
      acknowledged: acknowledged,
    );
    if (result == null) return;
    final prior = result.favorite;
    state = prior == null ? state.remove(postId) : state.add(postId, prior);
  }

  void removeLocalFavorite(int postId) {
    _mutatedAt[postId] = ++_mutationRevision;
    _mutations.forget(postId);
    final newData = state.add(postId, false);
    state = newData;
  }
}
