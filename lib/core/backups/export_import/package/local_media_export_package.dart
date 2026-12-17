import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../../foundation/filesystem.dart';
import '../../../local_media/local_media_library.dart';
import '../../../local_media/local_media_models.dart';
import '../import/import_progress.dart';
import '../models/export_selection.dart';
import '../models/import_action.dart';
import '../models/package_manifest.dart';
import 'bookmark_transfer_format.dart';
import 'export_package_exception.dart';
import 'export_package_limits.dart';
import 'export_package_writer.dart';
import 'package_zip_index.dart';
import 'stored_zip_writer.dart';

const _manifestPath = 'manifest.json';

int? estimateMediaOnlyExportBytes({
  required LocalMediaLibrary library,
  required String appVersion,
  required DateTime createdAt,
}) {
  final metadata = library.backupSizeMetadata;
  if (metadata == null) return null;
  final manifest = _packageManifest(
    ExportPackageBuild(
      exportId: '00000000-0000-0000-0000-000000000000',
      createdAt: createdAt.toUtc(),
      appVersion: appVersion,
      sources: const [],
    ),
    [_mediaManifest(metadata.databaseBytes, '0' * 64)],
  );
  return StoredZipWriter.estimateBytes(
    payloadBytes:
        metadata.mediaBytes +
        metadata.databaseBytes +
        utf8.encode(jsonEncode(manifest.toJson())).length,
    entryCount: metadata.entryCount + 2,
    nameBytes:
        metadata.mediaNameBytes +
        _manifestPath.length +
        localMediaBackupDatabasePath.length,
  );
}

ExportSourceManifest _mediaManifest(int size, String digest) =>
    ExportSourceManifest(
      id: localMediaBackupSourceId,
      schemaVersion: localMediaBackupSourceVersion,
      selection: const ExportNodeSelection.all(localMediaBackupSourceId),
      recommendedAction: ImportAction.merge,
      parts: [
        ExportPartManifest(
          path: localMediaBackupDatabasePath,
          sha256: digest,
          byteLength: size,
        ),
      ],
    );

ExportPackageManifest _packageManifest(
  ExportPackageBuild build,
  List<ExportSourceManifest> sources,
) => ExportPackageManifest(
  formatVersion: kLocalMediaExportPackageFormatVersion,
  exportId: build.exportId ?? const Uuid().v4().toLowerCase(),
  createdAt: build.createdAt,
  appVersion: build.appVersion,
  preset: build.preset,
  containsCredentials: build.containsCredentials,
  sources: sources,
);

/// The ordinary sources use the existing part producers. Local Media owns
/// its snapshot and streams each file from the library under the writer lock.
Future<void> writeLocalMediaExportPackage({
  required AppFileSystem fs,
  required ExportPackageBuild build,
  required LocalMediaLibrary library,
  required Future<void> Function(Uint8List) write,
  required void Function() checkCancelled,
  void Function(int completed, int total)? onProgress,
}) async {
  final staging = await fs.createTempDirectory('boorusama_export_parts_');
  try {
    final parts = <(String path, File file, int size)>[];
    final sources = <ExportSourceManifest>[];
    final seen = <String>{};
    for (final source in build.sources) {
      final generated = await source.prepareParts?.call(staging);
      final manifests = <ExportPartManifest>[];
      for (final (path, produce) in [
        for (final part in source.parts) (part.path, part.write),
        for (final path in generated ?? const <String>[]) (path, null),
      ]) {
        checkCancelled();
        if (!_safePartPath(path) ||
            path == _manifestPath ||
            path.startsWith(localMediaBackupPrefix) ||
            !seen.add(path)) {
          throw const FormatException('Invalid export part path');
        }
        final file = File(p.join(staging, path));
        if (produce != null) {
          await file.parent.create(recursive: true);
          await produce(file.path);
        }
        final size = await file.length();
        manifests.add(
          ExportPartManifest(
            path: path,
            sha256: (await sha256.bind(file.openRead()).first).toString(),
            byteLength: size,
          ),
        );
        parts.add((path, file, size));
      }
      sources.add(
        ExportSourceManifest(
          id: source.id,
          schemaVersion: source.schemaVersion,
          selection: source.selection,
          recommendedAction: source.recommendedAction,
          itemRecommendedActions: source.itemRecommendedActions,
          parts: manifests,
        ),
      );
    }

    await library.withBackupLock(() async {
      checkCancelled();
      if (library.backupDatabaseBytes > localMediaBackupMaxDatabase) {
        throw const ExportPackageLimitException(
          'Local Media snapshot is too large',
        );
      }
      final snapshot = File(p.join(staging, 'local-media-snapshot.db'));
      await library.snapshotForBackup(snapshot);
      final inventory = await runImportWorker(
        _BackupInventoryReader(snapshot).run,
      );
      for (final entry in inventory.entries) {
        checkCancelled();
        final file = library.backupMediaFile(entry);
        if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
                FileSystemEntityType.file ||
            await file.length() != entry.size) {
          throw const ExportPackageException('Local Media file is unavailable');
        }
      }
      final dbSize = await snapshot.length();
      sources.add(
        _mediaManifest(
          dbSize,
          (await sha256.bind(snapshot.openRead()).first).toString(),
        ),
      );
      final manifest = _packageManifest(build, sources);
      final manifestBytes = utf8.encode(jsonEncode(manifest.toJson()));
      const limits = ExportPackageLimits(separateBookmarkBudget: true);
      if (manifestBytes.length > limits.maxManifestBytes) {
        throw const ExportPackageLimitException('Export manifest is too large');
      }
      _ordinaryExportBytes(manifest, limits, manifestBytes.length);
      final total =
          inventory.bytes +
          dbSize +
          manifestBytes.length +
          parts.fold<int>(0, (sum, part) => sum + part.$3);
      var written = 0;
      final zip = StoredZipWriter((bytes) {
        checkCancelled();
        return write(bytes);
      });
      void progress(int count) {
        written += count;
        onProgress?.call(written, total);
      }

      await zip.add(
        _manifestPath,
        manifestBytes.length,
        Stream.value(manifestBytes),
        onBytes: progress,
      );
      await zip.add(
        localMediaBackupDatabasePath,
        dbSize,
        snapshot.openRead(),
        onBytes: progress,
      );
      for (final (path, file, size) in parts) {
        await zip.add(path, size, file.openRead(), onBytes: progress);
      }
      for (final entry in inventory.entries) {
        await zip.add(
          entry.archivePath,
          entry.size,
          library.backupMediaFile(entry).openRead(),
          onBytes: progress,
        );
      }
      await zip.finish();
    });
  } finally {
    await fs.deleteDirectory(staging, recursive: true);
  }
}

final class _BackupInventoryReader {
  const _BackupInventoryReader(this.snapshot);

  final File snapshot;

  Future<LocalMediaBackupInventory> run() async =>
      LocalMediaBackupInventory.read(snapshot);
}

final class StagedLocalMediaExport {
  const StagedLocalMediaExport({
    required this.archive,
    required this.database,
    required this.inventory,
    required this.entries,
  });

  final File archive;
  final File database;
  final LocalMediaBackupInventory inventory;
  final Map<String, PackageZipEntry> entries;

  Future<void> extract(
    LocalMediaBackupEntry media,
    File target, {
    void Function()? checkCancelled,
  }) async {
    final entry = entries[media.archivePath]!;
    final sha = _DigestSink();
    final md = _DigestSink();
    final shaInput = sha256.startChunkedConversion(sha);
    final mdInput = md5.startChunkedConversion(md);
    final header = BytesBuilder();
    final output = await target.open(mode: FileMode.writeOnly);
    try {
      await entry.extract(
        archive,
        (chunk) {
          if (header.length < 16) {
            header.add(chunk.take(16 - header.length).toList());
          }
          shaInput.add(chunk);
          mdInput.add(chunk);
          output.writeFromSync(chunk);
        },
        checkCancelled: () {
          checkCancelled?.call();
          _checkImportCancelled();
        },
      );
      shaInput.close();
      mdInput.close();
      if (sha.value != media.reference.sha256 ||
          md.value != media.md5 ||
          LocalMediaFormat.detect(header.takeBytes()) != media.format) {
        throw const ExportPackageException(
          'Local Media file failed verification',
        );
      }
      await output.flush();
    } finally {
      await output.close();
    }
  }
}

typedef StagedMediaPackage = ({
  ExportPackageManifest manifest,
  StagedLocalMediaExport media,
});

/// Returns null for ordinary archives, which keep using their existing reader.
Future<StagedMediaPackage?> stageLocalMediaExport(
  File archive,
  String staging,
  ExportPackageLimits limits,
) async {
  final input = await archive.open();
  PackageZipIndex index;
  Map<String, dynamic> decoded;
  try {
    try {
      index = PackageZipIndex.read(
        input,
        maxEntries:
            localMediaBackupMaxItems +
            limits.maxFileCount +
            bookmarkTransferPartCount +
            1,
        maxDirectoryBytes: 32 * 1024 * 1024,
      );
    } on ExportPackageLimitException {
      rethrow;
    } on ExportPackageException {
      // The ordinary reader accepts some ZIP layouts that the media reader
      // rejects. It independently validates the ZIP and only accepts v1.
      return null;
    } on FormatException {
      return null;
    }
    final entry = index.entries['manifest.json'];
    if (entry == null ||
        entry.size > limits.maxManifestBytes ||
        _unsafeRatio(entry, limits)) {
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await entry.extract(
      archive,
      bytes.add,
      checkCancelled: _checkImportCancelled,
    );
    final json = jsonDecode(utf8.decode(bytes.takeBytes()));
    if (json is! Map<String, dynamic> ||
        json['formatVersion'] != kLocalMediaExportPackageFormatVersion) {
      return null;
    }
    decoded = json;
  } finally {
    await input.close();
  }

  final headers = index.entries;
  final manifest = ExportPackageManifest.fromJson(
    decoded,
    allowLocalMedia: true,
  );
  final source = manifest.sources.singleWhere(
    (value) => value.id == localMediaBackupSourceId,
  );
  if ((source.schemaVersion != 1 &&
          source.schemaVersion != localMediaBackupSourceVersion) ||
      source.selection?.kind != ExportNodeSelectionKind.all ||
      source.parts.length != 1 ||
      source.parts.single.path != localMediaBackupDatabasePath ||
      source.parts.single.byteLength > localMediaBackupMaxDatabase) {
    throw const ExportPackageException('Unsupported Local Media source');
  }
  final parts = <String, ExportPartManifest>{};
  for (final item in manifest.sources) {
    for (final part in item.parts) {
      final header = headers[part.path];
      if (!_safePartPath(part.path) ||
          part.path == 'manifest.json' ||
          parts.containsKey(part.path) ||
          header == null ||
          header.size != part.byteLength ||
          _unsafeRatio(header, limits) ||
          (item.id != localMediaBackupSourceId &&
              part.path.startsWith(localMediaBackupPrefix))) {
        throw const ExportPackageException(
          'Archive parts do not match the manifest',
        );
      }
      parts[part.path] = part;
    }
  }

  final regularBytes = _ordinaryExportBytes(
    manifest,
    limits,
    headers['manifest.json']!.size,
  );
  final total = regularBytes + source.parts.single.byteLength;
  var extracted = 0;
  ImportProgress.current?.show(ImportProgressPhase.extracting, total: total);

  Future<File> copyPart(ExportPartManifest part) async {
    _checkImportCancelled();
    final file = File(p.join(staging, part.path));
    await file.parent.create(recursive: true);
    final output = await file.open(mode: FileMode.writeOnly);
    final digest = _DigestSink();
    final hash = sha256.startChunkedConversion(digest);
    try {
      await headers[part.path]!.extract(archive, (chunk) {
        hash.add(chunk);
        output.writeFromSync(chunk);
        extracted += chunk.length;
        ImportProgress.current?.show(
          ImportProgressPhase.extracting,
          completed: extracted,
          total: total,
        );
      }, checkCancelled: _checkImportCancelled);
      hash.close();
      if (digest.value != part.sha256) {
        throw const ExportPackageException('Part verification failed');
      }
    } finally {
      await output.close();
    }
    return file;
  }

  final database = await copyPart(source.parts.single);
  final inventory = LocalMediaBackupInventory.read(
    database,
    sourceVersion: source.schemaVersion,
  );
  final entries = <String, PackageZipEntry>{};
  for (final item in inventory.entries) {
    final entry = headers[item.archivePath];
    if (entry == null ||
        entry.size != item.size ||
        _unsafeRatio(entry, limits)) {
      throw const ExportPackageException(
        'Archive entries do not match the Local Media inventory',
      );
    }
    entries[item.archivePath] = entry;
  }
  if (headers.length != 1 + parts.length + entries.length) {
    throw const ExportPackageException('Unexpected archive entries');
  }
  for (final part in parts.values) {
    if (part.path != localMediaBackupDatabasePath) await copyPart(part);
  }
  return (
    manifest: manifest,
    media: StagedLocalMediaExport(
      archive: archive,
      database: database,
      inventory: inventory,
      entries: Map.unmodifiable(entries),
    ),
  );
}

bool _safePartPath(String path) =>
    isSafeExportPartPath(path) &&
    !path.contains('\u0000') &&
    !RegExp('^[A-Za-z]:').hasMatch(path);

bool _unsafeRatio(PackageZipEntry entry, ExportPackageLimits limits) =>
    entry.size > 0 &&
    (entry.compressed == 0 ||
        entry.size / entry.compressed > limits.maxExpansionRatio);

int _ordinaryExportBytes(
  ExportPackageManifest manifest,
  ExportPackageLimits limits,
  int manifestSize,
) {
  var generalBytes = manifestSize;
  var generalCount = 1;
  var bookmarkBytes = 0;
  var bookmarkCount = 0;
  for (final source in manifest.sources) {
    if (source.id == localMediaBackupSourceId) continue;
    final streamed =
        limits.separateBookmarkBudget && bookmarkTransferParts(source) != null;
    for (final part in source.parts) {
      if (streamed) {
        bookmarkBytes += part.byteLength;
        bookmarkCount++;
      } else {
        generalBytes += part.byteLength;
        generalCount++;
      }
      if (part.byteLength >
          (streamed ? bookmarkTransferPartBytes : limits.maxPartBytes)) {
        throw const ExportPackageLimitException('Archive part is too large');
      }
    }
  }
  if (generalCount > limits.maxFileCount ||
      generalBytes > limits.maxExpandedBytes ||
      bookmarkBytes > bookmarkTransferExpandedBytes ||
      bookmarkCount > bookmarkTransferPartCount) {
    throw const ExportPackageLimitException(
      'Archive exceeds ordinary source limits',
    );
  }
  return generalBytes + bookmarkBytes;
}

void _checkImportCancelled() {
  if (ImportProgress.current?.cancelled ?? false) {
    throw const ExportPackageException('Import cancelled');
  }
}

final class _DigestSink implements Sink<Digest> {
  String? value;

  @override
  void add(Digest data) => value = data.toString();

  @override
  void close() {}
}
