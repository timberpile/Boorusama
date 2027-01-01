import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cache/persistent/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/content/types.dart';

typedef NhentaiFavoriteState = ({
  Set<int> ids,
  Set<int> absent,
  Set<int> pending,
});

extension NhentaiFavoriteObservation on NhentaiFavoriteState {
  bool? status(int id) => ids.contains(id)
      ? true
      : absent.contains(id)
      ? false
      : null;
}

typedef NhentaiFavoriteOwner = ({String profileId, String fingerprint});

final nhentaiFavoriteCacheProvider =
    NotifierProvider.family<
      NhentaiFavoriteCache,
      NhentaiFavoriteState,
      NhentaiFavoriteOwner
    >(NhentaiFavoriteCache.new, dependencies: [persistentCacheStoreProvider]);

NhentaiFavoriteOwner nhentaiFavoriteOwner(ContentAccessContext access) => (
  profileId: access.key.profileId!,
  fingerprint: access.config!.auth.computeHash(),
);

final class NhentaiFavoritesRead {
  const NhentaiFavoritesRead._(this._lifetime, this._revision);

  final Object? _lifetime;
  final int _revision;
}

/// One in-memory index and ordered writer for each profile and account key.
class NhentaiFavoriteCache
    extends FamilyNotifier<NhentaiFavoriteState, NhentaiFavoriteOwner> {
  Object? _lifetime;
  var _revision = 0;
  final _confirmedAt = <int, int>{};
  Future<void> _writes = Future.value();

  String get _key => 'nhentai-favorites-v1/${arg.profileId}/${arg.fingerprint}';

  @override
  NhentaiFavoriteState build(NhentaiFavoriteOwner owner) {
    final store = ref.watch(persistentCacheStoreProvider);
    _lifetime = Object();
    _revision = 0;
    _confirmedAt.clear();
    ref.onDispose(() => _lifetime = null);
    try {
      final saved = store.get(_key);
      final decoded = saved == null ? null : jsonDecode(saved);
      if (decoded is List) {
        return (
          ids: Set.unmodifiable(decoded.whereType<int>().where((id) => id > 0)),
          absent: const {},
          pending: const {},
        );
      }
    } catch (_) {
      // The cache can be rebuilt from Favorites and confirmed changes.
    }
    return (ids: const {}, absent: const {}, pending: const {});
  }

  NhentaiFavoritesRead beginRead() =>
      NhentaiFavoritesRead._(_lifetime, _revision);

  Future<void> observeFavorites(Iterable<int> ids, NhentaiFavoritesRead read) {
    if (_lifetime == null || !identical(_lifetime, read._lifetime)) {
      return Future.value();
    }
    final merged = {
      ...state.ids,
      for (final id in ids)
        if (!state.pending.contains(id) &&
            (_confirmedAt[id] ?? 0) <= read._revision)
          id,
    };
    if (merged.length == state.ids.length) return Future.value();
    return _replace(merged, absent: state.absent.difference(merged));
  }

  Future<bool> setFavorite(
    int id,
    bool favorited, {
    // False preserves the prior observation; null invalidates it when the
    // transport cannot establish whether a mutation took effect.
    required Future<bool?> Function() confirm,
    bool verifyUnknown = false,
  }) async {
    final lifetime = _lifetime;
    if (lifetime == null || state.pending.contains(id)) return false;
    final before = verifyUnknown ? state.status(id) : state.ids.contains(id);
    if (before == favorited) return true;
    state = (
      ids: state.ids,
      absent: state.absent,
      pending: Set.unmodifiable({...state.pending, id}),
    );
    try {
      final confirmed = await confirm();
      if (confirmed == false || !identical(_lifetime, lifetime)) return false;
      _confirmedAt[id] = ++_revision;
      final ids = {...state.ids}..remove(id);
      final absent = {...state.absent}..remove(id);
      if (confirmed ?? false) (favorited ? ids : absent).add(id);
      await _replace(ids, absent: absent);
      return confirmed ?? false;
    } finally {
      if (identical(_lifetime, lifetime)) {
        final pending = {...state.pending}..remove(id);
        state = (
          ids: state.ids,
          absent: state.absent,
          pending: Set.unmodifiable(pending),
        );
      }
    }
  }

  Future<void> _replace(Set<int> ids, {required Set<int> absent}) {
    state = (
      ids: Set.unmodifiable(ids),
      absent: Set.unmodifiable(absent),
      pending: state.pending,
    );
    final store = ref.read(persistentCacheStoreProvider);
    final key = _key;
    return _writes = _writes.then((_) async {
      try {
        await store.put(key, jsonEncode(ids.toList()));
      } catch (_) {
        // A cache write cannot invalidate an acknowledged account change.
      }
    });
  }
}
