import 'retention.dart';
import 'android_storage.dart';
import 'collection_aliases.dart';
import 'seen_state.dart';
import 'failure.dart';
import 'receive_units.dart';
import 'identity_file.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../foundation/data_mutation_coordinator.dart';
import '../../../foundation/filesystem.dart';
import '../../bookmarks/src/data/hive/unified_bookmark_repository.dart';
import '../../bookmarks/src/types/bookmark_group.dart';
import '../../bookmarks/src/types/bookmark.dart';
import '../../bookmarks/src/types/bookmark_group_repository.dart';
import '../../bookmarks/src/types/bookmark_group_tree.dart';
import '../../bookmarks/src/types/bookmark_mirror_state.dart';
import '../../bookmarks/src/types/unified_bookmark_store.dart';
import '../../cache/misc_data_store.dart';
import '../../content/anonymous_source_policy.dart';
import '../../search/following_topics/src/types/following_mirror_state.dart';
import '../sources/search_backup_profile.dart';
import '../sources/bookmark_backup_codec.dart';
import '../export_import/import/import_progress.dart';
import 'bookmark_subscription_import.dart';
import 'bookmark_mirror_engine.dart';
import 'indexed_bookmark_publication.dart';
import 'streamed_bookmark_publication.dart';
import 'catalog.dart';
import 'catalog_gate.dart';
import 'local_events.dart';
import 'protocol.dart';
import 'publication.dart';
import 'receive_preparation.dart';
import 'revision_transport.dart';
import 'storage.dart';
import 'following_mirror_engine.dart';
import 'following_package.dart';
import 'following_publication.dart';

part 'service_following.dart';
part 'service_aliases.dart';
part 'service_maintenance.dart';

enum SyncTrigger {
  manual,
  poll,
  localChange,
  watcher,
  startup,
  resume,
  audit,
  background,
}

final class SyncBackgroundCancelled implements Exception {
  const SyncBackgroundCancelled();
}

enum SyncDomain { bookmarks, following }

enum MiteMiteSyncPhase {
  starting,
  checkingStorage,
  cleaningUp,
  publishing,
  finalizingPublication,
  findingDevices,
  checkingDevice,
  receivingBookmarks,
  receivingFollowing,
  finishing,
}

typedef MiteMiteSyncProgress = ({
  MiteMiteSyncPhase phase,
  int completed,
  int? total,
  ImportProgressValue? bookmarkProgress,
});

/// Untrusted discovery never grants approval or applies a package.
final class DiscoveredSyncDevice {
  const DiscoveredSyncDevice(this.id, this.key, [this.catalog]);
  final String id;
  final List<int> key;
  final SyncCatalog? catalog;
  String get name => catalog?.name ?? id;
  String get fingerprint => syncDigest(key);
}

typedef SyncStorageFactory = Future<MiteMiteStorage> Function(
  String location,
);

/// Coordinates real repositories, immutable packages and the shared journal.
/// Transport relocation changes only the location; identity/trust/counters stay
/// in installation-local storage. No missing advertisement authorizes removal.
final class MiteMiteService extends ChangeNotifier {
  MiteMiteService({
    required this.preferences,
    required this.store,
    required this.groups,
    required this.fs,
    required this.codec,
    required this.storageFor,
    required this.identity,
    required this.mutations,
    this.supportsDailyBackgroundSync = false,
    this.onApplied,
    this.onDomainsApplied,
    this.onBookmarkSeenApplied,
    this.followingStore,
    this.profiles,
    this.anonymousPolicy = _defaultAnonymousPolicy,
    DateTime Function()? now,
    Duration Function()? elapsed,
  }) : now = now ?? DateTime.now {
    _elapsed = elapsed ?? () => _clock.elapsed;
    _foregroundSince = _elapsed();
    if (store is! BookmarkMirrorStore ||
        !identical((store as BookmarkMirrorStore).coordinator, mutations)) {
      throw ArgumentError(
        'Sync requires the real coordinated mirror repository',
      );
    }
    lastSync = events.lastAttempt;
    lastSuccess = events.lastSuccess;
    final raw = preferences.get(_settingsKey);
    if (raw != null) {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['version'] != 1) {
        throw const FormatException('Unsupported Sync settings');
      }
      _enabled = data['enabled'] as bool? ?? true;
      _cleanupPending = data['cleanupPending'] as bool? ?? false;
      location =
          (_enabled ? data['location'] : data['pausedLocation']) as String?;
      name = syncLabel(data['name']);
      publishedRoots = Set.unmodifiable((data['roots'] as List).map(syncUuid));
      publishedFollowingRoots = Set.unmodifiable(
        ((data['followingRoots'] as List?) ?? const []).map(syncUuid),
      );
      discoveryNotifications = data['discoveryNotifications'] as bool? ?? true;
      dailyBackgroundSync = data['dailyBackgroundSync'] as bool? ?? false;
      if (data['dailyBackgroundSyncMinute'] case final int minute
          when minute >= 0 && minute < 24 * 60) {
        _dailyBackgroundSyncMinute = minute;
      }
    }
  }
  static const _settingsKey = 'mitemite.v1.settings';
  static const _completedPublicationsKey = 'mitemite.v1.completed_publications';
  static const _defaultDailyBackgroundSyncMinute = 8 * 60;
  final MiscDataStore preferences;
  final UnifiedBookmarkStore store;
  final BookmarkGroupRepository groups;
  final AppFileSystem fs;
  final BookmarkBackupCodec codec;
  final SyncStorageFactory storageFor;
  final SyncSigningIdentity identity;
  final DataMutationCoordinator mutations;
  final bool supportsDailyBackgroundSync;
  final Future<void> Function()? onApplied;
  final Future<void> Function(Set<SyncDomain>)? onDomainsApplied;
  final Future<void> Function(
    UnifiedBookmarkStore,
    int previousRevision,
    int revision,
    BookmarkMirrorState,
  )?
  onBookmarkSeenApplied;
  final Future<FollowingMirrorStore> Function()? followingStore;
  final List<BackupProfileReference> Function()? profiles;
  final AnonymousSourcePolicy Function() anonymousPolicy;
  static AnonymousSourcePolicy _defaultAnonymousPolicy() =>
      const AnonymousSourcePolicy();
  Future<FollowingMirrorStore>? _following;
  FollowingMirrorSnapshot? receiverFollowing;
  final DateTime Function() now;
  final _operations = DataMutationCoordinator();
  final _preparation = DataMutationCoordinator();
  String? location;
  var _enabled = true;
  var _cleanupPending = false;
  bool get enabled => _enabled;
  bool get cleanupPending => _cleanupPending;
  var name = 'Boorusama';
  var discoveryNotifications = true;
  var dailyBackgroundSync = false;
  var _dailyBackgroundSyncMinute = _defaultDailyBackgroundSyncMinute;
  int get dailyBackgroundSyncMinute => _dailyBackgroundSyncMinute;
  bool get backgroundSyncEnabled =>
      enabled && configured && dailyBackgroundSync;
  int? get scheduledBackgroundSyncMinute =>
      backgroundSyncEnabled ? dailyBackgroundSyncMinute : null;
  Set<String> publishedRoots = const {};
  Set<String> publishedFollowingRoots = const {};
  List<DiscoveredSyncDevice> devices = const [];
  Map<String, Object> deviceFailures = const {};
  // Transport serialization is independent of interactive UI availability.
  var busy = false;
  final _pendingActions = <String, int>{};
  Map<SyncCollectionId, BookmarkSubscriptionImport> _bookmarkImports = const {};
  Map<SyncCollectionId, BookmarkSubscriptionImport> get bookmarkImports =>
      _bookmarkImports;

  Future<void>? _updateRequest;
  var _foregroundJoinedUpdate = false;
  var _sourceRequested = true;
  var _sourcePass = false;
  var _storageGeneration = 0;
  final _verifiedCatalogs =
      <String, ({Uint8List bytes, VerifiedSyncCatalog ticket})>{};
  final _appliedBucketCatalogs = <String, (int, int, int)>{};
  ({String intent, Uint8List bytes})? _verifiedOwnCatalog;
  final _pendingProjection = <SyncDomain>{};
  late final _collectionAliases = SyncCollectionAliases(preferences);
  var _aliasesRecovered = false;
  final _repairSources = <String>{};
  Future<void>? _maintenance;
  Future<void> get maintenanceCompletion => _maintenance ?? Future.value();
  var _auditDue = true;
  var _foreground = true;
  final _clock = Stopwatch()..start();
  late final Duration Function() _elapsed;
  Duration? _foregroundSince;
  Duration _activeBefore = Duration.zero;
  var _nextAudit = const Duration(minutes: 15);

  Future<void>? _reconciliation;
  bool get isReconciling => _updateRequest != null || _reconciliation != null;
  final _syncProgress = ValueNotifier<MiteMiteSyncProgress?>(null);
  ValueListenable<MiteMiteSyncProgress?> get syncProgress => _syncProgress;
  bool get hasPendingActions => _pendingActions.isNotEmpty;
  Set<String> get pendingActionKeys => Set.unmodifiable(_pendingActions.keys);
  bool get folderAccessFailed =>
      [failure, outgoingFailure, ...deviceFailures.values]
          .whereType<Object>()
          .any((error) => syncFailureKind(error) == SyncFailureKind.permission);
  bool isActionPending(String key) => _pendingActions.containsKey(key);

  static String _subscriptionKey(SyncCollectionId collection) =>
      'subscription:${collection.key}';

  bool isSubscriptionPending(SyncCollectionId collection) =>
      isActionPending(_subscriptionKey(collection));

  Future<void> _subscriptionAction(
    String publisher,
    String kind,
    Set<String> roots,
    Future<void> Function(Set<String>) action,
  ) async {
    // Pending rows and the queued write must refer to the same captured roots.
    final captured = Set<String>.unmodifiable(roots);
    await _action(
      'subscription:$kind:$publisher',
      () => action(captured),
      additionalKeys: {
        for (final source in captured)
          _subscriptionKey(
            SyncCollectionId(publisher: publisher, kind: kind, source: source),
          ),
      },
    );
  }

  Future<T> _action<T>(
    String key,
    Future<T> Function() action, {
    bool local = false,
    Set<String> additionalKeys = const {},
  }) async {
    _ensureCurrent();
    final keys = {key, ...additionalKeys};
    for (final pending in keys) {
      _pendingActions.update(pending, (count) => count + 1, ifAbsent: () => 1);
    }
    _notify();
    try {
      return await (local ? mutations.runExclusive(action) : _run(action));
    } finally {
      for (final pending in keys) {
        final remaining = _pendingActions[pending]! - 1;
        if (remaining == 0) {
          _pendingActions.remove(pending);
        } else {
          _pendingActions[pending] = remaining;
        }
      }
      _notify();
    }
  }

  var applying = false;
  Object? failure;
  Object? outgoingFailure;
  Object? retentionFailure;
  Object? followingFailure;
  Object? reloadFailure;
  Object? activityFailure;
  BookmarkMirrorState? _receiverMirrors;
  BookmarkMirrorState? get receiverMirrors => _receiverMirrors;
  DateTime? lastSync;
  DateTime? lastSuccess;
  ({DateTime attemptedAt, DateTime? completedAt, List<SyncEvent> failures})?
  _pendingOutcome;
  final _pendingActionFailures = <SyncEvent>[];
  final _pendingDiscoveries = <String, SyncDiscovery>{};
  late final events = SyncLocalEvents(
    preferences: preferences,
    mutations: mutations,
    now: now,
  );
  var _disposed = false;
  bool get configured => location != null;
  SyncCatalogGate get gate =>
      SyncCatalogGate(store: preferences, mutations: mutations);
  BookmarkMirrorStore get mirrors => store as BookmarkMirrorStore;

  Future<void> _save(
    String? nextLocation,
    String nextName,
    Set<String> roots, {
    Set<String>? followingRoots,
    bool? notifications,
    bool? backgroundSync,
    int? backgroundSyncMinute,
    bool? enabled,
    bool? cleanupPending,
  }) => mutations.runExclusive(() async {
    _ensureCurrent();
    final nextFollowingRoots = Set<String>.of(
      followingRoots ?? publishedFollowingRoots,
    );
    final nextNotifications = notifications ?? discoveryNotifications;
    final nextBackgroundSync = backgroundSync ?? dailyBackgroundSync;
    final nextBackgroundSyncMinute =
        backgroundSyncMinute ?? dailyBackgroundSyncMinute;
    final nextEnabled = enabled ?? _enabled;
    final nextCleanupPending = cleanupPending ?? _cleanupPending;
    await preferences.put(
      _settingsKey,
      canonicalSyncJson({
        'version': 1,
        'location': nextEnabled ? nextLocation : null,
        if (!nextEnabled) 'pausedLocation': nextLocation,
        'enabled': nextEnabled,
        'cleanupPending': nextCleanupPending,
        'name': nextName,
        'discoveryNotifications': nextNotifications,
        if (nextBackgroundSync) 'dailyBackgroundSync': true,
        if (nextBackgroundSyncMinute != _defaultDailyBackgroundSyncMinute)
          'dailyBackgroundSyncMinute': nextBackgroundSyncMinute,
        'roots': roots.toList()..sort(),
        'followingRoots': nextFollowingRoots.toList()..sort(),
      }),
    );
    // Commit the in-memory settings while still owning the metadata transaction.
    // Local preference changes can then complete during deferred transport I/O.
    if (location != nextLocation || _enabled != nextEnabled) {
      _storageGeneration++;
      _verifiedCatalogs.clear();
      _verifiedOwnCatalog = null;
      _repairSources.clear();
      _auditDue = true;
      _sourceRequested = true;
    }
    location = nextLocation;
    _enabled = nextEnabled;
    _cleanupPending = nextCleanupPending;
    name = nextName;
    publishedRoots = Set.unmodifiable(roots);
    publishedFollowingRoots = Set.unmodifiable(nextFollowingRoots);
    discoveryNotifications = nextNotifications;
    dailyBackgroundSync = nextBackgroundSync;
    _dailyBackgroundSyncMinute = nextBackgroundSyncMinute;
  });

  void _ensureCurrent() {
    if (_disposed) throw StateError('Sync service disposed');
  }

  Future<MiteMiteStorage> _open(
    String location, {
    void Function()? check,
    bool backgroundReads = false,
  }) async {
    final current = check ?? _ensureCurrent;
    current();
    final storage = await storageFor(location);
    current();
    return _CurrentStorage(
      backgroundReads && storage is AndroidMiteMiteStorage
          ? storage.forBackgroundReads()
          : storage,
      current,
    );
  }

  void Function() _storageGuard(MiteMiteStorage storage) =>
      storage is _CurrentStorage ? storage.ensureCurrent : _ensureCurrent;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _reportSyncProgress(
    MiteMiteSyncPhase phase, {
    int completed = 0,
    int? total,
    ImportProgressValue? bookmarkProgress,
  }) {
    if (_disposed) return;
    _syncProgress.value = (
      phase: phase,
      completed: completed,
      total: total,
      bookmarkProgress: bookmarkProgress,
    );
  }

  void _clearSyncProgress() {
    if (!_disposed) _syncProgress.value = null;
  }

  Future<T> _run<T>(Future<T> Function() action, {void Function()? check}) =>
      _operations.runExclusive(() async {
        if (_disposed) throw StateError('Sync service disposed');
        check?.call();
        busy = true;
        failure = null;
        _notify();
        try {
          await _recoverForgets();
          await _flushActivity();
          try {
            return await action();
          } finally {
            await _flushActivity();
          }
        } on SyncBackgroundCancelled {
          rethrow;
        } catch (error) {
          failure = error;
          if (!_disposed) {
            _pendingActionFailures.addAll(
              _failureEvents(
                error is SyncPublicationPending && outgoingFailure != null
                    ? outgoingFailure!
                    : error,
                sourceKind:
                    error is SyncPublicationPending ||
                        error is SyncOwnIdentityUnavailable
                    ? 'outgoing'
                    : 'transport',
              ),
            );
            if (_pendingActionFailures.length > SyncLocalEvents.historyLimit) {
              _pendingActionFailures.removeRange(
                0,
                _pendingActionFailures.length - SyncLocalEvents.historyLimit,
              );
            }
            await _flushActivity();
          }
          rethrow;
        } finally {
          busy = false;
          _notify();
        }
      });

  Future<void> _flushActivity() async {
    _ensureCurrent();
    if (_pendingForgets().isNotEmpty) return;
    Object? pending;
    Future<void> deliver(Future<void> Function() action) async {
      _ensureCurrent();
      try {
        await action();
      } catch (error) {
        _ensureCurrent();
        pending ??= error;
      }
    }

    await deliver(_flushPublicationActivity);
    final discoveries = [
      ..._pendingDiscoveries.values,
      for (final device in devices)
        SyncDiscovery(device.id, device.fingerprint),
    ];
    await deliver(() async {
      await events.discover(discoveries, lastSync ?? now());
      for (final device in discoveries) {
        _pendingDiscoveries.remove(device.key);
      }
    });
    await deliver(() async {
      final state = await mirrors.readMirrorState();
      await events.consume(
        'bookmarks',
        state.activity,
        forgottenPublishers: state.forgotten,
      );
      if (state.activity.pendingPosts.isNotEmpty) {
        await _applied(
          () => _engine(_OfflineStorage())
              .acknowledgePostNotifications(events.activityCursor('bookmarks')),
          presentation: false,
        );
      }
    });
    if (followingStore != null) {
      await deliver(() async {
        final repository = await _followingRepository();
        final activity = repository is FollowingMirrorActivityReader
            ? await (repository as FollowingMirrorActivityReader)
                  .readMirrorActivity()
            : (await repository.readMirrorSnapshot()).mirrors.activity;
        await events.consume('following_topics', activity);
        if (activity.pendingPosts.isNotEmpty &&
            repository is FollowingNotificationReceiptStore) {
          await _applied(
            () => (repository as FollowingNotificationReceiptStore)
                .acknowledgeMirrorNotifications(
                  events.activityCursor('following_topics'),
                ),
            domains: const {SyncDomain.following},
            presentation: false,
          );
        }
      });
    }
    if (_pendingOutcome case final outcome?) {
      await deliver(() async {
        await events.reconcileFailures(
          outcome.failures,
          attemptedAt: outcome.attemptedAt,
          completedAt: outcome.completedAt,
        );
        _pendingOutcome = null;
      });
    }
    if (_pendingActionFailures.isNotEmpty) {
      final captured = List<SyncEvent>.of(_pendingActionFailures);
      await deliver(() async {
        for (final event in captured) {
          await events.recordFailure(event);
        }
        _pendingActionFailures.removeRange(0, captured.length);
      });
    }
    activityFailure = pending;
  }

  Future<void> retryActivity() => _action('activity', () async {});

  Future<void> _flushPublicationActivity() async {
    final completed = preferences.get(_completedPublicationsKey);
    if (completed == null) {
      await events.reconcilePublications(
        {
          'bookmarks': publishedRoots,
          'following_topics': publishedFollowingRoots,
        },
        now(),
        seedOnly: true,
      );
      return;
    }
    final data = jsonDecode(completed) as Map<String, dynamic>;
    if (data['version'] != 1) {
      throw const FormatException('Invalid publication completion receipt');
    }
    final roots = data['roots'] as Map<String, dynamic>;
    await events.reconcilePublications({
      for (final kind in const ['bookmarks', 'following_topics'])
        kind: (roots[kind] as List).map(syncUuid).toSet(),
    }, data['at'] is String ? DateTime.parse(data['at'] as String) : now());
  }

  Future<void> setEnabled(bool value) => _action('enabled', () async {
    if (enabled == value) {
      if (!value) await _finishCleanup();
      return;
    }
    if (value) {
      await _finishCleanup();
      await _save(location, name, publishedRoots, enabled: true);
      if (location != null) await _sync(await _open(location!));
    } else {
      await _save(
        location,
        name,
        publishedRoots,
        enabled: false,
        cleanupPending: location != null,
      );
      devices = const [];
      deviceFailures = const {};
      outgoingFailure = null;
      retentionFailure = null;
      _notify();
      await _finishCleanup();
    }
  });

  Future<void> _finishCleanup() async {
    if (!cleanupPending) return;
    final storage = await _open(location!);
    await storage.deleteOwnedDirectory(
      'devices/${identity.id}',
      owner: identity.id,
    );
    await _save(location, name, publishedRoots, cleanupPending: false);
  }

  /// Explicit setup only. Verify the new transport before replacing settings.
  Future<void> configure(String nextLocation, {String? deviceName}) =>
      _action('location', () async {
        await _finishCleanup();
        final nextName = syncLabel(deviceName ?? name);
        final storage = await _open(nextLocation);
        await storage.list('');
        if (enabled) await writeOwnSyncIdentity(storage, identity);
        await _save(nextLocation, nextName, publishedRoots);
        if (enabled) await _sync(storage, verifyExisting: true);
      });

  Future<void> rename(String nextName) => _action('name', () async {
    final checked = syncLabel(nextName);
    await _save(location, checked, publishedRoots);
    name = checked;
    if (enabled && location != null) await _sync(await _open(location!));
  });

  Future<void> setDiscoveryNotifications(bool enabled) =>
      _action('notifications', () async {
        await _save(location, name, publishedRoots, notifications: enabled);
      }, local: true);

  Future<void> setDailyBackgroundSync(bool enabled) =>
      _action('backgroundSync', () {
        return _save(location, name, publishedRoots, backgroundSync: enabled);
      }, local: true);

  Future<void> setDailyBackgroundSyncMinute(int minute) =>
      _action('backgroundSync', () {
        RangeError.checkValueInInterval(minute, 0, 24 * 60 - 1, 'minute');
        return _save(
          location,
          name,
          publishedRoots,
          backgroundSyncMinute: minute,
        );
      }, local: true);

  Future<void> publishRoots(Set<String> roots) =>
      _run(() => _setPublishedRoots(roots));

  /// Read the current root set only after admission; two queued contextual
  /// actions cannot overwrite each other's selections with a stale screen set.
  Future<void> publishGroup(String source) =>
      _action('publication:bookmarks:$source', () async {
        final id = syncUuid(source);
        if (publishedRoots.contains(id)) return;
        await _setPublishedRoots({...publishedRoots, id});
      });

  Future<void> stopPublishingGroup(String source) =>
      _action('publication:bookmarks:$source', () async {
        final id = syncUuid(source);
        if (!publishedRoots.contains(id)) return;
        await _setPublishedRoots({...publishedRoots}..remove(id));
        if (enabled) unawaited(_scheduleMaintenance(force: true));
      });

  Future<void> _setPublishedRoots(Set<String> roots) async {
    final captured = Set<String>.of(roots.map(syncUuid));
    await store.runReadWriteScope(() async {
      final local = {for (final group in await groups.getGroups()) group.id};
      final ownership = await mirrors.readMirrorState();
      if (!local.containsAll(captured.difference(publishedRoots)) ||
          captured.any(ownership.isReceived)) {
        throw const BookmarkMirrorReadOnly();
      }
      await _save(location, name, captured);
    });
    publishedRoots = Set.unmodifiable(captured);
    await markDirty();
    if (enabled && location != null) {
      await _sync(await _open(location!));
      if (outgoingFailure != null) throw const SyncPublicationPending();
    }
  }

  static const _dirtyKey = 'mitemite.v1.dirty_epoch';
  static const _publishedKey = 'mitemite.v1.published_epoch';
  int _epoch(String key) {
    final raw = preferences.get(key);
    if (raw == null) return 0;
    final value = int.tryParse(raw);
    if (value == null || value < 0 || value > miteMiteMaxSequence) {
      throw const FormatException('Invalid local publication epoch');
    }
    return value;
  }

  bool get hasUnpublishedChanges => _epoch(_dirtyKey) > _epoch(_publishedKey);
  Future<void> markDirty() => mutations.runExclusive(() async {
    _ensureCurrent();
    final next = _epoch(_dirtyKey) + 1;
    syncPositiveInteger(next);
    await preferences.put(_dirtyKey, '$next');
  });

  Future<void> acknowledgeDiscoveries(Set<String> keys) => _run(
    () => events.acknowledgeDiscoveries(keys),
  );

  Future<void> setDeviceAlias(String publisher, String? alias) =>
      _action('alias:$publisher', () async {
        await _applied(
          () => _engine(_OfflineStorage()).setAlias(publisher, alias),
        );
      });

  Future<void> synchronize({
    SyncTrigger trigger = SyncTrigger.manual,
    bool Function()? backgroundCurrent,
  }) {
    var cancelled = false;
    void check() {
      _ensureCurrent();
      if (cancelled ||
          (backgroundCurrent != null &&
              (!backgroundCurrent() ||
                  (!_foregroundJoinedUpdate && !backgroundSyncEnabled)))) {
        cancelled = true;
        throw const SyncBackgroundCancelled();
      }
    }

    if (const {
      SyncTrigger.startup,
      SyncTrigger.resume,
      SyncTrigger.localChange,
      SyncTrigger.audit,
      SyncTrigger.background,
    }.contains(trigger)) {
      _sourceRequested = true;
    }
    final active = _updateRequest;
    if (active != null) {
      if (trigger != SyncTrigger.background) _foregroundJoinedUpdate = true;
      return active;
    }
    _foregroundJoinedUpdate = false;
    late final Future<void> request;
    request =
        () async {
          do {
            check();
            _sourcePass = _sourceRequested;
            _sourceRequested = false;
            await _run(() async {
              check();
              if (!enabled) {
                if (cleanupPending) {
                  _reportSyncProgress(MiteMiteSyncPhase.cleaningUp);
                  await _finishCleanup();
                }
                return;
              }
              if (location == null) return;
              _reportSyncProgress(MiteMiteSyncPhase.checkingStorage);
              await _sync(
                await _open(
                  location!,
                  check: check,
                  backgroundReads: backgroundCurrent != null,
                ),
                reconcileSource: _sourcePass,
              );
            }, check: check);
          } while (_sourceRequested && !_disposed);
        }().whenComplete(() {
          if (identical(_updateRequest, request)) {
            _updateRequest = null;
            if (_reconciliation == null) _clearSyncProgress();
          }
          _notify();
          if (!_disposed) {
            unawaited(
              _scheduleMaintenance(force: trigger == SyncTrigger.audit),
            );
          }
        });
    _updateRequest = request;
    if (_syncProgress.value == null) {
      _reportSyncProgress(MiteMiteSyncPhase.starting);
    }
    _notify();
    return trigger == SyncTrigger.audit
        ? request.then((_) => _scheduleMaintenance(force: true))
        : request;
  }

  SyncBookmarkMirrorEngine _engine(MiteMiteStorage storage) =>
      SyncBookmarkMirrorEngine(
        store: store,
        groups: groups,
        gate: gate,
        preparation: SyncReceivePreparation(
          storage: storage,
          fs: fs,
          codec: codec,
        ),
        now: now,
        ensureCurrent: _storageGuard(storage),
      );

  Future<void> _applied(
    Future<void> Function() operation, {
    Set<SyncDomain> domains = const {SyncDomain.bookmarks},
    bool presentation = true,
  }) async {
    _ensureCurrent();
    final before = <SyncDomain, int>{};
    for (final domain in domains) {
      try {
        before[domain] = await _projectionEpoch(domain);
      } catch (_) {
        _aliasesRecovered = false;
        if (presentation) _pendingProjection.add(domain);
      }
    }
    applying = true;
    try {
      await operation();
    } finally {
      try {
        final changed = <SyncDomain>{};
        for (final domain in domains) {
          try {
            final after = await _projectionEpoch(domain);
            if (presentation && after != before[domain]) {
              _pendingProjection.add(domain);
              changed.add(domain);
            }
          } catch (_) {
            _aliasesRecovered = false;
            if (presentation) _pendingProjection.add(domain);
          }
        }
        try {
          if (changed.isNotEmpty || !_aliasesRecovered) {
            try {
              await _pruneCollectionAliases(
                changed.isEmpty ? domains : changed,
              );
            } catch (_) {
              _aliasesRecovered = false;
              rethrow;
            }
          }
        } finally {
          await _refreshProjection(domains: const {});
        }
      } finally {
        applying = false;
      }
    }
  }

  Future<int> _projectionEpoch(SyncDomain domain) async {
    if (domain == SyncDomain.bookmarks) {
      final snapshot = await mirrors.readMirrorState();
      if (_receiverMirrors?.epoch != snapshot.epoch) {
        _receiverMirrors = snapshot;
      }
      return snapshot.epoch;
    }
    final snapshot = await (await _followingRepository()).readMirrorSnapshot();
    if (receiverFollowing?.structureDigest != snapshot.structureDigest ||
        receiverFollowing?.mirrors.epoch != snapshot.mirrors.epoch) {
      receiverFollowing = snapshot;
    }
    return snapshot.mirrors.epoch;
  }

  Future<void> _refreshProjection({
    Set<SyncDomain> domains = const {
      SyncDomain.bookmarks,
      SyncDomain.following,
    },
  }) async {
    _pendingProjection.addAll(
      domains.where(
        (domain) => domain == SyncDomain.bookmarks || followingStore != null,
      ),
    );
    Object? pending;
    for (final domain in Set<SyncDomain>.of(_pendingProjection)) {
      try {
        await _projectionEpoch(domain);
        _ensureCurrent();
        if (onDomainsApplied case final callback?) {
          await callback({domain});
        } else {
          await onApplied?.call();
        }
        _pendingProjection.remove(domain);
        if (domain == SyncDomain.bookmarks) {
          final finished = _bookmarkImports.values
              .where((operation) => operation.waitingForProjection)
              .map((operation) => operation.collection)
              .toList();
          finished.forEach(_removeBookmarkImport);
        }
      } catch (error) {
        pending ??= error;
      }
    }
    _ensureCurrent();
    reloadFailure = pending;
  }

  Future<void> retryProjection() => _action('projection', () async {
    await _refreshProjection();
    if (reloadFailure case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  });

  Future<void> acknowledgeOffers(Set<String> captured) => captured.isEmpty
      ? Future<void>.value()
      : _action('offer-seen', () async {
          final unseen = events.unseenOffers;
          final eligible = <String>{
            for (final key in captured)
              if (unseen[key] case final item?)
                if (gate.approvedKey(item.publisher) case final pinned?)
                  if (syncDigest(pinned) == item.fingerprint) key,
          };
          await events.acknowledgeOffers(eligible);
        });

  Future<void> approve(DiscoveredSyncDevice device) => _action(
    'trust:${device.id}',
    () async {
      if (!enabled) throw const SyncPublisherUnavailable();
      final live = devices.where((d) => d.id == device.id).firstOrNull;
      if (live == null || live.fingerprint != device.fingerprint) {
        throw const SyncTrustRequired();
      }
      // Persist the current authenticated offer baseline before granting trust.
      // A failed receipt write cannot pin a key then lose its initial baseline.
      if (gate.approvedKey(device.id) == null &&
          (live.catalog == null || live.catalog!.publicationRoots != null)) {
        await events.seedOfferBaseline(
          publisher: device.id,
          fingerprint: device.fingerprint,
          sequence: live.catalog?.sequence ?? 0,
          roots: live.catalog?.publicationRoots ?? const <SyncCollectionId>{},
          replace: true,
        );
      }
      await gate.approvePublisher(publisher: device.id, publicKey: device.key);
      final storage = await _open(location!);
      await _engine(storage).approvePublisher(device.id);
      await _sync(storage);
    },
  );
  Future<void> importBookmarkSubscription(SyncCollectionId collection) async {
    _ensureCurrent();
    if (collection.kind != 'bookmarks') throw const SyncConflict();
    if (_bookmarkImports.containsKey(collection) ||
        isSubscriptionPending(collection)) {
      return;
    }
    final device = devices.firstWhere(
      (item) => item.id == collection.publisher,
    );
    final offer = device.catalog?.offeredEntries
        .where((entry) => entry.id == collection)
        .firstOrNull;
    if (offer == null) throw const SyncConflict();
    final operation = BookmarkSubscriptionImport(
      collection: collection,
      name: offer.name,
      publisherName: device.name,
    );
    _bookmarkImports = Map.unmodifiable({
      ..._bookmarkImports,
      collection: operation,
    });
    _notify();
    try {
      await _subscribe(collection.publisher, {
        collection.source,
      }, transfer: operation);
    } finally {
      final subscribed =
          _receiverMirrors?.subscriptions[collection.publisher]?.contains(
            collection.source,
          ) ??
          false;
      if (!_disposed &&
          operation.value.saving &&
          subscribed &&
          reloadFailure != null) {
        operation.deferProjection();
      } else {
        _removeBookmarkImport(collection);
      }
    }
  }

  void _removeBookmarkImport(SyncCollectionId collection) {
    final operation = _bookmarkImports[collection];
    if (operation == null) return;
    _bookmarkImports = Map.unmodifiable(
      Map<SyncCollectionId, BookmarkSubscriptionImport>.of(_bookmarkImports)
        ..remove(collection),
    );
    _notify();
    operation.dispose();
  }

  Future<void> subscribe(String publisher, Set<String> roots) =>
      _subscribe(publisher, roots);

  Future<void> _subscribe(
    String publisher,
    Set<String> roots, {
    BookmarkSubscriptionImport? transfer,
  }) => _subscriptionAction(publisher, 'bookmarks', roots, (roots) async {
    try {
      transfer?.checkCancelled();
      if (!enabled) throw const SyncPublisherUnavailable();
      final storage = await _open(location!);
      final device = devices.singleWhere((device) => device.id == publisher);
      final ticket = await _ticket(storage, device);
      final prior =
          (await mirrors.readMirrorState()).subscriptions[publisher] ??
          const <String>{};
      final additions = roots.difference(prior);
      if (additions.isNotEmpty) {
        final offers = SyncCatalog.fromJson(ticket.content).publicationRoots;
        if (offers == null) throw const SyncUpdateRequired();
        if (additions.any(
          (source) => !offers.contains(
            SyncCollectionId(
              publisher: publisher,
              kind: 'bookmarks',
              source: source,
            ),
          ),
        )) {
          throw const SyncConflict();
        }
      }
      await _receive(storage, device, ticket, roots: roots, transfer: transfer);
    } on BookmarkSubscriptionCancelled {
      if (transfer == null) rethrow;
    }
  });
  Future<void> unsubscribe(String publisher, String source) =>
      _subscriptionAction(publisher, 'bookmarks', {source}, (_) async {
        // Management requires no working shared directory.
        await _applied(
          () => _engine(_OfflineStorage()).unsubscribe(publisher, source),
        );
      });
  Future<void> forget(String publisher) =>
      _action('forget:$publisher', () async {
        final id = syncUuid(publisher);
        await mutations.runExclusive(
          () => preferences.put(
            _forgetKey,
            canonicalSyncJson(
              {..._pendingForgets(), id}.toList()..sort(),
            ),
          ),
        );
        await _recoverForgets();
      });
  Future<BookmarkGroup> localCopy(String groupId) => _run(() async {
    late BookmarkGroup copied;
    await _applied(() async {
      copied = await _engine(_OfflineStorage()).createLocalCopy(groupId);
    });

    return copied;
  });
  Future<void> acknowledge(String groupId, int revision) => _run(
    () => _applySeen(
      () => _engine(_OfflineStorage()).acknowledgeArrival(groupId, revision),
    ),
  );

  Future<void> markSeen(String groupId, Set<String> identities) {
    final captured = Set<String>.unmodifiable(identities);
    return _run(
      () => _applySeen(
        () => _engine(_OfflineStorage()).markSeen(groupId, captured),
      ),
    );
  }

  Future<void> markSeenTargets(Iterable<BookmarkSeenTarget> targets) {
    final captured = List<BookmarkSeenTarget>.unmodifiable(targets);
    return _run(
      () => _applySeen(
        () => _engine(_OfflineStorage()).markSeenTargets(captured),
      ),
    );
  }

  Future<void> _applySeen(Future<void> Function() operation) async {
    final project = onBookmarkSeenApplied;
    if (project == null || _pendingProjection.contains(SyncDomain.bookmarks)) {
      await _applied(operation);
      return;
    }
    final change = await store.runReadWriteScope(() async {
      final before = await mirrors.readMirrorState();
      final previousRevision = await store.readRevision();
      await operation();
      final after = await mirrors.readMirrorState();
      if (after.epoch == before.epoch) return null;
      return (
        before.epoch,
        previousRevision,
        await store.readRevision(),
        after,
      );
    });
    if (change == null) return;
    final (previousEpoch, previousRevision, revision, snapshot) = change;
    _receiverMirrors = snapshot;
    _appliedBucketCatalogs.updateAll(
      (_, applied) => applied.$2 == previousEpoch
          ? (applied.$1, snapshot.epoch, applied.$3)
          : applied,
    );
    try {
      _ensureCurrent();
      await project(store, previousRevision, revision, snapshot);
    } catch (error) {
      _pendingProjection.add(SyncDomain.bookmarks);
      reloadFailure = error;
    }
  }

  Future<VerifiedSyncCatalog> _ticket(
    MiteMiteStorage storage,
    DiscoveredSyncDevice device,
  ) async {
    final catalog = device.catalog;
    if (catalog == null) throw const SyncRevisionUnavailable();
    final bytes = await storage.read(
      catalog.path,
      maxBytes: miteMiteMaxMetadataBytes,
    );
    if (bytes == null) throw const SyncRevisionUnavailable();
    return _verifyCatalog(device.id, catalog.sequence, bytes);
  }

  Future<void> _receive(
    MiteMiteStorage storage,
    DiscoveredSyncDevice device,
    VerifiedSyncCatalog ticket, {
    Set<String>? roots,
    BookmarkSubscriptionImport? transfer,
    ImportProgress? progress,
  }) async {
    final bucketed = SyncCatalog.fromJson(ticket.content).usesBookmarkManifests;
    final epoch = _receiverMirrors?.epoch;
    if (bucketed &&
        roots == null &&
        epoch != null &&
        _appliedBucketCatalogs[device.id] ==
            (ticket.sequence, epoch, _storageGeneration)) {
      if (reloadFailure != null) await _refreshProjection(domains: const {});
      return;
    }
    await _applied(
      () async {
        await _engine(storage).receive(
          ticket: ticket,
          publisherKey: device.key,
          directRoots: roots,
          transfer: transfer,
          progress: progress,
        );
        if (transfer?.value.saving ?? false) {
          transfer!.progress.show(ImportProgressPhase.loadingLibrary);
        }
      },
    );
    if (_receiverMirrors case final mirrors? when bucketed) {
      _appliedBucketCatalogs[device.id] = (
        ticket.sequence,
        mirrors.epoch,
        _storageGeneration,
      );
    }
  }

  List<SyncEvent> _failureEvents(
    Object error, {
    required String sourceKind,
    String? publisher,
    String? source,
  }) {
    if (error is SyncPartialReceiveFailure) {
      return [
        for (final entry in error.failures.entries)
          ..._failureEvents(
            entry.value,
            sourceKind: error.sourceKind,
            publisher: publisher,
            source: entry.key,
          ),
      ];
    }
    String? identity(String? value) {
      if (value == null) return null;
      try {
        return syncUuid(value);
      } catch (_) {
        return null;
      }
    }

    return [
      SyncEvent(
        kind: SyncEventKind.failed,
        at: now(),
        publisher: identity(publisher),
        source: identity(source),
        sourceKind: sourceKind,
        failure: syncFailureKind(error),
      ),
    ];
  }

  Future<void> _sync(
    MiteMiteStorage storage, {
    bool reconcileSource = true,
    bool verifyExisting = false,
  }) {
    late final Future<void> running;
    running =
        _reconcile(
              storage,
              reconcileSource: reconcileSource,
              verifyExisting: verifyExisting,
            )
            .then((_) async {
              _storageGuard(storage)();
              if (!_aliasesRecovered) {
                await _pruneCollectionAliases(const {
                  SyncDomain.bookmarks,
                  SyncDomain.following,
                });
                _aliasesRecovered = true;
              }
            })
            .whenComplete(() {
              if (identical(_reconciliation, running)) {
                _reconciliation = null;
                if (_updateRequest == null) _clearSyncProgress();
              }
              _notify();
            });
    _reconciliation = running;
    _notify();
    return running;
  }

  Future<void> _reconcile(
    MiteMiteStorage storage, {
    required bool reconcileSource,
    required bool verifyExisting,
  }) async {
    final check = _storageGuard(storage);
    check();
    _reportSyncProgress(MiteMiteSyncPhase.checkingStorage);
    final attempt = now().toUtc();
    lastSync = attempt;
    try {
      await events.markAttempt(attempt);
    } catch (error) {
      activityFailure = error;
    }
    final failures = <SyncEvent>[];
    followingFailure = null;
    if (followingStore != null) {
      try {
        await _projectionEpoch(SyncDomain.following);
      } catch (error) {
        followingFailure = error;
        failures.addAll(_failureEvents(error, sourceKind: 'following_topics'));
      }
    }
    final dirty = _epoch(_dirtyKey);
    final retryOutgoing = outgoingFailure != null;
    outgoingFailure = null;
    try {
      await writeOwnSyncIdentity(storage, identity);
      final catalogPresent = await _ownCatalogPresent(storage);
      if (reconcileSource ||
          hasUnpublishedChanges ||
          retryOutgoing ||
          _repairSources.isNotEmpty ||
          !catalogPresent) {
        _reportSyncProgress(MiteMiteSyncPhase.publishing);
        await _publish(
          storage,
          verifyExisting:
              verifyExisting ||
              retryOutgoing ||
              !catalogPresent ||
              _repairSources.isNotEmpty,
        );
      }
      await mutations.runExclusive(() async {
        check();
        await preferences.put(_publishedKey, '$dirty');
      });
    } on SyncBackgroundCancelled {
      rethrow;
    } catch (error) {
      check();
      // A failed outgoing archive must not starve healthy incoming devices.
      outgoingFailure = error;
      failures.addAll(_failureEvents(error, sourceKind: 'outgoing'));
    }
    final found = <DiscoveredSyncDevice>[];
    final errors = <String, Object>{};
    _reportSyncProgress(MiteMiteSyncPhase.findingDevices);
    final publishers = (await storage.list('devices'))
        .where((publisher) => publisher != identity.id)
        .toList();
    for (final (index, publisher) in publishers.indexed) {
      check();
      void report(
        MiteMiteSyncPhase phase, {
        ImportProgressValue? bookmarkProgress,
      }) => _reportSyncProgress(
        phase,
        completed: index,
        total: publishers.length,
        bookmarkProgress: bookmarkProgress,
      );
      report(MiteMiteSyncPhase.checkingDevice);
      try {
        syncUuid(publisher);
        final bytes = await storage.read(
          'devices/$publisher/identity.json',
          maxBytes: miteMiteMaxMetadataBytes,
        );
        if (bytes == null) continue;
        final document = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        if (document['id'] != publisher ||
            document['protocol'] != miteMiteProtocol) {
          throw const SyncUpdateRequired();
        }
        final key = base64Decode(syncString(document['publicKey']));
        if (key.length != 32) {
          throw const FormatException('Invalid signing key');
        }
        final discovery = SyncDiscovery(publisher, syncDigest(key));
        _pendingDiscoveries[discovery.key] = discovery;
        final approved = gate.approvedKey(publisher);
        if (approved != null && syncDigest(approved) != syncDigest(key)) {
          throw const SyncTrustRequired();
        }
        final numbers = [
          for (final file in await storage.list('devices/$publisher/catalog'))
            if (RegExp(r'^[1-9][0-9]{0,15}\.json$').hasMatch(file))
              int.parse(file.split('.').first),
        ]..sort();
        if (numbers.isEmpty) {
          found.add(DiscoveredSyncDevice(publisher, List.unmodifiable(key)));
          continue;
        }
        final sequence = numbers.last;
        final catalogBytes = await storage.read(
          'devices/$publisher/catalog/$sequence.json',
          maxBytes: miteMiteMaxMetadataBytes,
        );
        if (catalogBytes == null) continue;
        // An approved publisher advances OBSERVED before compatibility checks.
        VerifiedSyncCatalog? verified;
        final content = approved == null
            ? await verifySyncDocument(catalogBytes, key)
            : (verified = await _verifyCatalog(
                publisher,
                sequence,
                catalogBytes,
                check: check,
              )).content;
        check();
        final previous = devices
            .where(
              (device) =>
                  device.id == publisher &&
                  device.fingerprint == discovery.fingerprint,
            )
            .firstOrNull;
        final catalog =
            approved != null && previous?.catalog?.sequence == sequence
            ? previous!.catalog!
            : SyncCatalog.fromJson(content);
        if (catalog.publisher != publisher || catalog.sequence != sequence) {
          throw const FormatException('Catalog identity mismatch');
        }
        final device = identical(previous?.catalog, catalog)
            ? previous!
            : DiscoveredSyncDevice(publisher, List.unmodifiable(key), catalog);
        found.add(device);
        if (approved != null) {
          final ticket = verified!;
          if (catalog.publicationRoots case final roots?) {
            try {
              await events.observeOffers(
                publisher: publisher,
                fingerprint: ticket.fingerprint,
                sequence: catalog.sequence,
                roots: roots,
                at: attempt,
                activeCollections: catalog.completeSnapshot
                    ? catalog.entries.map((entry) => entry.id).toSet()
                    : null,
              );
            } catch (error) {
              activityFailure = error;
            }
          }
          try {
            final subscriptions =
                (await mirrors.readMirrorState()).subscriptions[publisher];
            if (subscriptions?.isNotEmpty ?? false) {
              report(MiteMiteSyncPhase.receivingBookmarks);
              await _receive(
                storage,
                device,
                ticket,
                progress: ImportProgress(
                  (sample) => report(
                    MiteMiteSyncPhase.receivingBookmarks,
                    bookmarkProgress: sample,
                  ),
                ),
              );
            }
          } on SyncBackgroundCancelled {
            rethrow;
          } catch (error) {
            check();
            errors[publisher] = error;
            failures.addAll(
              _failureEvents(
                error,
                sourceKind: 'bookmarks',
                publisher: publisher,
              ),
            );
          }
          if (followingStore != null) {
            try {
              final following = await (await _followingRepository())
                  .readMirrorSnapshot();
              if (following.mirrors.subscriptions[publisher]?.isNotEmpty ??
                  false) {
                report(MiteMiteSyncPhase.receivingFollowing);
                await _receiveFollowing(storage, device, ticket);
              }
            } on SyncBackgroundCancelled {
              rethrow;
            } catch (error) {
              check();
              errors[publisher] ??= error;
              failures.addAll(
                _failureEvents(
                  error,
                  sourceKind: 'following_topics',
                  publisher: publisher,
                ),
              );
            }
          }
        }
      } on SyncBackgroundCancelled {
        rethrow;
      } catch (error) {
        check();
        errors[publisher] = error;
        failures.addAll(
          _failureEvents(error, sourceKind: 'transport', publisher: publisher),
        );
      }
    }
    check();
    _reportSyncProgress(MiteMiteSyncPhase.finishing);
    if (retentionFailure != null) {
      failures.addAll(
        _failureEvents(retentionFailure!, sourceKind: 'retention'),
      );
    }
    final foundIds = found.map((device) => device.id).toSet();
    _verifiedCatalogs.removeWhere(
      (publisher, _) =>
          !foundIds.contains(publisher) || gate.approvedKey(publisher) == null,
    );
    Map<String, Set<String>> bookmarkSubscriptions;
    try {
      bookmarkSubscriptions = (await mirrors.readMirrorState()).subscriptions;
    } catch (error) {
      bookmarkSubscriptions = _receiverMirrors?.subscriptions ?? const {};
      failures.addAll(_failureEvents(error, sourceKind: 'bookmarks'));
      reloadFailure = error;
    }
    check();
    final knownErrors = errors.keys.toSet();
    for (final (kind, subscriptions) in [
      ('bookmarks', bookmarkSubscriptions),
      (
        'following_topics',
        receiverFollowing?.mirrors.subscriptions ??
            const <String, Set<String>>{},
      ),
    ]) {
      for (final entry in subscriptions.entries) {
        if (entry.value.isEmpty ||
            foundIds.contains(entry.key) ||
            knownErrors.contains(entry.key)) {
          continue;
        }
        const error = SyncPublisherUnavailable();
        errors[entry.key] = error;
        for (final source in entry.value) {
          failures.addAll(
            _failureEvents(
              error,
              sourceKind: kind,
              publisher: entry.key,
              source: source,
            ),
          );
        }
      }
    }
    if (!listEquals(devices, found)) devices = List.unmodifiable(found);
    deviceFailures = Map.unmodifiable(errors);
    if (outgoingFailure == null &&
        retentionFailure == null &&
        errors.isEmpty &&
        reloadFailure == null &&
        followingFailure == null) {
      lastSuccess = now().toUtc();
    }
    _pendingOutcome = (
      attemptedAt: attempt,
      completedAt:
          failures.isEmpty &&
              reloadFailure == null &&
              followingFailure == null &&
              retentionFailure == null
          ? lastSuccess
          : null,
      failures: failures,
    );
    _notify();
  }

  Future<void> _completePublication(SyncCatalog catalog) =>
      mutations.runExclusive(() async {
        _ensureCurrent();
        final roots = catalog.publicationRoots;
        if (roots == null) throw const SyncUpdateRequired();
        final completed = {
          for (final kind in const ['bookmarks', 'following_topics'])
            kind: [
              for (final root in roots)
                if (root.kind == kind) root.source,
            ]..sort(),
        };
        final previous = preferences.get(_completedPublicationsKey);
        if (previous != null &&
            canonicalSyncJson(
                  (jsonDecode(previous) as Map<String, dynamic>)['roots'],
                ) ==
                canonicalSyncJson(completed)) {
          return;
        }
        await preferences.put(
          _completedPublicationsKey,
          canonicalSyncJson({
            'version': 1,
            'roots': completed,
            'at': now().toUtc().toIso8601String(),
          }),
        );
      });

  Future<void> _publish(
    MiteMiteStorage storage, {
    bool verifyExisting = false,
  }) async {
    final check = _storageGuard(storage);
    check();
    final writer = SyncPublicationWriter(
      storage: storage,
      sequences: SyncPublicationSequences(
        store: preferences,
        mutations: mutations,
        ensureCurrent: check,
      ),
      identity: identity,
    );
    final repository = store;
    final indexed =
        repository is BookmarkHiveRepository &&
            publishedRoots.isNotEmpty &&
            repository.bookmarkPublicationIndexPath != null
        ? IndexedBookmarkPublication(
            repository: repository,
            groups: groups,
            codec: codec,
            writer: writer,
            path: repository.bookmarkPublicationIndexPath!,
            destination: syncDigest(syncJsonBytes([identity.id, location])),
          )
        : null;
    try {
      await _publishWithIndex(
        storage,
        writer,
        indexed,
        verifyExisting: verifyExisting,
      );
    } finally {
      indexed?.close();
    }
  }

  Future<void> _publishWithIndex(
    MiteMiteStorage storage,
    SyncPublicationWriter writer,
    IndexedBookmarkPublication? indexed, {
    required bool verifyExisting,
  }) async {
    final check = _storageGuard(storage);
    check();
    final intent = preferences.get(
      'mitemite.v1.outgoing.${identity.id}.catalog_intent',
    );
    final prior = intent == null
        ? null
        : SyncCatalog.fromJson(
            (jsonDecode(intent) as Map<String, dynamic>)['catalog']
                as Map<String, dynamic>,
          );
    final capturedProfiles = List<BackupProfileReference>.unmodifiable(
      profiles?.call() ?? const [],
    );
    SyncFollowingDefinitions? following;
    if (publishedFollowingRoots.isNotEmpty) {
      following = SyncFollowingDefinitions(
        snapshot: await (await _followingRepository()).readMirrorSnapshot(),
        publisher: identity.id,
        roots: publishedFollowingRoots,
        profiles: capturedProfiles,
      );
    }
    final snapshot = await store.runReadWriteScope(() async {
      check();
      final organization = indexed == null
          ? await groups.getGroups()
          : await indexed.repository.readLocalPublicationDefinitions();
      final ownership = indexed == null
          ? await mirrors.readMirrorState()
          : null;
      final local = {
        for (final group in organization)
          if (!(ownership?.isReceived(group.id) ?? false)) group.id: group,
      };
      final tree = BookmarkGroupTree(local.values);
      final covered = {
        for (final root in publishedRoots)
          if (local.containsKey(root)) ...tree.subtreeIds(root),
      };
      return (
        local: local,
        covered: covered,
        revision: await store.readRevision(),
      );
    });
    final local = snapshot.local;
    final covered = snapshot.covered;
    final generation = _storageGeneration;
    final sourceFollowing = following;
    Future<void> validateSnapshot() async {
      check();
      if (!listEquals(
        capturedProfiles,
        profiles?.call() ?? const <BackupProfileReference>[],
      )) {
        throw const SyncConflict();
      }
      if (sourceFollowing != null &&
          (await (await _followingRepository()).readMirrorSnapshot())
                  .structureDigest !=
              sourceFollowing.snapshot.structureDigest) {
        throw const SyncConflict();
      }
      if (generation != _storageGeneration ||
          await store.readRevision() != snapshot.revision) {
        throw const SyncConflict();
      }
      check();
    }

    await indexed?.prepare(
      covered,
      snapshotRevision: snapshot.revision,
      validateSnapshot: validateSnapshot,
      checkCurrent: check,
    );
    final previousBookmarks = {
      for (final entry in prior?.entries ?? const <SyncCatalogEntry>[])
        if (entry.id.kind == 'bookmarks' &&
            entry.state == SyncPublicationState.active)
          entry.id.source: entry.revision!,
    };
    final verifiedBookmarkManifests = <SyncRevision>{};
    final publisher = SyncBookmarkPublisher(
      writer: writer,
      builder: SyncBookmarkStreamedPackageBuilder(fs: fs, codec: codec),
      workQueue: _preparation,
    );
    Stream<Bookmark> seenMembers(BookmarkGroup group) async* {
      var count = 0;
      for (final id in group.bookmarkIds) {
        if (count++ % 256 == 0) {
          check();
          if (generation != _storageGeneration ||
              await store.readRevision() != snapshot.revision) {
            throw const SyncConflict();
          }
        }
        final record = await store.read(id);
        if (record == null) throw const SyncConflict();
        yield record;
      }
    }

    final entries = <SyncCatalogEntry>[];
    final total = covered.length + (following?.scope.covered.length ?? 0);
    void reportCollections() => _reportSyncProgress(
      MiteMiteSyncPhase.publishing,
      completed: entries.length,
      total: total,
    );
    reportCollections();
    for (final id in covered) {
      check();
      final group = local[id]!;
      final collection = SyncCollectionId(
        publisher: identity.id,
        kind: 'bookmarks',
        source: id,
      );
      final verify = verifyExisting || _repairSources.contains(collection.key);
      final revision = indexed == null
          ? await publisher.publishIfChanged(
              collection: collection,
              group: group,
              records: seenMembers(group),
              appVersion: 'Boorusama',
              createdAt: now(),
              verifyExisting: verify,
              validateSnapshot: validateSnapshot,
            )
          : await indexed.publish(
              collection: collection,
              previous: previousBookmarks[id],
              verifyExisting: verify,
              validateSnapshot: validateSnapshot,
            );
      if (indexed != null) verifiedBookmarkManifests.add(revision);
      entries.add(
        SyncCatalogEntry(
          id: revision.collection,
          name: group.name,
          state: SyncPublicationState.active,
          revision: revision,
          parent: covered.contains(group.parentGroupId)
              ? group.parentGroupId
              : null,
          position: group.position,
        ),
      );
      reportCollections();
    }
    if (following != null) {
      final publisher = SyncFollowingPublisher(
        writer: writer,
        builder: SyncFollowingPackageBuilder(fs: fs),
        workQueue: _preparation,
      );
      for (final source in following.scope.covered) {
        check();
        final revision = await publisher.publishIfChanged(
          collection: SyncCollectionId(
            publisher: identity.id,
            kind: 'following_topics',
            source: source,
          ),
          data: following.definitions[source]!,
          appVersion: 'Boorusama',
          createdAt: now(),
          verifyExisting:
              verifyExisting ||
              _repairSources.contains(
                SyncCollectionId(
                  publisher: identity.id,
                  kind: 'following_topics',
                  source: source,
                ).key,
              ),
          validateSnapshot: validateSnapshot,
        );
        final node = following.nodes[source]!;
        entries.add(
          SyncCatalogEntry(
            id: revision.collection,
            name: following.labels[source]!,
            state: SyncPublicationState.active,
            revision: revision,
            // Projected roots can share a name if their source parents differ.
            // Keep that namespace without advertising an unpublished parent ID.
            parent:
                node.parent == null ||
                    following.scope.covered.contains(node.parent)
                ? node.parent
                : const Uuid().v5(
                    identity.id,
                    'mitemite-siblings/${node.parent}',
                  ),
            position: node.position,
          ),
        );
        reportCollections();
      }
    }
    _reportSyncProgress(MiteMiteSyncPhase.finalizingPublication);
    final roots = <SyncCollectionId>{
      for (final source in publishedRoots)
        if (local.containsKey(source))
          SyncCollectionId(
            publisher: identity.id,
            kind: 'bookmarks',
            source: source,
          ),
      for (final source in following?.scope.directRoots ?? const <String>{})
        SyncCollectionId(
          publisher: identity.id,
          kind: 'following_topics',
          source: source,
        ),
    };
    Object? rootJson(Set<SyncCollectionId>? values) => values == null
        ? null
        : [
            for (final root
                in values.toList()..sort((a, b) => a.key.compareTo(b.key)))
              root.toJson(),
          ];
    final content = canonicalSyncJson({
      'publicationRoots': rootJson(roots),
      'name': name,
      'entries': entries.map((entry) => entry.toJson()).toList()
        ..sort(
          (a, b) => '${a['kind']}/${a['source']}'.compareTo(
            '${b['kind']}/${b['source']}',
          ),
        ),
    });
    final same =
        prior != null &&
        prior.completeSnapshot &&
        content ==
            canonicalSyncJson({
              'publicationRoots': rootJson(prior.publicationRoots),
              'name': prior.name,
              'entries': prior.entries.map((entry) => entry.toJson()).toList()
                ..sort(
                  (a, b) => '${a['kind']}/${a['source']}'.compareTo(
                    '${b['kind']}/${b['source']}',
                  ),
                ),
            });
    if (same) {
      try {
        final retained = await storage.read(
          prior.path,
          maxBytes: miteMiteMaxMetadataBytes,
        );
        if (retained != null) {
          final verified = await verifySyncDocument(
            retained,
            identity.publicKey,
          );
          if (canonicalSyncJson(verified) ==
              canonicalSyncJson(prior.toJson())) {
            await _completePublication(prior);
            indexed?.acknowledge();
            _repairSources.clear();
            return;
          }
        }
      } on FormatException {
        // Repair our own incomplete/corrupt publication at a fresh sequence.
        // Existing immutable bytes must never be overwritten.
      }
    }
    // Even an empty configured publisher needs a signed discovery catalog.
    await validateSnapshot();
    final complete = await writer.publishCatalog(
      name: name,
      entries: entries,
      publicationRoots: roots,
      completeSnapshot: true,
      verifiedBookmarkManifests: verifiedBookmarkManifests,
    );
    final published = entries.map((entry) => entry.id).toSet();
    await _completePublication(complete);
    indexed?.acknowledge();
    if (prior?.entries.any((entry) => !published.contains(entry.id)) ?? false) {
      unawaited(_scheduleMaintenance(force: true));
    }
    _repairSources.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _syncProgress.dispose();
    for (final operation in _bookmarkImports.values.toList()) {
      if (operation.waitingForProjection) {
        _removeBookmarkImport(operation.collection);
      } else {
        operation.cancel();
      }
    }
    super.dispose();
  }
}

final class _OfflineStorage implements MiteMiteStorage {
  Never _offline() =>
      throw StateError('Offline management must not use transport');
  @override
  Future<List<String>> list(String path) async => _offline();
  @override
  Future<Uint8List?> read(
    String path, {
    int maxBytes = miteMiteMaxBytes,
  }) async => _offline();
  @override
  Future<void> writeImmutable(String path, Uint8List bytes) async => _offline();
  @override
  Future<void> deleteOwnedRevision(
    String path, {
    required String owner,
  }) async => _offline();
  @override
  Future<void> deleteOwnedDirectory(String path, {required String owner}) =>
      throw UnsupportedError('Directory cleanup');
}

/// Cancellation is checked again after each transport await, before authority
/// can advance or prepared data can reach a replaced repository generation.
final class _CurrentStorage implements MiteMitePayloadStorage {
  _CurrentStorage(this.delegate, this.ensureCurrent);
  final MiteMiteStorage delegate;
  final void Function() ensureCurrent;
  @override
  Future<List<String>> list(String path) async {
    ensureCurrent();
    try {
      return await delegate.list(path);
    } finally {
      ensureCurrent();
    }
  }

  @override
  Future<Uint8List?> read(
    String path, {
    int maxBytes = miteMiteMaxBytes,
  }) async {
    ensureCurrent();
    try {
      return await delegate.read(path, maxBytes: maxBytes);
    } finally {
      ensureCurrent();
    }
  }

  @override
  Future<void> writeImmutable(String path, Uint8List bytes) async {
    ensureCurrent();
    await delegate.writeImmutable(path, bytes);
    ensureCurrent();
  }

  @override
  Future<bool> copyPayload(
    String path, {
    String? destination,
    required int length,
    required String sha256,
  }) async {
    ensureCurrent();
    try {
      return await copyMiteMitePayloadFromStorage(
        delegate,
        path,
        destination: destination,
        length: length,
        sha256: sha256,
      );
    } finally {
      ensureCurrent();
    }
  }

  @override
  Future<void> writePayload(
    String path, {
    required String sourcePath,
    required int length,
    required String sha256,
  }) async {
    ensureCurrent();
    await writeMiteMitePayloadToStorage(
      delegate,
      path,
      sourcePath: sourcePath,
      length: length,
      sha256: sha256,
    );
    ensureCurrent();
  }

  @override
  Future<void> deleteOwnedRevision(String path, {required String owner}) async {
    ensureCurrent();
    await delegate.deleteOwnedRevision(path, owner: owner);
    ensureCurrent();
  }

  @override
  Future<void> deleteOwnedDirectory(
    String path, {
    required String owner,
  }) async {
    ensureCurrent();
    await delegate.deleteOwnedDirectory(path, owner: owner);
    ensureCurrent();
  }
}

/// The local selection is durable, but shared bytes still require a retry.
final class SyncPublicationPending implements Exception {
  const SyncPublicationPending();
}
