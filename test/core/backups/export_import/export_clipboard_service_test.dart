import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:boorusama/core/backups/export_import/clipboard/export_clipboard_service.dart';
import 'package:boorusama/foundation/filesystem.dart';

void main() {
  late Directory directory;
  late _RecordingFileSystem fs;
  late _MemoryClipboard clipboard;
  late ExportClipboardService service;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('export_clipboard_');
    fs = _RecordingFileSystem();
    clipboard = _MemoryClipboard();
    service = ExportClipboardService(fs: fs, clipboard: clipboard);
  });
  tearDown(() => directory.delete(recursive: true));

  test('clipboard Base64 round trips the exact bsexport bytes', () async {
    final source = '${directory.path}/source.bsexport';
    await fs.writeBytes(source, Uint8List.fromList([0, 1, 2, 250, 255]));

    expect(
      await service.copy(
        source,
        containsCredentials: false,
        confirmSensitiveCopy: () async => fail('Unexpected confirmation'),
      ),
      ExportClipboardCopyResult.copied,
    );
    final restored = await service.importToTemporaryFile();

    expect(await fs.readBytes(restored.path), await fs.readBytes(source));
    expect(clipboard.value, startsWith(kExportClipboardPrefix));
    expect(clipboard.sensitive, isFalse);
    await restored.dispose();
    expect(await fs.directoryExists(restored.directoryPath), isFalse);
  });

  test(
    'detection checks metadata without reading the clipboard payload',
    () async {
      clipboard.detected = true;

      expect(await service.detect(), isTrue);
      expect(clipboard.readCount, 0);
    },
  );

  test(
    'sensitive copy confirms every time before reading or writing',
    () async {
      final source = '${directory.path}/source.bsexport';
      await fs.writeBytes(source, Uint8List.fromList([0, 1, 2]));
      clipboard.value = 'previous clip';

      expect(
        await service.copy(
          source,
          containsCredentials: true,
          confirmSensitiveCopy: () async {
            expect(fs.payloadReads, 0);
            expect(clipboard.value, 'previous clip');
            return true;
          },
        ),
        ExportClipboardCopyResult.copied,
      );
      expect(fs.payloadReads, 1);
      expect(clipboard.sensitive, isTrue);
      expect(clipboard.value, '${kExportClipboardPrefix}AAEC');

      clipboard.value = 'new clip';
      expect(
        await service.copy(
          source,
          containsCredentials: true,
          confirmSensitiveCopy: () async => false,
        ),
        ExportClipboardCopyResult.cancelled,
      );
      expect(fs.payloadReads, 1);
      expect(clipboard.value, 'new clip');
    },
  );

  for (final sensitive in [false, true]) {
    test(
      'preserves the encoded size boundary with sensitive=$sensitive',
      () async {
        final source = '${directory.path}/boundary.bsexport';
        const maxBytes =
            ((kExportClipboardMaxEncodedBytes -
                    kExportClipboardPrefix.length) ~/
                4) *
            3;
        await fs.writeBytes(source, Uint8List(maxBytes));
        expect(await service.canCopy(source), isTrue);
        expect(
          await service.copy(
            source,
            containsCredentials: sensitive,
            confirmSensitiveCopy: () async => true,
          ),
          ExportClipboardCopyResult.copied,
        );
        final previous = clipboard.value;
        expect(
          previous!.length,
          maxBytes ~/ 3 * 4 + kExportClipboardPrefix.length,
        );

        await fs.writeBytes(source, Uint8List(maxBytes + 1));
        expect(await service.canCopy(source), isFalse);
        expect(
          await service.copy(
            source,
            containsCredentials: sensitive,
            confirmSensitiveCopy: () async => fail('Unexpected confirmation'),
          ),
          ExportClipboardCopyResult.tooLarge,
        );
        expect(clipboard.value, previous);
        expect(fs.payloadReads, 1);
      },
    );
  }

  test('copy rechecks size if the file grows during confirmation', () async {
    final source = '${directory.path}/source.bsexport';
    await fs.writeBytes(source, Uint8List(3));
    expect(
      await service.copy(
        source,
        containsCredentials: true,
        confirmSensitiveCopy: () async {
          await fs.writeBytes(source, Uint8List(800000));
          return true;
        },
      ),
      ExportClipboardCopyResult.tooLarge,
    );
    expect(clipboard.value, isNull);
  });

  test('a missing export produces a safe failure result', () async {
    expect(
      await service.copy(
        '${directory.path}/missing.bsexport',
        containsCredentials: true,
        confirmSensitiveCopy: () async => fail('Unexpected confirmation'),
      ),
      ExportClipboardCopyResult.failed,
    );
    expect(clipboard.value, isNull);
  });
}

final class _RecordingFileSystem extends IoFileSystem {
  var payloadReads = 0;

  @override
  Future<Uint8List> readBytes(String path) {
    payloadReads++;
    return super.readBytes(path);
  }
}

final class _MemoryClipboard implements ExportClipboardPort {
  String? value;
  var detected = false;
  var readCount = 0;
  bool? sensitive;

  @override
  Future<bool> containsExport() async => detected;

  @override
  Future<String?> read() async {
    readCount++;
    return value;
  }

  @override
  Future<void> write(String value, {required bool sensitive}) async {
    this.value = value;
    this.sensitive = sensitive;
    detected = true;
  }
}
