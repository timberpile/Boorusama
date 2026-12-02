import 'dart:async';
import 'dart:io';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/boorus/rule34video/posts.dart';
import 'package:boorusama/boorus/rule34video/rule34video.dart';
import 'package:boorusama/core/app_scope.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/ddos/handler/providers.dart';
import 'package:boorusama/core/downloads/background/downloader.dart';
import 'package:boorusama/core/downloads/downloader/providers.dart';
import 'package:boorusama/core/downloads/downloader/types.dart';
import 'package:boorusama/core/downloads/sidecar/data.dart';
import 'package:boorusama/core/downloads/sidecar/types.dart';
import 'package:boorusama/core/downloads/urls/providers.dart';
import 'package:boorusama/core/http/client/src/data/source_media_http_adapter.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/core/widgets/reboot.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../application/support/fake_booru_backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'download stages the chosen published MP4 with stable metadata',
    () async {
      final harness = await _Harness.create();
      final result = await harness.notifier.download(
        harness.post,
        quality: '720p',
        postUrl: 'https://rule34video.com/get_file/fixture/100.mp4/?token=leak',
      );

      expect(result, isNotNull);
      expect(p.basename(result!.path), '100_720p.mp4');
      expect(await File(result.path).readAsBytes(), [1, 2, 3, 4]);
      final saved = harness.downloader.requests.single;
      expect(saved.url, 'https://rule34video.com/video/100/video/');
      expect(saved.headers, isEmpty);
      expect(saved.protectedTransfer, isNotNull);
      expect(saved.sidecar?.quality, '720p');
      expect(
        saved.sidecar?.postUrl,
        'https://rule34video.com/video/100/fixture/',
      );
      expect(
        harness.media.requests.single.path,
        '/get_file/fixture/100_720p.mp4/',
      );
      expect(harness.media.requests.single.queryParameters['download'], '1');
      final sidecar = await File('${result.path}.json').readAsString();
      expect(sidecar, contains('720p'));
      expect(sidecar, isNot(contains('token')));
      expect(
        saved.metadata?.toJsonString(),
        isNot(contains('fixture-signature')),
      );
    },
  );

  test('a media-only folder accepts the MP4 staging file', () async {
    final harness = await _Harness.create(mediaOnlyFolder: true);

    final result = await harness.notifier.download(harness.post);

    final recorded = harness.downloader.results.single;
    expect(
      recorded,
      isA<DownloadCompleted>(),
      reason: recorded is DownloadFailure
          ? recorded.error.getErrorMessage()
          : null,
    );
    expect(result, isNotNull);
    expect(p.dirname(result!.path), harness.destination);
    expect(await File(result.path).readAsBytes(), [1, 2, 3, 4]);
    expect(
      await Directory(harness.destination).list().map((e) => e.path).toList(),
      [
        result.path,
      ],
    );
  });

  test(
    'media staging preserves a destination created during transfer',
    () async {
      final bodyStarted = Completer<void>();
      final releaseBody = Completer<void>();
      final harness = await _Harness.create(
        mediaOnlyFolder: true,
        skipExisting: true,
        media: (_) async => ResponseBody(
          (() async* {
            bodyStarted.complete();
            await releaseBody.future;
            yield Uint8List.fromList([1, 2, 3, 4]);
          })(),
          200,
          headers: _videoHeaders,
        ),
      );
      final pending = harness.notifier.download(harness.post);
      final existing = File(p.join(harness.destination, '100_720p.mp4'));
      try {
        await bodyStarted.future.timeout(const Duration(seconds: 10));
        await existing.writeAsBytes([5, 6]);
      } finally {
        releaseBody.complete();
        await pending;
      }

      expect(harness.downloader.results.single, isA<DownloadSkipped>());
      expect(await existing.readAsBytes(), [5, 6]);
      expect(
        await Directory(harness.destination).list().map((e) => e.path).toList(),
        [
          existing.path,
        ],
      );
    },
  );

  test(
    'player links do not make a video downloadable or shareable as media',
    () async {
      final harness = await _Harness.create(downloads: false);
      final extractor = harness.container.read(
        downloadFileUrlExtractorProvider(harness.profile.auth),
      );
      expect(
        await extractor.getDownloadFileUrl(
          post: harness.post,
          quality: 'original',
        ),
        isNull,
      );
      expect(harness.detailReads, 0);
      expect(await harness.notifier.download(harness.post), isNull);
      expect(harness.detailReads, 1);
      expect(harness.downloader.requests, isEmpty);
      expect(harness.media.requests, isEmpty);
    },
  );

  test('a stale download quality does not fall back to playback', () async {
    final harness = await _Harness.create();
    expect(
      await harness.notifier.download(harness.post, quality: '1080p'),
      isNull,
    );
    expect(harness.downloader.requests, isEmpty);
    expect(harness.media.requests, isEmpty);
  });

  test(
    'transport errors do not publish files or expose signed addresses',
    () async {
      final harness = await _Harness.create(
        media: (request) async => throw DioException(
          requestOptions: request,
          message: 'Media unavailable: ${request.uri}',
        ),
      );
      expect(await harness.notifier.download(harness.post), isNull);
      expect(await Directory(harness.destination).list().toList(), isEmpty);
      final failure = harness.downloader.results.single as DownloadFailure;
      expect(
        failure.error.getErrorMessage(),
        isNot(contains('fixture-signature')),
      );
    },
  );

  test(
    'refreshing a signature does not admit a duplicate active download',
    () async {
      final bodyStarted = Completer<void>();
      final releaseBody = Completer<void>();
      final harness = await _Harness.create(
        media: (_) async => ResponseBody(
          (() async* {
            bodyStarted.complete();
            await releaseBody.future;
            yield Uint8List.fromList([1, 2, 3, 4]);
          })(),
          200,
          headers: _videoHeaders,
        ),
      );
      final first = harness.notifier.download(harness.post);
      await bodyStarted.future;
      try {
        expect(await harness.notifier.download(harness.post), isNull);
        expect(harness.detailReads, 2);
        expect(harness.downloader.requests, hasLength(1));
        expect(harness.media.requests, hasLength(1));
      } finally {
        releaseBody.complete();
      }
      expect(await first, isNotNull);
    },
  );

  test(
    'profile removal cancels a stalled transfer and deletes staging',
    () async {
      final bodyStarted = Completer<void>();
      final cancelled = Completer<void>();
      final body = StreamController<Uint8List>();
      addTearDown(body.close);
      body.onListen = () {
        body.add(Uint8List.fromList([1, 2]));
        bodyStarted.complete();
      };
      body.onCancel = () => cancelled.complete();

      final harness = await _Harness.create(
        mediaOnlyFolder: true,
        media: (_) async =>
            ResponseBody(body.stream, 200, headers: _videoHeaders),
      );
      final pending = harness.notifier.download(harness.post);
      await bodyStarted.future.timeout(const Duration(seconds: 10));

      harness.profiles.removeAll();

      await cancelled.future.timeout(const Duration(seconds: 10));
      expect(await pending, isNull);
      expect(await Directory(harness.destination).list().toList(), isEmpty);
      final failure = harness.downloader.results.single as DownloadFailure;
      expect(failure.error, isA<GenericDownloadError>());
      expect(
        failure.error.getErrorMessage(),
        isNot(contains('fixture-signature')),
      );
    },
  );
}

const _videoHeaders = {
  'content-type': ['video/mp4'],
  'content-length': ['4'],
};

class _MediaOnlyFileSystem extends IoFileSystem {
  const _MediaOnlyFileSystem(this.directory);

  final String directory;

  @override
  Future<StreamSink<List<int>>> openWrite(String path) {
    if (p.dirname(path) == directory && p.extension(path) != '.mp4') {
      return Future.error(
        FileSystemException(
          'Cannot create a nonmedia file in Pictures',
          path,
          const OSError('Operation not permitted', 1),
        ),
      );
    }
    return super.openWrite(path);
  }
}

class _Profiles extends BooruConfigNotifier {
  _Profiles(BooruConfig profile) : super(initialConfigs: [profile]);

  void removeAll() => state = [];
}

class _Transport implements HttpClientAdapter {
  _Transport(this.load);

  final Future<ResponseBody> Function(RequestOptions) load;
  final requests = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options.uri);
    return load(options);
  }

  @override
  void close({bool force = false}) {}
}

class _RecordingDownloader implements DownloadService {
  _RecordingDownloader(this.delegate);

  final DownloadService delegate;
  final requests = <DownloadOptions>[];
  final results = <DownloadResult>[];

  @override
  Future<DownloadResult> download(DownloadOptions options) async {
    requests.add(options);
    final result = await delegate.download(options);
    results.add(result);
    return result;
  }

  @override
  Future<bool> cancelAll(String group) => throw UnimplementedError();
  @override
  Future<void> pauseAll(String group) => throw UnimplementedError();
  @override
  Future<void> resumeAll(String group) => throw UnimplementedError();
}

class _Harness {
  const _Harness({
    required this.container,
    required this.profiles,
    required this.profile,
    required this.downloader,
    required this.media,
    required this.destination,
    required this.detail,
  });

  final ProviderContainer container;
  final _Profiles profiles;
  final BooruConfig profile;
  final _RecordingDownloader downloader;
  final _Transport media;
  final _Transport detail;
  final String destination;

  int get detailReads => detail.requests.length;

  Post get post => rule34VideoPostFromItem(
    const Rule34VideoItem(
      id: 100,
      detailPath: '/video/100/fixture/',
      title: 'Fixture Video',
    ),
    profileId: profile.id,
  );

  DownloadNotifier get notifier => container.read(
    downloadNotifierProvider(
      container.read(
        downloadNotifierParamsProvider((profile.auth, profile.download)),
      ),
    ).notifier,
  );

  static Future<_Harness> create({
    bool downloads = true,
    bool mediaOnlyFolder = false,
    bool skipExisting = false,
    Future<ResponseBody> Function(RequestOptions)? media,
  }) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final root = await Directory.systemTemp.createTemp('boorusama-video-test-');
    addTearDown(() => root.delete(recursive: true));
    final destination = p.join(
      root.path,
      mediaOnlyFolder ? 'Pictures' : 'Download',
    );
    final fs = mediaOnlyFolder
        ? _MediaOnlyFileSystem(destination)
        : const IoFileSystem();
    // Use the real registry and blacklist policy. Replacing either one hides
    // a circular read from the engine provider into its dependent policy.
    final engine = createRule34video();
    final backend = FakeBooruBackend(
      additionalBoorus: {BooruType.rule34video: engine.parser.parse()},
    );
    backend.registry.register(BooruType.rule34video, engine);
    final profile = BooruConfig.fromJson({
      ...BooruConfig.defaultConfig(
        booruType: BooruType.rule34video,
        url: rule34VideoSite.toString(),
        customDownloadFileNameFormat: '{id}.{extension}',
      ).toJson(),
      'id': backend.config.id,
    });
    final profiles = _Profiles(profile);
    final downloader = _RecordingDownloader(
      BackgroundDownloader(
        fs: fs,
        sidecarStore: Future.value(
          SidecarStore(directory: p.join(root.path, 'sidecars'), fs: fs),
        ),
      ),
    );
    var signature = 0;
    final html = _Transport(
      (_) async => ResponseBody.fromString(
        '''
        <link rel="canonical" href="/video/100/fixture/">
        <h1>Fixture Video</h1>
        <script>
          var flashvars = {
            video_url: '/get_file/fixture/100_360p.mp4/?token=playback',
            video_url_text: '360p'
          };
        </script>
        ${downloads ? '''
          <a class="tag_item_download" href="/get_file/fixture/100_360p.mp4/?v-acctoken=fixture-signature-${signature++}&amp;download=1">360p</a>
          <a class="tag_item_download" href="/get_file/fixture/100_720p.mp4/?v-acctoken=fixture-signature-$signature&amp;download=1">720p</a>
        ''' : ''}
      ''',
        200,
        headers: {
          'content-type': ['text/html'],
        },
      ),
    );
    final transport = _Transport(
      media ??
          (_) async => ResponseBody.fromBytes(
            [1, 2, 3, 4],
            200,
            headers: _videoHeaders,
          ),
    );
    final detailDio = Dio()..httpClientAdapter = html;
    final mediaDio = Dio()
      ..httpClientAdapter = SourceMediaHttpClientAdapter(
        delegate: transport,
        source: rule34VideoSite,
        current: () => true,
      );
    addTearDown(() {
      mediaDio.close(force: true);
      detailDio.close(force: true);
    });
    final runtime = backend.createRuntime(
      configs: [profile],
      settings: Settings.defaultSettings.copyWith(
        downloadPath: destination,
        downloadSidecarFormat: mediaOnlyFolder
            ? SidecarFormat.off
            : SidecarFormat.json,
        downloadFileExistedBehavior: skipExisting
            ? DownloadFileExistedBehavior.skip
            : DownloadFileExistedBehavior.appDecide,
        downloadNetworkPolicy: DownloadNetworkPolicy.anyNetwork,
      ),
      downloadService: downloader,
      fileSystem: fs,
    );
    final initial = runtime.initialState;
    final container = ProviderContainer(
      overrides: [
        ...buildBoorusamaOverrides(
          runtime,
          RebootData(
            config: profile,
            configs: [profile],
            settings: initial.settings,
          ),
        ),
        booruConfigProvider.overrideWith(() => profiles),
        rule34VideoClientProvider.overrideWith(
          (_, _) => Rule34VideoClient(detailDio),
        ),
        rule34VideoMediaDioProvider.overrideWith((_, _) => mediaDio),
        bypassDdosHeadersProvider.overrideWith(
          (_, _) => throw StateError(
            'Protected downloads must use guarded transport',
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return _Harness(
      container: container,
      profiles: profiles,
      profile: profile,
      downloader: downloader,
      media: transport,
      destination: destination,
      detail: html,
    );
  }
}
