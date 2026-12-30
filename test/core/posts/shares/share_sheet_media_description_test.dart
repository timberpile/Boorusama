import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/foundation/loggers.dart';

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:boorusama/core/ddos/handler/providers.dart';
import 'package:boorusama/core/content/content_media_access.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/http/client/src/data/source_media_http_adapter.dart';
import 'package:boorusama/core/configs/network/providers.dart';
import 'package:boorusama/core/configs/network/types.dart';
import 'package:boorusama/core/posts/shares/src/share_action_adapter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/downloads/urls/providers.dart';
import 'package:boorusama/core/downloads/urls/types.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/posts/details/providers.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/shares/src/share_payload_tile.dart';
import 'package:boorusama/core/posts/shares/src/share_payloads.dart';
import 'package:boorusama/core/posts/shares/src/unified_post_share_sheet.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:cache_manager/cache_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/src/gen/strings.g.dart' show TranslationProvider;
import 'package:image/image.dart' as img;
import 'package:kurumi/kurumi.dart';
import 'package:mocktail/mocktail.dart';
import 'package:oktoast/oktoast.dart';

import '../../../bulk_downloads/common.dart';
import 'share_test_utils.dart';

class _PendingExtractor
    implements DownloadFileUrlExtractor, ExactVideoUrlExtractor {
  final result = Completer<DownloadUrlData?>();
  var calls = 0;

  @override
  bool canResolveExactVideo(Post post) => true;

  @override
  Future<DownloadUrlData?> getDownloadFileUrl({
    required Post post,
    required String quality,
  }) {
    calls++;
    return result.future;
  }
}

class _FileSystem extends Mock implements AppFileSystem {}

class _CacheManager extends Mock implements ImageCacheManager {}

class _ManagedCache extends Mock implements ManagedImageCacheManager {}

class _FileLease extends ImageCacheFileLease {
  _FileLease(this.path);
  @override
  final String path;
  @override
  bool get isRetained => true;
  @override
  Future<void> release() async {}
}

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

Future<void> _openSheet(
  WidgetTester tester, {
  BooruConfigAuth auth = _auth,
  required Post post,
  required DownloadFileUrlExtractor extractor,
  AppFileSystem? fileSystem,
  MediaUrlResolver? mediaUrlResolver,
  double textScale = 1,
  ImageCacheManager? imageCacheManager,
  ValueNotifier<Post>? postNotifier,
  Future<void> Function(String, String)? imageFileClipboardWriter,
  Dio? dio,
  ShareActionAdapter? shareAdapter,
  List<Override> overrides = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        loggerProvider.overrideWithValue(AppLogger()),
        if (dio != null) ...[
          dioForWidgetProvider.overrideWith((ref, auth) => dio),
          httpHeadersProvider.overrideWith((ref, auth) => const {}),
          bypassDdosHeadersProvider.overrideWith((ref, url) => const {}),
        ],
        automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        downloadFileUrlExtractorProvider.overrideWith(
          (ref, config) => extractor,
        ),
        mediaUrlResolverProvider.overrideWith(
          (ref, config) => mediaUrlResolver ?? const SampleMediaUrlResolver(),
        ),
        postLinkGeneratorProvider.overrideWith(
          (ref, config) => const IntIdPostLinkGenerator(
            baseUrl: 'https://site.test',
            pathTemplate: 'posts/{id}',
          ),
        ),
        if (fileSystem != null)
          appFileSystemProvider.overrideWithValue(fileSystem),
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: const [KurumiExtendedColorScheme()]),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: KurumiTheme(
            data: KurumiThemeData.fromMaterial(Theme.of(context)),
            child: OKToast(child: TranslationProvider(child: child!)),
          ),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (context) {
                  Widget sheet(Post currentPost) => UnifiedPostShareSheet(
                    post: currentPost,
                    auth: auth,
                    viewer: _viewer,
                    shareAdapter: shareAdapter,
                    imageFileClipboardWriter: imageFileClipboardWriter,
                    imageCacheManager:
                        imageCacheManager ?? DefaultImageCacheManager(),
                  );
                  return postNotifier == null
                      ? sheet(post)
                      : ValueListenableBuilder<Post>(
                          valueListenable: postNotifier,
                          builder: (context, currentPost, _) =>
                              sheet(currentPost),
                        );
                },
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

class _HeldMedia extends Fake implements HttpClientAdapter {
  late RequestOptions request;
  @override
  void close({bool force = false}) {}
  final headers = Completer<ResponseBody>();
  final bytes = StreamController<Uint8List>();
  final requested = Completer<Uri>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    request = options;
    requested.complete(options.uri);
    return headers.future;
  }

  Future<void> finish() => bytes.close();

  void respond(String mime) {
    headers.complete(
      ResponseBody(
        bytes.stream,
        200,
        headers: {
          Headers.contentTypeHeader: [mime],
        },
      ),
    );
  }
}

void main() {
  testWidgets('bad UTF-8 keeps the valid thumbnail but disables Original', (
    tester,
  ) async {
    const thumb = 'https://site.test/%C3%A9.png';
    final cache = _CacheManager();
    when(() => cache.generateCacheKey(thumb)).thenReturn('thumbnail');
    when(() => cache.getCachedFileBytes('thumbnail')).thenReturn(null);
    await _openSheet(
      tester,
      post: dummyPost(
        sampleImageUrl: 'https://site.test/%FF.jpg',
        originalImageUrl: 'https://site.test/%C3.png',
        thumbnailImageUrl: thumb,
      ),
      extractor: const UrlInsidePostExtractor(),
      imageCacheManager: cache,
    );
    SharePayloadTile tile(SharePayloadId id) =>
        tester.widget<SharePayloadTile>(find.byKey(ValueKey(id)));
    expect(tile(SharePayloadId.image).value, thumb);
    expect(tile(SharePayloadId.original).value, isNull);
    expect(tile(SharePayloadId.original).deferred, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(UnifiedPostShareSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final path in ['app/%C3%A9', 'other/file', 'app%2Fother/file']) {
    testWidgets('unbound Share scopes extractor and profile cookies: $path', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp('share-scope-');
        addTearDown(() => root.delete(recursive: true));
        final auth = BooruConfig.defaultConfig(
          booruType: BooruType.hydrus,
          url: 'https://site.test/app/',
          customDownloadFileNameFormat: null,
        ).auth;
        final url = 'https://site.test/$path.mp4';
        final trusted = path.startsWith('app/');
        final fs = _FileSystem();
        when(fs.getTemporaryPath).thenAnswer((_) async => root.path);
        final transport = _HeldMedia();
        final source = Dio(BaseOptions(headers: {'Authorization': 'fixture'}))
          ..httpClientAdapter = transport;
        coordinateApiDio(
          source,
          ApiRequestCoordinator(),
          imageSource: Uri.parse(auth.url),
        );
        addTearDown(() => source.close(force: true));
        var profileReads = 0;
        var replacement = false;
        final shared = Completer<List<int>>();
        await _openSheet(
          tester,
          auth: auth,
          post: dummyPost(format: 'mp4', videoUrl: url, originalImageUrl: url),
          extractor: _PendingExtractor()
            ..result.complete(
              DownloadUrlData(url: url, cookie: 'exact=fixture'),
            ),
          fileSystem: fs,
          overrides: [
            dioForWidgetProvider.overrideWith((ref, config) => source),
            httpHeadersProvider.overrideWith(
              (ref, config) => const {'X-Profile': 'fixture'},
            ),
            bypassDdosHeadersProvider.overrideWith((ref, uri) {
              profileReads++;
              return const {'cookie': 'session=profile; cf_clearance=profile'};
            }),
            mediaOverrideDioProvider.overrideWith((ref, config) {
              replacement = true;
              final client = Dio()
                ..httpClientAdapter = SourceMediaHttpClientAdapter(
                  delegate: transport,
                  source: Uri.parse(config.url),
                  current: () => true,
                  replacement: true,
                );
              ref.onDispose(client.close);
              return client;
            }),
          ],
          shareAdapter: ShareActionAdapter((params) async {
            shared.complete(await params.files!.single.readAsBytes());
            return const ShareResult('', ShareResultStatus.success);
          }),
        );
        await tester.tap(find.byTooltip('Share Video'));
        const guard = Duration(seconds: 10);
        expect(await transport.requested.future.timeout(guard), Uri.parse(url));
        final data = Uint8List.fromList([
          0,
          0,
          0,
          12,
          102,
          116,
          121,
          112,
          1,
          2,
          3,
          4,
        ]);
        transport.respond('video/mp4');
        transport.bytes.add(data);
        await transport.finish();
        expect(await shared.future.timeout(guard), data);
        await pumpUntilShareCondition(
          tester,
          () => Directory('${root.path}/boorusama-share').listSync().isEmpty,
          reason: 'successful handoff releases the staged file',
        );
        expect(replacement, !trusted);
        expect(profileReads, trusted ? 1 : 0);
        expect(transport.request.followRedirects, isFalse);
        expect(
          transport.request.headers['cookie'],
          trusted ? 'exact=fixture' : null,
        );
        expect(
          transport.request.headers['Authorization'],
          trusted ? 'fixture' : null,
        );
        expect(
          transport.request.headers['X-Profile'],
          trusted ? 'fixture' : null,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      });
    });
  }

  for (final outcome in [
    'original',
    'video',
    'cancel',
    'failure',
    'revocation',
  ]) {
    testWidgets('uncached override share survives disposal frames: $outcome', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final root = await Directory.systemTemp.createTemp('share-override-');
        addTearDown(() => root.delete(recursive: true));
        final video = outcome != 'original';
        final extension = video ? 'mp4' : 'png';
        final tooltip = video ? 'Share Video' : 'Share Original';
        final url = 'https://files.test/original.$extension';
        final extractor = _PendingExtractor()
          ..result.complete(DownloadUrlData.urlOnly(url));
        final fs = _FileSystem();
        when(fs.getTemporaryPath).thenAnswer((_) async => root.path);
        final cache = _CacheManager();
        when(() => cache.generateCacheKey(any())).thenReturn('uncached');
        when(() => cache.getCachedFileBytes(any())).thenReturn(null);
        final transport = _HeldMedia();
        final requireAccess = StateProvider<bool>((ref) => false);
        final source = Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (_, _) => fail('Unexpected source request'),
            ),
          );
        addTearDown(() => source.close(force: true));
        var disposed = false;
        final handoffs = <List<int>>[];
        await _openSheet(
          tester,
          post: dummyPost(
            id: 43,
            format: extension,
            sampleImageUrl: 'https://site.test/sample.png',
            originalImageUrl: url,
            videoUrl: video ? url : '',
          ),
          extractor: extractor,
          fileSystem: fs,
          imageCacheManager: cache,
          dio: source,
          overrides: [
            contentAccessRequiredProvider.overrideWith(
              (ref) => ref.watch(requireAccess),
            ),
            networkSettingsProvider.overrideWith(
              (ref, config) => NetworkSettings(
                mediaHostOverrides: [
                  MediaHostOverride(from: 'files.test', to: 'cdn.test'),
                ],
              ),
            ),
            mediaOverrideDioProvider.overrideWith((ref, config) {
              final dio = Dio()
                ..httpClientAdapter = SourceMediaHttpClientAdapter(
                  delegate: transport,
                  source: Uri.parse(config.url),
                  replacement: true,
                  current: () => true,
                );
              ref.onDispose(() {
                disposed = true;
                dio.close();
              });
              return dio;
            }),
          ],
          shareAdapter: ShareActionAdapter((params) async {
            handoffs.add(await params.files!.single.readAsBytes());
            return const ShareResult('', ShareResultStatus.success);
          }),
        );
        await tester.tap(find.byTooltip(tooltip));
        // Let real I/O progress before the next provider disposal frame.
        // Hold the original before headers or the video after chunk one.
        const guard = Duration(seconds: 10);
        final requested = await transport.requested.future.timeout(guard);
        expect(requested.host, 'cdn.test');
        final data = video
            ? Uint8List.fromList([0, 0, 0, 12, 102, 116, 121, 112, 1, 2, 3, 4])
            : Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 2)));
        if (video) {
          transport.respond('video/mp4');
          transport.bytes.add(data.sublist(0, 8));
          final directory = Directory('${root.path}/boorusama-share');
          final elapsed = Stopwatch()..start();
          while (!directory.listSync().whereType<File>().any(
            (file) => file.lengthSync() == 8,
          )) {
            if (elapsed.elapsed > guard) fail('First video chunk not written');
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        }
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(disposed, isFalse);
        expect(handoffs, isEmpty);
        if (outcome == 'cancel') {
          await pumpUntilShareCondition(
            tester,
            () => find.text('Cancel').evaluate().isNotEmpty,
            reason: 'cancellation control visible',
          );
          await tester.tap(find.text('Cancel'));
        } else if (outcome == 'revocation') {
          final container = ProviderScope.containerOf(
            tester.element(find.byType(UnifiedPostShareSheet)),
            listen: false,
          );
          container.read(requireAccess.notifier).state = true;
          await tester.pump();
          expect(find.byTooltip(tooltip), findsNothing);
        } else if (outcome == 'failure') {
          transport.bytes.addError(const FileSystemException('fixture'));
        } else {
          if (!video) transport.respond('image/png');
          transport.bytes.add(video ? data.sublist(8) : data);
        }
        await transport.finish();
        await pumpUntilShareCondition(
          tester,
          () =>
              disposed &&
              (outcome == 'revocation' || shareActionEnabled(tester, tooltip)),
          reason: 'sheet releases the override after preparation',
        );
        if (outcome == 'original' || outcome == 'video') {
          expect(handoffs.single, data);
        } else {
          expect(handoffs, isEmpty);
          expect(Directory('${root.path}/boorusama-share').listSync(), isEmpty);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    });
  }
  for (final metadataFails in [false, true]) {
    testWidgets(
      'successful Image Copy refreshes this sheet (metadata failure: $metadataFails)',
      (tester) async {
        await tester.runAsync(() async {
          final root = await Directory.systemTemp.createTemp(
            'share-description-',
          );
          final png = Uint8List.fromList(
            img.encodePng(img.Image(width: 3, height: 2)),
          );
          final file = await File('${root.path}/image.png').writeAsBytes(png);
          final fs = _FileSystem();
          when(fs.getTemporaryPath).thenAnswer((_) async => root.path);
          final cache = _ManagedCache();
          var prepared = false;
          var copied = false;
          when(() => cache.generateCacheKey(any())).thenReturn('sample');
          when(() => cache.getCachedFileBytes('sample')).thenAnswer(
            (_) => Future.sync(() {
              if (!prepared) return null;
              if (metadataFails) throw StateError('metadata unavailable');
              return png;
            }),
          );
          when(() => cache.acquireFile('sample')).thenAnswer((_) async {
            prepared = true;
            return _FileLease(file.path);
          });
          final dio = Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (_, handler) => fail(
                  'Cache reuse and subtitle refresh must not request media',
                ),
              ),
            );
          await _openSheet(
            tester,
            post: dummyPost(
              id: 42,
              sampleImageUrl: 'https://site.test/sample.png',
              originalImageUrl: 'https://site.test/original.png',
              format: 'png',
            ),
            extractor: const UrlInsidePostExtractor(),
            fileSystem: fs,
            imageCacheManager: cache,
            dio: dio,
            imageFileClipboardWriter: (path, mime) async {
              expect(mime, 'image/png');
              expect(await File(path).readAsBytes(), png);
              copied = true;
            },
          );
          final image = find.byKey(const ValueKey(SharePayloadId.image));
          expect(tester.widget<SharePayloadTile>(image).description, isNull);
          final before = tester.getSize(image);
          await tester.tap(find.byTooltip('Copy Image'));
          await pumpUntilShareCondition(
            tester,
            () =>
                copied &&
                shareActionEnabled(tester, 'Copy Image') &&
                (metadataFails ||
                    tester.widget<SharePayloadTile>(image).description != null),
            reason: 'The open sheet must settle after preparation and clipboard acknowledgement',
          );
          expect(
            tester.widget<SharePayloadTile>(image).description,
            metadataFails ? null : '3 × 2 · ${png.length} B · PNG',
          );
          expect(tester.getSize(image), before);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await root.delete(recursive: true);
        });
      },
    );
  }

  testWidgets('Image describes encoded bytes already cached for its URL', (
    tester,
  ) async {
    final cache = _CacheManager();
    final bytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 3, height: 2)),
    );
    when(
      () => cache.generateCacheKey('https://site.test/sample.png'),
    ).thenReturn('sample-key');
    when(() => cache.getCachedFileBytes('sample-key')).thenReturn(bytes);

    await _openSheet(
      tester,
      post:
          dummyPost(
            id: 47,
            sampleImageUrl: 'https://site.test/sample.png',
            originalImageUrl: 'https://site.test/original.jpg',
            width: 2400,
            height: 1600,
            fileSize: 2097152,
            format: 'jpg',
          ).withDetailFacts(
            const PostDetailFacts(
              originalWidth: 2400,
              originalHeight: 1600,
              originalByteSize: 2097152,
              originalFormat: 'jpg',
            ),
          ),
      extractor: _PendingExtractor(),
      imageCacheManager: cache,
    );

    final image = tester.widget<SharePayloadTile>(
      find.byKey(const ValueKey(SharePayloadId.image)),
    );
    expect(image.description, '3 × 2 · ${bytes.length} B · PNG');
  });

  testWidgets(
    'Image subtitle keeps the sheet height steady as cache bytes arrive',
    (
      tester,
    ) async {
      final cache = _CacheManager();
      final cachedBytes = Completer<Uint8List?>();
      final bytes = Uint8List.fromList(
        img.encodePng(img.Image(width: 3, height: 2)),
      );
      when(
        () => cache.generateCacheKey('https://site.test/sample.png'),
      ).thenReturn('sample-key');
      when(
        () => cache.getCachedFileBytes('sample-key'),
      ).thenAnswer((_) => cachedBytes.future);

      await _openSheet(
        tester,
        post: dummyPost(
          id: 48,
          sampleImageUrl: 'https://site.test/sample.png',
          originalImageUrl: 'https://site.test/original.jpg',
        ),
        extractor: _PendingExtractor(),
        imageCacheManager: cache,
        textScale: 2,
      );
      final sheet = find.byType(UnifiedPostShareSheet);
      final before = tester.getTopLeft(sheet).dy;
      final imageTile = find.byKey(const ValueKey(SharePayloadId.image));
      final rowHeight = tester.getSize(imageTile).height;
      expect(
        tester
            .widget<SharePayloadTile>(
              find.byKey(const ValueKey(SharePayloadId.image)),
            )
            .description,
        isNull,
      );

      final title = find.descendant(
        of: imageTile,
        matching: find.text('Image'),
      );
      expect(
        tester.getCenter(title).dy,
        closeTo(tester.getCenter(imageTile).dy, 0.5),
      );

      cachedBytes.complete(bytes);
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widget<SharePayloadTile>(
              find.byKey(const ValueKey(SharePayloadId.image)),
            )
            .description,
        '3 × 2 · ${bytes.length} B · PNG',
      );
      expect(tester.getTopLeft(sheet).dy, before);
      expect(tester.getSize(imageTile).height, rowHeight);
    },
  );

  final unavailableCacheCases = [
    (name: 'missing', bytes: null),
    (name: 'unknown', bytes: Uint8List.fromList([1, 2, 3])),
    (
      name: 'corrupt',
      bytes: Uint8List.fromList([
        0x89,
        0x50,
        0x4e,
        0x47,
        0x0d,
        0x0a,
        0x1a,
        0x0a,
      ]),
    ),
  ];
  for (final testCase in unavailableCacheCases) {
    testWidgets('Image omits metadata for ${testCase.name} cached bytes', (
      tester,
    ) async {
      final cache = _CacheManager();
      final extractor = _PendingExtractor();
      when(
        () => cache.generateCacheKey('https://site.test/sample.png'),
      ).thenReturn('sample-key');
      when(
        () => cache.getCachedFileBytes('sample-key'),
      ).thenReturn(testCase.bytes);
      await _openSheet(
        tester,
        post: dummyPost(
          id: 49,
          sampleImageUrl: 'https://site.test/sample.png',
          originalImageUrl: 'https://site.test/original.jpg',
        ),
        extractor: extractor,
        imageCacheManager: cache,
      );
      final image = tester.widget<SharePayloadTile>(
        find.byKey(const ValueKey(SharePayloadId.image)),
      );
      expect(image.description, isNull);
      final tile = find.byKey(const ValueKey(SharePayloadId.image));
      final title = find.descendant(of: tile, matching: find.text('Image'));
      expect(
        tester.getCenter(title).dy,
        closeTo(tester.getCenter(tile).dy, 0.5),
      );
      expect(find.text('Cancel'), findsNothing);
      expect(extractor.calls, 0);
    });
  }
  testWidgets('late cache bytes cannot replace a newly selected Image', (
    tester,
  ) async {
    final cache = _CacheManager();
    final oldBytes = Completer<Uint8List?>();
    final newBytes = Completer<Uint8List?>();
    const oldUrl = 'https://site.test/old.png';
    const newUrl = 'https://site.test/new.png';
    when(() => cache.generateCacheKey(oldUrl)).thenReturn('old-key');
    when(() => cache.generateCacheKey(newUrl)).thenReturn('new-key');
    when(
      () => cache.getCachedFileBytes('old-key'),
    ).thenAnswer((_) => oldBytes.future);
    when(
      () => cache.getCachedFileBytes('new-key'),
    ).thenAnswer((_) => newBytes.future);
    final first = dummyPost(
      id: 51,
      sampleImageUrl: oldUrl,
      originalImageUrl: 'https://site.test/original.jpg',
    );
    final selectedPost = ValueNotifier<Post>(first);
    addTearDown(selectedPost.dispose);
    final extractor = _PendingExtractor();
    await _openSheet(
      tester,
      post: first,
      postNotifier: selectedPost,
      extractor: extractor,
      imageCacheManager: cache,
    );
    selectedPost.value = dummyPost(
      id: 51,
      sampleImageUrl: newUrl,
      originalImageUrl: 'https://site.test/original.jpg',
    );
    await tester.pump();

    final selectedBytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 4, height: 2)),
    );
    newBytes.complete(selectedBytes);
    await tester.pump();
    await tester.pump();
    final imageFinder = find.byKey(const ValueKey(SharePayloadId.image));
    expect(
      tester.widget<SharePayloadTile>(imageFinder).description,
      '4 × 2 · ${selectedBytes.length} B · PNG',
    );

    oldBytes.complete(
      Uint8List.fromList(img.encodePng(img.Image(width: 1, height: 1))),
    );
    await tester.pump();
    await tester.pump();
    expect(
      tester.widget<SharePayloadTile>(imageFinder).description,
      '4 × 2 · ${selectedBytes.length} B · PNG',
    );
    expect(extractor.calls, 0);
  });
  testWidgets(
    'Original shows known file details without resolving a file name',
    (
      tester,
    ) async {
      final extractor = _PendingExtractor();
      await _openSheet(
        tester,
        post:
            dummyPost(
              id: 42,
              sampleImageUrl: 'https://site.test/sample.jpg',
              originalImageUrl: 'https://site.test/original.jpg',
              width: 1920,
              height: 1080,
              fileSize: 1048576,
              format: 'jpg',
            ).withDetailFacts(
              const PostDetailFacts(
                originalWidth: 1920,
                originalHeight: 1080,
                originalByteSize: 1048576,
                originalFormat: 'jpg',
              ),
            ),
        extractor: extractor,
      );

      expect(find.text('1920 × 1080 · 1.0 MB · JPG'), findsOneWidget);
      expect(find.text('File Name'), findsNothing);
      expect(find.byTooltip('Copy File Name'), findsNothing);
      expect(find.byTooltip('Share File Name'), findsNothing);
      expect(extractor.calls, 0);
    },
  );

  testWidgets('Image omits original details for a different viewer variant', (
    tester,
  ) async {
    await _openSheet(
      tester,
      post:
          dummyPost(
            id: 43,
            sampleImageUrl: 'https://site.test/sample.jpg',
            originalImageUrl: 'https://site.test/original.jpg',
            width: 1920,
            height: 1080,
            fileSize: 1048576,
            format: 'jpg',
          ).withDetailFacts(
            const PostDetailFacts(
              originalWidth: 1920,
              originalHeight: 1080,
              originalByteSize: 1048576,
              originalFormat: 'jpg',
            ),
          ),
      extractor: _PendingExtractor(),
    );

    final image = tester.widget<SharePayloadTile>(
      find.byKey(const ValueKey(SharePayloadId.image)),
    );
    final original = tester.widget<SharePayloadTile>(
      find.byKey(const ValueKey(SharePayloadId.original)),
    );
    expect(image.description, isNull);
    expect(original.description, '1920 × 1080 · 1.0 MB · JPG');
  });

  testWidgets('Image shows details when it uses the stored original URL', (
    tester,
  ) async {
    await _openSheet(
      tester,
      post:
          dummyPost(
            id: 44,
            sampleImageUrl: 'https://site.test/sample.png',
            originalImageUrl: 'https://site.test/original.png',
            width: 800,
            height: 600,
            format: 'png',
          ).withDetailFacts(
            const PostDetailFacts(
              originalWidth: 800,
              originalHeight: 600,
              originalFormat: 'png',
            ),
          ),
      extractor: _PendingExtractor(),
      mediaUrlResolver: _OriginalMediaUrlResolver(),
    );

    expect(find.text('800 × 600 · PNG'), findsNWidgets(2));
    expect(find.textContaining('0 B'), findsNothing);
  });

  testWidgets(
    'Image omits original details when stored original is a preview',
    (
      tester,
    ) async {
      await _openSheet(
        tester,
        post:
            dummyPost(
                  id: 46,
                  thumbnailImageUrl: 'https://site.test/thumb.jpg',
                  sampleImageUrl: 'https://site.test/big-preview.jpg',
                  originalImageUrl: 'https://site.test/big-preview.jpg',
                  width: 2400,
                  height: 1600,
                  fileSize: 2097152,
                  format: 'jpg',
                )
                .withDetailFacts(
                  const PostDetailFacts(
                    originalWidth: 2400,
                    originalHeight: 1600,
                    originalByteSize: 2097152,
                    originalFormat: 'jpg',
                  ),
                )
                .copyWith(
                  origin: PostOrigin.forBooruType(BooruType.animePictures),
                ),
        extractor: _PendingExtractor(),
      );

      final image = tester.widget<SharePayloadTile>(
        find.byKey(const ValueKey(SharePayloadId.image)),
      );
      final original = tester.widget<SharePayloadTile>(
        find.byKey(const ValueKey(SharePayloadId.original)),
      );
      expect(image.description, isNull);
      expect(original.description, '2400 × 1600 · 2.0 MB · JPG');
    },
  );

  testWidgets('Original omits a file type that conflicts with its URL', (
    tester,
  ) async {
    await _openSheet(
      tester,
      post:
          dummyPost(
            id: 45,
            sampleImageUrl: 'https://site.test/sample.jpg',
            originalImageUrl: 'https://site.test/original.png',
            width: 800,
            height: 600,
            format: 'jpg',
          ).withDetailFacts(
            const PostDetailFacts(
              originalWidth: 800,
              originalHeight: 600,
              originalFormat: 'jpg',
            ),
          ),
      extractor: _PendingExtractor(),
    );

    final original = tester.widget<SharePayloadTile>(
      find.byKey(const ValueKey(SharePayloadId.original)),
    );
    expect(original.description, '800 × 600');
  });

  testWidgets('Original has no subtitle when all file details are unknown', (
    tester,
  ) async {
    await _openSheet(
      tester,
      post: dummyPost(originalImageUrl: 'https://site.test/original.jpg'),
      extractor: _PendingExtractor(),
    );

    final original = tester.widget<SharePayloadTile>(
      find.byKey(const ValueKey(SharePayloadId.original)),
    );
    expect(original.description, isNull);
  });

  testWidgets('fast Video Copy never reveals media progress', (tester) async {
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _openSheet(
      tester,
      post: dummyPost(
        id: 50,
        format: 'mp4',
        videoUrl: 'https://site.test/full.mp4',
        originalImageUrl: 'https://site.test/full.mp4',
      ).withDetailFacts(const PostDetailFacts(originalFormat: 'mp4')),
      extractor: const UrlInsidePostExtractor(),
    );

    await tester.tap(find.byTooltip('Copy Video Link'));
    await tester.pump();
    expect(find.text('Cancel'), findsNothing);
    await tester.pump(const Duration(milliseconds: 499));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Cancel'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(copied, 'https://site.test/full.mp4');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
  final cases = [
    (name: 'Image Copy', tooltip: 'Copy Image', video: false),
    (name: 'Original Copy', tooltip: 'Copy Original', video: false),
    (name: 'Original Share', tooltip: 'Share Original', video: false),
    (name: 'Video Copy', tooltip: 'Copy Video Link', video: true),
  ];

  for (final testCase in cases) {
    testWidgets('${testCase.name} cancellation restores the sheet', (
      tester,
    ) async {
      final extractor = _PendingExtractor();
      final fileSystem = _FileSystem();
      final temporaryPath = Completer<String?>();
      when(fileSystem.getTemporaryPath).thenAnswer((_) => temporaryPath.future);
      await _openSheet(
        tester,
        post:
            dummyPost(
              id: 43,
              format: testCase.video ? 'mp4' : 'jpg',
              sampleImageUrl: 'https://site.test/sample.jpg',
              originalImageUrl: testCase.video
                  ? 'https://site.test/full.mp4'
                  : 'https://site.test/original.jpg',
              videoUrl: testCase.video ? 'https://site.test/full.mp4' : '',
            ).withDetailFacts(
              PostDetailFacts(originalFormat: testCase.video ? 'mp4' : 'jpg'),
            ),
        extractor: extractor,
        fileSystem: fileSystem,
      );
      final sheet = find.byType(UnifiedPostShareSheet);
      final before = tester.getTopLeft(sheet).dy;

      await tester.tap(find.byTooltip(testCase.tooltip));
      await tester.pump();
      expect(find.text('Cancel'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 499));
      expect(find.text('Cancel'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(tester.getTopLeft(sheet).dy, before);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(sheet).dy, before);
      if (!extractor.result.isCompleted) {
        extractor.result.complete(
          const DownloadUrlData.urlOnly('https://cdn.test/full.mp4'),
        );
      }
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Preparation cancelled. Retry'), findsNothing);
      if (!temporaryPath.isCompleted) temporaryPath.complete(null);
    });
  }
}

class _OriginalMediaUrlResolver extends DefaultMediaUrlResolver {
  _OriginalMediaUrlResolver() : super(postQuality: PostQuality.high);

  @override
  String resolveMediaUrl(Post post, BooruConfigViewer config) =>
      super.resolveMediaUrl(
        post,
        BooruConfigViewer(
          imageDetaisQuality: 'original',
          videoQuality: config.videoQuality,
          viewerNotesFetchBehavior: config.viewerNotesFetchBehavior,
          settings: config.settings,
        ),
      );
}
