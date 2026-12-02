import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:boorusama/core/backups/export_import/import/import_journal.dart';
import 'package:boorusama/core/backups/export_import/import/import_plan.dart';
import 'package:boorusama/core/backups/export_import/import/import_recovery_service.dart';
import 'package:boorusama/core/backups/export_import/import/import_transaction.dart';
import 'package:boorusama/core/backups/export_import/import/search_runtime_snapshot.dart';
import 'package:boorusama/core/hive/following_topic_hive_adapter.dart';
import 'package:boorusama/core/hive/hive_registrar.g.dart';
import 'package:boorusama/core/search/following_topics/src/data/hive/following_topic_hive_object.dart';
import 'package:boorusama/core/search/following_topics/src/data/hive/following_topic_repository_hive.dart';
import 'package:boorusama/core/search/following_topics/types.dart';
import 'package:boorusama/core/search/following_topics/src/services/conservative_refresh_policy.dart';
import 'package:boorusama/foundation/filesystem.dart';

import '../../search/following_topics/topic_test_utils.dart';
import 'import_transaction_test_utils.dart';

void main() {
  late FollowingTopicRepository repository;
  late SearchRuntimeSnapshotService service;
  late SearchRuntimeSnapshot expected;

  setUp(() async {
    repository = memorySubscriptionRepository();
    service = SearchRuntimeSnapshotService(repository);
    final checkedAt = DateTime.utc(2026, 10, 2, 8);
    final independent = FollowingTopic(
      id: 'independent',
      profileId: '00000000-0000-4000-8000-000000000004',
      query: 'rating:safe cats',
      orderedPostWindow: const [42, 10],
      autoUpdateEnabled: false,
      newPostCountEstimate: 7,
      newPostCountIsLowerBound: true,
      name: 'Cats',
      position: 0,
      createdAt: checkedAt.subtract(const Duration(days: 3)),
      previews: [
        SearchPostPreview(
          postId: 42,
          postCreatedAt: checkedAt.subtract(const Duration(hours: 1)),
          thumbnailUrl: 'https://example.com/42-thumb.jpg',
          sampleUrl: 'https://example.com/42.jpg',
          discoveredAt: checkedAt,
        ),
      ],
      recentPostIdentities: [
        RecentSearchPostIdentity(
          postId: 41,
          postCreatedAt: checkedAt.subtract(const Duration(hours: 2)),
        ),
      ],
      unreadCount: 1,
      lastAttemptAt: checkedAt,
      lastSuccessfulCheckAt: checkedAt.subtract(const Duration(minutes: 5)),
      highestSeenPostId: 42,
      lastErrorKind: SearchRefreshErrorKind.rateLimited,
      runtimeRevision: 7,
      adaptiveState: const AdaptiveRefreshState(
        interval: Duration(hours: 21),
        consecutiveEmptyAutomatic: 1,
      ),
      lastMaterialEditAt: checkedAt.subtract(const Duration(days: 2)),
    );
    final feedSource = FollowingTopic(
      id: 'feed-source',
      profileId: '00000000-0000-4000-8000-000000000004',
      query: 'landscape',
      position: 0,
      createdAt: checkedAt.subtract(const Duration(days: 2)),
      previews: const [],
      recentPostIdentities: const [],
      unreadCount: 0,
      lastAttemptAt: checkedAt,
      lastSuccessfulCheckAt: checkedAt,
      highestSeenPostId: 100,
      runtimeRevision: 3,
    );
    await repository.restoreForProfile('00000000-0000-4000-8000-000000000004', [
      independent,
      feedSource,
    ]);
    await repository.restoreFeeds('00000000-0000-4000-8000-000000000004', [
      TopicFeed(
        id: 'feed',
        profileId: '00000000-0000-4000-8000-000000000004',
        name: 'Landscapes',
        cacheGeneration: 3,
        sourceIds: const ['feed-source'],
        posts: [
          feedPostSnapshotFromPost(testSearchPost(100, checkedAt)),
        ],
      ),
    ]);
    await repository.replaceOrganization(
      TopicOrganization(
        folders: [
          TopicFolder(
            id: 'folder',
            name: 'Reference',
            searchIds: const ['independent'],
          ),
        ],
      ),
    );
    expected = await service.capture();
  });

  test('round trips every search and feed runtime field', () {
    expect(expected.feeds.single.cacheGeneration, 3);
    expect(
      expected.searches
          .firstWhere((row) => row.id == 'independent')
          .orderedPostWindow,
      [42, 10],
    );
    final decoded = const SearchRuntimeSnapshotCodec().decode(
      const SearchRuntimeSnapshotCodec().encode(expected),
    );

    expect(decoded, expected);
  });

  test('private rollback codec preserves publisher name scopes and exclusion identities', () {
    final snapshot = SearchRuntimeSnapshot(
      searches: const [],
      feeds: const [],
      sourceOwnedIds: const {'first', 'second'},
      organization: TopicOrganization(
        folders: [
          TopicFolder(id: 'first', name: 'Same name', nameScope: 'publisher-a'),
          TopicFolder(
            id: 'second',
            name: 'Same name',
            nameScope: 'publisher-b',
          ),
        ],
      ),
    );
    expect(
      const SearchRuntimeSnapshotCodec().decode(
        const SearchRuntimeSnapshotCodec().encode(snapshot),
      ),
      snapshot,
    );
  });

  test('legacy mirror rollback can recover name scopes from its own journaled authority metadata', () {
    final organization = TopicOrganization(
      folders: [
        TopicFolder(id: 'a', name: 'Same', nameScope: 'publisher-a'),
        TopicFolder(id: 'b', name: 'Same', nameScope: 'publisher-b'),
      ],
    );
    final snapshot = SearchRuntimeSnapshot(
      searches: const [],
      feeds: const [],
      organization: organization,
    );
    final legacy = jsonDecode(
      const SearchRuntimeSnapshotCodec().encode(snapshot),
    ) as Map<String, dynamic>;
    legacy.remove('folderScopes');
    expect(
      const SearchRuntimeSnapshotCodec().decode(
        jsonEncode(legacy),
        folderScopes: {'a': 'publisher-a', 'b': 'publisher-b'},
      ),
      snapshot,
    );
  });

  test('reads legacy and empty ordered windows and rejects invalid IDs', () {
    const codec = SearchRuntimeSnapshotCodec();
    final json = jsonDecode(codec.encode(expected)) as Map;
    final rows = json['searches'] as List;
    final row = rows.cast<Map>().firstWhere(
      (row) => row['id'] == 'independent',
    );
    List<int>? window() => codec
        .decode(jsonEncode(json))
        .searches
        .firstWhere((row) => row.id == 'independent')
        .orderedPostWindow;

    row.remove('orderedPostWindow');
    expect(window(), isNull);
    row['orderedPostWindow'] = [];
    expect(window(), isEmpty);
    row['orderedPostWindow'] = [42, 42];
    expect(window, throwsFormatException);
  });

  test(
    'startup recovery restores the ordered window in reopened Hive',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'ordered_recovery_',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      Hive.registerAdapters();
      Hive.registerAdapter(FollowingTopicHiveObjectAdapter());

      Future<SearchRuntimeSnapshotService> open() async =>
          SearchRuntimeSnapshotService(
            HiveFollowingTopicRepository(
              box: await Hive.openBox<FollowingTopicHiveObject>('topics'),
              organizationBox: await Hive.openBox<dynamic>('organization'),
            ),
          );

      const fs = IoFileSystem();
      final store = ImportJournalStore(fs: fs, rootPath: directory.path);
      final transaction = ImportTransaction(store: store, fs: fs);
      final beforeRestart = await open();
      await beforeRestart.restore(expected);
      final runtime = _RuntimeImportSource(
        service: beforeRestart,
        fs: fs,
        failRestore: true,
      );
      final failing = FakeImportSource('later', fs, failApply: true);
      await expectLater(
        transaction.execute(
          transactionId: 'interrupted',
          plan: buildValidatedPlan(['pinned_searches', 'later']),
          sources: {'pinned_searches': runtime, 'later': failing},
        ),
        throwsA(isA<ImportRollbackException>()),
      );
      expect((await beforeRestart.capture()).searches, isEmpty);
      await Hive.close();

      final afterRestart = await open();
      final recovery = await ImportRecoveryService(
        store: store,
        transaction: transaction,
        sources: () => {
          'pinned_searches': _RuntimeImportSource(
            service: afterRestart,
            fs: fs,
          ),
          'later': failing,
        },
      ).recoverPending();
      expect(recovery.failures, isEmpty);
      expect(recovery.recoveredTransactionIds, ['interrupted']);
      await Hive.close();
      expect(await (await open()).capture(), expected);
    },
  );

  test('restores searches, feed caches, and organization exactly', () async {
    await service.restore(SearchRuntimeSnapshot.empty());

    await service.restore(expected);

    expect(await service.capture(), expected);
  });

  test('a later import failure restores all search runtime state', () async {
    final directory = await Directory.systemTemp.createTemp(
      'search_runtime_rollback_',
    );
    addTearDown(() => directory.delete(recursive: true));
    const fs = IoFileSystem();
    final store = ImportJournalStore(fs: fs, rootPath: directory.path);
    final runtime = _RuntimeImportSource(service: service, fs: fs);
    final failing = FakeImportSource('later', fs, failApply: true);

    await expectLater(
      ImportTransaction(store: store, fs: fs).execute(
        transactionId: 'runtime',
        plan: buildValidatedPlan(['pinned_searches', 'later']),
        sources: {'pinned_searches': runtime, 'later': failing},
      ),
      throwsStateError,
    );

    expect(await service.capture(), expected);
  });
}

final class _RuntimeImportSource implements ImportTransactionSource {
  const _RuntimeImportSource({
    required this.service,
    required this.fs,
    this.failRestore = false,
  });

  final SearchRuntimeSnapshotService service;
  final AppFileSystem fs;
  final bool failRestore;

  @override
  String get id => 'pinned_searches';

  @override
  Future<void> apply(ResolvedImportSource plan) =>
      service.restore(SearchRuntimeSnapshot.empty());

  @override
  Future<void> captureRollback(String outputPath) async {
    final snapshot = await service.capture();
    await fs.writeString(
      outputPath,
      const SearchRuntimeSnapshotCodec().encode(snapshot),
    );
  }

  @override
  Future<void> durableSync() async {}

  @override
  Future<String> revisionToken() async => 'revision';

  @override
  Future<void> restore(String rollbackPath) async {
    if (failRestore) throw StateError('Interrupted before runtime rollback');
    await service.restore(
      const SearchRuntimeSnapshotCodec().decode(
        await fs.readString(rollbackPath),
      ),
    );
  }
}
