import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/foundation/loggers.dart';

// ignore_for_file: avoid_slow_async_io
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/content/content_access.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/posts/links/boorusama_post_link.dart';
import 'package:boorusama/core/posts/shares/src/gif_editor_page.dart';
import 'package:boorusama/core/local_media/local_media_library.dart';
import 'package:boorusama/core/local_media/local_media_providers.dart';
import 'package:boorusama/core/posts/image_text_editor/caption_stage.dart';
import 'package:boorusama/core/ddos/handler/providers.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/downloads/urls/providers.dart';
import 'package:boorusama/core/posts/details/providers.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/shares/src/gif_export_contract.dart';
import 'package:boorusama/core/posts/shares/src/gif_save_service.dart';
import 'package:boorusama/core/posts/shares/src/gif_loop_video_preview.dart';
import 'package:boorusama/core/posts/shares/src/gif_trim_navigator.dart';
import 'package:boorusama/core/posts/shares/src/gif_ffmpeg_runner.dart';
import 'package:boorusama/core/posts/shares/src/gif_output_inspection.dart';
import 'package:boorusama/core/posts/shares/src/share_action_adapter.dart';
import 'package:boorusama/core/posts/shares/src/share_payloads.dart';
import 'package:boorusama/core/posts/shares/src/unified_post_share_sheet.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, MethodCall, MethodChannel;
import 'package:i18n/src/gen/strings.g.dart'
    show TranslationProvider, AppLocale, LocaleSettings;
import 'package:image/image.dart' as image;
import 'package:kurumi/kurumi.dart';
import 'package:mocktail/mocktail.dart';
import 'package:oktoast/oktoast.dart';
import 'package:share_plus/share_plus.dart';

import '../../../bulk_downloads/common.dart';

class _FileSystem extends Mock implements AppFileSystem {}

class _Cache extends Mock implements ImageCacheManager {}

const _auth = BooruConfigAuth(
  booruId: 1,
  booruIdHint: 1,
  url: 'https://site.test',
  apiKey: null,
  login: null,
  passHash: null,
  proxySettings: null,
  networkSettings: null,
);
const _viewer = BooruConfigViewer(
  imageDetaisQuality: null,
  videoQuality: null,
  viewerNotesFetchBehavior: null,
  settings: null,
);

void main() {
  const backgroundChannel = MethodChannel('boorusama/gif_background');
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(backgroundChannel, (_) async => null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(backgroundChannel, null);
  });
  testWidgets('GIF action is absent for images and unsupported platforms', (
    tester,
  ) async {
    await _open(tester, post: dummyPost(), backend: _Encoder());
    expect(find.byKey(const ValueKey('create-gif')), findsNothing);
    await _open(tester, post: _video, backend: null);
    expect(find.byKey(const ValueKey('create-gif')), findsNothing);
  });

  for (final locale in [AppLocale.enUs, AppLocale.deDe]) {
    testWidgets(
      'GIF matches the Video row with a single generate action (${locale.languageCode})',
      (tester) async {
        await tester.runAsync(() => LocaleSettings.setLocale(locale));
        addTearDown(() => LocaleSettings.setLocale(AppLocale.enUs));
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        tester.view.viewInsets = const FakeViewPadding(bottom: 200);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final root = await tester.runAsync(
          () => Directory.systemTemp.createTemp('gif-payload-row-'),
        );
        addTearDown(() => root!.delete(recursive: true));
        await _open(
          tester,
          post: _video,
          root: root,
          backend: _Encoder(),
          textScale: 2,
        );
        final gif = find.byKey(const ValueKey('gif-share-payload'));
        final video = find.byKey(const ValueKey(SharePayloadId.video));
        expect(
          find.descendant(of: gif, matching: find.text('GIF')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: gif,
            matching: find.byIcon(Icons.gif_box_outlined),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: gif, matching: find.byIcon(Icons.auto_fix_high)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: gif, matching: find.byType(IconButton)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: video, matching: find.byType(IconButton)),
          findsNWidgets(2),
        );
        final gifMaterial = tester.widget<Material>(
          find.descendant(of: gif, matching: find.byType(Material)).first,
        );
        final videoMaterial = tester.widget<Material>(
          find.descendant(of: video, matching: find.byType(Material)).first,
        );
        expect(gifMaterial.color, videoMaterial.color);
        expect(gifMaterial.borderRadius, videoMaterial.borderRadius);
        expect(tester.getRect(gif).width, tester.getRect(video).width);
        expect(tester.getRect(gif).top, greaterThan(tester.getRect(video).top));
        final generate = find.byKey(const ValueKey('create-gif'));
        expect(
          tester.getRect(generate).right,
          tester
              .getRect(
                find
                    .descendant(of: video, matching: find.byType(IconButton))
                    .last,
              )
              .right,
        );
        expect(generate.hitTestable(), findsOneWidget);
        expect(
          tester.widget<IconButton>(generate).tooltip,
          locale == AppLocale.enUs ? 'Create GIF' : 'GIF erstellen',
        );
        expect(tester.takeException(), isNull);
        await tester.runAsync(() => tester.tap(generate));
        await _driveUntil(
          tester,
          () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
        );
        await tester.runAsync(() => tester.pageBack());
        await tester.pumpAndSettle();
        await _driveUntil(
          tester,
          () => Directory('${root!.path}/boorusama-share').listSync().isEmpty,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'GIF creation shares the output once and cleans temporary files',
    (
      tester,
    ) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('gif-sheet-'),
      );
      addTearDown(() => root!.delete(recursive: true));
      final files = <String>[];
      final library = (await tester.runAsync(
        () => LocalMediaLibrary.open(root!),
      ))!;
      addTearDown(library.close);
      final encoder = _Encoder();
      await _open(
        tester,
        post: _video,
        backend: encoder,
        root: root,
        library: library,
        adapter: ShareActionAdapter((params) async {
          expect(params.files!.single.mimeType, 'image/gif');
          files.add(params.files!.single.path);
          expect(await File(files.single).exists(), isTrue);
          return const ShareResult('', ShareResultStatus.success);
        }),
      );
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('create-gif')));
      });
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
      );
      expect(encoder.calls, 0);
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('gif-convert'))),
      );
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-share')).evaluate().isNotEmpty,
      );
      final edit = find.byKey(const ValueKey('gif-remix'));
      final save = find.byKey(const ValueKey('gif-save-local'));
      await tester.ensureVisible(edit);
      await tester.pump();
      await tester.runAsync(() => tester.tap(edit.hitTestable()));
      await _driveUntil(
        tester,
        () => find.byType(CaptionStage).evaluate().isNotEmpty,
      );
      expect(library.list(), isEmpty);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await _driveUntil(
        tester,
        () => tester.widget<OutlinedButton>(save).onPressed != null,
        advance: const Duration(milliseconds: 50),
      );
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.runAsync(() => tester.tap(save.hitTestable()));
      await _driveUntil(
        tester,
        () => library.list().isNotEmpty && _canOpenLocal(tester),
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.byKey(const ValueKey('kurumi-success-toast')),
        findsOneWidget,
      );
      dismissAllToast();
      await tester.pump(const Duration(milliseconds: 350));
      final share = find.byKey(const ValueKey('gif-share'));
      await tester.ensureVisible(share);
      await tester.pump();
      await tester.runAsync(() => tester.tap(share.hitTestable()));
      await _driveUntil(tester, () => files.isNotEmpty);
      await tester.runAsync(() async {
        final saved = await library.resolve(library.list().single.reference);
        expect(
          await saved!.readAsBytes(),
          orderedEquals(await File(files.single).readAsBytes()),
        );
      });
      await tester.runAsync(() async {
        await tester.pageBack();
      });
      await tester.pumpAndSettle();
      await _driveUntil(
        tester,
        () =>
            tester
                .widget<IconButton>(find.byKey(const ValueKey('create-gif')))
                .onPressed !=
            null,
      );
      await _driveUntil(
        tester,
        () => Directory('${root!.path}/boorusama-share').listSync().isEmpty,
      );
      expect(encoder.calls, 1);
      expect(files, hasLength(1));
      expect(encoder.calls, 1);
      expect(
        find.text(
          'Could not create a GIF from this video. You can still share the video.',
        ),
        findsNothing,
      );
      expect(
        await tester.runAsync(
          () => Directory('${root!.path}/boorusama-share').list().toList(),
        ),
        isEmpty,
      );
      expect(find.byTooltip('Share Video'), findsOneWidget);
    },
  );

  for (final stage in [
    'download',
    'filtered download',
    'filtered before tap',
    'wrong site',
    'inspection',
    'inspection cancelled',
    'inspection disposed',
    'inspection invalid',
    'partial',
    'short',
    'preview',
    'trim',
    'conversion',
    'result',
  ]) {
    testWidgets('Share GIF access boundary at $stage', (
      tester,
    ) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('gif-share-revoke-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final gate = Completer<void>();
      final encoder = _Encoder(
        conversionGate: stage == 'conversion' ? gate.future : null,
        inspectionGate: stage.startsWith('inspection') ? gate.future : null,
        inspectError: stage == 'inspection invalid'
            ? const GifConversionException(GifConversionFailure.incomplete)
            : null,
      );
      final download = _Download(
        stage: stage,
        gate: stage == 'filtered download' ? gate.future : null,
      );
      final library = (await tester.runAsync(
        () => LocalMediaLibrary.open(root),
      ))!;
      addTearDown(library.close);
      final shared = <Uint8List>[];
      final access = ContentAccessContext.profile(
        config: BooruConfig.fromJson({
          ...BooruConfig.empty.toJson(),
          'id': '11111111-1111-4111-8111-111111111111',
          'booruId': _auth.booruId,
          'booruIdHint': _auth.booruIdHint,
          'url': 'http://site.test',
        }),
        authEpoch: 1,
        policyEpoch: 1,
      );
      final auth = access.config!.auth;
      final post = Post(
        origin: PostOrigin.fromSource(
          booruType: auth.booruType,
          booruId: auth.booruId,
          source: stage == 'wrong site' ? 'https://other.test' : auth.url,
        ),
        core: _video.core,
        booruData: _video.booruData,
      );
      await _open(
        tester,
        post: post,
        root: root,
        backend: encoder,
        access: access,
        download: download,
        library: library,
        adapter: ShareActionAdapter((params) async {
          shared.add(await File(params.files!.single.path).readAsBytes());
          return const ShareResult('', ShareResultStatus.success);
        }),
      );
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(UnifiedPostShareSheet)),
      );
      if (stage == 'wrong site' || stage == 'filtered before tap') {
        scope.read(_visibility.notifier).state = const AsyncData(false);
        await tester.pump();
        expect(find.byTooltip('Share Video'), findsNothing);
        if (stage == 'wrong site') {
          expect(find.byKey(const ValueKey('create-gif')), findsNothing);
          expect(download.calls, 0);
          return;
        }
      }
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('create-gif'))),
      );
      final temp = Directory('${root.path}/boorusama-share');
      if (stage.startsWith('inspection')) {
        await _driveUntil(tester, () => encoder.inspections == 1);
        expect(
          (temp.listSync().single as File).readAsBytesSync(),
          orderedEquals(
            File('test/fixtures/post_quality/remix.mp4').readAsBytesSync(),
          ),
        );
        scope.read(_authorized.notifier).state = false;
        await tester.pump();
        expect(download.token!.isCancelled, isFalse);
        expect(find.byType(GifEditorPage), findsNothing);
        expect(encoder.calls, 0);
        if (stage == 'inspection cancelled') {
          await _driveUntil(
            tester,
            () => find.text('Cancel').evaluate().isNotEmpty,
          );
          await tester.tap(find.text('Cancel').hitTestable());
          expect(download.token!.isCancelled, isTrue);
        } else if (stage == 'inspection disposed') {
          await tester.pumpWidget(const SizedBox.shrink());
          expect(download.token!.isCancelled, isTrue);
        }
        gate.complete();
        if (stage != 'inspection') {
          await _driveUntil(tester, () => temp.listSync().isEmpty);
          expect(find.byType(GifEditorPage), findsNothing);
          expect(download.calls, 1);
          expect(library.list(), isEmpty);
          return;
        }
      }
      if (stage == 'filtered download') {
        await _driveUntil(tester, () => download.calls == 1);
        scope.read(_visibility.notifier).state = const AsyncData(false);
        await tester.pump();
        expect(download.token!.isCancelled, isFalse);
        gate.complete();
      }
      if (stage == 'download' || stage == 'partial' || stage == 'short') {
        await _driveUntil(tester, () => download.calls == 1);
        if (stage == 'download') {
          scope.read(_authorized.notifier).state = false;
          await tester.pump();
          await _driveUntil(tester, () => download.cancelled);
        } else {
          await _driveUntil(
            tester,
            () => find.text('Retry').evaluate().isNotEmpty,
          );
        }
        expect(encoder.inspections, 0);
        expect(find.byType(GifEditorPage), findsNothing);
        await _driveUntil(tester, () => temp.listSync().isEmpty);
        return;
      }
      final convert = find.byKey(const ValueKey('gif-convert'));
      await _driveUntil(tester, () => convert.evaluate().isNotEmpty);
      expect(find.byType(GifLoopVideoPreview), findsOneWidget);
      if (stage == 'trim') {
        await tester.tap(find.byKey(const ValueKey('gif-open-trim')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('gif-trim-apply')), findsOneWidget);
      } else if (stage == 'conversion' || stage == 'result') {
        await tester.runAsync(() => tester.tap(convert.hitTestable()));
        await _driveUntil(tester, () => encoder.entered.isCompleted);
        if (stage == 'result') {
          await _driveUntil(
            tester,
            () => find.byKey(const ValueKey('gif-share')).evaluate().isNotEmpty,
          );
        } else {
          expect(encoder.lastToken!.isCancelled, isFalse);
        }
      }

      scope.read(_authorized.notifier).state = false;
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byType(GifEditorPage, skipOffstage: false), findsOneWidget);
      if (stage == 'trim') {
        await tester.tap(find.byKey(const ValueKey('gif-trim-apply')));
        await tester.pumpAndSettle();
      }
      if (stage == 'conversion') {
        expect(encoder.lastToken!.isCancelled, isFalse);
        gate.complete();
      } else if (stage != 'result') {
        await tester.runAsync(() => tester.tap(convert.hitTestable()));
      }
      final share = find.byKey(const ValueKey('gif-share'));
      await _driveUntil(tester, () => share.evaluate().isNotEmpty);
      if (stage == 'preview') {
        final edit = find.byKey(const ValueKey('gif-remix'));
        await tester.ensureVisible(edit);
        await tester.pump();
        await tester.runAsync(() => tester.tap(edit.hitTestable()));
        await _driveUntil(
          tester,
          () => find.byType(CaptionStage).evaluate().isNotEmpty,
        );
        await tester.binding.handlePopRoute();
        await _driveUntil(
          tester,
          () =>
              share.evaluate().isNotEmpty &&
              tester.widget<ButtonStyleButton>(share).onPressed != null,
          advance: const Duration(milliseconds: 50),
        );
      }
      expect(library.list(), isEmpty);
      await tester.ensureVisible(share);
      await tester.pump();
      await tester.runAsync(() => tester.tap(share.hitTestable()));
      await _driveUntil(tester, () => shared.isNotEmpty);
      expect(inspectGifOutput(shared.single).frameCount, greaterThan(1));
      final save = find.byKey(const ValueKey('gif-save-local'));
      await tester.ensureVisible(save);
      await tester.pump();
      await tester.runAsync(() => tester.tap(save.hitTestable()));
      await _driveUntil(
        tester,
        () => library.list().isNotEmpty && _canOpenLocal(tester),
      );
      final item = library.list().single;
      expect(library.originalPost(item)?.site, Uri.parse(auth.url));
      expect(
        library.originalPost(item),
        BoorusamaPostLink.fromPost(post, auth: auth),
      );
      expect(
        await tester.runAsync(
          () async => (await library.resolve(item.reference))!.readAsBytes(),
        ),
        orderedEquals(shared.single),
      );
      dismissAllToast();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('create-gif')), findsNothing);
      expect(download.calls, 1);
      expect(encoder.calls, 1);
      await _driveUntil(tester, () => temp.listSync().isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Create GIF shows the same fractional speed before and after export',
    (tester) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('gif-rate-sheet-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final encoder = _Encoder(
        duration: const Duration(seconds: 7),
        frameRate: 7.14,
      );
      await _open(tester, post: _video, backend: encoder, root: root);
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('create-gif'))),
      );
      final convert = find.byKey(const ValueKey('gif-convert'));
      await _driveUntil(tester, () => convert.evaluate().isNotEmpty);
      await tester.ensureVisible(find.byKey(const ValueKey('gif-speed')));
      await tester.pump();
      expect(find.text('7.14 fps · 100%'), findsOneWidget);
      expect(find.text('7.0 s selected → 7.0 s GIF'), findsOneWidget);
      await tester.runAsync(() => tester.tap(convert.hitTestable()));
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-adjust')).evaluate().isNotEmpty,
      );
      expect(encoder.lastPlan!.playbackFrameRate, 7.14);
      expect(
        find.text('7.0 s GIF · 16 × 16 · 7.14 → 7.14 fps · 100%'),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await _driveUntil(
        tester,
        () => Directory('${root.path}/boorusama-share').listSync().isEmpty,
        advance: const Duration(milliseconds: 50),
      );
    },
  );

  testWidgets('Share Create GIF offers the complete 624-frame output', (
    tester,
  ) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('gif-share-long-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final encoder = _Encoder(
      duration: const Duration(seconds: 26),
      frameRate: 24,
    );
    int? sharedFrames;
    await _open(
      tester,
      post: _video,
      backend: encoder,
      root: root,
      adapter: ShareActionAdapter((params) async {
        final file = params.files!.single;
        expect(file.mimeType, 'image/gif');
        sharedFrames = inspectGifOutput(await file.readAsBytes()).frameCount;
        return const ShareResult('', ShareResultStatus.success);
      }),
    );
    await tester.runAsync(
      () => tester.tap(find.byKey(const ValueKey('create-gif'))),
    );
    final convert = find.byKey(const ValueKey('gif-convert'));
    await _driveUntil(tester, () => convert.evaluate().isNotEmpty);
    await tester.runAsync(() => tester.tap(convert.hitTestable()));
    final share = find.byKey(const ValueKey('gif-share'));
    await _driveUntil(tester, () => share.evaluate().isNotEmpty);
    await tester.ensureVisible(share);
    await tester.pump();
    await tester.runAsync(() => tester.tap(share.hitTestable()));
    await _driveUntil(tester, () => sharedFrames != null);
    expect(sharedFrames, 624);
    expect(encoder.calls, 1);
    await tester.binding.handlePopRoute();
    await _driveUntil(
      tester,
      () => Directory('${root.path}/boorusama-share').listSync().isEmpty,
      advance: const Duration(milliseconds: 50),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Create GIF preserves the 1152x720 source aspect ratio', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = await tester.runAsync(
      () => Directory.systemTemp.createTemp('gif-preview-ratio-'),
    );
    addTearDown(() => root!.delete(recursive: true));
    await _open(
      tester,
      post: _video,
      root: root,
      backend: _Encoder(width: 1152, height: 720),
    );
    await tester.runAsync(
      () => tester.tap(find.byKey(const ValueKey('create-gif'))),
    );
    await _driveUntil(
      tester,
      () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
    );
    final size = tester.getSize(find.byType(GifLoopVideoPreview));
    expect(size.width / size.height, closeTo(1.6, .0001));
    expect(size.width, greaterThan(300));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final textScale in [1.0, 2.0]) {
    testWidgets(
      '1280 by 720 offers a selectable Original at narrow width and $textScale text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final root = await tester.runAsync(
          () => Directory.systemTemp.createTemp('gif-original-choice-'),
        );
        addTearDown(() => root!.delete(recursive: true));
        await _open(
          tester,
          post: _video,
          root: root,
          backend: _Encoder(width: 1280, height: 720),
          textScale: textScale,
        );
        await tester.runAsync(
          () => tester.tap(find.byKey(const ValueKey('create-gif'))),
        );
        await _driveUntil(
          tester,
          () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('gif-size-options')),
          100,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.pump();
        final original = find.byKey(const ValueKey('gif-size-original'));
        final smaller = find.byKey(const ValueKey('gif-size-720'));
        await tester.drag(
          find.byKey(const ValueKey('gif-size-options')),
          const Offset(-800, 0),
        );
        await tester.pumpAndSettle();
        expect(original.hitTestable(), findsOneWidget);
        expect(smaller, findsOneWidget);
        expect(
          tester.getTopLeft(original).dy,
          tester.getTopLeft(smaller).dy,
        );
        expect(find.text('480 × 270 px'), findsOneWidget);
        await tester.tap(original);
        await tester.pump();
        expect(tester.widget<ChoiceChip>(original).selected, isTrue);
        expect(find.text('1280 × 720 px'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.runAsync(() => tester.pageBack());
        await tester.pumpAndSettle();
        await _driveUntil(
          tester,
          () => Directory('${root!.path}/boorusama-share').listSync().isEmpty,
        );
      },
    );
  }

  testWidgets(
    'estimated size warns only above 20 MB and updates without blocking conversion',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('gif-size-warning-'),
      );
      addTearDown(() => root!.delete(recursive: true));
      await _open(
        tester,
        post: _video,
        root: root,
        backend: _Encoder(
          width: 500,
          height: 500,
          duration: const Duration(seconds: 20),
        ),
        textScale: 2,
      );
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('create-gif'))),
      );
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('gif-size-original')),
        100,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pumpAndSettle();
      final original = find.byKey(const ValueKey('gif-size-original'));
      expect(original.hitTestable(), findsOneWidget);
      await tester.tap(original);
      await tester.pump();
      expect(tester.widget<ChoiceChip>(original).selected, isTrue);
      expect(find.text('500 × 500 px'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('gif-source-fps')),
        100,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.pump();
      final fps = tester.widget<Slider>(
        find.byKey(const ValueKey('gif-source-fps')),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      addTearDown(tester.view.resetViewInsets);
      for (final (index, warns) in [(7.0, false), (8.0, true), (6.0, false)]) {
        fps.onChanged!(index);
        await tester.pump();
        final estimate = tester.widget<Text>(
          find.byKey(const ValueKey('gif-estimated-size')),
        );
        final warning = find.byIcon(Icons.warning_amber_rounded);
        expect(warning, warns ? findsOneWidget : findsNothing);
        expect(estimate.style?.color, warns ? Colors.amber : null);
        if (warns) {
          expect(tester.widget<Icon>(warning).color, Colors.amber);
          final trailing = (estimate.textSpan! as TextSpan).children!.last;
          expect(trailing, isA<WidgetSpan>());
        }
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('gif-convert')))
              .onPressed,
          isNotNull,
        );
        expect(
          tester
              .getRect(find.byKey(const ValueKey('gif-estimated-size')))
              .right,
          lessThanOrEqualTo(320),
        );
        expect(tester.takeException(), isNull);
      }
      await tester.runAsync(() => tester.pageBack());
      await tester.pumpAndSettle();
      await _driveUntil(
        tester,
        () => Directory('${root!.path}/boorusama-share').listSync().isEmpty,
      );
    },
  );

  for (final locale in [AppLocale.enUs, AppLocale.deDe]) {
    testWidgets(
      'trim and settings work at narrow width with enlarged text and keyboard inset (${locale.languageCode})',
      (tester) async {
        await tester.runAsync(() => LocaleSettings.setLocale(locale));
        addTearDown(() => LocaleSettings.setLocale(AppLocale.enUs));
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final root = await tester.runAsync(
          () => Directory.systemTemp.createTemp('gif-edit-controls-'),
        );
        addTearDown(() => root!.delete(recursive: true));
        final encoder = _Encoder(
          duration: const Duration(seconds: 9),
          width: 960,
          height: 32,
        );
        await _open(
          tester,
          post: _video,
          root: root,
          backend: encoder,
          textScale: 2,
        );
        await tester.runAsync(
          () => tester.tap(find.byKey(const ValueKey('create-gif'))),
        );
        await _driveUntil(
          tester,
          () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
        );
        await tester.pump(const Duration(seconds: 1));
        expect(
          find.text(locale == AppLocale.enUs ? 'Create GIF' : 'GIF erstellen'),
          findsWidgets,
        );
        expect(find.byType(TextField), findsNothing);
        expect(find.text('width & height'), findsNothing);
        final pinnedPreview = tester.getRect(
          find.byKey(const ValueKey('gif-preview')),
        );
        Future<void> reveal(String key) async {
          final target = find.byKey(ValueKey(key));
          await tester.scrollUntilVisible(
            target,
            100,
            scrollable: find
                .byWidgetPredicate(
                  (widget) =>
                      widget is Scrollable &&
                      widget.axisDirection == AxisDirection.down,
                )
                .last,
          );
          await Scrollable.ensureVisible(tester.element(target), alignment: .5);
          await tester.pumpAndSettle();
        }

        final originalPreview = tester.widget<GifLoopVideoPreview>(
          find.byType(GifLoopVideoPreview),
        );
        originalPreview.position.value = const Duration(seconds: 2);
        originalPreview.onPlaybackIntent!(false);
        await tester.tap(find.byKey(const ValueKey('gif-open-trim')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('gif-trim-cancel')));
        await tester.pumpAndSettle();
        final restored = tester.widget<GifLoopVideoPreview>(
          find.byType(GifLoopVideoPreview),
        );
        expect(restored.autoplay, isFalse);
        expect(restored.position.value, const Duration(seconds: 2));
        await tester.tap(find.byKey(const ValueKey('gif-open-trim')));
        await tester.pumpAndSettle();
        await reveal('gif-trim-focus');
        await tester.tap(find.byKey(const ValueKey('gif-trim-focus')));
        await tester.pump();
        await reveal('gif-trim-1');
        expect(
          tester
              .widget<GifTrimNavigator>(find.byType(GifTrimNavigator))
              .selection
              .end,
          const Duration(seconds: 9),
        );
        await tester.drag(
          find.byKey(const ValueKey('gif-trim-1')),
          const Offset(-70, 0),
        );
        await tester.pump();
        await tester.drag(
          find.byKey(const ValueKey('gif-trim-window')),
          const Offset(50, 0),
        );
        await tester.pump();
        final draft = tester
            .widget<GifTrimNavigator>(find.byType(GifTrimNavigator))
            .selection;
        expect(draft.duration, lessThan(const Duration(seconds: 9)));
        expect(draft.start, greaterThan(Duration.zero));
        await tester.tap(find.byKey(const ValueKey('gif-trim-apply')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('gif-open-trim')), findsOneWidget);
        final applied = tester
            .widget<GifLoopVideoPreview>(find.byType(GifLoopVideoPreview))
            .selection;
        expect((applied.start, applied.end), (draft.start, draft.end));
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('gif-size-480')),
          160,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.pump();
        expect(
          tester
              .widget<ChoiceChip>(find.byKey(const ValueKey('gif-size-480')))
              .selected,
          isTrue,
        );
        expect(find.byKey(const ValueKey('gif-size-360')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('gif-size-480')));
        await tester.pump();
        expect(find.text('480 × 16 px'), findsOneWidget);
        expect(
          find.text('Frames per source second; speed is separate.'),
          findsNothing,
        );
        expect(find.text('Preview the result before sharing.'), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('gif-source-fps')),
          160,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.pump();
        final fps = tester.widget<Slider>(
          find.byKey(const ValueKey('gif-source-fps')),
        );
        fps.onChanged!(5);
        await tester.pump();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('gif-speed')),
          160,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.pump();
        expect(
          tester.getRect(find.byKey(const ValueKey('gif-preview'))),
          pinnedPreview,
        );
        final speed = tester.widget<Slider>(
          find.byKey(const ValueKey('gif-speed')),
        );
        expect(speed.divisions, lessThanOrEqualTo(7));
        speed.onChanged!(1);
        await tester.pump();
        tester.view.viewInsets = const FakeViewPadding(bottom: 200);
        addTearDown(tester.view.resetViewInsets);
        await tester.pump();
        expect(
          tester.getRect(find.byKey(const ValueKey('gif-convert'))).bottom,
          lessThanOrEqualTo(440),
        );
        expect(tester.takeException(), isNull);
        await tester.runAsync(
          () => tester.tap(find.byKey(const ValueKey('gif-convert'))),
        );
        await _driveUntil(tester, () => encoder.calls == 1);
        expect(encoder.lastPlan!.width, 480);
        expect(encoder.lastPlan!.frameRate, 6);
        expect(encoder.lastPlan!.playbackFrameRate, 3);
        expect(encoder.lastPlan!.start, greaterThan(Duration.zero));
        tester.view.resetViewInsets();
        await _driveUntil(
          tester,
          () => find.byKey(const ValueKey('gif-share')).evaluate().isNotEmpty,
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('gif-result-actions')),
          100,
          scrollable: find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.pump();
        final adjustRect = tester.getRect(
          find.byKey(const ValueKey('gif-adjust')),
        );
        final saveRect = tester.getRect(find.byKey(const ValueKey('gif-save')));
        final shareRect = tester.getRect(
          find.byKey(const ValueKey('gif-share')),
        );
        expect(saveRect.top, adjustRect.top);
        expect(shareRect.top, adjustRect.top);
        expect(shareRect.right, lessThanOrEqualTo(320));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('gif-save')),
            matching: find.byIcon(Icons.save_alt),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('gif-share')),
            matching: find.byIcon(Icons.share),
          ),
          findsOneWidget,
        );
        expect(
          find.text(locale == AppLocale.enUs ? 'Share' : 'Teilen'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      },
    );
  }

  testWidgets(
    'notification drawer and backgrounding keep conversion running until Cancel',
    (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('gif-inactive-'),
      );
      addTearDown(() => root!.delete(recursive: true));
      final encoder = _Encoder(pending: true);
      await _open(tester, post: _video, root: root, backend: encoder);
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('create-gif'))),
      );
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
      );
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('gif-convert'))),
      );
      await _driveUntil(tester, () => encoder.entered.isCompleted);
      await tester.pump();
      expect(find.byKey(const ValueKey('gif-cancel')), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('gif-convert')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('gif-open-trim')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.restart_alt),
            )
            .onPressed,
        isNull,
      );
      for (final slider in tester.widgetList<Slider>(find.byType(Slider))) {
        expect(slider.onChanged, isNull);
      }
      for (final chip in tester.widgetList<ChoiceChip>(
        find.byType(ChoiceChip),
      )) {
        expect(chip.onSelected, isNull);
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(encoder.lastToken!.isCancelled, isFalse);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('gif-cancel')), findsOneWidget);
      expect(find.byKey(const ValueKey('gif-preview')), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(encoder.lastToken!.isCancelled, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(encoder.lastToken!.isCancelled, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('gif-cancel'))),
      );
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
      );
      expect(encoder.lastToken!.isCancelled, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.runAsync(() async {
        await tester.pageBack();
      });
      await tester.pumpAndSettle();
      await _driveUntil(
        tester,
        () => Directory('${root!.path}/boorusama-share').listSync().isEmpty,
      );
    },
  );

  testWidgets(
    'Save uses configured folder and keeps result alive while the write is pending',
    (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('gif-save-widget-'),
      );
      addTearDown(() => root!.delete(recursive: true));
      final reply = Completer<bool>();
      String? savedPath;
      int? requestId;
      const channel = MethodChannel('boorusama/gif_save');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var saveCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        saveCalls++;
        final args = Map<String, Object?>.from(call.arguments as Map);
        savedPath = args['source']! as String;
        requestId = args['requestId']! as int;
        expect(call.method, 'saveToDirectory');
        expect(args['name'], 'boorusama_42.gif');
        expect(args['directory'], '/storage/emulated/0/Download/GIFs');
        if (saveCalls == 1) return false;
        return reply.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await _open(tester, post: _video, root: root, backend: _Encoder());
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('create-gif'))),
      );
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
      );
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('gif-convert'))),
      );
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-save')).evaluate().isNotEmpty,
      );
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('gif-save'))),
      );
      await _driveUntil(tester, () => saveCalls == 1);
      expect(find.text('GIF ready'), findsOneWidget);
      expect(await tester.runAsync(() => File(savedPath!).exists()), isTrue);
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('gif-save'))),
      );
      await _driveUntil(tester, () => saveCalls == 2);
      final progress = find.byType(LinearProgressIndicator);
      expect(progress, findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<LinearProgressIndicator>(progress).value, isNull);
      Future<void> copied(int written, int total, int request) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('saveProgress', {
              'requestId': request,
              'written': written,
              'total': total,
            }),
          ),
          (_) {},
        );
        await tester.pump();
      }

      final total = File(savedPath!).lengthSync();
      await copied(total ~/ 2, total, requestId! - 1);
      expect(tester.widget<LinearProgressIndicator>(progress).value, isNull);
      await copied(total ~/ 2, total, requestId!);
      expect(
        tester.widget<LinearProgressIndicator>(progress).value,
        (total ~/ 2) / total,
      );
      await copied(total, 0, requestId!);
      expect(tester.widget<LinearProgressIndicator>(progress).value, isNull);
      expect(find.byType(SnackBar), findsNothing);
      await tester.runAsync(() async {
        await tester.pageBack();
      });
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => File(savedPath!).exists()), isTrue);
      reply.complete(true);
      await _driveUntil(tester, () => !File(savedPath!).existsSync());
      await copied(total, total, requestId!);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'long videos offer GIF creation and default to their full duration',
    (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('gif-long-sheet-'),
      );
      addTearDown(() => root!.delete(recursive: true));
      final encoder = _Encoder(duration: const Duration(minutes: 3));
      await _open(tester, post: _video, backend: encoder, root: root);
      expect(
        tester
            .widget<IconButton>(find.byKey(const ValueKey('create-gif')))
            .onPressed,
        isNotNull,
      );
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('create-gif'))),
      );
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
      );
      expect(find.text('0.000 s → 180.000 s'), findsOneWidget);
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('gif-convert'))),
      );
      await _driveUntil(
        tester,
        () => find.byKey(const ValueKey('gif-share')).evaluate().isNotEmpty,
      );
      expect(encoder.inspections, 1);
      expect(encoder.lastPlan!.start, Duration.zero);
      expect(encoder.lastPlan!.duration, encoder.duration);
      await tester.runAsync(() => tester.pageBack());
      await tester.pumpAndSettle();
      await _driveUntil(
        tester,
        () => Directory('${root!.path}/boorusama-share').listSync().isEmpty,
      );
      expect(find.byTooltip('Share Video'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('GIF failure shows the failing stage and reason', (tester) async {
    final root = await tester.runAsync(
      () => Directory.systemTemp.createTemp('gif-error-sheet-'),
    );
    addTearDown(() => root!.delete(recursive: true));
    await _open(
      tester,
      post: _video,
      backend: _Encoder(failure: true),
      root: root,
    );
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('create-gif')));
    });
    await _driveUntil(
      tester,
      () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
    );
    await tester.runAsync(
      () => tester.tap(find.byKey(const ValueKey('gif-convert'))),
    );
    await _driveUntil(
      tester,
      () => find.textContaining('[GIF-encoding-encoder]').evaluate().isNotEmpty,
    );
    expect(find.text('Adjust'), findsOneWidget);
  });

  testWidgets('missing native call names only its method and channel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = await tester.runAsync(
      () => Directory.systemTemp.createTemp('gif-plugin-sheet-'),
    );
    addTearDown(() => root!.delete(recursive: true));
    await _open(
      tester,
      post: _video,
      root: root,
      textScale: 2,
      backend: _Encoder(
        inspectError: MissingPluginException(
          'No implementation found for method rotation on channel boorusama/gif_metadata',
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('create-gif')));
    });
    await _driveUntil(
      tester,
      () => find
          .textContaining('[NATIVE:rotation@boorusama/gif_metadata]')
          .evaluate()
          .isNotEmpty,
    );
    expect(
      find.textContaining('[GIF-inspecting-encoderUnavailable]'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow enlarged sheet can cancel GIF encoding quietly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = await tester.runAsync(
      () => Directory.systemTemp.createTemp('gif-cancel-sheet-'),
    );
    addTearDown(() => root!.delete(recursive: true));
    final encoder = _Encoder(pending: true);
    var shares = 0;
    await _open(
      tester,
      post: _video,
      backend: encoder,
      root: root,
      textScale: 2,
      adapter: ShareActionAdapter((_) async {
        shares++;
        return const ShareResult('', ShareResultStatus.success);
      }),
    );
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('create-gif')));
    });
    await _driveUntil(
      tester,
      () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
    );
    expect(tester.takeException(), isNull);
    await tester.runAsync(
      () => tester.tap(find.byKey(const ValueKey('gif-convert'))),
    );
    await _driveUntil(tester, () => encoder.entered.isCompleted);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('gif-cancel')),
      100,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .last,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('gif-cancel')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await _driveUntil(
      tester,
      () => find.byKey(const ValueKey('gif-convert')).evaluate().isNotEmpty,
    );
    expect(encoder.inspections, 1);
    await tester.runAsync(() async {
      await tester.pageBack();
    });
    await tester.pumpAndSettle();
    await _driveUntil(
      tester,
      () =>
          tester
              .widget<IconButton>(find.byKey(const ValueKey('create-gif')))
              .onPressed !=
          null,
    );
    await _driveUntil(
      tester,
      () => Directory('${root!.path}/boorusama-share').listSync().isEmpty,
    );
    expect(shares, 0);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(
      await tester.runAsync(
        () => Directory('${root!.path}/boorusama-share').list().toList(),
      ),
      isEmpty,
    );
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('create-gif')))
          .onPressed,
      isNotNull,
    );
  });
}

class _ShareScopes extends ContentAccessScopes {
  _ShareScopes(this.access);
  final ContentAccessContext access;

  @override
  Map<String, ContentProfileScope> build() => {
    if (ref.watch(_authorized))
      access.config!.id: (
        config: access.config!,
        authEpoch: access.key.authEpoch,
        bindingEpoch: ref.watch(_visibility).requireValue ? 1 : 2,
      ),
  };
}

final _authorized = StateProvider((_) => true);
final _visibility = StateProvider<AsyncValue<bool>>(
  (_) => const AsyncData(true),
);

final _video = dummyPost(
  id: 42,
  format: 'mp4',
  originalImageUrl: 'https://site.test/full.mp4',
  videoUrl: 'https://site.test/full.mp4',
);

bool _canOpenLocal(WidgetTester tester) {
  final open = find.byKey(const ValueKey('gif-open-local'));
  return open.evaluate().isNotEmpty &&
      tester.widget<OutlinedButton>(open).onPressed != null;
}

Future<void> _open(
  WidgetTester tester, {
  required Post post,
  required GifEncoderBackend? backend,
  Directory? root,
  LocalMediaLibrary? library,
  ShareActionAdapter? adapter,
  double textScale = 1,
  ContentAccessContext? access,
  _Download? download,
}) async {
  final fs = _FileSystem();
  when(fs.getTemporaryPath).thenAnswer((_) async => root?.path);
  final cache = _Cache();
  when(() => cache.generateCacheKey(any())).thenReturn('key');
  when(() => cache.getCachedFileBytes(any())).thenReturn(null);
  final dio = Dio()..httpClientAdapter = download ?? _Download();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (access != null) ...[
          contentAccessScopesProvider.overrideWith(() => _ShareScopes(access)),
          contentAccessContextProvider.overrideWith(
            (ref, key) =>
                key == access.key &&
                    ref.watch(_authorized) &&
                    ref.watch(_visibility).requireValue
                ? access
                : null,
          ),
          contentPostVisibilityProvider.overrideWith(
            (ref, request) => ref.watch(_visibility),
          ),
        ],
        if (library != null) ...[
          localMediaAvailableProvider.overrideWithValue(true),
          localMediaLibraryProvider.overrideWith((_) => library),
        ],
        loggerProvider.overrideWithValue(AppLogger()),
        gifEncoderBackendProvider.overrideWithValue(backend),
        gifSaveServiceProvider.overrideWithValue(
          GifSaveService(
            resolveDirectory: () async => '/storage/emulated/0/Download/GIFs',
          ),
        ),
        appFileSystemProvider.overrideWithValue(fs),
        downloadFileUrlExtractorProvider.overrideWith(
          (ref, config) => const UrlInsidePostExtractor(),
        ),
        mediaUrlResolverProvider.overrideWith(
          (ref, config) => const SampleMediaUrlResolver(),
        ),
        postLinkGeneratorProvider.overrideWith(
          (ref, config) => const IntIdPostLinkGenerator(
            baseUrl: 'https://site.test',
            pathTemplate: 'posts/{id}',
          ),
        ),
        bypassDdosHeadersProvider.overrideWith((ref, url) => const {}),
        httpHeadersProvider.overrideWith((ref, config) => const {}),
        dioForWidgetProvider.overrideWith((ref, config) => dio),
      ],
      child: OKToast(
        child: MaterialApp(
          theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
          builder: (context, child) => KurumiTheme(
            data: KurumiThemeData.fromMaterial(Theme.of(context)),
            child: TranslationProvider(
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
            ),
          ),
          home: Scaffold(
            body: UnifiedPostShareSheet(
              post: post,
              auth: access?.config?.auth ?? _auth,
              accessKey: access?.key,
              viewer: _viewer,
              imageCacheManager: cache,
              shareAdapter: adapter,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Download implements HttpClientAdapter {
  _Download({this.stage, this.gate});
  final Future<void>? gate;
  CancelToken? token;
  final String? stage;
  var calls = 0;
  var cancelled = false;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    token = options.cancelToken;
    if (gate != null) await gate;
    if (stage == 'download') {
      await cancelFuture;
      cancelled = true;
    }
    return ResponseBody.fromBytes(
      File('test/fixtures/post_quality/remix.mp4').readAsBytesSync(),
      stage == 'partial' ? 206 : 200,
      headers: {
        Headers.contentTypeHeader: ['video/mp4'],
        if (stage == 'short') Headers.contentLengthHeader: ['99999999'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Encoder implements GifEncoderBackend {
  _Encoder({
    this.conversionGate,
    this.inspectionGate,
    this.pending = false,
    this.failure = false,
    this.inspectError,
    this.duration = const Duration(seconds: 2),
    this.frameRate = 12,
    this.width = 16,
    this.height = 16,
  });
  final double frameRate;
  final int width;
  final int height;
  final Duration duration;
  var inspections = 0;
  final bool pending;
  final Future<void>? conversionGate;
  final Future<void>? inspectionGate;
  final bool failure;
  final Exception? inspectError;
  final entered = Completer<void>();
  var calls = 0;
  GifExportPlan? lastPlan;
  CancelToken? lastToken;
  @override
  Future<GifSourceMetadata> inspect(
    String path, {
    required CancelToken cancelToken,
  }) async {
    inspections++;
    if (inspectionGate != null) await inspectionGate;
    if (inspectError case final error?) throw error;
    return GifSourceMetadata(
      duration: duration,
      complete: true,
      width: width,
      height: height,
      rotationDegrees: 0,
      sampleAspectRatio: 1,
      frameRate: frameRate,
    );
  }

  @override
  Future<void> encode(
    GifEncodeRequest request, {
    required CancelToken cancelToken,
    void Function(double?)? onProgress,
  }) async {
    calls++;
    lastPlan = request.plan;
    lastToken = cancelToken;
    if (failure) {
      throw const GifConversionException(GifConversionFailure.encoder);
    }
    if (!entered.isCompleted) entered.complete();
    if (conversionGate != null) await conversionGate;
    if (pending) {
      await cancelToken.whenCancel;
      return;
    }
    final encoder = image.GifEncoder();
    final frames =
        (request.plan.duration.inMicroseconds /
                1000000 *
                request.plan.encodedSourceFrameRate)
            .ceil();
    final delay = 100 / request.plan.encodedPlaybackFrameRate;
    for (var i = 0; i < frames; i++) {
      encoder.addFrame(
        image.Image(width: request.plan.width, height: request.plan.height),
        duration: ((i + 1) * delay).round() - (i * delay).round(),
      );
    }
    await File(request.outputPath).writeAsBytes(encoder.finish()!);
  }

  @override
  Future<GifOutputValidation> validateOutput(
    GifEncodeRequest request, {
    required CancelToken cancelToken,
  }) async => inspectGifOutput(await File(request.outputPath).readAsBytes());
}

Future<void> _driveUntil(
  WidgetTester tester,
  bool Function() complete, {
  Duration? advance,
}) async {
  // File I/O uses real time; Riverpod/rendering also need fake-clock pumps.
  for (var attempt = 0; attempt < 100 && !complete(); attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(advance);
  }
  expect(
    complete(),
    isTrue,
    reason: 'The media operation did not reach its expected state',
  );
  await tester.pump(const Duration(seconds: 1));
}
