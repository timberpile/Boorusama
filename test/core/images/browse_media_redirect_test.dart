import 'dart:io' as io;
import 'dart:typed_data';

import 'package:boorusama/boorus/hydrus/hydrus.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/ddos/handler/providers.dart';
import 'package:boorusama/core/ddos/handler/types.dart';
import 'package:boorusama/core/ddos/solver/types.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/http/client/providers.dart';
import 'package:boorusama/core/http/client/src/data/source_media_http_adapter.dart';
import 'package:boorusama/core/http/client/types.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_grid_item.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/foundation/info/device_info.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:boorusama/foundation/platform.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart' show Mock;

import '../posts/details/progressive_image_test_utils.dart' as images;

const _root = 'https://site.example.test/';
const _base = '${_root}app/';
const _sibling = 'https://img.example.test/';
const _port = 'https://site.example.test:8443/app/';
const _key = 'hydrus-client-api-access-key';
const _session = 'session=fixture';
const _clearance = 'cf_clearance=destination';

void main() {
  for (final (name, hops) in const <(String, List<(String, String?)>)>[
    (
      'bad-%FF.jpg with protection retry',
      [('${_base}bad-%FF.jpg', null), ('${_base}bad-%FF.jpg', null)],
    ),
    (
      'valid encoded redirect',
      [('${_base}normal.jpg', _session), ('$_base%C3%A9.jpg', _session)],
    ),
    (
      'source redirect through a rejected path',
      [
        ('${_base}thumbnail.jpg', _session),
        ('${_base}next.jpg', _session),
        ('$_base%FF.jpg', null),
        ('${_base}final.jpg', null),
      ],
    ),
    (
      'malformed sibling with protection retry',
      [('${_sibling}bad-%FF.jpg', null), ('${_sibling}bad-%FF.jpg', null)],
    ),
    (
      'sibling clearance followed by a malformed hop',
      [
        ('${_sibling}start.jpg', _clearance),
        ('${_sibling}next.jpg', _clearance),
        ('$_sibling%FF.jpg', null),
        ('${_sibling}final.jpg', null),
      ],
    ),
    (
      'outside the installation',
      [
        ('${_root}media/%C3%A9.jpg', null),
        ('${_root}media/actual.jpg', null),
      ],
    ),
    (
      'alternate port',
      [('${_port}normal.jpg', null), ('$_port%C3%A9.jpg', null)],
    ),
  ]) {
    testWidgets('Browse checks source headers for $name', (tester) async {
      final config = BooruConfig.defaultConfig(
        booruType: BooruType.hydrus,
        url: _base,
        customDownloadFileNameFormat: null,
      ).copyWith(apiKey: 'fixture').auth;
      final container = _container();
      addTearDown(container.dispose);
      final connection = _Connection();
      final dio = container.read(dioForWidgetProvider(config));
      addTearDown(() => dio.close(force: true));
      final coordinated = dio.httpClientAdapter as CoordinatedHttpClientAdapter;
      (coordinated.delegate as IOHttpClientAdapter).createHttpClient = () =>
          connection;
      final replacement = container.listen(
        mediaOverrideDioProvider(config),
        (_, _) {},
      );
      final transport = replacement.read().httpClientAdapter;
      final raw = transport is SourceMediaHttpClientAdapter
          ? transport.delegate
          : transport;
      (raw as IOHttpClientAdapter).createHttpClient = () => connection;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: images.testApp(
            PostGridImage(
              config: config,
              media: GridThumbnailMedia(url: hops.first.$1, aspectRatio: 1),
            ),
          ),
        ),
      );
      final requests = connection.requests;
      await tester.runAsync(
        () => images.pumpUntil(
          tester,
          () => requests.isNotEmpty && requests.first.headers.values.isNotEmpty,
          reason: 'initial outgoing image headers',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(requests.first.headers.values['cookie']?.single, hops.first.$2);
      expect(requests.first.followRedirects, isFalse);
      await tester.runAsync(
        () => images.waitForPixel(tester, [0, 0, 255, 255]),
      );
      expect(requests, hasLength(hops.length));
      for (final (index, request) in requests.indexed) {
        final (url, cookie) = hops[index];
        expect(request.uri, Uri.parse(url));
        expect(request.followRedirects, isFalse);
        final headers = request.headers.values;
        expect(headers['cookie']?.single, cookie);
        expect(headers[_key]?.single, cookie == _session ? 'fixture' : null);
        expect(headers['user-agent'], ['grid']);
        expect(headers['referer'], [_root]);
      }

      // An ordinary data request on the same client still needs admission and
      // its own source credentials even after a filtered image redirect.
      var starts = 0;
      final response = await tester.runAsync(
        () => runWithApiRequestContext(
          ApiRequestContext(onStarted: () => starts++),
          () => dio.get<String>(
            '${_base}api',
            options: Options(responseType: ResponseType.plain),
          ),
        ).timeout(const Duration(seconds: 10)),
      );
      expect(tester.takeException(), isNull);
      expect(starts, 1);
      expect(response?.data, 'ok');
      expect(requests.last.headers.values[_key], ['fixture']);
      expect(requests.last.headers.values['cookie'], ['session=fixture']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      tester.binding.imageCache.clear();
    });
  }
}

ProviderContainer _container() => ProviderContainer(
  overrides: [
    booruEngineRegistryProvider.overrideWith((ref) {
      final components = createHydrus();
      return BooruEngineRegistry()..register(
        BooruType.hydrus,
        BooruEngine(
          booru: components.parser.parse(),
          builder: components.createBuilder(),
          repository: components.createRepository(ref),
        ),
      );
    }),
    httpDdosProtectionBypassProvider.overrideWithValue(_Protection()),
    publicReadProtectionHandlerProvider.overrideWithValue(_Protection()),
    cachedBypassDdosHeadersProvider.overrideWith(
      (ref, url) => const {'Referer': _root},
    ),
    loggerProvider.overrideWithValue(_Logger()),
    defaultUserAgentProvider.overrideWithValue('grid'),
    defaultNetworkProtocolInfoProvider.overrideWith(
      (ref, config) => NetworkProtocolInfo.generic(
        appPlatform: AppPlatform.linux,
      ),
    ),
    deviceInfoProvider.overrideWithValue(const DeviceInfo()),
    automaticMediaLoadingEnabledProvider.overrideWithValue(true),
    imageListingSettingsProvider.overrideWithValue(
      Settings.defaultSettings.listing,
    ),
    defaultImageCacheManagerProvider.overrideWithValue(
      images.TestImageCache({}),
    ),
  ],
);

// Only the connection below Dio's IO adapter is replaced. The widget uses the
// registered Hydrus repository, its default headers and the production client.
class _Connection extends Mock implements io.HttpClient {
  final requests = <_Request>[];

  @override
  Future<io.HttpClientRequest> openUrl(String method, Uri url) async {
    final request = _Request(url);
    requests.add(request);
    return request;
  }
}

class _Request extends Mock implements io.HttpClientRequest {
  _Request(this.uri);
  @override
  final Uri uri;
  final _headers = _Headers();
  @override
  _Headers get headers => _headers;
  @override
  var followRedirects = true;

  @override
  Future<io.HttpClientResponse> close() async {
    final location = switch (uri.path) {
      '/media/%C3%A9.jpg' => 'actual.jpg',
      '/start.jpg' => 'next.jpg',
      '/next.jpg' => '%FF.jpg',
      '/%FF.jpg' => 'final.jpg',
      '/app/normal.jpg' => '%C3%A9.jpg',
      '/app/thumbnail.jpg' => 'next.jpg',
      '/app/next.jpg' => '%FF.jpg',
      '/app/%FF.jpg' => 'final.jpg',
      _ => null,
    };
    return _Response(location, api: uri.path == '/app/api');
  }
}

class _Headers extends Fake implements io.HttpHeaders {
  final values = <String, List<String>>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name.toLowerCase()] = [value.toString()];
  }

  @override
  void forEach(void Function(String name, List<String> values) action) =>
      values.forEach(action);
}

class _Response extends Fake implements io.HttpClientResponse {
  _Response(this.location, {required this.api}) {
    if (location != null) headers.set('location', location!);
    headers.set('content-type', api ? 'text/plain' : 'image/png');
  }

  final String? location;
  final bool api;
  @override
  final headers = _Headers();
  @override
  int get statusCode => isRedirect ? 302 : 200;
  @override
  bool get isRedirect => location != null;
  @override
  List<io.RedirectInfo> get redirects => const [];
  @override
  String get reasonPhrase => isRedirect ? 'Found' : 'OK';
  @override
  Stream<R> cast<R>() => Stream.value(
    api ? Uint8List.fromList('ok'.codeUnits) : images.targetPng,
  ).cast<R>();
}

class _Logger extends Mock implements Logger {}

class _Protection extends Mock implements HttpProtectionHandler {
  @override
  ProtectionAttempt beginAttempt(Uri uri, ProtectionSource source) =>
      ProtectionAttempt(source: source, host: uri.host);

  @override
  Future<Map<String, String>> prepareRequestHeaders(
    Uri uri,
    Map<String, String> headers, {
    ProtectionAttempt? attempt,
  }) async => {
    ...headers,
    // Model a .example.test domain session even on the replacement client.
    'cookie': uri.host == 'img.example.test'
        ? '$_session; $_clearance'
        : _session,
  };

  @override
  Future<void> confirmRetry(Uri uri, ProtectionAttempt attempt) async {}

  @override
  Future<bool> handleResponse(
    HttpResponse response, {
    ProtectionAttempt? attempt,
    Uri? challengeUri,
  }) async => challengeUri?.path.endsWith('/bad-%FF.jpg') ?? false;
}
