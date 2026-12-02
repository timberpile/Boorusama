import 'dart:convert';

import '../../../../foundation/clipboard.dart';
import '../../../../foundation/filesystem.dart';

const kExportClipboardPrefix = 'BOORUSAMA-EXPORT:1\n';
const kExportClipboardMaxEncodedBytes = 1024 * 1024;

abstract interface class ExportClipboardPort {
  Future<void> write(String value, {required bool sensitive});
  Future<bool> containsExport();
  Future<String?> read();
}

final class AppExportClipboardPort implements ExportClipboardPort {
  const AppExportClipboardPort();

  @override
  Future<bool> containsExport() => AppClipboard.containsExport();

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

  Future<bool> detect() => clipboard.containsExport();

  Future<ClipboardExportFile> importToTemporaryFile() async {
    final value = await clipboard.read();
    if (value == null || !value.startsWith(kExportClipboardPrefix)) {
      throw const FormatException('Clipboard does not contain an export');
    }
    final encoded = value.substring(kExportClipboardPrefix.length).trim();
    if (encoded.length + kExportClipboardPrefix.length >
        kExportClipboardMaxEncodedBytes) {
      throw const FormatException('Clipboard export is too large');
    }
    final bytes = base64Decode(encoded);
    final directory = await fs.createTempDirectory('boorusama_clipboard_');
    final path = '$directory/clipboard.bsexport';
    await fs.writeBytes(path, bytes);
    return ClipboardExportFile(path: path, directoryPath: directory, fs: fs);
  }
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
