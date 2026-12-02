import 'dart:convert';
import 'dart:typed_data';

import '../../../../foundation/clipboard.dart';
import '../../../../foundation/filesystem.dart';

const _exportClipboardHeader = 'BOORUSAMA-EXPORT:1';
const kExportClipboardPrefix = '$_exportClipboardHeader\n';
const _exportClipboardCrLfPrefix = '$_exportClipboardHeader\r\n';
const kExportClipboardMaxEncodedBytes = 1024 * 1024;

abstract interface class ExportClipboardPort {
  Future<void> write(String value, {required bool sensitive});
  Future<String?> read();
}

final class AppExportClipboardPort implements ExportClipboardPort {
  const AppExportClipboardPort();

  @override
  Future<String?> read() => AppClipboard.pasteExport();

  @override
  Future<void> write(String value, {required bool sensitive}) =>
      AppClipboard.copyExport(value, sensitive: sensitive);
}

enum ExportClipboardCopyResult { copied, cancelled, tooLarge, failed }

final class ExportClipboardService {
  const ExportClipboardService({required this.fs, required this.clipboard});

  final AppFileSystem fs;
  final ExportClipboardPort clipboard;

  Future<bool> canCopy(String packagePath) async =>
      _fitsClipboard(await fs.fileSize(packagePath));

  Future<ExportClipboardCopyResult> copy(
    String packagePath, {
    required bool containsCredentials,
    required Future<bool> Function() confirmSensitiveCopy,
    bool Function()? canWrite,
  }) async {
    try {
      if (!await canCopy(packagePath)) {
        return ExportClipboardCopyResult.tooLarge;
      }
      if (containsCredentials && !await confirmSensitiveCopy()) {
        return ExportClipboardCopyResult.cancelled;
      }
      final bytes = await fs.readBytes(packagePath);
      if (!_fitsClipboard(bytes.length)) {
        return ExportClipboardCopyResult.tooLarge;
      }
      if (canWrite?.call() == false) {
        return ExportClipboardCopyResult.cancelled;
      }
      await clipboard.write(
        '$kExportClipboardPrefix${base64Encode(bytes)}',
        sensitive: containsCredentials,
      );
      return ExportClipboardCopyResult.copied;
    } catch (_) {
      // Clipboard exceptions can contain the attempted payload.
      return ExportClipboardCopyResult.failed;
    }
  }

  bool _fitsClipboard(int bytes) =>
      ((bytes + 2) ~/ 3) * 4 + kExportClipboardPrefix.length <=
      kExportClipboardMaxEncodedBytes;

  Future<String?> readText() => clipboard.read();

  Future<ClipboardExportFile> importTextToTemporaryFile(String text) async {
    final trimmed = text.trimLeft();
    final prefixLength = switch (trimmed) {
      _ when trimmed.startsWith(kExportClipboardPrefix) =>
        kExportClipboardPrefix.length,
      _ when trimmed.startsWith(_exportClipboardCrLfPrefix) =>
        _exportClipboardCrLfPrefix.length,
      _ => 0,
    };
    if (prefixLength == 0 && trimmed.startsWith('BOORUSAMA-EXPORT')) {
      throw ExportTextError.unsupportedVersion;
    }
    final encoded = trimmed.substring(prefixLength).trim();
    final encodedLength =
        encoded.length +
        (prefixLength == 0 ? 0 : kExportClipboardPrefix.length);
    if (encodedLength > kExportClipboardMaxEncodedBytes) {
      throw ExportTextError.tooLarge;
    }
    if (encoded.isEmpty) throw ExportTextError.empty;
    // Dart's decoder also accepts URI escapes, which are outside Base64.
    if (encoded.contains('%')) throw ExportTextError.invalidBase64;

    final Uint8List bytes;
    try {
      bytes = base64Decode(encoded);
    } on FormatException {
      throw ExportTextError.invalidBase64;
    }
    final directory = await fs.createTempDirectory('boorusama_clipboard_');
    final path = '$directory/clipboard.bsexport';
    final package = ClipboardExportFile(
      path: path,
      directoryPath: directory,
      fs: fs,
    );
    try {
      await fs.writeBytes(path, bytes);
      return package;
    } catch (_) {
      await package.dispose();
      rethrow;
    }
  }
}

enum ExportTextError implements Exception {
  empty,
  tooLarge,
  unsupportedVersion,
  invalidBase64,
}

final class ClipboardExportFile {
  const ClipboardExportFile({
    required this.path,
    required this.directoryPath,
    required this.fs,
  });

  final String path;
  final String directoryPath;
  final AppFileSystem fs;

  Future<void> dispose() async {
    if (await fs.directoryExists(directoryPath)) {
      await fs.deleteDirectory(directoryPath, recursive: true);
    }
  }
}
