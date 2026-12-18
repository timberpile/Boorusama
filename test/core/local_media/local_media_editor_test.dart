import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:boorusama/boorus/danbooru/tags/edit/src/tag_edit_page.dart';
import 'package:boorusama/core/local_media/local_media_actions.dart';
import 'package:boorusama/core/local_media/local_media_library.dart';
import 'package:boorusama/core/local_media/local_media_models.dart';
import 'package:boorusama/core/local_media/local_media_providers.dart';
import 'package:boorusama/core/local_media/local_media_tags.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/search/search/src/views/simple_tag_search_view.dart';
import 'package:boorusama/core/tags/autocompletes/providers.dart';
import 'package:boorusama/core/tags/autocompletes/types.dart';
import 'package:boorusama/core/tags/categories/types.dart';
import 'package:boorusama/core/tags/tag/types.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

import '../../application/support/headless_app_harness.dart';
import '../posts/details/progressive_image_test_utils.dart' show lowerPng;

const _captureDirectory = String.fromEnvironment('EDITOR_CAPTURE');

void main() {
  setUpAll(() async {
    // Use real Android text metrics for the compact editor and search field.
    final config = File('.dart_tool/package_config.json');
    final json =
        jsonDecode(await config.readAsString()) as Map<String, dynamic>;
    final flutter = (json['packages'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((p) => p['name'] == 'flutter');
    final sdk = config.absolute.uri
        .resolve('${flutter['rootUri']}/')
        .resolve('../../');
    for (final (family, file) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(
            File.fromUri(
              sdk.resolve('bin/cache/artifacts/material_fonts/$file'),
            ).readAsBytes().then(ByteData.sublistView),
          ))
          .load();
    }
    await (FontLoader('packages/material_symbols_icons/MaterialSymbolsOutlined')
          ..addFont(
            rootBundle.load(
              'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
            ),
          ))
        .load();
  });
  for (final (width, scale) in [(320.0, 2.0), (960.0, 1.0)]) {
    testWidgets('Metadata save preserves pending enrichment at ${width}dp', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final directory = Directory.systemTemp.createTempSync('metadata-edit');
      addTearDown(() => directory.deleteSync(recursive: true));
      final library = (await tester.runAsync(() async {
        final library = await LocalMediaLibrary.open(directory);
        await library.import(
          Stream.value(lowerPng),
          inspect: (_, _) async => (width: 1, height: 1, durationMs: null),
          cancellation: LocalMediaCancellation(),
          budget: LocalMediaImportBudget(),
        );
        return library;
      }))!;
      addTearDown(library.close);
      final item = library.list().single;
      final key = GlobalKey();
      final harness = await HeadlessAppHarness.mount(
        tester,
        phone: TestPhone(
          name: 'editor',
          size: Size(width, 720),
          keyboardHeight: 260,
        ),
        appWrapper: (app) => RepaintBoundary(key: key, child: app),
        additionalOverrides: [
          localMediaLibraryProvider.overrideWith((_) => library),
          autocompleteRepoProvider(localMediaTagAuth).overrideWithValue(
            AutocompleteRepositoryBuilder(
              autocomplete: (_) async => const [
                AutocompleteData(
                  label: 'miku',
                  value: 'miku',
                  type: AutocompleteData.tag,
                  category: '4',
                ),
              ],
            ),
          ),
        ],
      );
      final browse = find.text('Browse');
      await harness.pumpUntilFound(tester, browse);
      final route = editLocalMedia(
        tester.element(browse),
        () async => library,
        item,
        (names) async {
          expect(names, {'miku'});
          // Finish the background lookup while Save resolves the new tag.
          await library.applyEnrichment(
            item,
            () => (
              tags: [(name: 'new_artist', category: 'artist')],
              rating: Rating.sensitive,
              source: 'source',
              matches: {},
            ),
          );
          return [Tag.noCount(name: 'miku', category: TagCategory.character())];
        },
      );
      final editor = find.byType(PostTagEditEditor);
      await harness.pumpUntilFound(tester, editor);
      await harness.settle(tester);
      await tester.tap(find.text('Search').hitTestable());
      final input = find.descendant(
        of: find.byType(SimpleTagSearchView),
        matching: find.byType(EditableText),
      );
      await harness.pumpUntilFound(tester, input);
      await tester.enterText(input, 'miku');
      final suggestion = find.byKey(const ValueKey('miku')).hitTestable();
      await harness.pumpUntilFound(tester, suggestion);
      await harness.settle(tester);
      expect(harness.keyboard.isShown, isTrue);
      expect(
        tester.getBottomLeft(suggestion).dy,
        lessThanOrEqualTo(harness.keyboard.visibleArea.bottom),
      );
      await _capture(tester, key, 'search-$width');
      await tester.tap(suggestion);
      await harness.settle(tester);
      expect(harness.keyboard.isShown, isFalse);
      await _capture(tester, key, 'editor-$width');
      final save = find.byTooltip('Save').hitTestable();
      await tester.runAsync(() async {
        final saved = library.changes.firstWhere(
          (_) => library.find(item.reference)!.metadataRevision == 1,
        );
        await tester.tap(save);
        await saved.timeout(const Duration(seconds: 10));
      });
      await harness.pumpUntilComplete(tester, route);
      expect(editor, findsNothing);
      final updated = library.find(item.reference)!;
      expect(updated.rating, Rating.sensitive);
      expect(updated.tags, [
        (name: 'miku', category: 'character'),
        (name: 'new_artist', category: 'artist'),
      ]);
      expect(updated.source, 'source');
    });
  }
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  if (_captureDirectory.isEmpty) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$_captureDirectory/$name.png')
          .writeAsBytes(png.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
