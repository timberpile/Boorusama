import 'dart:io';
import 'dart:typed_data';

import 'package:boorusama/core/backups/export_import/import/import_journal.dart';
import 'package:boorusama/core/backups/export_import/import/import_plan.dart';
import 'package:boorusama/core/backups/export_import/import/import_preflight.dart';
import 'package:boorusama/core/backups/export_import/import/import_recovery_service.dart';
import 'package:boorusama/core/backups/export_import/import/import_transaction.dart';
import 'package:boorusama/core/backups/export_import/import/local_media_transaction_source.dart';
import 'package:boorusama/core/backups/export_import/models/import_action.dart';
import 'package:boorusama/core/backups/export_import/package/export_package_reader.dart';
import 'package:boorusama/core/backups/export_import/package/export_package_writer.dart';
import 'package:boorusama/core/backups/export_import/package/local_media_export_package.dart';
import 'package:boorusama/core/backups/export_import/package/package_zip_index.dart';
import 'package:boorusama/core/backups/export_import/package/stored_zip_writer.dart';
import 'package:boorusama/core/local_media/local_media_library.dart';
import 'package:boorusama/core/local_media/local_media_models.dart';
import 'package:boorusama/core/local_media/local_media_reference.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/posts/links/boorusama_post_link.dart';
import 'package:boorusama/foundation/filesystem/io_file_system.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

const _fs = IoFileSystem();

void main() {
  late Directory root;
  late LocalMediaLibrary current;
  late LocalMediaLibrary incoming;
  late Directory activeRoot;
  late Directory sourceRoot;
  late File archive;
  late ImportJournalStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('local-media-export-test');
    activeRoot = Directory(p.join(root.path, 'active'));
    sourceRoot = Directory(p.join(root.path, 'source'));
    current = await LocalMediaLibrary.open(activeRoot);
    incoming = await LocalMediaLibrary.open(sourceRoot);
    archive = File(p.join(root.path, 'library.bsexport'));
    store = ImportJournalStore(
      fs: _fs,
      rootPath: p.join(root.path, 'import_transactions'),
    );
  });

  tearDown(() async {
    await current.close();
    await incoming.close();
    await root.delete(recursive: true);
  });

  Future<void> writePackage({
    bool settings = false,
    LocalMediaLibrary? library,
  }) async {
    final output = await archive.open(mode: FileMode.writeOnly);
    try {
      await writeLocalMediaExportPackage(
        fs: _fs,
        build: ExportPackageBuild(
          appVersion: '1.0',
          createdAt: DateTime.utc(2026, 12, 2),
          sources: [
            if (settings)
              ExportPackageSourceBuild(
                id: 'settings',
                schemaVersion: 1,
                parts: [
                  ExportPackagePartBuild(
                    path: 'sources/settings/data.json',
                    write: (path) => File(path).writeAsString('{}'),
                  ),
                ],
              ),
          ],
        ),
        library: library ?? incoming,
        write: output.writeFrom,
        checkCancelled: () {},
      );
    } finally {
      await output.close();
    }
  }

  ImportTransaction transaction() => ImportTransaction(store: store, fs: _fs);

  Future<LocalMediaPackagePreview> planFor(
    StagedLocalMediaExport media,
  ) async => LocalMediaPackagePreview(
    library: current,
    package: media,
    preview: await current.previewBackupRestore(media.inventory),
    revision: current.backupRevision,
    localDatabaseBytes: current.backupDatabaseBytes,
    incomingDatabaseBytes: await media.database.length(),
  );

  Future<void> apply(
    StagedLocalMediaExport media,
    LocalMediaRestoreMode mode, {
    Map<String, ImportTransactionSource> extra = const {},
  }) => current.withBackupLock(() async {
    final adapter = LocalMediaTransactionSource(
      library: current,
      package: media,
      mode: mode,
      cancellation: LocalMediaCancellation(),
      onPrepared: () {},
    );
    final id = mode == LocalMediaRestoreMode.merge ? 'merge' : 'replace';
    await transaction().execute(
      transactionId: id,
      plan: ValidatedImportPlan(
        plan: ResolvedImportPlan(
          sources: [
            ResolvedImportSource(
              id: localMediaBackupSourceId,
              items: const [],
              action: mode == LocalMediaRestoreMode.merge
                  ? ImportAction.merge
                  : ImportAction.replace,
            ),
            for (final id in extra.keys)
              ResolvedImportSource(
                id: id,
                action: ImportAction.replace,
                items: const [],
              ),
          ],
        ),
        revisionTokens: {
          localMediaBackupSourceId: current.backupRevision,
          for (final id in extra.keys) id: await extra[id]!.revisionToken(),
        },
        summary: const PlannedChangeSummary(),
      ),
      sources: {localMediaBackupSourceId: adapter, ...extra},
    );
    current.notifyBackupRestore(
      replaced: mode == LocalMediaRestoreMode.replace,
    );
  });

  const released = 'test/fixtures/released_upgrade/v4.6.3-timberpile.1';
  const digest =
      '275f1bcbbb585c71e3b2184304eccfa0e37de92022ca3b6f4e9c10df32318d85';
  final link = BoorusamaPostLink.parse(
    'boorusama://post/open?v=1&engine=pixiv&site=https%3A%2F%2Fwww.pixiv.net&key=work-page%3A123456%3A7',
  );

  // Independent inputs from scripts/fixtures/released_local_media_writer.dart.txt.
  Future<void> checkReleased(
    LocalMediaLibrary library, {
    required int id,
  }) async {
    final ref = LocalMediaReference.parse(digest);
    final item = library.find(ref)!;
    expect(item.id, id);
    expect(item.reference, ref);
    expect(item.importedAt, DateTime.utc(2026, 12, 2));
    expect(item.rating, Rating.general);
    expect(item.probe, (width: 1, height: 2, durationMs: null));
    expect(item.tags.single, (name: 'released', category: 'general'));
    expect(library.originalPost(item), isNull);
    final file = await library.resolve(ref);
    expect(await file!.readAsBytes(), [137, 80, 78, 71, 13, 10, 26, 10, 1]);
  }

  test(
    'released library upgrades in place and reopens with its bytes',
    () async {
      final dir = Directory(p.join(root.path, 'upgrade'))..createSync();
      File('$released/library.db').copySync('${dir.path}/library.db');
      const path = 'media/27/$digest.png';
      File('${dir.path}/$path').parent.createSync(recursive: true);
      File('$released/$path').copySync('${dir.path}/$path');
      for (var i = 0; i < 2; i++) {
        final library = await LocalMediaLibrary.open(dir);
        try {
          expect(library.list(), hasLength(1));
          await checkReleased(library, id: 1);
          await writePackage(library: library);
        } finally {
          await library.close();
        }
      }
    },
  );

  for (final mode in LocalMediaRestoreMode.values) {
    test(
      'released v1 ${mode.name} and re-export restore into empty libraries',
      () async {
        var input = '$released/local.bsexport';
        for (final version in [1, 2]) {
          final staged = await const ExportPackageReader(
            fs: _fs,
            allowLocalMedia: true,
          ).stage(input);
          addTearDown(staged.dispose);
          expect(staged.manifest.sources.single.schemaVersion, version);
          expect(current.list(), isEmpty);
          await apply(staged.localMedia!, mode);
          await current.close();
          current = await LocalMediaLibrary.open(activeRoot);
          expect(current.list(), hasLength(1));
          await checkReleased(current, id: 1);
          expect(current.exactMatches(1), isEmpty);
          if (version == 1) {
            await writePackage(library: current);
            input = archive.path;
            await current.close();
            activeRoot = Directory(p.join(root.path, 'fresh'));
            current = await LocalMediaLibrary.open(activeRoot);
          }
        }
      },
    );

    for (final legacy in [true, false]) {
      test(
        'Remix provenance ${mode.name} with ${legacy ? 'released v1' : 'v2'}',
        () async {
          final existing = await _add(current, 2, 'existing');
          final copy = LocalMediaReference.parse(digest);
          if (legacy) {
            await File('$released/local.bsexport').copy(archive.path);
          } else {
            expect(await _add(incoming, 1, 'copy', originalPost: link), copy);
            await writePackage();
          }
          final staged = await const ExportPackageReader(
            fs: _fs,
            allowLocalMedia: true,
          ).stage(archive.path);
          addTearDown(staged.dispose);
          expect(staged.manifest.sources.single.schemaVersion, legacy ? 1 : 2);
          await apply(staged.localMedia!, mode);
          final merge = mode == LocalMediaRestoreMode.merge;
          final id = current.find(copy)!.id;
          expect(id, merge ? isNot(1) : equals(1));
          Future<void> checkRestore() async {
            expect(
              current.list().map((item) => item.reference),
              unorderedEquals([if (merge) existing, copy]),
            );
            final item = current.find(copy)!;
            expect(item.id, id);
            expect(item.tags.single.name, legacy ? 'released' : 'copy');
            expect(current.originalPost(item), legacy ? null : link);
            expect(current.exactMatches(item.id), isEmpty);
            if (legacy) await checkReleased(current, id: id);
          }

          await checkRestore();
          await current.close();
          current = await LocalMediaLibrary.open(activeRoot);
          await checkRestore();
          await writePackage(library: current);
          final roundTrip = await const ExportPackageReader(
            fs: _fs,
            allowLocalMedia: true,
          ).stage(archive.path);
          addTearDown(roundTrip.dispose);
          await apply(roundTrip.localMedia!, mode);
          await current.close();
          current = await LocalMediaLibrary.open(activeRoot);
          await checkRestore();
        },
      );
    }
  }

  test('empty development table stays on disk but not in exports', () async {
    final db = sqlite3.open(p.join(sourceRoot.path, 'library.db'));
    addTearDown(db.close);
    db.execute(
      'CREATE TABLE media_original_post(media_id INTEGER PRIMARY KEY)',
    );
    await writePackage();
    final staged = await const ExportPackageReader(
      fs: _fs,
      allowLocalMedia: true,
    ).stage(archive.path);
    addTearDown(staged.dispose);
    expect(db.select('SELECT * FROM media_original_post'), isEmpty);
    db.execute('INSERT INTO media_original_post VALUES (1)');
    await expectLater(writePackage(), throwsA(isA<FormatException>()));
    expect(
      db.select('SELECT * FROM media_original_post').single['media_id'],
      1,
    );
  });

  test(
    'Replace refuses to discard unpublished provenance; Merge keeps it',
    () async {
      final existing = await _add(current, 2, 'existing');
      final db = sqlite3.open(p.join(activeRoot.path, 'library.db'));
      addTearDown(db.close);
      db.execute(
        'CREATE TABLE media_original_post(media_id INTEGER PRIMARY KEY)',
      );
      db.execute('INSERT INTO media_original_post VALUES (1)');
      final copy = await _add(incoming, 1, 'copy', originalPost: link);
      await writePackage();
      final staged = await const ExportPackageReader(
        fs: _fs,
        allowLocalMedia: true,
      ).stage(archive.path);
      addTearDown(staged.dispose);
      await expectLater(
        apply(staged.localMedia!, LocalMediaRestoreMode.replace),
        throwsFormatException,
      );
      expect(current.list().single.reference, existing);
      await apply(staged.localMedia!, LocalMediaRestoreMode.merge);
      expect(current.originalPost(current.find(copy)!), link);
      expect(current.originalPost(current.find(existing)!), isNull);
      expect(
        db.select('SELECT * FROM media_original_post').single['media_id'],
        1,
      );
    },
  );

  test('source versions reject mismatched shapes and invalid links', () async {
    final v1 = File('$released/library.db').copySync('${root.path}/legacy.db');
    expect(() => LocalMediaBackupInventory.read(v1), throwsFormatException);
    final v2 = File(p.join(sourceRoot.path, 'library.db'));
    await _add(incoming, 1, 'linked', originalPost: link);
    expect(
      () => LocalMediaBackupInventory.read(v2, sourceVersion: 1),
      throwsFormatException,
    );
    expect(
      () => LocalMediaBackupInventory.read(v2, sourceVersion: 3),
      throwsFormatException,
    );
    final db = sqlite3.open(v2.path);
    addTearDown(db.close);
    for (final uri in [
      '${link.uri}&profile=recipient',
      link.uri.toString().replaceFirst('%3A', ':'),
      'invalid',
    ]) {
      db.execute('UPDATE media_original_link SET uri = ?', [uri]);
      expect(() => LocalMediaBackupInventory.read(v2), throwsFormatException);
    }
    db.execute('UPDATE media_original_link SET uri = ?', [link.uri.toString()]);
    db.execute('UPDATE media SET editor_made = 0');
    expect(() => LocalMediaBackupInventory.read(v2), throwsFormatException);
  });

  test('even empty Local Media exports declare source schema 2', () async {
    await writePackage();
    final staged = await const ExportPackageReader(
      fs: _fs,
      allowLocalMedia: true,
    ).stage(archive.path);
    addTearDown(staged.dispose);
    expect(staged.manifest.sources.single.schemaVersion, 2);
  });

  test('ordinary packages retain the existing ZIP reader behavior', () async {
    final path = await const ExportPackageWriter(fs: _fs).write(
      ExportPackageBuild(
        appVersion: '1.0',
        createdAt: DateTime.utc(2026, 12, 2),
        sources: [
          ExportPackageSourceBuild(
            id: 'settings',
            schemaVersion: 1,
            parts: [
              ExportPackagePartBuild(
                path: 'sources/settings/data.json',
                write: (path) => File(path).writeAsString('{}'),
              ),
            ],
          ),
        ],
      ),
      archive.path,
    );
    // The existing reader allows bytes after the end-of-directory record.
    await File(path).writeAsBytes([0], mode: FileMode.append);
    final ordinary = await const ExportPackageReader(fs: _fs).stage(path);
    addTearDown(ordinary.dispose);
    final staged = await const ExportPackageReader(
      fs: _fs,
      allowLocalMedia: true,
    ).stage(path);
    addTearDown(staged.dispose);
    expect(staged.manifest, ordinary.manifest);
    expect(
      await File(staged.pathFor('sources/settings/data.json')).readAsString(),
      '{}',
    );
  });

  test(
    'stages an export from the published v6 writer with Local Media enabled',
    () async {
      final staged = await const ExportPackageReader(
        fs: _fs,
        allowLocalMedia: true,
      ).stage('test/boorus/rule34video/fixtures/released-v6.bsexport');
      addTearDown(staged.dispose);
      expect(staged.manifest.formatVersion, 1);
      expect(staged.manifest.sources.single.id, 'bookmarks');
      expect(staged.manifest.sources.single.schemaVersion, 6);
      expect(staged.localMedia, isNull);
    },
  );

  test('a rejected Media ZIP cannot use the ordinary package reader', () async {
    await writePackage();
    await archive.writeAsBytes([0], mode: FileMode.append);
    await expectLater(
      const ExportPackageReader(
        fs: _fs,
        allowLocalMedia: true,
      ).stage(archive.path),
      throwsException,
    );
  });

  test(
    'releases the input when a concurrent cleanup removes the stage',
    () async {
      await writePackage();
      final staged = await const ExportPackageReader(
        fs: _StageRemovedBeforeDeletion(),
        allowLocalMedia: true,
      ).stage(archive.path);
      var inputReleased = false;
      expect(staged.retainInput(() async => inputReleased = true), isTrue);

      await staged.dispose();

      expect(inputReleased, isTrue);
      expect(Directory(staged.directoryPath).existsSync(), isFalse);
    },
  );

  test('matches the media-only size estimate to an empty export', () async {
    final size = estimateMediaOnlyExportBytes(
      library: incoming,
      appVersion: '1.0',
      createdAt: DateTime.utc(2026, 12, 2),
    );
    await writePackage();
    expect(size, await archive.length());
  });

  test(
    'validates snapshot metadata before emitting any archive bytes',
    () async {
      await _add(incoming, 13, 'incoming', source: 's' * 65537);
      await expectLater(writePackage(), throwsFormatException);
      expect(await archive.length(), 0);
      expect(incoming.list().single.source, hasLength(65537));
    },
  );

  test('Replace budgets for a larger incoming database', () async {
    await _add(incoming, 13, 'incoming', source: 's' * 65536);
    await writePackage();
    final staged = await const ExportPackageReader(
      fs: _fs,
      allowLocalMedia: true,
    ).stage(archive.path);
    addTearDown(staged.dispose);
    final media = staged.localMedia!;
    final incomingBytes = await media.database.length();
    expect(incomingBytes, greaterThan(2 * current.backupDatabaseBytes));

    final preview = await planFor(media);
    expect(
      preview.project(ImportAction.replace).rollbackBytes,
      media.inventory.bytes + incomingBytes,
    );
    expect(
      preview.project(ImportAction.merge).rollbackBytes,
      media.inventory.bytes + current.backupDatabaseBytes + incomingBytes,
    );
  });

  test(
    'plans 60 additions before restoring the deleted half of a backup',
    () async {
      final references = [
        for (var index = 0; index < 120; index++)
          await _add(current, index, 'backup'),
      ];
      final size = estimateMediaOnlyExportBytes(
        library: current,
        appVersion: '1.0',
        createdAt: DateTime.utc(2026, 12, 2),
      );
      await writePackage(library: current);
      expect(size, await archive.length());
      for (final reference in references.take(60)) {
        await current.delete(reference);
      }

      final staged = await const ExportPackageReader(
        fs: _fs,
        allowLocalMedia: true,
      ).stage(archive.path);
      addTearDown(staged.dispose);
      final media = staged.localMedia!;
      final plan = await planFor(media);
      final merge = plan.project(ImportAction.merge).summary!;
      expect(merge.created, 60);
      expect(merge.preserved, 60);
      expect(merge.previewRows.single.counts.added, 60);
      expect(merge.previewRows.single.counts.total, 60);
      expect(plan.project(ImportAction.skip).summary!.previewRows, isEmpty);

      await apply(media, LocalMediaRestoreMode.merge);
      expect(
        current.list(limit: 121).map((entry) => entry.reference),
        unorderedEquals(references),
      );
      final repeated = (await planFor(media))
          .project(ImportAction.merge)
          .summary!;
      expect(repeated.created, 0);
      expect(repeated.updated, 0);
      expect(repeated.previewRows, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('Merge rollback preserves a path the restore did not publish', () async {
    final restored = await _add(incoming, 12, 'incoming');
    await writePackage();
    final staged = await const ExportPackageReader(
      fs: _fs,
      allowLocalMedia: true,
    ).stage(archive.path);
    addTearDown(staged.dispose);
    final media = staged.localMedia!;
    final destination = current.backupMediaFile(media.inventory.entries.single);
    final existing = [1, 2, 3];
    final checkpointPath = p.join(root.path, 'merge.data');
    await current.withBackupLock(() async {
      final checkpoint = await current.prepareBackupRestore(
        journalPath: checkpointPath,
        mode: LocalMediaRestoreMode.merge,
        database: media.database,
        inventory: media.inventory,
        extract: media.extract,
        checkCancelled: () {},
      );
      await destination.parent.create(recursive: true);
      await destination.writeAsBytes(existing);
      await expectLater(
        current.applyBackupRestore(checkpoint),
        throwsFormatException,
      );
      await current.rollbackBackupRestore(checkpointPath);
    });
    expect(await destination.readAsBytes(), existing);
    expect(current.find(restored), isNull);
  });

  test(
    'streams a WAL-consistent package and merges overlap and missing media',
    () async {
      final wal = sqlite3.open(p.join(sourceRoot.path, 'library.db'));
      addTearDown(wal.close);
      wal.execute('PRAGMA journal_mode = WAL');
      wal.execute('PRAGMA wal_autocheckpoint = 0');
      // Keep a connection open so the media commits are still in WAL at export.
      await _add(incoming, 1, 'source-tag');
      final restored = await _add(incoming, 2, 'new-tag');
      final lost = await _add(incoming, 3, 'source-repair-tag');
      final overlap = await _add(current, 1, 'local-tag');
      await _add(current, 3, 'local-repair-tag');
      await _add(current, 4, 'local-only');
      await (await current.resolve(lost))!.delete();

      await writePackage(settings: true);
      expect(
        File(p.join(sourceRoot.path, 'library.db-wal')).lengthSync(),
        greaterThan(0),
      );
      await expectLater(
        const ExportPackageReader(fs: _fs).stage(archive.path),
        throwsException,
      );
      final staged = await const ExportPackageReader(
        fs: _fs,
        allowLocalMedia: true,
      ).stage(archive.path);
      addTearDown(staged.dispose);
      expect(staged.manifest.formatVersion, 2);
      expect(
        await File(staged.pathFor('sources/settings/data.json')).readAsString(),
        '{}',
      );
      final media = staged.localMedia!;
      expect(media.inventory.entries, hasLength(3));
      expect(media.entries.values.every((entry) => entry.method == 0), isTrue);
      final plan = await planFor(media);
      final merge = plan
          .project(ImportAction.merge)
          .summary!
          .previewRows
          .single
          .counts;
      expect(merge.added, 1);
      expect(merge.changed, 1);
      expect(merge.removed, 0);
      final replace = plan
          .project(ImportAction.replace)
          .summary!
          .previewRows
          .single
          .counts;
      expect(replace.added, 1);
      expect(replace.changed, 2);
      expect(replace.removed, 1);
      await apply(media, LocalMediaRestoreMode.merge);
      await apply(media, LocalMediaRestoreMode.merge);

      expect(current.find(overlap)!.tags.single.name, 'local-tag');
      expect(current.find(restored)!.tags.single.name, 'new-tag');
      expect(current.find(lost)!.tags.single.name, 'local-repair-tag');
      expect(await current.resolve(lost), isNotNull);
      expect(current.list(), hasLength(4));
    },
  );

  test(
    'rolls every source back when a source fails after media is published',
    () async {
      final original = await _add(current, 4, 'original');
      final added = await _add(incoming, 5, 'incoming');
      await writePackage();
      final staged = await const ExportPackageReader(
        fs: _fs,
        allowLocalMedia: true,
      ).stage(archive.path);
      addTearDown(staged.dispose);
      final other = _FailingSource();
      for (final mode in LocalMediaRestoreMode.values) {
        await expectLater(
          apply(staged.localMedia!, mode, extra: {other.id: other}),
          throwsStateError,
        );
        expect(other.value, 'original');
        expect(await current.resolve(original), isNotNull);
        expect(current.find(added), isNull);
        final incomingFile = current.backupMediaFile(
          staged.localMedia!.inventory.entries.single,
        );
        expect(incomingFile.existsSync(), isFalse);
        await current.close();
        current = await LocalMediaLibrary.open(activeRoot);
        expect(current.list().single.reference, original);
        expect(await store.pending(), isEmpty);
      }
      await apply(staged.localMedia!, LocalMediaRestoreMode.replace);
      expect(current.list().single.reference, added);
      expect(await current.resolve(original), isNull);
      expect(await current.resolve(added), isNotNull);
    },
  );

  test('startup recovery rolls back a published Replace before opening the library', () async {
    final original = await _add(current, 6, 'original');
    final replacement = await _add(incoming, 7, 'replacement');
    await writePackage();
    final staged = await const ExportPackageReader(
      fs: _fs,
      allowLocalMedia: true,
    ).stage(archive.path);
    addTearDown(staged.dispose);
    final adapter = LocalMediaTransactionSource(
      library: current,
      package: staged.localMedia!,
      mode: LocalMediaRestoreMode.replace,
      cancellation: LocalMediaCancellation(),
      onPrepared: () {},
    );
    final plan = ValidatedImportPlan(
      plan: ResolvedImportPlan(
        sources: [
          ResolvedImportSource(
            id: localMediaBackupSourceId,
            action: ImportAction.replace,
            items: const [],
          ),
        ],
      ),
      revisionTokens: {localMediaBackupSourceId: current.backupRevision},
      summary: const PlannedChangeSummary(),
    );
    var journal = await store.create('restart', plan);
    final checkpoint =
        '${store.rollbackPath('restart', localMediaBackupSourceId)}.data';
    await adapter.captureRollback(checkpoint);
    journal = journal.copyWith(
      state: ImportJournalState.applying,
      currentSourceId: localMediaBackupSourceId,
      rollbackHashes: {
        localMediaBackupSourceId: sha256
            .convert(await File(checkpoint).readAsBytes())
            .toString(),
      },
    );
    await store.write(journal);
    await adapter.apply(plan.plan.sources.single);
    expect(current.list().single.reference, replacement);
    await current.close();

    final recovered = await ImportRecoveryService(
      store: store,
      transaction: transaction(),
      sources: () => {
        localMediaBackupSourceId: LocalMediaTransactionSource.recovery(
          () async => activeRoot,
        ),
      },
    ).recoverPending();
    current = await LocalMediaLibrary.open(activeRoot);
    expect(recovered.failures, isEmpty);
    expect(recovered.recoveredTransactionIds, ['restart']);
    expect(current.list().single.reference, original);
    expect(await current.resolve(original), isNotNull);
  });

  test('rejects a bad media digest before touching the destination', () async {
    final original = await _add(current, 8, 'original');
    final modified = await _add(incoming, 9, 'incoming');
    final source = (await incoming.resolve(modified))!;
    final bytes = await source.readAsBytes();
    bytes[bytes.length - 1] ^= 1;
    await source.writeAsBytes(bytes);
    // The writer uses the recorded SHA and computes ZIP CRC during the stream.
    await writePackage();
    final staged = await const ExportPackageReader(
      fs: _fs,
      allowLocalMedia: true,
    ).stage(archive.path);
    addTearDown(staged.dispose);
    await expectLater(
      apply(staged.localMedia!, LocalMediaRestoreMode.merge),
      throwsException,
    );
    expect(current.list().single.reference, original);
    expect(await current.resolve(original), isNotNull);
  });

  test('writes and reads ZIP64 central directory entry counts', () async {
    final output = await archive.open(mode: FileMode.writeOnly);
    var nameBytes = 0;
    try {
      final zip = StoredZipWriter(output.writeFrom);
      for (var entry = 0; entry < 65535; entry++) {
        final name = 'entry-$entry';
        nameBytes += name.length;
        await zip.add(name, 0, const Stream.empty());
      }
      await zip.finish();
    } finally {
      await output.close();
    }
    expect(
      await archive.length(),
      StoredZipWriter.estimateBytes(
        payloadBytes: 0,
        entryCount: 65535,
        nameBytes: nameBytes,
      ),
    );
    final input = await archive.open();
    try {
      final index = PackageZipIndex.read(
        input,
        maxEntries: 70000,
        maxDirectoryBytes: 16 * 1024 * 1024,
      );
      expect(index.entries.length, 65535);
      expect(index.entries['entry-65534']!.size, 0);
    } finally {
      await input.close();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<LocalMediaReference> _add(
  LocalMediaLibrary library,
  int suffix,
  String tag, {
  String? source,
  BoorusamaPostLink? originalPost,
}) async {
  final bytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, suffix]);
  await library.import(
    Stream.value(bytes),
    inspect: (_, _) async => (width: 1, height: 2, durationMs: null),
    cancellation: LocalMediaCancellation(),
    budget: LocalMediaImportBudget(),
    tags: [(name: tag, category: 'general')],
    rating: Rating.general,
    source: source,
    editorMade: originalPost != null,
    originalPost: originalPost,
  );
  return LocalMediaReference.parse(sha256.convert(bytes).toString());
}

final class _StageRemovedBeforeDeletion extends IoFileSystem {
  const _StageRemovedBeforeDeletion();

  @override
  Future<void> deleteDirectory(String path, {bool recursive = false}) async {
    await super.deleteDirectory(path, recursive: recursive);
    await super.deleteDirectory(path, recursive: recursive);
  }
}

final class _FailingSource implements ImportTransactionSource {
  @override
  String get id => 'other';

  var value = 'original';

  @override
  Future<String> revisionToken() async => 'version';

  @override
  Future<void> captureRollback(String outputPath) =>
      File(outputPath).writeAsString(value);

  @override
  Future<void> apply(ResolvedImportSource plan) {
    value = 'imported';
    throw StateError('Fault after media apply');
  }

  @override
  Future<void> durableSync() async {}

  @override
  Future<void> restore(String rollbackPath) async {
    value = await File(rollbackPath).readAsString();
  }
}
