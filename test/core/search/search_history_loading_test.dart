import 'dart:async';

import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/search/histories/providers.dart';
import 'package:boorusama/core/search/histories/src/data/coordinated_search_history_repository.dart';
import 'package:boorusama/core/search/histories/src/data/repo_sqlite.dart';
import 'package:boorusama/core/search/histories/src/types/search_history_repository.dart';
import 'package:boorusama/core/search/selected_tags/selected_tag_controller.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:boorusama/foundation/data_mutation_coordinator.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../support/fakes/memory_repositories.dart';

void main() {
  final config = BooruConfig.defaultConfig(
    booruType: BooruType.e621,
    url: 'https://page.example',
    customDownloadFileNameFormat: null,
  ).auth;

  late DataMutationCoordinator coordinator;
  late MemorySearchHistoryRepository repository;
  late Completer<void> ready;
  late ProviderContainer container;
  late SearchHistoryNotifier notifier;

  setUp(() {
    coordinator = DataMutationCoordinator();
    repository = MemorySearchHistoryRepository();
    ready = Completer<void>();
    container = ProviderContainer(
      overrides: [
        dataMutationCoordinatorProvider.overrideWithValue(coordinator),
        searchHistoryRepoProvider.overrideWith((ref) async {
          final source = repository;
          await ready.future;
          return CoordinatedSearchHistoryRepository(source, coordinator);
        }),
      ],
    );
    addTearDown(container.dispose);
    notifier = container.read(searchHistoryProvider.notifier);
  });

  test(
    'cold additions retain source, raw query and submission order',
    () async {
      final first = notifier.addHistory('cat -dog', config);
      final second = notifier.addHistory(
        '["bird"]',
        config,
        queryType: QueryType.list,
      );
      ready.complete();
      await Future.wait([first, second]);
      final loaded = await container.read(searchHistoryProvider.future);
      expect(loaded.histories.map((h) => h.query), ['["bird"]', 'cat -dog']);
      expect(loaded.histories.last.queryType, QueryType.simple);
      expect(loaded.histories.first.queryType, QueryType.list);
      expect(
        loaded.histories.every((h) => h.siteUrl == 'page.example'),
        isTrue,
      );
      expect(repository.historiesForTest, loaded.histories);
    },
  );

  test(
    'a filter entered during loading applies to the first results',
    () async {
      await repository.addHistory(
        'cat',
        queryType: QueryType.simple,
        booruTypeName: 'e621',
        siteUrl: 'page.example',
      );
      notifier.filterHistories('dog');
      ready.complete();
      final loaded = await container.read(searchHistoryProvider.future);
      expect(loaded.histories, hasLength(1));
      expect(loaded.currentQuery, 'dog');
      expect(loaded.filteredHistories, isEmpty);
    },
  );

  test(
    'a failed open reports the error without failing search or Clear All',
    () async {
      final adding = notifier.addHistory('cat', config);
      final clearing = notifier.clearHistories();
      final loading = expectLater(
        container.read(searchHistoryProvider.future),
        throwsStateError,
      );
      ready.completeError(StateError('history unavailable'));
      await loading;
      await Future.wait([adding, clearing]);
      await notifier.clearHistories();
      expect(container.read(searchHistoryProvider).hasError, isTrue);
      expect(repository.historiesForTest, isEmpty);
    },
  );

  for (final pending in [true, false]) {
    test(
      'Clear All ${pending ? 'during' : 'after'} a failed read clears unreadable SQLite rows',
      () async {
        final db = sqlite3.openInMemory();
        addTearDown(db.close);
        final store = SearchHistoryRepositorySqlite(db: db)..initialize();
        await store.addHistory(
          'old',
          queryType: QueryType.simple,
          booruTypeName: 'e621',
          siteUrl: 'page.example',
        );
        db.execute('UPDATE $kSearchHistoryTable SET search_count = NULL');
        final scope = ProviderContainer(
          overrides: [
            searchHistoryRepoProvider.overrideWith((_) async {
              await ready.future;
              return store;
            }),
          ],
        );
        addTearDown(scope.dispose);
        final writer = scope.read(searchHistoryProvider.notifier);
        final loading = expectLater(
          scope.read(searchHistoryProvider.future),
          throwsA(isA<TypeError>()),
        );
        if (!pending) {
          ready.complete();
          await loading;
          await writer.addHistory('before', config);
          expect(
            db
                .select('SELECT search_count FROM $kSearchHistoryTable')
                .single['search_count'],
            isNull,
          );
        }

        final clearing = writer.clearHistories();
        final next = pending ? writer.addHistory('new', config) : null;
        writer.filterHistories('old');
        if (pending) ready.complete();
        await loading;
        await clearing;
        await next;

        final rows = db.select(
          'SELECT query, search_count FROM $kSearchHistoryTable',
        );
        expect(
          rows.map((row) => (row['query'], row['search_count'])),
          pending ? [('new', 1)] : isEmpty,
        );
        final state = scope.read(searchHistoryProvider).requireValue;
        expect(state.histories, await store.getHistories());
        expect(state.currentQuery, 'old');
        expect(state.filteredHistories, isEmpty);
      },
    );
  }

  test('cold history captures the controller before later edits', () async {
    final controller = SelectedTagController(metatagExtractor: null);
    addTearDown(controller.dispose);
    const raw = 'cat  -dog (bird OR fish)';
    controller.addTag(const TagSearchItem.raw(tag: raw));
    final first = notifier.addHistoryFromController(controller, config);
    controller
      ..clear()
      ..addTag(TagSearchItem.fromString('blue_hair'));
    final other = BooruConfig.defaultConfig(
      booruType: BooruType.danbooru,
      url: 'https://other.example',
      customDownloadFileNameFormat: null,
    ).auth;
    final second = notifier.addHistoryFromController(controller, other);
    controller.clear();
    ready.complete();
    await Future.wait([first, second]);
    expect(
      repository.historiesForTest.map(
        (h) => (h.query, h.siteUrl, h.booruTypeName),
      ),
      [
        ('["blue_hair"]', 'other.example', 'danbooru'),
        (raw, 'page.example', 'e621'),
      ],
    );
  });

  test(
    'rapid repeats keep their count, last source and position in SQLite',
    () async {
      final db = sqlite3.openInMemory();
      addTearDown(db.close);
      final store = SearchHistoryRepositorySqlite(db: db)..initialize();
      final scope = ProviderContainer(
        overrides: [
          searchHistoryRepoProvider.overrideWith((_) async {
            await ready.future;
            return store;
          }),
        ],
      );
      addTearDown(scope.dispose);
      final other = BooruConfig.defaultConfig(
        booruType: BooruType.danbooru,
        url: 'https://other.example',
        customDownloadFileNameFormat: null,
      ).auth;
      await withClock(Clock.fixed(DateTime.utc(2026)), () async {
        final writer = scope.read(searchHistoryProvider.notifier);
        final adds = [
          writer.addHistory('cat', config),
          writer.addHistory('bird', config),
          writer.addHistory('cat', other),
        ];
        ready.complete();
        await Future.wait(adds);
      });
      final rows = await SearchHistoryRepositorySqlite(db: db).getHistories();
      expect(
        rows.map((h) => (h.query, h.searchCount, h.siteUrl, h.booruTypeName)),
        [
          ('cat', 2, 'other.example', 'danbooru'),
          ('bird', 1, 'page.example', 'e621'),
        ],
      );
      expect(scope.read(searchHistoryProvider).requireValue.histories, rows);
    },
  );

  test('reset during loading clears the pending filter', () async {
    notifier.filterHistories('dog');
    notifier.resetFilter();
    final adding = notifier.addHistory('cat', config);
    ready.complete();
    await adding;
    final loaded = await container.read(searchHistoryProvider.future);
    expect(loaded.currentQuery, isEmpty);
    expect(loaded.filteredHistories.single.query, 'cat');
  });

  test('a delayed add applies the current history filter', () async {
    ready.complete();
    await container.read(searchHistoryProvider.future);
    await notifier.addHistory('cat', config);
    notifier.filterHistories('cat');
    final gate = Completer<void>();
    final busy = coordinator.runExclusive(() => gate.future);
    final adding = notifier.addHistory('dog', config);
    notifier.filterHistories('dog');
    gate.complete();
    await busy;
    await adding;
    final loaded = container.read(searchHistoryProvider).requireValue;
    expect(loaded.currentQuery, 'dog');
    expect(loaded.filteredHistories.single.query, 'dog');
  });

  test('queued add does not outlive a restored repository', () async {
    ready.complete();
    await container.read(searchHistoryProvider.future);
    final old = repository;
    final gate = Completer<void>();
    final busy = coordinator.runExclusive(() => gate.future);
    final adding = notifier.addHistory('obsolete', config);
    // Let the notifier obtain the old repository and queue behind the restore.
    await container.read(searchHistoryRepoProvider);
    repository = MemorySearchHistoryRepository();
    container.invalidate(searchHistoryRepoProvider);
    gate.complete();
    await busy;
    await adding;
    final refreshed = await container.read(searchHistoryProvider.future);
    expect(refreshed.histories, isEmpty);
    expect(old.historiesForTest, isEmpty);
    expect(repository.historiesForTest, isEmpty);
  });

  test('Clear All after a cold add wins in storage and on screen', () async {
    final first = notifier.addHistory('cat', config);
    final clearing = notifier.clearHistories();
    ready.complete();
    await Future.wait([first, clearing]);
    final loaded = await container.read(searchHistoryProvider.future);
    expect(loaded.histories, isEmpty);
    expect(repository.historiesForTest, isEmpty);
  });

  test(
    'a new search after Clear All survives with the latest filter',
    () async {
      final first = notifier.addHistory('cat', config);
      final clearing = notifier.clearHistories();
      final next = notifier.addHistory('bird', config);
      notifier.filterHistories('dog');
      ready.complete();
      await Future.wait([first, clearing, next]);
      final loaded = container.read(searchHistoryProvider).requireValue;
      expect(loaded.histories.single.query, 'bird');
      expect(repository.historiesForTest, loaded.histories);
      expect(loaded.currentQuery, 'dog');
      expect(loaded.filteredHistories, isEmpty);
      notifier.resetFilter();
      expect(
        container
            .read(searchHistoryProvider)
            .requireValue
            .filteredHistories
            .single
            .query,
        'bird',
      );
    },
  );

  test('replacement during opening discards old adds and clears', () async {
    final old = repository;
    final clearing = notifier.clearHistories();
    final adding = notifier.addHistory('obsolete', config);
    repository = MemorySearchHistoryRepository();
    await repository.addHistory(
      'restored',
      queryType: QueryType.simple,
      booruTypeName: 'e621',
      siteUrl: 'page.example',
    );
    container.invalidate(searchHistoryRepoProvider);
    final fresh = container
        .read(searchHistoryProvider.notifier)
        .addHistory('new', config);
    ready.complete();
    await Future.wait([clearing, adding, fresh]);
    final loaded = await container.read(searchHistoryProvider.future);
    expect(old.historiesForTest, isEmpty);
    expect(loaded.histories.map((entry) => entry.query), ['new', 'restored']);
    expect(repository.historiesForTest, loaded.histories);
  });
}
