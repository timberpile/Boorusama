import 'dart:io';

import '../../../local_media/local_media_library.dart';
import '../../../local_media/local_media_models.dart';
import '../models/import_action.dart';
import '../package/local_media_export_package.dart';
import 'import_change_preview.dart';
import 'import_plan.dart';
import 'import_preflight.dart';
import 'import_progress.dart';
import 'import_transaction.dart';

final class LocalMediaTransactionSource implements ImportTransactionSource {
  LocalMediaTransactionSource({
    required LocalMediaLibrary library,
    required StagedLocalMediaExport package,
    required LocalMediaRestoreMode mode,
    required LocalMediaCancellation cancellation,
    required void Function() onPrepared,
  }) : _library = library,
       _package = package,
       _mode = mode,
       _cancellation = cancellation,
       _onPrepared = onPrepared,
       _root = null,
       _current = null;

  LocalMediaTransactionSource.recovery(
    Future<Directory> Function() root, {
    LocalMediaLibrary? Function()? current,
  }) : _root = root,
       _current = current,
       _library = null,
       _package = null,
       _mode = null,
       _cancellation = null,
       _onPrepared = null;

  final LocalMediaLibrary? _library;
  final StagedLocalMediaExport? _package;
  final LocalMediaRestoreMode? _mode;
  final LocalMediaCancellation? _cancellation;
  final void Function()? _onPrepared;
  final Future<Directory> Function()? _root;
  final LocalMediaLibrary? Function()? _current;
  late LocalMediaRestoreCheckpoint _checkpoint;

  @override
  String get id => localMediaBackupSourceId;

  @override
  Future<String> revisionToken() async => _library!.backupRevision;

  @override
  Future<void> captureRollback(String outputPath) async {
    final package = _package!;
    final cancellation = _cancellation!;
    final progress = ImportProgress.current;
    _checkpoint = await _library!.prepareBackupRestore(
      journalPath: outputPath,
      mode: _mode!,
      database: package.database,
      inventory: package.inventory,
      extract: (entry, destination) => package.extract(
        entry,
        destination,
        checkCancelled: cancellation.check,
      ),
      checkCancelled: cancellation.check,
      onProgress: (completed, total) => progress?.show(
        ImportProgressPhase.extracting,
        completed: completed,
        total: total,
      ),
    );
    cancellation.check();
    _onPrepared?.call();
  }

  @override
  Future<void> apply(ResolvedImportSource plan) =>
      _library!.applyBackupRestore(_checkpoint);

  @override
  Future<void> durableSync() async {
    // The local repository durably publishes before apply returns.
  }

  @override
  Future<void> restore(String rollbackPath) async {
    if (_library case final library?) {
      await library.rollbackBackupRestore(rollbackPath);
    } else if (_current?.call() case final library?) {
      await library.recoverBackupRestore(rollbackPath);
    } else {
      await rollbackLocalMediaBackup(rollbackPath, await _root!());
    }
  }
}

final class LocalMediaPackagePreview {
  const LocalMediaPackagePreview({
    required this.library,
    required this.package,
    required this.preview,
    required this.revision,
    required this.localDatabaseBytes,
    required this.incomingDatabaseBytes,
  });

  final LocalMediaLibrary library;
  final StagedLocalMediaExport package;
  final LocalMediaRestorePreview preview;
  final String revision;
  final int localDatabaseBytes;
  final int incomingDatabaseBytes;

  SourcePreflightSnapshot project(ImportAction action) {
    final (counts, preserved, bytes) = switch (action) {
      ImportAction.merge => (
        ImportChangeCounts(added: preview.added, changed: preview.repaired),
        preview.existing - preview.repaired,
        preview.added + preview.repaired == 0
            ? 0
            : preview.mergeDiskBytes +
                  localDatabaseBytes +
                  incomingDatabaseBytes,
      ),
      ImportAction.replace => (
        ImportChangeCounts(
          added: preview.added,
          changed: preview.existing,
          removed: preview.removed,
        ),
        0,
        package.inventory.bytes + incomingDatabaseBytes,
      ),
      _ => (const ImportChangeCounts(), 0, 0),
    };
    return SourcePreflightSnapshot(
      sourceId: localMediaBackupSourceId,
      revisionToken: revision,
      summary: PlannedChangeSummary(
        created: counts.added,
        updated: counts.changed,
        deleted: counts.removed,
        preserved: preserved,
        previewRows: [
          if (counts.total > 0)
            ImportChangePreviewRow(
              category: localMediaBackupSourceId,
              id: localMediaBackupSourceId,
              kind: ImportChangeKind.changed,
              label: localMediaBackupSourceId,
              countOverride: counts,
            ),
        ],
      ),
      rollbackBytes: bytes,
    );
  }
}
