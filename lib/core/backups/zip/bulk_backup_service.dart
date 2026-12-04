// Dart imports:
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

// Package imports:
import 'package:archive/archive_io.dart';
import 'package:collection/collection.dart';
import 'package:coreutils/coreutils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/material.dart';
import 'package:path/path.dart' as p;

// Project imports:
import '../../../foundation/filesystem.dart';
import '../../../foundation/info/package_info.dart';
import '../../../foundation/loggers.dart';
import '../../configs/manage/providers.dart';
import '../preparation/version_checking.dart';
import '../preparation/preparation_pipeline.dart';
import '../sources/search_backup_import_preflight.dart';
import '../sources/topic_feeds_source.dart';
import '../sources/following_topics_source.dart';
import '../sources/providers.dart';
import '../types/backup_data_source.dart';
import '../types/backup_registry.dart';
import '../utils/backup_utils.dart';
import 'types.dart';
import '../../search/following_topics/src/compatibility/topic_storage_contract.dart';

class ZipCreationMessage {
  const ZipCreationMessage({
    required this.tempDirPath,
    required this.zipPath,
    required this.sendPort,
  });

  final String tempDirPath;
  final String zipPath;
  final SendPort sendPort;
}

class ZipProgressUpdate {
  const ZipProgressUpdate({
    required this.filesProcessed,
    required this.totalFiles,
    required this.isComplete,
    this.error,
  });

  final int filesProcessed;
  final int totalFiles;
  final bool isComplete;
  final String? error;

  double get progress => totalFiles > 0 ? filesProcessed / totalFiles : 0.0;
}

sealed class _SourceExportResult {
  const _SourceExportResult();
}

class _SourceExported extends _SourceExportResult {
  const _SourceExported(this.fileName);

  final FileName fileName;
}

class _SourceSkipped extends _SourceExportResult {
  const _SourceSkipped(this.reason);

  final String reason;
}

class _SourceFailed extends _SourceExportResult {
  const _SourceFailed(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}

final bulkBackupServiceProvider = Provider<BulkBackupService>((ref) {
  return BulkBackupService(
    registry: ref.watch(backupRegistryProvider),
    appVersion: ref.watch(appVersionProvider),
    logger: ref.watch(loggerProvider),
    ref: ref,
    fs: ref.watch(appFileSystemProvider),
  );
});

class BulkBackupService {
  const BulkBackupService({
    required this.registry,
    required this.appVersion,
    required this.logger,
    required this.ref,
    required this.fs,
  });

  final BackupRegistry registry;
  final Version? appVersion;
  final Logger logger;
  final Ref ref;
  final AppFileSystem fs;

  static const _manifestVersion = 1;
  static const _manifestFileName = 'manifest.json';

  // Isolate entry point for zip creation
  static Future<void> _createZipInIsolate(ZipCreationMessage message) async {
    try {
      final tempDir = Directory(message.tempDirPath);
      final files = tempDir
          .listSync(recursive: true)
          .whereType<File>()
          .toList();
      final totalFiles = files.length;

      final encoder = ZipFileEncoder()..create(message.zipPath);

      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        final relativePath = p.relative(file.path, from: tempDir.path);
        await encoder.addFile(file, relativePath);

        // Send progress update
        message.sendPort.send(
          ZipProgressUpdate(
            filesProcessed: i + 1,
            totalFiles: totalFiles,
            isComplete: false,
          ),
        );
      }

      await encoder.close();

      // Send completion
      message.sendPort.send(
        const ZipProgressUpdate(
          filesProcessed: 0,
          totalFiles: 0,
          isComplete: true,
        ),
      );
    } catch (e) {
      message.sendPort.send(
        ZipProgressUpdate(
          filesProcessed: 0,
          totalFiles: 0,
          isComplete: true,
          error: e.toString(),
        ),
      );
    }
  }

  Future<ZipPreviewResult> previewZip(String zipPath) async {
    logger.verbose(
      'Backup',
      'Starting streaming zip preview',
    );

    // Use streaming decoder to avoid loading entire zip into memory
    final inputStream = InputFileStream(zipPath);
    final archive = ZipDecoder().decodeStream(inputStream);

    // Find manifest file without extracting other files
    ArchiveFile? manifestFile;
    for (final file in archive.files) {
      if (file.name == _manifestFileName) {
        manifestFile = file;
        break;
      }
    }

    await inputStream.close();

    if (manifestFile == null) {
      throw Exception('Manifest file not found in zip: $_manifestFileName');
    }

    // Read manifest content directly from archive file
    final manifestContent = manifestFile.readBytes();

    if (manifestContent == null || manifestContent.isEmpty) {
      throw Exception('Manifest file is empty: $_manifestFileName');
    }

    final manifestJson =
        jsonDecode(utf8.decode(manifestContent)) as Map<String, dynamic>;
    final manifest = BulkBackupManifest.fromJson(manifestJson);

    logger.verbose(
      'Backup',
      'Loaded manifest with ${manifest.sources.length} sources',
    );

    // Check which sources are available in current registry
    final availableSources = <BackupDataSource>[];
    final missingSources = <String>[];

    for (final sourceId in manifest.sources) {
      final source = registry.getSource(sourceId);
      if (source != null) {
        availableSources.add(source);
      } else {
        missingSources.add(sourceId);
      }
    }

    logger.verbose(
      'Backup',
      'Preview result: ${availableSources.length} available, ${missingSources.length} missing',
    );

    return ZipPreviewResult(
      manifest: manifest,
      availableSources: availableSources,
      missingSources: missingSources,
    );
  }

  Future<BulkExportResult> exportToZip(
    String directoryPath,
    List<String> sourceIds, {
    void Function(ZipProgressUpdate)? onProgress,
  }) async {
    logger.verbose(
      'Backup',
      'Starting ZIP export for ${sourceIds.length} requested sources',
    );

    await BackupUtils.ensureStoragePermissions(ref);

    final timestamp = DateFormat('yyyy.MM.dd.HH.mm.ss').format(DateTime.now());
    final zipFileName = 'boorusama_backup_$timestamp.zip';
    final zipPath = p.join(directoryPath, zipFileName);

    final tempDirPath = await fs.createTempDirectory('boorusama_backup_');

    try {
      // Filter sources by provided IDs
      final allSources = registry.getAllSources();
      final selectedSources = allSources
          .where((source) => sourceIds.contains(source.id))
          .toList();

      logger.verbose(
        'Backup',
        'Found ${selectedSources.length} sources to export from ${allSources.length} total sources',
      );

      final sourceFiles = <String, String>{};
      final failed = <String>[];
      final skipped = <String>[];

      // Export each selected source to temp directory
      for (final source in selectedSources) {
        logger.verbose('Backup', 'Exporting source: ${source.id}');
        final result = await _exportSource(source, tempDirPath);
        switch (result) {
          case _SourceFailed(:final error, :final stackTrace):
            logger.handledError(
              'Backup',
              'export_zip_source',
              error: error,
              stackTrace: stackTrace,
              outcome: 'source=${source.id}',
            );
            failed.add(source.id);
          case _SourceSkipped(:final reason):
            logger.verbose(
              'Backup',
              'Skipped source ${source.id}: $reason',
            );
            skipped.add(source.id);
          case _SourceExported(:final fileName):
            logger.verbose(
              'Backup',
              'Successfully exported source ${source.id}',
            );
            sourceFiles[source.id] = fileName;
        }
      }

      // Add any requested source IDs that don't exist in registry
      final existingSourceIds = allSources.map((s) => s.id).toSet();
      final missingSourceIds = sourceIds.where(
        (id) => !existingSourceIds.contains(id),
      );
      if (missingSourceIds.isNotEmpty) {
        logger.warn(
          'Backup',
          '${missingSourceIds.length} requested sources missing from registry',
        );
        failed.addAll(missingSourceIds);
      }

      logger.verbose(
        'Backup',
        'Export summary: ${sourceFiles.length} successful, ${skipped.length} skipped, ${failed.length} failed',
      );

      // Create manifest
      final manifest = BulkBackupManifest(
        version: _manifestVersion,
        appVersion: appVersion?.toString(),
        exportDate: DateTime.now(),
        sourceFiles: sourceFiles,
        failed: failed,
        skipped: skipped,
      );

      final manifestPath = p.join(tempDirPath, _manifestFileName);
      await fs.writeString(manifestPath, jsonEncode(manifest.toJson()));
      logger
        ..verbose('Backup', 'Created manifest file')
        ..verbose('Backup', 'Starting zip creation');
      await _createZipWithProgress(tempDirPath, zipPath, onProgress);
      final zipSize = await _verifyZipCreated(zipPath);
      logger.logEvent(
        'Backup',
        'create_zip_archive',
        'ZIP archive created ($zipSize bytes)',
        level: LogLevel.verbose,
      );

      return BulkExportResult(
        success: sourceFiles.isNotEmpty,
        exported: sourceFiles.keys.toList(),
        failed: failed,
        skipped: skipped,
        filePath: zipPath,
      );
    } finally {
      // Cleanup temp directory
      try {
        await fs.deleteDirectory(tempDirPath, recursive: true);
        logger.verbose('Backup', 'Cleaned up temp directory');
      } catch (error, stackTrace) {
        logger.handledError(
          'Backup',
          'cleanup_zip_temp',
          error: error,
          stackTrace: stackTrace,
          level: LogLevel.warning,
        );
      }
    }
  }

  Future<_SourceExportResult> _exportSource(
    BackupDataSource source,
    String tempDirPath,
  ) async {
    try {
      final fileCapability = source.capabilities.file;
      if (fileCapability == null) {
        return const _SourceSkipped('No file export capability');
      }

      // Get files before export
      final filesBefore = _getDirectoryFiles(tempDirPath);

      await fileCapability.export(tempDirPath);

      // Get files after export to find what was created
      final filesAfter = _getDirectoryFiles(tempDirPath);
      final newFiles = filesAfter
          .where((f) => !filesBefore.contains(f))
          .toList();

      if (newFiles.isEmpty) {
        return const _SourceSkipped('No files created during export');
      }

      // Use the first new file (sources should only create one file)
      return _SourceExported(p.basename(newFiles.first));
    } catch (error, stackTrace) {
      return _SourceFailed(error, stackTrace);
    }
  }

  List<String> _getDirectoryFiles(String dirPath) {
    return fs
        .listDirectorySync(dirPath)
        .where((e) => e.isFile)
        .map((e) => e.path)
        .toList();
  }

  Future<void> _createZipWithProgress(
    String tempDirPath,
    String zipPath,
    void Function(ZipProgressUpdate)? onProgress,
  ) async {
    final receivePort = ReceivePort();
    final completer = Completer<void>();

    receivePort.listen((data) {
      if (data is ZipProgressUpdate) {
        if (onProgress != null) {
          onProgress(data);
        }

        if (data.isComplete) {
          receivePort.close();
          if (data.error != null) {
            completer.completeError(Exception(data.error));
          } else {
            completer.complete();
          }
        }
      }
    });

    await Isolate.spawn(
      _createZipInIsolate,
      ZipCreationMessage(
        tempDirPath: tempDirPath,
        zipPath: zipPath,
        sendPort: receivePort.sendPort,
      ),
    );

    await completer.future;
  }

  Future<int> _verifyZipCreated(String zipPath) async {
    if (!fs.fileExistsSync(zipPath)) {
      throw Exception('Backup zip was not created: $zipPath');
    }

    final size = await fs.fileSize(zipPath);
    if (size <= 0) {
      throw Exception('Backup zip is empty: $zipPath');
    }

    return size;
  }

  Future<BulkImportResult> importFromZip(
    String zipPath,
    BuildContext? uiContext, {
    List<String>? onlySourceIds,
  }) async {
    final sourceFilter = onlySourceIds != null
        ? '${onlySourceIds.length} requested sources'
        : 'all sources';
    logger.verbose(
      'Backup',
      'Starting zip import - $sourceFilter',
    );

    await BackupUtils.ensureStoragePermissions(ref);

    final tempDirPath = await fs.createTempDirectory('boorusama_import_');
    final restarts = <Future<void> Function()>[];

    try {
      final bytes = await fs.readBytes(zipPath);
      logger.verbose(
        'Backup',
        'Read ${bytes.length} bytes from zip file',
      );

      final archive = ZipDecoder().decodeBytes(bytes);
      logger.verbose(
        'Backup',
        'Decoded zip archive with ${archive.length} files',
      );

      for (final file in archive) {
        final filename = file.name;
        if (file.isFile) {
          final data = file.content as List<int>;
          final extractedPath = p.join(tempDirPath, filename);
          final extractedDir = p.dirname(extractedPath);
          await fs.createDirectory(extractedDir, recursive: true);
          await fs.writeBytes(extractedPath, Uint8List.fromList(data));
        }
      }
      logger.verbose('Backup', 'Extracted all files from archive');

      // Read manifest
      final manifestPath = p.join(tempDirPath, _manifestFileName);
      if (!fs.fileExistsSync(manifestPath)) {
        throw Exception(
          'Manifest file not found in zip: $_manifestFileName',
        );
      }

      final manifestContent = await fs.readString(manifestPath);
      final manifestJson = jsonDecode(manifestContent) as Map<String, dynamic>;
      final manifest = BulkBackupManifest.fromJson(manifestJson);

      logger.verbose(
        'Backup',
        'Loaded manifest with ${manifest.sources.length} sources',
      );

      // Determine sources to process
      final sourcesToProcess = onlySourceIds != null
          ? manifest.sources.where((id) => onlySourceIds.contains(id)).toList()
          : manifest.sources;

      logger.verbose(
        'Backup',
        'Processing ${sourcesToProcess.length} sources',
      );

      final imported = <String>[];
      final failed = <String>[];
      final skipped = <String>[];

      // Check for requested sources not in zip
      if (onlySourceIds != null) {
        final zipSourceIds = manifest.sources.toSet();
        final notInZip = onlySourceIds.where(
          (id) => !zipSourceIds.contains(id),
        );
        if (notInZip.isNotEmpty) {
          logger.warn(
            'Backup',
            '${notInZip.length} requested sources missing from ZIP',
          );
          failed.addAll(notInZip);
        }
      }

      final sourcesToImport = sourcesToProcess
          .map((id) => registry.getSource(id))
          .where((source) => source != null)
          .nonNulls
          .sorted((a, b) => a.priority.compareTo(b.priority));

      final prepared = <String, ImportPreparation>{};

      // Prepare every source before any source writes.
      for (final source in sourcesToImport) {
        final sourceId = source.id;
        logger.verbose('Backup', 'Processing source: $sourceId');

        try {
          final source = registry.getSource(sourceId);
          if (source == null) {
            logger.warn(
              'Backup',
              'Source not found in registry, skipping: $sourceId',
            );
            skipped.add(sourceId);
            continue;
          }

          final fileCapability = source.capabilities.file;
          if (fileCapability == null) {
            logger.warn(
              'Backup',
              'Source has no file capability, skipping: $sourceId',
            );
            skipped.add(sourceId);
            continue;
          }

          // Get exact filename from manifest
          final fileName = manifest.sourceFiles[sourceId];
          if (fileName == null) {
            logger.error(
              'Backup',
              'No filename found in manifest for source: $sourceId',
            );
            failed.add(sourceId);
            continue;
          }

          final sourceFilePath = p.join(tempDirPath, fileName);
          if (!fs.fileExistsSync(sourceFilePath)) {
            logger.error(
              'Backup',
              'Source file does not exist for source: $sourceId',
            );
            failed.add(sourceId);
            continue;
          }

          logger.verbose(
            'Backup',
            'Preparing import for source $sourceId',
          );
          final preparation = await fileCapability.prepareImport(
            sourceFilePath,
            uiContext != null && uiContext.mounted ? uiContext : null,
          );

          prepared[sourceId] = preparation;
        } on ImportCancelledException {
          rethrow;
        } catch (error, stackTrace) {
          logger.handledError(
            'Backup',
            'prepare_zip_source',
            error: error,
            stackTrace: stackTrace,
            outcome: 'source=$sourceId',
          );
          failed.add(sourceId);
        }
      }

      final topicsSource = registry.getSource(followingTopicsBackupSourceId);
      final feedSource = registry.getSource(topicFeedsBackupSourceId);
      final selectedIds = (onlySourceIds ?? sourcesToProcess).toSet();
      var profilesFailed =
          selectedIds.contains('profiles') && !prepared.containsKey('profiles');
      final approvals = profilesFailed
          ? <String, SearchBackupImportApproval>{}
          : await preflightSearchBackups(
              prepared: prepared,
              selectedIds: selectedIds,
              topicsSource: topicsSource is FollowingTopicsBackupSource
                  ? topicsSource
                  : null,
              feedSource: feedSource is TopicFeedsBackupSource
                  ? feedSource
                  : null,
              currentProfiles: () => ref.read(booruConfigRepoProvider).getAll(),
              context: uiContext != null && uiContext.mounted
                  ? uiContext
                  : null,
            );
      for (final entry in prepared.entries) {
        if (profilesFailed &&
            {
              followingTopicsBackupSourceId,
              topicFeedsBackupSourceId,
            }.contains(entry.key)) {
          failed.add(entry.key);
          continue;
        }
        try {
          await entry.value.executeImport(
            deferRestart: true,
            approval: approvals[entry.key],
          );
          imported.add(entry.key);
          if (entry.value.restartApp case final restart?) restarts.add(restart);
        } on ImportCancelledException {
          rethrow;
        } catch (error, stackTrace) {
          logger.handledError(
            'Backup',
            'apply_zip_source',
            error: error,
            stackTrace: stackTrace,
            outcome: 'source=${entry.key}',
          );
          failed.add(entry.key);
          if (entry.key == 'profiles') profilesFailed = true;
        }
      }

      logger.verbose(
        'Backup',
        'Import completed: ${imported.length} imported, ${failed.length} failed, ${skipped.length} skipped',
      );

      return BulkImportResult(
        success: imported.isNotEmpty,
        imported: imported,
        failed: failed,
        skipped: skipped,
      );
    } finally {
      // Cleanup temp directory
      try {
        await fs.deleteDirectory(tempDirPath, recursive: true);
        logger.verbose('Backup', 'Cleaned up temp directory');
      } catch (error, stackTrace) {
        logger.handledError(
          'Backup',
          'cleanup_zip_temp',
          error: error,
          stackTrace: stackTrace,
          level: LogLevel.warning,
        );
      }
      for (final restart in restarts) {
        await restart();
      }
    }
  }
}

typedef FileName = String;
