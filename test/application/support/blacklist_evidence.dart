import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void setUpBlacklistEvidence() {
  if (Platform.environment.containsKey('BOOKMARK_BLACKLIST_EVIDENCE')) {
    setUpAll(() async {
      final roboto = FontLoader('Roboto');
      for (final weight in ['Regular', 'Medium', 'Bold']) {
        roboto.addFont(
          File(
            '.fvm/flutter_sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      }
      await roboto.load();
      for (final (family, asset) in [
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        (
          'packages/material_symbols_icons/MaterialSymbolsOutlined',
          'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
        ),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
      }
    });
  }
}

Future<void> captureBlacklist(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  final dir = Platform.environment['BOOKMARK_BLACKLIST_EVIDENCE'];
  if (dir == null) return;
  await tester.runAsync(() async {
    final img =
        await (boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage();
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    img.dispose();
  });
}
