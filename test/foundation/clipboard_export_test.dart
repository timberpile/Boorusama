import 'package:boorusama/foundation/clipboard.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.timberpile.boorusama/export_clipboard');
  const value = 'BOORUSAMA-EXPORT:1\nAAEC';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'native writes carry the existing MIME and UTI with sensitivity',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await AppClipboard.copyExport(value, sensitive: true);
      await AppClipboard.copyExport(value, sensitive: false);

      expect(calls.map((call) => call.method), ['writeExport', 'writeExport']);
      expect(calls.map((call) => call.arguments), [
        for (final sensitive in [true, false])
          {
            'mimeType': AppClipboard.exportMimeType,
            'uti': AppClipboard.exportUti,
            'text': value,
            'sensitive': sensitive,
          },
      ]);
    },
  );

  test(
    'Android without the handler uses plain text only for ordinary copy',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final writes = <Object?>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') writes.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await expectLater(
        AppClipboard.copyExport(value, sensitive: true),
        throwsA(isA<MissingPluginException>()),
      );
      expect(writes, isEmpty);
      await AppClipboard.copyExport(value, sensitive: false);
      expect(writes, [
        {'text': value},
      ]);
    },
  );
}
