import 'dart:async';
import 'dart:typed_data';

import 'package:coreutils/coreutils.dart';
import 'package:dio/dio.dart';

import '../../../../configs/network/types.dart';
import '../coordination/api_request_context.dart';

/// Restricts credentials and redirects while borrowing the source transport.
final class SourceMediaHttpClientAdapter implements HttpClientAdapter {
  SourceMediaHttpClientAdapter({
    required this.delegate,
    required this.source,
    required this.current,
    this.replacement = false,
  });

  final HttpClientAdapter delegate;
  final Uri source;
  final bool Function() current;
  final bool replacement;
  final _pending = <Completer<void>>{};
  var _closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.extra[apiMediaRequestKey] != true ||
        !const ['GET', 'HEAD'].contains(options.method.toUpperCase()) ||
        options.data != null ||
        requestStream != null) {
      throw DioException(
        requestOptions: options,
        message: 'Invalid media request',
      );
    }
    final cancelled = Completer<void>();
    _pending.add(cancelled);
    if (cancelFuture != null) {
      unawaited(
        cancelFuture.then(
          (_) {
            if (!cancelled.isCompleted) cancelled.complete();
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!cancelled.isCompleted) cancelled.complete();
          },
        ),
      );
    }
    bool revoked() => _closed || cancelled.isCompleted || !current();
    Never deny() => throw DioException(
      requestOptions: options,
      type: DioExceptionType.cancel,
      message: 'Media access revoked',
    );
    void check() {
      if (revoked()) deny();
    }

    var request = options;
    Uri? previous;
    var redirects = 0;
    var handedOff = false;
    try {
      final first = options.uri;
      final clearanceOrigin =
          replacement && first.scheme == 'https' && first.host != source.host
          ? first.replace(path: '')
          : null;
      while (true) {
        check();
        final uri = request.uri;
        if (!_validUri(uri) ||
            (previous?.scheme == 'https' && uri.scheme != 'https')) {
          throw DioException(
            requestOptions: options,
            message: 'Invalid media destination',
          );
        }
        final trusted =
            !replacement && MediaRequest.permitsSourceHeaders(uri, source);
        final headers = trusted
            ? Map<String, dynamic>.of(request.headers)
            : MediaRequest.filterSourceHeaders(
                request.headers,
                source: source,
                destination: uri,
              );
        // A replacement may carry its own host-only public clearance. Never
        // restore a cookie from the initial request after a rejected hop.
        if (clearanceOrigin != null &&
            MediaRequest.permitsSourceHeaders(uri, clearanceOrigin)) {
          final cookie = request.headers['cookie'];
          if (cookie is String) {
            final clearance = CookieUtils.parseCookieHeader(
              cookie,
            )['cf_clearance'];
            if (clearance != null && clearance.isNotEmpty) {
              headers['cookie'] = 'cf_clearance=$clearance';
            }
          }
        }
        final fetch = delegate.fetch(
          request.copyWith(headers: headers, followRedirects: false),
          null,
          cancelled.future,
        );
        final body = await Future.any<ResponseBody?>([
          fetch,
          cancelled.future.then((_) => null),
        ]);
        if (body == null || revoked()) {
          // The delegate may still return a body after losing the race.
          fetch
              .then((lateBody) => lateBody.stream.listen(null).cancel())
              .ignore();
          deny();
        }
        final location = [
          for (final entry in body.headers.entries)
            if (entry.key.toLowerCase() == 'location') ...entry.value,
        ];
        final redirect = const [
          301,
          302,
          303,
          307,
          308,
        ].contains(body.statusCode);
        if (!redirect || !options.followRedirects || location.isEmpty) {
          final original = body.stream;
          body.stream = _guardStream(original, cancelled, check);
          handedOff = true;
          return body;
        }
        await body.stream.listen(null).cancel();
        check();
        if (location.length != 1 || redirects++ >= options.maxRedirects) {
          throw DioException(
            requestOptions: options,
            message: 'Invalid media redirect',
          );
        }
        previous = uri;
        request = request.copyWith(
          path: uri.resolve(location.single).toString(),
          baseUrl: '',
          queryParameters: const {},
          headers: headers,
        );
      }
    } catch (_) {
      // An abort can beat the cancellation signal to the headers.
      check();
      rethrow;
    } finally {
      if (!handedOff) _finish(cancelled);
    }
  }

  Stream<Uint8List> _guardStream(
    Stream<Uint8List> stream,
    Completer<void> cancelled,
    void Function() check,
  ) {
    final output = StreamController<Uint8List>();
    late final StreamSubscription<Uint8List> upstream;
    Future<void>? cleanup;

    Future<void> release() async {
      _finish(cancelled);
      try {
        await upstream.cancel();
      } catch (_) {
        // An abort during cleanup must not replace the terminal event or
        // escape after the downstream subscription has been disposed.
      }
    }

    Future<void> stop() => cleanup ??= release();

    // Downstream disposal is silent. Revocation, including an abort or EOF
    // racing it, must instead fail any reader still waiting for the body.
    void forward({Uint8List? data, Object? error, StackTrace? stack}) {
      if (cleanup != null) return;
      try {
        check();
        if (data != null) {
          output.add(data);
          return;
        }
        if (error != null) output.addError(error, stack);
      } catch (e, trace) {
        output.addError(e, trace);
      }
      unawaited(output.close());
      unawaited(stop());
    }

    output.onListen = () {
      upstream = stream.listen(
        (data) => forward(data: data),
        onError: (Object error, StackTrace stack) =>
            forward(error: error, stack: stack),
        onDone: forward,
      );
      unawaited(cancelled.future.then((_) => forward()));
    };
    output.onPause = () => upstream.pause();
    output.onResume = () => upstream.resume();
    output.onCancel = stop;
    return output.stream;
  }

  void _finish(Completer<void> cancelled) {
    _pending.remove(cancelled);
    if (!cancelled.isCompleted) cancelled.complete();
  }

  bool _validUri(Uri uri) =>
      const ['http', 'https'].contains(uri.scheme) &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;

  @override
  void close({bool force = false}) {
    _closed = true;
    for (final cancellation in _pending.toList()) {
      if (!cancellation.isCompleted) cancellation.complete();
    }
    _pending.clear();
  }
}
