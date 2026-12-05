import 'dart:async';
import 'dart:io';

// Project imports:
import '../../../../foundation/filesystem.dart';
import '../models/package_manifest.dart';
import 'local_media_export_package.dart';

final class StagedExportPackage {
  StagedExportPackage({
    required this.manifest,
    required this.directoryPath,
    required AppFileSystem fs,
    this.localMedia,
  }) : _fs = fs;

  final ExportPackageManifest manifest;
  final String directoryPath;
  final AppFileSystem _fs;
  final StagedLocalMediaExport? localMedia;
  Future<void> Function()? _disposeInput;

  bool retainInput(Future<void> Function() dispose) {
    if (_disposed) return false;
    _disposeInput = dispose;
    return true;
  }

  var _disposed = false;
  var _readers = 0;
  Completer<void>? _readersFinished;

  String pathFor(String relativePath) {
    if (!isSafeExportPartPath(relativePath)) {
      throw ArgumentError.value(relativePath, 'relativePath');
    }
    return '$directoryPath/$relativePath';
  }

  Future<T> read<T>(Future<T> Function() operation) async {
    if (_disposed) throw StateError('The staged export has been disposed');
    _readers++;
    try {
      return await operation();
    } finally {
      if (--_readers == 0) _readersFinished?.complete();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (_readers != 0) await (_readersFinished = Completer<void>()).future;
    try {
      if (await _fs.directoryExists(directoryPath)) {
        await _fs.deleteDirectory(directoryPath, recursive: true);
      }
    } on PathNotFoundException {
      if (await _fs.directoryExists(directoryPath)) rethrow;
    } finally {
      await _disposeInput?.call();
    }
  }
}
