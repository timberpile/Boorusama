import 'dart:io';
import 'dart:typed_data';

import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/network/providers.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/images/booru_image.dart';
import 'package:boorusama/core/images/booru_image_candidates.dart';
import 'package:boorusama/core/images/image_candidate_picker.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/images/private_image_provider.dart';
import 'package:boorusama/core/posts/details/src/widgets/progressive_post_image.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/foundation/info/device_info.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:extended_image/extended_image.dart';
import 'package:extended_image/src/cache_usage_image_provider.dart';
import 'package:extended_image/src/cached_network_avif_image.dart';
import 'package:extended_image/src/dio_extended_image_provider.dart';
import 'package:extended_image/src/image/raw_image.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../posts/details/progressive_image_test_utils.dart';
import 'image_diagnostic_expectations.dart';

const _site = 'https://image-fixture.invalid';
const _primary = '$_site/primary.jpg?marker=query-fixture';
const _alternate = '$_site/alternate.jpeg';
const _fallback = '$_site/fallback.png';
const _preview = '$_site/preview.jpg';
const _decoded = Key('decoded');
final _header = StateProvider((ref) => 'header-fixture');
final _network = StateProvider((ref) => const NetworkSettings());

class _ManagedCache extends TestImageCache implements ManagedImageCacheManager {
  _ManagedCache() : super({});

  @override
  final cacheDomain = Object();

  @override
  Future<void> touch(String key) async {}
}

void main() {
  final profile = BooruConfig.empty.copyWith(
    url: _site,
    login: 'profile-fixture',
  );
  late ControlledImageAdapter adapter;
  late Dio dio;
  late ProviderContainer container;
  setUp(() {
    adapter = ControlledImageAdapter();
    dio = Dio()..httpClientAdapter = adapter;
    container = ProviderContainer(
      overrides: [
        automaticMediaLoadingEnabledProvider.overrideWithValue(true),
        dioForWidgetProvider.overrideWith((ref, _) => dio),
        mediaOverrideDioProvider.overrideWith((ref, _) => dio),
        httpHeadersProvider.overrideWith(
          (ref, _) => {'X-Fixture': ref.watch(_header)},
        ),
        networkSettingsProvider.overrideWith((ref, _) => ref.watch(_network)),
        imageListingSettingsProvider.overrideWithValue(
          Settings.defaultSettings.listing,
        ),
        defaultImageCacheManagerProvider.overrideWithValue(TestImageCache({})),
        deviceInfoProvider.overrideWithValue(const DeviceInfo()),
      ],
    );
  });
  tearDown(() {
    container.dispose();
    dio.close(force: true);
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  Widget app(Widget child) => UncontrolledProviderScope(
    container: container,
    child: testApp(child),
  );

  Widget candidates({
    BooruConfig? config,
    List<String> urls = const [_primary, _alternate, _fallback],
    int? width,
    TestImageCache? cache,
  }) => app(
    BooruImageCandidates(
      config: (config ?? profile).auth,
      urls: List.of(urls),
      imageCacheManager: cache,
      decodeSize: width == null ? null : (width: width, height: null),
      placeholder: const SizedBox.shrink(),
      builder: (_) => const SizedBox(key: _decoded),
    ),
  );

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    // Drain the fixture's queued Dio callbacks after detaching the image.
    await tester.pump(Duration.zero);
  }

  test(
    'avatar decoration hides the request and preserves URL identity',
    () async {
      ImageProvider avatar(String url) =>
          PrivateImageProvider(NetworkImage(url));
      final image = avatar(_primary);
      expect(image, avatar(_primary));
      expect(image, isNot(avatar(_alternate)));
      expect(
        await image.obtainKey(ImageConfiguration.empty),
        const NetworkImage(_primary),
      );
      expectImageDiagnosticsRedacted(
        DecoratedBox(
          decoration: BoxDecoration(image: DecorationImage(image: image)),
        ),
        keyed: false,
      );
    },
  );

  test('file widget hides the path and preserves file identity', () async {
    ImageProvider local(String path) =>
        PrivateImageProvider(FileImage(File(path)));
    const path = '/image-fixture/private.png';
    final image = local(path);
    expect(image, local(path));
    expect(image, isNot(local('/image-fixture/other.png')));
    expect(
      await image.obtainKey(ImageConfiguration.empty),
      FileImage(File(path)),
    );
    expectImageDiagnosticsRedacted(Image(image: image), keyed: false);
  });

  test('AVIF source label hides the signed request', () {
    final provider = CustomCachedNetworkAvifImageProvider(_primary, dio: dio);
    expect(
      provider.describeAvifSource(provider).contains('query-fixture'),
      isFalse,
    );
  });

  testWidgets('signed image stays private through failure, retry and decode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    void checkTree() {
      final root = find.byType(BooruImage);
      expect(root, findsOneWidget);
      for (final widget in tester.widgetList<Widget>(
        find.descendant(
          of: root,
          matching: find.byWidgetPredicate((_) => true),
          skipOffstage: false,
        ),
      )) {
        expectImageDiagnosticsRedacted(widget, keyed: widget.key != null);
      }
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(
        app(BooruImage(config: profile.auth, imageUrl: _primary)),
      );
      await pumpUntil(
        tester,
        () => adapter.pending.containsKey(_primary),
        reason: 'image request',
      );
      adapter.complete(_primary, Uint8List(0), status: 404);
      await pumpUntil(
        tester,
        () => find.byType(ImageRetryButton).evaluate().isNotEmpty,
        reason: 'failed request',
      );
    });
    checkTree();
    adapter.pending.remove(_primary);
    await tester.tap(find.byType(ImageRetryButton));
    await tester.runAsync(() async {
      await pumpUntil(
        tester,
        () => adapter.pending.containsKey(_primary),
        reason: 'retry request',
      );
      adapter.complete(_primary, targetPng);
      await pumpUntil(
        tester,
        () => tester
            .widgetList<ExtendedRawImage>(find.byType(ExtendedRawImage))
            .any((w) => w.image != null),
        reason: 'decoded image',
      );
    });
    checkTree();
    expect(find.byType(ImageRetryButton), findsNothing);
    final raw = tester.widget<ExtendedRawImage>(find.byType(ExtendedRawImage));
    await unmount(tester);
    expect(raw.debugImageLabel?.contains('query-fixture') ?? false, isFalse);
  });

  testWidgets('candidate picker diagnostics omit private request metadata', (
    tester,
  ) async {
    await tester.pumpWidget(candidates());
    final picker = tester.widget<ImageCandidatePicker>(
      find.byType(ImageCandidatePicker),
    );
    await unmount(tester);
    expectImageDiagnosticsRedacted(picker);
  });

  for (final extension in ['jpg', 'avif']) {
    for (final managed in [false, true]) {
      testWidgets(
        'network $extension diagnostics hide signed URLs (managed: $managed)',
        (tester) async {
          final url = '$_site/private.$extension?signature=query-fixture';
          await tester.pumpWidget(
            app(
              BooruImage(
                config: profile.auth,
                imageUrl: url,
                imageCacheManager: managed
                    ? _ManagedCache()
                    : TestImageCache({}),
              ),
            ),
          );
          final image = tester.widget<ExtendedImage>(
            find.descendant(
              of: find.byType(BooruRawImage),
              matching: find.byType(ExtendedImage),
            ),
          );
          await unmount(tester);
          final provider = image.image;
          expect(provider is CacheUsageImageProvider, managed);
          final inner = provider is CacheUsageImageProvider
              ? provider.inner
              : provider;
          expect(
            inner,
            extension == 'avif'
                ? isA<CustomCachedNetworkAvifImageProvider>()
                : isA<DioExtendedNetworkImageProvider>(),
          );
          expectImageDiagnosticsRedacted(image, keyed: false);
        },
      );
    }
  }

  testWidgets('ordinary images redact URLs without losing URL identity', (
    tester,
  ) async {
    Future<BooruRawImage> mount(String url) async {
      await tester.pumpWidget(
        app(BooruImage(config: profile.auth, imageUrl: url)),
      );
      return tester.widget<BooruRawImage>(find.byType(BooruRawImage));
    }

    final first = await mount(_primary);
    expect((await mount(_primary)).key, first.key);
    expect((await mount(_alternate)).key, isNot(first.key));
    await unmount(tester);
    expectImageDiagnosticsRedacted(first);
  });

  testWidgets(
    'progressive image hides its profile and retains media identity',
    (
      tester,
    ) async {
      final finder = find.byType(RawProgressivePostImage);
      Future<void> mount(int mediaId, BooruConfig actor) => tester.pumpWidget(
        app(
          ProgressivePostImage(
            mediaIdentity: mediaId,
            config: actor.auth,
            imageUrl: _primary,
            lowerMedia: const GridThumbnailMedia(url: _primary, aspectRatio: 1),
            aspectRatio: 1,
            geometryAspectRatio: 1,
          ),
        ),
      );

      await mount(1, profile);
      final image = tester.widget<RawProgressivePostImage>(finder);
      final first = tester.state(finder);
      await mount(1, profile);
      expect(tester.state(finder), same(first));
      await mount(2, profile);
      final second = tester.state(finder);
      expect(second, isNot(same(first)));
      await mount(2, profile.copyWith(login: 'another-fixture'));
      expect(tester.state(finder), isNot(same(second)));
      await unmount(tester);
      expectImageDiagnosticsRedacted(image);
    },
  );

  testWidgets('retained thumbnail and retry share a redacted URL key', (
    tester,
  ) async {
    Future<Widget> mount(String thumbnail) async {
      await tester.pumpWidget(
        app(
          BooruImage(
            config: profile.auth,
            imageUrl: _primary,
            placeholderUrl: thumbnail,
            fallbackUrl: thumbnail,
            forceLoadPlaceholder: true,
            retainThumbnailOnUpgradeFailure: true,
          ),
        ),
      );
      expectImageDiagnosticsRedacted(
        tester.widget<BooruRawImage>(find.byType(BooruRawImage)),
      );
      final poster = tester.widget<ExtendedImage>(
        find.byType(ExtendedImage).first,
      );
      final loading = poster.placeholderWidget!;
      expect(loading.key, isNotNull);
      expect(Widget.canUpdate(loading, poster.errorWidget!), isTrue);
      return loading;
    }

    final preview = await mount(_preview);
    expect((await mount(_preview)).key, preview.key);
    expect((await mount(_alternate)).key, isNot(preview.key));
    await unmount(tester);
    expectImageDiagnosticsRedacted(preview);
  });

  testWidgets(
    'candidate state and fallback history use the full request identity',
    (tester) async {
      final finder = find.byType(ImageCandidatePicker);
      ImageCandidatePicker picker() =>
          tester.widget<ImageCandidatePicker>(finder);
      try {
        await tester.runAsync(() async {
          await tester.pumpWidget(candidates());
          final original = picker().key!;
          final state = tester.state(finder);
          await pumpUntil(
            tester,
            () =>
                adapter.pending.containsKey(_primary) &&
                adapter.pending.containsKey(_alternate),
            reason: 'primary image probes',
          );
          for (final url in [_primary, _alternate]) {
            adapter.complete(url, Uint8List(0), status: 404);
          }
          await pumpUntil(
            tester,
            () => adapter.pending.containsKey(_fallback),
            reason: 'fallback image probe',
          );
          adapter.complete(_fallback, targetPng);
          await pumpUntil(
            tester,
            () => find.byKey(_decoded).evaluate().isNotEmpty,
            reason: 'decoded fallback',
          );
          await tester.pumpWidget(candidates());
          expect(picker().key, original);
          expect(picker().key.hashCode, original.hashCode);
          expect(tester.state(finder), same(state));
          expect(picker().preferredIndex, 2);

          Future<void> checkNewRequest(Widget next) async {
            await tester.pumpWidget(next);
            expect(picker().key, isNot(original));
            expect(tester.state(finder), isNot(same(state)));
            expect(picker().preferredIndex, isNull);
          }

          await checkNewRequest(
            candidates(urls: [_alternate, _primary, _fallback]),
          );
          await checkNewRequest(
            candidates(config: profile.copyWith(login: 'another-fixture')),
          );
          await checkNewRequest(candidates(width: 80));
          await checkNewRequest(candidates(cache: TestImageCache({})));
          container.read(_network.notifier).state = const NetworkSettings(
            mediaHostOverridesEnabled: false,
          );
          await checkNewRequest(candidates());
          container.read(_network.notifier).state = const NetworkSettings();
          container.read(_header.notifier).state = 'updated-fixture';
          await checkNewRequest(candidates());
          container.read(_header.notifier).state = 'header-fixture';
          await tester.pumpWidget(candidates());
          expect(picker().key, original);
          expect(picker().preferredIndex, 2);
        });
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
