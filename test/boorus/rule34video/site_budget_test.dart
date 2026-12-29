import 'dart:async';
import 'dart:typed_data';

import 'package:boorusama/boorus/rule34video/account/client_provider.dart';
import 'package:boorusama/boorus/rule34video/account/session.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

class _Transport implements HttpClientAdapter {
  _Transport(this.clock);

  final FakeAsync clock;
  final starts = <(String, Duration)>[];
  final pending = <Completer<ResponseBody>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    starts.add((options.uri.path, clock.elapsed));
    final result = Completer<ResponseBody>();
    pending.add(result);
    return result.future;
  }

  void respond(int status) {
    pending
        .removeAt(0)
        .complete(
          ResponseBody.fromString(
            '',
            status,
            headers: {
              if (status == 429) 'Retry-After': ['12'],
            },
          ),
        );
    clock.flushMicrotasks();
  }

  @override
  void close({bool force = false}) {}
}

class _Site {
  _Site(this.clock);

  final FakeAsync clock;
  late final transport = _Transport(clock);
  late final coordinator = ApiRequestCoordinator(elapsed: () => clock.elapsed);
  final failures = <Object>[];

  void request(
    String path, {
    bool passive = false,
    void Function()? onStart,
    HttpClientAdapter? delegate,
  }) {
    final adapter = CoordinatedHttpClientAdapter(
      delegate ?? transport,
      coordinator,
    );
    final context = ApiRequestContext(
      requestClass: passive
          ? ApiRequestClass.automatic
          : ApiRequestClass.interactive,
      onStarted: onStart,
    );
    final options = RequestOptions(
      path: 'https://rule34video.com/$path/',
      extra: {apiRequestContextKey: context},
    );
    unawaited(
      adapter
          .fetch(options, null, null)
          .then<void>(
            (body) => body.stream.drain<void>(),
            onError: (Object error) => failures.add(error),
          ),
    );
    clock.flushMicrotasks();
  }
}

void main() {
  test(
    'data meter counts dispatched retries but not cancelled queue entries',
    () {
      fakeAsync((clock) {
        final site = _Site(clock);
        var count = 0;
        site.coordinator.onVideoDataDispatch = () => count++;
        site.request('video/18');
        expect(count, 1);
        final token = CancelToken();
        final adapter = CoordinatedHttpClientAdapter(
          site.transport,
          site.coordinator,
        );
        final queued = RequestOptions(
          path: 'https://rule34video.com/video/19/',
          cancelToken: token,
        );
        unawaited(
          adapter
              .fetch(queued, null, token.whenCancel)
              .then<void>(
                (_) => fail('Cancelled request escaped'),
                onError: (Object error) => site.failures.add(error),
              ),
        );
        clock.flushMicrotasks();
        expect(
          site.coordinator.snapshot(ApiQuotaKey.fromUri(queued.uri)).queued,
          1,
        );
        token.cancel();
        site.transport.respond(500);
        site.request('video/18');
        expect(count, 1);
        clock.elapse(const Duration(seconds: 2));
        expect(site.failures.single, isA<DioException>());
        expect(site.transport.starts.map((entry) => entry.$1), [
          '/video/18/',
          '/video/18/',
        ]);
        expect(count, 2);
        site.transport.respond(200);
        site.coordinator.dispose();
      });
    },
  );

  test('locally rejected signed request never reaches the meter', () {
    fakeAsync((clock) {
      final site = _Site(clock);
      var count = 0;
      site.coordinator.onVideoDataDispatch = () => count++;
      site.request(
        'video/42/fixture',
        delegate: createRule34VideoAccountHttpAdapter(
          site.transport,
          cookies: Rule34VideoSessionCookies(
            member: 'fixture-member',
            phpSession: 'fixture-session',
            csrfToken: 'fixture-csrf',
          ),
          current: () => false,
        ),
      );
      expect(site.failures.single, isA<DioException>());
      expect(site.transport.starts, isEmpty);
      expect(count, 0);
      site.coordinator.dispose();
    });
  });

  for (final status in [429, 403]) {
    test('discarded account $status still reaches the shared budget once', () {
      fakeAsync((clock) {
        final site = _Site(clock);
        var count = 0;
        site.coordinator.onVideoDataDispatch = () => count++;
        var current = true;
        final token = CancelToken();
        final guard = createRule34VideoAccountHttpAdapter(
          site.transport,
          cookies: Rule34VideoSessionCookies(
            member: 'fixture-member',
            phpSession: 'fixture-session',
            csrfToken: 'fixture-csrf',
          ),
          current: () => current,
          onCookies: (_) async => fail('Discarded cookies'),
        );
        final account = CoordinatedHttpClientAdapter(guard, site.coordinator);
        final options = RequestOptions(
          path: 'https://rule34video.com/video/42/fixture/',
          cancelToken: token,
        );
        DioException? cancelled;
        unawaited(
          account
              .fetch(options, null, token.whenCancel)
              .then<void>(
                (_) => fail('Discarded response escaped'),
                onError: (Object error) {
                  cancelled = error as DioException;
                },
              ),
        );
        clock.flushMicrotasks();
        final profileB = BooruConfig.defaultConfig(
          booruType: BooruType.rule34video,
          url: 'https://rule34video.com/',
          customDownloadFileNameFormat: null,
        );
        final public = createRule34VideoPublicHttpAdapter(
          site.transport,
          profileB.auth,
        );
        void readPublic() => site.request(
          'latest-updates',
          passive: status == 403,
          delegate: public,
        );
        readPublic();
        expect(count, 1);
        final key = ApiQuotaKey.fromUri(options.uri);
        expect(site.coordinator.snapshot(key).queued, 1);
        if (status == 429) {
          current = false;
        } else {
          token.cancel();
        }
        clock.elapse(const Duration(seconds: 3));
        var discarded = false;
        final payload = StreamController<Uint8List>(
          onCancel: () {
            discarded = true;
            return Future<void>.value();
          },
        )..add(Uint8List.fromList('private fixture'.codeUnits));
        unawaited(payload.close());
        site.transport.pending
            .removeAt(0)
            .complete(
              ResponseBody(
                payload.stream,
                status,
                headers: {
                  'Set-Cookie': ['fixture=private'],
                  if (status == 429) 'Retry-After': ['12'],
                },
              ),
            );
        clock.flushMicrotasks();
        expect(discarded, isTrue);
        expect(cancelled?.type, DioExceptionType.cancel);
        expect(cancelled!.response, isNull);
        expect(
          cancelled!.requestOptions.headers.containsKey('Cookie'),
          isFalse,
        );
        if (status == 429) {
          clock.elapse(const Duration(milliseconds: 11999));
          expect(site.transport.starts, hasLength(1));
          expect(site.failures.single, isA<ApiCooldownException>());
          readPublic();
          expect(site.transport.starts, hasLength(1));
          clock.elapse(const Duration(milliseconds: 1));
          readPublic();
          expect(site.transport.starts.last, (
            '/latest-updates/',
            const Duration(seconds: 15),
          ));
          site.transport.respond(200);
        } else {
          expect(site.transport.starts, hasLength(2));
          site.transport.respond(403);
          readPublic();
          clock.elapse(const Duration(seconds: 2));
          expect(site.transport.starts, hasLength(2));
          expect(site.failures.single, isA<ApiRequestDeferredException>());
        }
        site.coordinator.dispose();
      });
    });
  }

  test(
    'visible reads precede queued automation at physical start intervals',
    () {
      fakeAsync((clock) {
        final site = _Site(clock);
        site.request(
          'latest-updates',
          onStart: () {
            clock.elapseBlocking(const Duration(milliseconds: 300));
          },
        );
        site.request('latest-updates/2', passive: true);
        site.request('video/18');
        site.transport.respond(200);
        clock.elapse(const Duration(milliseconds: 1999));
        expect(site.transport.starts, hasLength(1));
        clock.elapse(const Duration(milliseconds: 1));
        expect(site.transport.starts.last, (
          '/video/18/',
          const Duration(milliseconds: 2300),
        ));
        site.transport.respond(200);
        clock.elapse(const Duration(seconds: 2));
        expect(site.transport.starts.last.$1, '/latest-updates/2/');
        site.transport.respond(200);
        site.coordinator.dispose();
      });
    },
  );

  test(
    'repeated denials pause queued and new automation but not explicit reads',
    () {
      fakeAsync((clock) {
        final site = _Site(clock);
        site.request('video/18');
        site.transport.respond(403);
        site.request('video/19');
        site.request('latest-updates', passive: true);
        clock.elapse(const Duration(seconds: 2));
        site.transport.respond(403);
        site.request('latest-updates/2', passive: true);
        site.request('video/20');
        clock.elapse(const Duration(seconds: 4));
        expect(site.transport.starts.map((entry) => entry.$1), [
          '/video/18/',
          '/video/19/',
          '/video/20/',
        ]);
        expect(
          site.failures.whereType<ApiRequestDeferredException>(),
          hasLength(2),
        );
        site.transport.respond(200);
        clock.elapse(const Duration(minutes: 1));
        site.request('latest-updates', passive: true);
        expect(site.transport.starts, hasLength(4));
        site.transport.respond(200);
        site.coordinator.dispose();
      });
    },
  );

  test(
    'Rule34Video denials leave unrelated engine automation eligible',
    () async {
      final coordinator = ApiRequestCoordinator();
      addTearDown(coordinator.dispose);
      final video = ApiQuotaKey.fromUri(Uri.https('rule34video.com'));
      final other = ApiQuotaKey.fromUri(Uri.https('danbooru.donmai.us'));
      coordinator
        ..recordForbidden(video)
        ..recordForbidden(video)
        ..recordForbidden(other)
        ..recordForbidden(other);
      const background = ApiRequestContext(
        requestClass: ApiRequestClass.automatic,
      );
      await expectLater(
        coordinator.acquire(video, context: background),
        throwsA(isA<ApiRequestDeferredException>()),
      );
      (await coordinator.acquire(other, context: background)).release();
    },
  );

  test('Retry-After stops queued and new reads across clients', () {
    fakeAsync((clock) {
      final site = _Site(clock);
      site.request('latest-updates', passive: true);
      site.request('video/18');
      site.transport.respond(429);
      clock.elapse(const Duration(seconds: 11));
      site.request('video/19');
      expect(site.transport.starts, hasLength(1));
      expect(site.failures.whereType<ApiCooldownException>(), hasLength(2));
      clock.elapse(const Duration(seconds: 1));
      site.request('video/20');
      expect(site.transport.starts, hasLength(2));
      site.transport.respond(200);
      site.coordinator.dispose();
    });
  });
}
