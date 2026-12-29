import 'dart:convert';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:coreutils/coreutils.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/client/coordination.dart';
import '../../../core/http/client/providers.dart';
import 'session.dart';
import 'automatic_sign_in.dart';

final rule34VideoAccountClientProvider =
    Provider.family<Rule34VideoAccountClient?, String>(
      (ref, profileId) {
        final sessionProvider = rule34VideoSessionProvider(profileId);
        final session = _currentSession(ref.watch(sessionProvider));
        if (session == null) return null;

        var active = true;
        final dio = _accountDio(
          ref,
          session.cookies,
          readCookies: () => session.cookies,
          onCookies: (updated) async {
            try {
              await ref.read(sessionProvider.notifier).rotate(session, updated);
            } catch (_) {
              // A storage failure must not mask an acknowledged account action.
            }
          },
          current: () =>
              active &&
              identical(_currentSession(ref.read(sessionProvider)), session),
        );
        ref.onDispose(() {
          active = false;
          dio.close(force: true);
        });
        return Rule34VideoAccountClient(
          dio,
          expectedAccountId: session.accountId,
        );
      },
      dependencies: [
        rule34VideoSessionProvider,
        defaultUserAgentProvider,
        apiRequestCoordinatorProvider,
      ],
    );

final rule34VideoRemoteSignOutProvider =
    Provider<Future<void> Function(Rule34VideoSession, bool Function())>(
      (ref) => (session, current) async {
        final dio = _accountDio(ref, session.cookies, current: current);
        try {
          await Rule34VideoAccountClient(
            dio,
            expectedAccountId: session.accountId,
          ).logout();
        } finally {
          dio.close(force: true);
        }
      },
    );

Rule34VideoSession? _currentSession(AsyncValue<Rule34VideoSession?> value) =>
    value.isLoading ? null : value.asData?.value;

Dio _accountDio(
  Ref ref,
  Rule34VideoSessionCookies cookies, {
  required bool Function() current,
  Rule34VideoSessionCookies Function()? readCookies,
  Future<void> Function(Rule34VideoSessionCookies)? onCookies,
}) {
  final dio = newGenericDio(
    baseUrl: rule34VideoSite.toString(),
    userAgent: ref.read(defaultUserAgentProvider),
  );
  dio.options.followRedirects = false;
  dio.options.extra[privateRequestDiagnosticsKey] = true;
  dio.httpClientAdapter = createRule34VideoAccountHttpAdapter(
    dio.httpClientAdapter,
    cookies: cookies,
    current: current,
    readCookies: readCookies,
    onCookies: onCookies,
  );
  // The guard runs immediately before the actual exchange, after the delay
  // imposed by the shared public and account origin quota.
  coordinateApiDio(dio, ref.read(apiRequestCoordinatorProvider));
  return dio;
}

HttpClientAdapter createRule34VideoAccountHttpAdapter(
  HttpClientAdapter delegate, {
  required Rule34VideoSessionCookies cookies,
  required bool Function() current,
  Rule34VideoSessionCookies Function()? readCookies,
  Future<void> Function(Rule34VideoSessionCookies)? onCookies,
}) => _Rule34VideoAccountHttpAdapter(
  delegate,
  readCookies ?? (() => cookies),
  current,
  onCookies,
);

const _accountHeaders = {
  'authorization',
  'content-length',
  'cookie',
  'proxy-authorization',
  'origin',
  'referer',
  'transfer-encoding',
  'x-playlist-csrf',
};

// Remember video denials across route disposal, not across sign-ins.
final _deniedVideos = Expando<Set<int>>();
final _statusDenial = Expando<void Function()>();

// Grant passive access only to the scoped viewer read, never to an arbitrary
// account request issued with a preload priority.
final _viewerReads = Expando<({int id, void Function() deny})>();

Future<({Rule34VideoDetail detail, Rule34VideoAccountVideoState status})>
readRule34VideoViewerDetail(
  Rule34VideoAccountClient client,
  Rule34VideoSession session, {
  required int id,
  required String path,
  required ApiRequestContext context,
  required bool retry,
}) async {
  final denied = _deniedVideos[session] ??= <int>{};
  if (!retry && denied.contains(id)) {
    throw const Rule34VideoViewerDenied();
  }
  _viewerReads[context] = (id: id, deny: () => denied.add(id));
  try {
    final result = await runWithApiRequestContext(
      context,
      () =>
          client.viewerDetail(id, path: path, cancelToken: context.cancelToken),
    );
    if (retry && (context.canStart?.call() ?? false)) denied.remove(id);
    return result;
  } finally {
    _viewerReads[context] = null;
  }
}

final class Rule34VideoViewerDenied implements Exception {
  const Rule34VideoViewerDenied();
}

Future<Rule34VideoAccountVideoState?> readRule34VideoStatus(
  Rule34VideoAccountClient client,
  Rule34VideoSession session, {
  required int id,
  required String path,
  required CancelToken token,
  required bool Function() automatic,
  required bool Function() current,
}) async {
  final denied = _deniedVideos[session] ??= <int>{};
  if (automatic() && denied.contains(id)) return null;
  final context = ApiRequestContext(
    requestClassResolver: () =>
        automatic() ? ApiRequestClass.automatic : ApiRequestClass.userInitiated,
    replaySafety: ApiReplaySafety.safeRead,
    cancelToken: token,
    canStart: () => current() && (!automatic() || !denied.contains(id)),
    allowCooldownRetry: false,
  );
  _statusDenial[context] = () => denied.add(id);
  try {
    final result = await runWithApiRequestContext(
      context,
      () => client.videoState(id, path: path, cancelToken: token),
    );
    if (!automatic() && current()) denied.remove(id);
    return result;
  } on DioException catch (error) {
    if (error.response?.statusCode == 403) denied.add(id);
    rethrow;
  }
}

final class _Rule34VideoAccountHttpAdapter with DiscardedResponseAccounting {
  _Rule34VideoAccountHttpAdapter(
    this._delegate,
    this._readCookies,
    this._current,
    this._onCookies,
  );

  final HttpClientAdapter _delegate;
  final Rule34VideoSessionCookies Function() _readCookies;
  final bool Function() _current;
  final Future<void> Function(Rule34VideoSessionCookies)? _onCookies;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    final route = rule34VideoAccountRequest(
      uri: uri,
      method: options.method,
      data: options.data,
    );
    final context =
        options.extra[apiRequestContextKey] as ApiRequestContext? ??
        ApiRequestContext.current();
    if (!_current() || (options.cancelToken?.isCancelled ?? false)) {
      throw _cancelled(options);
    }
    final protectedForm =
        route == Rule34VideoAccountRequest.favoriteMutation ||
        route == Rule34VideoAccountRequest.subscriptionMutation;
    final vote = route == Rule34VideoAccountRequest.voteMutation;
    final form = protectedForm || vote;
    final playlistCsrf = options.headers.entries
        .where((entry) => entry.key.toLowerCase() == 'x-playlist-csrf')
        .singleOrNull
        ?.value;
    final viewer = _viewerReads[context];
    if (viewer != null &&
        (route != Rule34VideoAccountRequest.videoState ||
            rule34VideoIdFromPath(uri.path) != viewer.id ||
            (context.requestClass != ApiRequestClass.preload &&
                context.requestClass != ApiRequestClass.interactive) ||
            context.cancelToken == null ||
            !identical(context.cancelToken, options.cancelToken) ||
            context.canStart?.call() != true)) {
      throw _cancelled(options);
    }
    final statusDenied = _statusDenial[context];
    // videoState can also verify an ambiguous account identity at the root.
    final statusRead =
        statusDenied != null &&
        (route == Rule34VideoAccountRequest.videoState ||
            route == Rule34VideoAccountRequest.identity);
    if (route == null ||
        (context.isPassive && !statusRead && viewer == null) ||
        options.extra[apiMediaRequestKey] == true ||
        (!form && requestStream != null) ||
        (form &&
            options.contentType?.split(';').first !=
                Headers.formUrlEncodedContentType) ||
        (protectedForm &&
            (playlistCsrf is! String ||
                !isRule34VideoPlaylistCsrf(playlistCsrf)))) {
      throw DioException(
        requestOptions: _safeOptions(options),
        message: 'Rule34Video account request unavailable',
      );
    }

    final cookies = _readCookies();
    final headers = _safeHeaders(options);
    headers['Cookie'] = cookies.cookieHeader;
    headers['Referer'] = form
        ? rule34VideoSite.resolve(uri.path).toString()
        : rule34VideoSite.toString();
    if (protectedForm) headers[rule34VideoPlaylistCsrfHeader] = playlistCsrf;
    if (form) headers['Origin'] = rule34VideoSite.origin;
    Map<String, Object?>? body;
    Stream<Uint8List>? stream;
    if (form) {
      body = {
        ...options.data as Map<String, Object?>,
        if (vote) 'csrf_token': cookies.csrfToken,
      };
      final encoded = utf8.encode(Uri(queryParameters: body).query);
      headers[Headers.contentLengthHeader] = encoded.length;
      stream = Stream.value(encoded);
    }

    final scoped = options.copyWith(
      headers: headers,
      data: body,
      followRedirects: false,
    );
    final ResponseBody response;
    try {
      recordGuardedDispatch(options);
      response = await _delegate.fetch(scoped, stream, cancelFuture);
    } on DioException catch (error) {
      throw DioException(
        requestOptions: _safeOptions(options),
        type: error.type,
        message: 'Rule34Video account transport failed',
      );
    }
    // Mark denial before the permit can pass to another queued viewer.
    if (response.statusCode == 403) {
      statusDenied?.call();
      viewer?.deny();
    }
    if (!_current() || (options.cancelToken?.isCancelled ?? false)) {
      recordDiscardedResponse(options, response);
      await response.stream.listen(null).cancel();
      throw _cancelled(options);
    }
    if (_onCookies case final update?) {
      final setCookies = response.headers['set-cookie'];
      if (setCookies != null &&
          response.statusCode >= 200 &&
          response.statusCode < 400) {
        final jar = Rule34VideoCookieJar(cookies)
          ..accept(
            setCookies,
            defaultPathIsRoot: uri.path.lastIndexOf('/') <= 0,
          );
        if (jar.session case final refreshed?
            when !cookies.matches(refreshed)) {
          await update(refreshed);
        }
      }
    }
    return response;
  }

  @override
  void close({bool force = false}) => _delegate.close(force: force);
}

Map<String, dynamic> _safeHeaders(RequestOptions options) =>
    Map<String, dynamic>.of(options.headers)
      ..removeWhere((name, _) => _accountHeaders.contains(name.toLowerCase()));

RequestOptions _safeOptions(RequestOptions options) =>
    options.copyWith(headers: _safeHeaders(options));

DioException _cancelled(RequestOptions options) => DioException(
  requestOptions: _safeOptions(options),
  type: DioExceptionType.cancel,
);
