import 'package:boorusama/core/backups/export_import/export/export_save_service.dart';
import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('boorusama/export_save');
  late FilePickerPlatform original;
  late _Picker picker;
  setUp(() {
    original = FilePickerPlatform.instance;
    picker = _Picker();
    FilePickerPlatform.instance = picker;
  });
  tearDown(() {
    FilePickerPlatform.instance = original;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'saves to a granted document URI without reading export into memory',
    () async {
      MethodCall? request;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            request = call;
            return 'content://provider/document/export';
          });
      expect(
        await const AndroidExportSaveService().save('/cache/file.bsexport'),
        true,
      );
      expect(request?.method, 'saveToDirectory');
      expect(request?.arguments, {
        'source': '/cache/file.bsexport',
        'directory': 'content://provider/tree/folder',
      });
      expect(picker.options?.accessMode, AndroidSAFAccessMode.readWrite);
      expect(picker.options?.persistGrant, false);
    },
  );

  test('sends the chosen file name to the native SAF writer', () async {
    MethodCall? request;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          request = call;
          return 'content://provider/document/custom-export';
        });

    expect(
      await const AndroidExportSaveService().save(
        '/cache/file.bsexport',
        fileName: 'My bookmarks.bsexport',
      ),
      true,
    );
    expect(request?.method, 'saveToDirectory');
    expect(request?.arguments, {
      'source': '/cache/file.bsexport',
      'directory': 'content://provider/tree/folder',
      'fileName': 'My bookmarks.bsexport',
    });
  });

  test('invalid file names are rejected before opening the picker', () async {
    await expectLater(
      const AndroidExportSaveService().save(
        '/cache/file.bsexport',
        fileName: '../invalid.bsexport',
      ),
      throwsArgumentError,
    );
    expect(picker.options, isNull);
  });

  test('canceling folder selection does not request a write', () async {
    picker.path = null;
    var writes = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
          writes++;
          return 'content://provider/document/export';
        });
    expect(
      await const AndroidExportSaveService().save('/cache/file.bsexport'),
      false,
    );
    expect(writes, 0);
  });

  test(
    'native write errors propagate without reporting a successful save',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) => Future<Object?>.error(
              PlatformException(code: 'export_save_failed'),
            ),
          );
      await expectLater(
        const AndroidExportSaveService().save('/cache/file.bsexport'),
        throwsA(isA<PlatformException>()),
      );
    },
  );

  test(
    'stream returns the acknowledged ZIP bytes and published name',
    () async {
      final events = <String>[];
      final chunkSizes = <int>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            events.add(call.method);
            if (call.method == 'writeStreamingExport') {
              chunkSizes.add((call.arguments as Uint8List).length);
            }
            if (call.method == 'finishStreamingExport') {
              return {
                'fileName': 'library-2.bsexport',
                'folderName': 'Backups',
              };
            }
            return null;
          });

      const chunkSize = 256 * 1024;
      final receipt = await const AndroidExportSaveService().saveStream(
        fileName: 'library.bsexport',
        checkCancelled: () {},
        onFinalizing: () => events.add('finalizing'),
        produce: (write) async {
          await write(Uint8List(20));
          await write(Uint8List(22));
          await write(Uint8List(chunkSize + 7));
          await write(Uint8List(18));
        },
      );

      expect(receipt?.byteLength, chunkSize + 67);
      expect(receipt?.fileName, 'library-2.bsexport');
      expect(receipt?.folderName, 'Backups');
      expect(chunkSizes, [42, chunkSize, 7, 18]);
      expect(events, [
        'beginStreamingExport',
        for (final _ in chunkSizes) 'writeStreamingExport',
        'finalizing',
        'finishStreamingExport',
      ]);
    },
  );

  test('stream picker cancellation never stages an export', () async {
    picker.path = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
          fail('Unexpected streaming request: ${call.method}');
        });
    final receipt = await const AndroidExportSaveService().saveStream(
      fileName: 'library.bsexport',
      checkCancelled: () => fail('Cancellation checked after picker dismissal'),
      onFinalizing: () => fail('Export entered finalization'),
      produce: (_) async => fail('Export producer ran'),
    );
    expect(receipt, isNull);
  });

  for (final failure in [
    'cancel',
    'writeStreamingExport',
    'finishStreamingExport',
  ]) {
    test('stream aborts on $failure without a receipt', () async {
      final events = <String>[];
      var cancelled = false;
      final error = PlatformException(code: failure);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            events.add(call.method);
            if (call.method == failure) throw error;
            if (call.method == 'writeStreamingExport') {
              cancelled = failure == 'cancel';
            }
            return null;
          });
      await expectLater(
        const AndroidExportSaveService().saveStream(
          fileName: 'library.bsexport',
          checkCancelled: () {
            if (cancelled) throw error;
          },
          onFinalizing: () => events.add('finalizing'),
          produce: (write) => write(Uint8List(42)),
        ),
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', failure),
        ),
      );
      expect(events, [
        'beginStreamingExport',
        'writeStreamingExport',
        if (failure == 'finishStreamingExport') ...[
          'finalizing',
          'finishStreamingExport',
        ],
        'abortStreamingExport',
      ]);
    });
  }
}

class _Picker extends FilePickerPlatform {
  String? path = 'content://provider/tree/folder';
  AndroidSAFOptions? options;

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
  }) async {
    options = switch (androidOptions) {
      FilePickerAndroidOptions(:final safOptions) => safOptions,
      _ => null,
    };
    return path;
  }
}
