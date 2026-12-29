import 'dart:io';
import 'dart:typed_data';

import 'package:boorusama/core/developer_options/providers.dart'
    show developerOptionsRepositoryProvider;
import 'package:boorusama/core/developer_options/rule34video_request_hud.dart';
import 'package:boorusama/core/developer_options/src/developer_options_repository.dart';
import 'package:boorusama/core/developer_options/types.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/settings/src/pages/settings_page.dart';
import 'package:boorusama/core/settings/src/widgets/settings_navigation_pane.dart';
import 'package:boorusama/foundation/info/package_info.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kurumi/material.dart';

import 'support/app_flow_finders.dart';
import 'support/headless_app_harness.dart';

class _Transport implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString('', 200);

  @override
  void close({bool force = false}) {}
}

void main() {
  test('HUD requires explicit dev or preview flavor', () {
    expect(rule34VideoHudAvailable('dev'), isTrue);
    expect(rule34VideoHudAvailable('preview'), isTrue);
    for (final flavor in [null, '', 'prod', 'unknown']) {
      expect(rule34VideoHudAvailable(flavor), isFalse);
    }
  });

  test('reopening the flag counts startup dispatch before any UI, never stale totals', () async {
    final directory = await Directory.systemTemp.createTemp('hud-restart-');
    Hive.init(directory.path);
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    const existing = DeveloperOptions(
      automaticMediaLoadingEnabled: false,
      zoomStudyEnabled: true,
    );
    final first = await createDeveloperOptionsRepository(
      loadRequestCounter: true,
    );
    await first.save(existing);
    expect(first.rule34VideoCounterEnabled, isFalse);
    Future<ProviderContainer> restart(String? flavor) async {
      await Hive.box<bool>('developer_options').close();
      final repository = await createDeveloperOptionsRepository(
        loadRequestCounter: rule34VideoHudAvailable(flavor),
      );
      expect(await repository.load(), existing);
      if (!rule34VideoHudAvailable(flavor)) {
        expect(repository.rule34VideoCounterEnabled, isFalse);
      }
      final root = ProviderContainer(
        overrides: [
          developerOptionsRepositoryProvider.overrideWithValue(repository),
          rule34VideoHudAvailableProvider.overrideWithValue(
            rule34VideoHudAvailable(flavor),
          ),
        ],
      );
      final adapter = CoordinatedHttpClientAdapter(
        _Transport(),
        root.read(apiRequestCoordinatorProvider),
      );
      final response = await adapter.fetch(
        RequestOptions(path: 'https://rule34video.com/latest-updates/'),
        null,
        null,
      );
      await response.stream.drain<void>();
      return root;
    }

    var root = await restart('dev');
    expect(root.read(rule34VideoRequestCountProvider), isNull);
    await root.read(rule34VideoRequestCountProvider.notifier).setEnabled(true);
    expect(root.read(rule34VideoRequestCountProvider), 0);
    root.dispose();

    for (final flavor in ['preview', 'dev']) {
      root = await restart(flavor);
      expect(root.read(rule34VideoRequestCountProvider), 1);
      root.read(rule34VideoRequestCountProvider.notifier).reset();
      expect(root.read(rule34VideoRequestCountProvider), 0);
      expect(
        root.read(developerOptionsRepositoryProvider).rule34VideoCounterEnabled,
        isTrue,
      );
      root
          .read(apiRequestCoordinatorProvider)
          .recordDataDispatch(
            RequestOptions(path: 'https://rule34video.com/search/'),
          );
      expect(root.read(rule34VideoRequestCountProvider), 1);
      root.dispose();
    }
    for (final flavor in ['prod', null]) {
      root = await restart(flavor);
      expect(root.read(rule34VideoRequestCountProvider), isNull);
      expect(
        root.read(apiRequestCoordinatorProvider).onVideoDataDispatch,
        isNull,
      );
      root.dispose();
    }
    root = await restart('preview');
    expect(root.read(rule34VideoRequestCountProvider), 1);
    await root.read(rule34VideoRequestCountProvider.notifier).setEnabled(false);
    root.dispose();
    root = await restart('preview');
    expect(root.read(rule34VideoRequestCountProvider), isNull);
    expect(
      root.read(apiRequestCoordinatorProvider).onVideoDataDispatch,
      isNull,
    );
    expect(Hive.box<bool>('developer_options').length, 3);
    root.dispose();
  });

  for (final flavor in ['prod', 'dev', 'preview']) {
    final available = rule34VideoHudAvailable(flavor);
    testWidgets(
      'Rule34Video counter across Settings, Browse and Viewer ($flavor)',
      (tester) async {
        final harness = await HeadlessAppHarness.mount(
          tester,
          viewportSize: kMobileViewport,
          additionalOverrides: [
            currentEnvironmentProvider.overrideWithValue(flavor),
            rule34VideoHudAvailableProvider.overrideWithValue(available),
          ],
        );
        await harness.pumpUntilFound(tester, postTile(101));
        final root = ProviderScope.containerOf(
          tester.element(postTile(101)),
          listen: false,
        );
        final counter = find.byType(Rule34VideoRequestSwitch);
        final label = find.text('Rule34Video request counter');
        final zero = find.text('R34V · 0');
        final one = find.text('R34V · 1');
        Future<void> settings() async {
          await harness.settle(tester);
          await tester.tap(find.byKey(const Key('nav-menu-toggle')).first);
          await harness.settle(tester);
          await tester.tap(find.text('Settings').last);
          await harness.settle(tester);
          expect(find.byType(SettingsPageOtherSection), findsOneWidget);
          expect(counter, findsNothing);
          final items = tester
              .widget<SettingsSearchPane>(find.byType(SettingsSearchPane))
              .items
              .map((item) => item.id);
          expect(
            items.contains('developer_options.rule34video_request_counter'),
            available,
          );
          expect(
            items.contains('developer_options.block_automatic_media'),
            flavor == 'dev',
          );
          final developer = find.text('Developer options');
          if (!available) {
            expect(developer, findsNothing);
            return;
          }
          await tester.ensureVisible(developer);
          await harness.settle(tester);
          await tester.tap(developer);
          await harness.settle(tester);
          expect(
            find.text('Zoom Study'),
            flavor == 'dev' ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Block automatic media loading'),
            flavor == 'dev' ? findsOneWidget : findsNothing,
          );
          await tester.ensureVisible(label);
          await harness.settle(tester);
        }

        Future<void> back() async {
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
        }

        expect(zero, findsNothing);
        await settings();
        if (!available) {
          expect(counter, findsNothing);
          await root
              .read(rule34VideoRequestCountProvider.notifier)
              .setEnabled(true);
          expect(root.read(rule34VideoRequestCountProvider), isNull);
          return;
        }
        Future<void> toggle() async {
          await tester.ensureVisible(label);
          await harness.settle(tester);
          final control = find.descendant(
            of: counter,
            matching: find.byType(Switch),
          );
          expect(control.hitTestable(), findsOneWidget);
          await tester.tap(control);
          await harness.settle(tester);
        }

        await toggle();
        await back();
        await back();
        expect(zero.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(zero).dy, greaterThan(kToolbarHeight));
        await harness.openFirstPost(tester);
        final adapter = CoordinatedHttpClientAdapter(
          _Transport(),
          root.read(apiRequestCoordinatorProvider),
        );
        Future<void> start(String url, {bool media = false}) async {
          final response = await adapter.fetch(
            RequestOptions(
              path: url,
              extra: {if (media) apiMediaRequestKey: true},
            ),
            null,
            null,
          );
          await response.stream.drain<void>();
        }

        await tester.runAsync(
          () => start('https://rule34video.com/video/18/sample/'),
        );
        await tester.pump();
        expect(one, findsOneWidget);
        await tester.runAsync(
          () => start(
            'https://rule34video.com/contents/avatars/10.png',
            media: true,
          ),
        );
        await tester.runAsync(
          () => start(
            'https://rule34video.com/contents/videos_screenshots/18/preview.jpg',
            media: true,
          ),
        );
        await tester.runAsync(() => start('https://other.invalid/search/'));
        await tester.pump();
        expect(one.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(one).dy, greaterThan(kToolbarHeight));
        await tester.tap(one);
        await tester.pump();
        expect(zero, findsOneWidget);
        await back();
        expect(postTile(101), findsOneWidget);
        expect(zero, findsOneWidget);
        root
            .read(apiRequestCoordinatorProvider)
            .recordDataDispatch(
              RequestOptions(path: 'https://rule34video.com/search/'),
            );
        await tester.pump();
        expect(one, findsOneWidget);
        await settings();
        await toggle();
        expect(one, findsNothing);
        expect(zero, findsNothing);
        expect(
          root.read(apiRequestCoordinatorProvider).onVideoDataDispatch,
          isNull,
        );
        await toggle();
        expect(zero, findsOneWidget);
      },
    );
  }
}
