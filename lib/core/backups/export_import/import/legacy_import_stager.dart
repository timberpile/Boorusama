import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../../../../foundation/filesystem.dart';
import '../../zip/types.dart';
import '../models/import_action.dart';
import '../models/package_manifest.dart';
import '../package/export_package_exception.dart';
import '../package/export_package_limits.dart';
import '../package/export_package_reader.dart';
import '../package/export_package_writer.dart';
import '../package/staged_export_package.dart';
import 'import_progress.dart';

final class LegacyImportSourceDescriptor {
  const LegacyImportSourceDescriptor({
    required this.id,
    required this.schemaVersion,
  });

  final String id;
  final int schemaVersion;
}

final class LegacyImportStager {
  const LegacyImportStager({
    required this.fs,
    required this.sources,
    this.allowLocalMedia = false,
    this.limits = const ExportPackageLimits(separateBookmarkBudget: true),
  });

  final AppFileSystem fs;
  final List<LegacyImportSourceDescriptor> sources;
  final ExportPackageLimits limits;
  final bool allowLocalMedia;

  Future<StagedExportPackage> stage(String path) async {
    final reader = ExportPackageReader(
      fs: fs,
      limits: limits,
      allowLocalMedia: allowLocalMedia,
    );
    try {
      return await reader.stage(path);
    } on ExportPackageException catch (error) {
      if (error is ExportPackageLimitException) rethrow;
      final extension = p.extension(path).toLowerCase();
      if (extension == '.bsexport' ||
          (ImportProgress.current?.cancelled ?? false)) {
        rethrow;
      }
      final converted = switch (extension) {
        '.zip' => await runImportWorker(
          _ConvertLegacyZip(path, sources, limits).run,
        ),
        _ => null,
      };
      if (converted == null) rethrow;
      try {
        return await reader.stage(converted.packagePath);
      } finally {
        await converted.dispose();
      }
    }
  }

  Future<_ConvertedLegacyPackage?> _convertZip(String path) async {
    InputFileStream? input;
    Archive? archive;
    String? extractionPath;
    try {
      input = InputFileStream(path);
      final decoder = ZipDecoder();
      archive = decoder.decodeStream(input);
      _validateHeaders(decoder);
      final manifestEntry = archive.find('manifest.json');
      if (manifestEntry == null ||
          !manifestEntry.isFile ||
          manifestEntry.size > limits.maxManifestBytes) {
        return null;
      }
      final manifestBytes = manifestEntry.readBytes();
      if (manifestBytes == null) return null;
      final manifestJson = jsonDecode(utf8.decode(manifestBytes));
      if (manifestJson is! Map<String, dynamic> ||
          manifestJson.containsKey('formatVersion') ||
          !manifestJson.containsKey('sourceFiles')) {
        return null;
      }
      final manifest = BulkBackupManifest.fromJson(manifestJson);
      final declaredPaths = manifest.sourceFiles.values.toSet();
      if (declaredPaths.length != manifest.sourceFiles.length) {
        throw const ExportPackageException(
          'Legacy backup repeats a source path',
        );
      }
      final archivePaths = decoder.directory.fileHeaders
          .map((header) => header.filename)
          .toSet();
      if (archivePaths.length != declaredPaths.length + 1 ||
          !archivePaths.contains('manifest.json') ||
          !archivePaths.containsAll(declaredPaths)) {
        throw const ExportPackageException(
          'Legacy archive entries do not match the manifest',
        );
      }

      final descriptors = {for (final source in sources) source.id: source};
      extractionPath = await fs.createTempDirectory('boorusama_legacy_');
      final payloads = <({LegacyImportSourceDescriptor source, String path})>[];
      final total = manifest.sourceFiles.entries
          .where((entry) => descriptors.containsKey(entry.key))
          .fold<int>(
            0,
            (sum, entry) => sum + (archive!.find(entry.value)?.size ?? 0),
          );
      var extracted = 0;
      final progress = ImportProgress.current;
      progress?.show(ImportProgressPhase.extracting, total: total);
      for (final entry in manifest.sourceFiles.entries) {
        final source = descriptors[entry.key];
        if (source == null) continue;
        final archiveFile = archive.find(entry.value);
        if (archiveFile == null || !archiveFile.isFile) {
          throw const ExportPackageException(
            'Legacy backup source is missing',
          );
        }
        final extension = p.extension(entry.value).toLowerCase();
        final outputPath = p.join(
          extractionPath,
          '${source.id}${extension == '.db' ? '.db' : '.json'}',
        );
        final output = OutputFileStream(outputPath);
        try {
          archiveFile.writeContent(output);
        } finally {
          await output.close();
        }
        extracted += archiveFile.size;
        progress?.show(
          ImportProgressPhase.extracting,
          completed: extracted,
          total: total,
        );
        payloads.add((source: source, path: outputPath));
      }
      if (payloads.isEmpty) {
        throw const ExportPackageException(
          'Legacy backup has no supported sources',
        );
      }
      progress?.show(ImportProgressPhase.preparing);
      final converted = await _writeConverted(
        createdAt: manifest.exportDate.toUtc(),
        appVersion: manifest.appVersion ?? 'legacy',
        payloads: payloads,
      );
      await fs.deleteDirectory(extractionPath, recursive: true);
      extractionPath = null;
      return converted;
    } on ExportPackageException {
      rethrow;
    } on FormatException catch (error) {
      throw ExportPackageException('Invalid legacy backup', cause: error);
    } catch (error) {
      throw ExportPackageException(
        'Unable to read legacy backup',
        cause: error,
      );
    } finally {
      if (archive != null) await archive.clear();
      if (input != null) await input.close();
      if (extractionPath != null && await fs.directoryExists(extractionPath)) {
        await fs.deleteDirectory(extractionPath, recursive: true);
      }
    }
  }

  Future<_ConvertedLegacyPackage> _writeConverted({
    required DateTime createdAt,
    required String appVersion,
    required List<({LegacyImportSourceDescriptor source, String path})>
    payloads,
  }) async {
    final directory = await fs.createTempDirectory('boorusama_converted_');
    try {
      final packagePath = await ExportPackageWriter(fs: fs).write(
        ExportPackageBuild(
          createdAt: createdAt,
          appVersion: appVersion,
          containsCredentials: payloads.any(
            (payload) => payload.source.id == 'profiles',
          ),
          sources: [
            for (final payload in payloads)
              ExportPackageSourceBuild(
                id: payload.source.id,
                schemaVersion: payload.source.schemaVersion,
                recommendedAction: ImportAction.replace,
                parts: [
                  ExportPackagePartBuild(
                    path:
                        'sources/${payload.source.id}/data${p.extension(payload.path).toLowerCase() == '.db' ? '.db' : '.json'}',
                    write: (outputPath) =>
                        fs.copyFile(payload.path, outputPath),
                  ),
                ],
              ),
          ],
        ),
        p.join(directory, 'converted'),
      );
      return _ConvertedLegacyPackage(
        packagePath: packagePath,
        directoryPath: directory,
        fs: fs,
      );
    } catch (_) {
      if (await fs.directoryExists(directory)) {
        await fs.deleteDirectory(directory, recursive: true);
      }
      rethrow;
    }
  }

  void _validateHeaders(ZipDecoder decoder) {
    final headers = decoder.directory.fileHeaders;
    if (headers.isEmpty || headers.length > limits.maxFileCount) {
      throw const ExportPackageException('Archive file count is invalid');
    }
    final paths = <String>{};
    var totalExpandedBytes = 0;
    for (final header in headers) {
      final path = header.filename;
      if (!isSafeExportPartPath(path) || !paths.add(path)) {
        throw ExportPackageException('Unsafe or repeated archive path: $path');
      }
      if ((header.generalPurposeBitFlag & 1) != 0) {
        throw const ExportPackageException(
          'Encrypted archives are unsupported',
        );
      }
      if (header.compressionMethod != 0 && header.compressionMethod != 8) {
        throw const ExportPackageException('Unsupported ZIP compression');
      }
      if (header.uncompressedSize < 0 ||
          header.uncompressedSize > limits.maxPartBytes) {
        throw const ExportPackageException('Archive entry is too large');
      }
      totalExpandedBytes += header.uncompressedSize;
      if (totalExpandedBytes > limits.maxExpandedBytes) {
        throw const ExportPackageException('Expanded archive is too large');
      }
      if (header.uncompressedSize > 0 &&
          (header.compressedSize == 0 ||
              header.uncompressedSize / header.compressedSize >
                  limits.maxExpansionRatio)) {
        throw const ExportPackageException('Archive expansion ratio is unsafe');
      }
    }
  }
}

final class _ConvertedLegacyPackage {
  const _ConvertedLegacyPackage({
    required this.packagePath,
    required this.directoryPath,
    required this.fs,
  });

  final String packagePath;
  final String directoryPath;
  final AppFileSystem fs;

  Future<void> dispose() async {
    if (await fs.directoryExists(directoryPath)) {
      await fs.deleteDirectory(directoryPath, recursive: true);
    }
  }
}

final class _ConvertLegacyZip {
  const _ConvertLegacyZip(this.path, this.sources, this.limits);

  final String path;
  final List<LegacyImportSourceDescriptor> sources;
  final ExportPackageLimits limits;

  Future<_ConvertedLegacyPackage?> run() => LegacyImportStager(
    fs: const IoFileSystem(),
    sources: sources,
    limits: limits,
  )._convertZip(path);
}
