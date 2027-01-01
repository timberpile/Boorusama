import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _captureDirectory = String.fromEnvironment(
  'NATIVE_FAVORITE_SELECTION_CAPTURES',
);

Future<void> loadNativeFavoriteSelectionCaptureFonts(
  WidgetTester tester, {
  bool forLayout = false,
}) async {
  if (!forLayout && _captureDirectory.isEmpty) return;
  await tester.runAsync(() async {
    final font = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      const sdkFonts = '.fvm/flutter_sdk/bin/cache/artifacts/material_fonts';
      font.addFont(
        Future.value(
          ByteData.sublistView(
            File('$sdkFonts/Roboto-$weight.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await font.load();
    if (_captureDirectory.isEmpty) return;
    for (final (family, asset) in [
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      (
        'packages/material_symbols_icons/MaterialSymbolsOutlined',
        'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
      ),
    ]) {
      final icons = FontLoader(family)
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('build/unit_test_assets/$asset').readAsBytesSync(),
            ),
          ),
        );
      await icons.load();
    }
  });
}

Future<void> captureNativeFavoriteSelection(
  WidgetTester tester,
  String name,
) async {
  const directory = String.fromEnvironment(
    'NATIVE_FAVORITE_SELECTION_CAPTURES',
  );
  if (directory.isEmpty) return;
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & view.size);
    try {
      final bytes = (await image.toByteData(format: ImageByteFormat.png))!;
      File('$_captureDirectory/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
    } finally {
      image.dispose();
    }
  });
}
