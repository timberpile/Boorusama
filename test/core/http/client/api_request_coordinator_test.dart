import 'package:boorusama/core/http/client/coordination.dart';
import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Rule34Video serializes HTML starts and honors site cooldown', () {
    fakeAsync((time) {
      final coordinator = ApiRequestCoordinator(elapsed: () => time.elapsed);
      final key = ApiQuotaKey.fromUri(Uri.https('rule34video.com'));
      final starts = <Duration>[];
      late ApiRequestPermit first;
      coordinator.acquire(key).then((permit) {
        first = permit;
        starts.add(time.elapsed);
      });
      coordinator.acquire(key).then((permit) {
        starts.add(time.elapsed);
        permit.release();
      });
      time.flushMicrotasks();
      first.release();
      time.elapse(const Duration(seconds: 1));
      expect(starts, [Duration.zero]);
      time.elapse(const Duration(seconds: 1));
      expect(starts, [Duration.zero, const Duration(seconds: 2)]);

      coordinator.recordRateLimit(key, retryAfter: '5');
      time.elapse(const Duration(seconds: 4));
      expect(coordinator.cooldownRemaining(key), const Duration(seconds: 1));
      var blocked = false;
      coordinator
          .acquire(key)
          .then(
            (permit) => permit.release(),
            onError: (Object error) {
              blocked = error is ApiCooldownException;
            },
          );
      time.flushMicrotasks();
      expect(blocked, isTrue);
      coordinator.dispose();
    });
  });

  for (final (host, interval) in [
    ('api.rule34.xxx', const Duration(seconds: 2)),
    ('rule34.xxx', const Duration(seconds: 2)),
    ('danbooru.donmai.us', const Duration(milliseconds: 1250)),
    ('safebooru.donmai.us', const Duration(milliseconds: 1250)),
    ('gelbooru.com', const Duration(milliseconds: 1250)),
    ('safebooru.org', const Duration(milliseconds: 1250)),
    ('other.test', const Duration(milliseconds: 1250)),
  ]) {
    test(
      'paces bulk transfers for $host while interactive work and other sites can continue',
      () {
        fakeAsync((time) {
          final coordinator = ApiRequestCoordinator(
            elapsed: () => time.elapsed,
          );
          final key = ApiQuotaKey.fromUri(Uri.parse('https://$host'));
          final starts = <Duration>[];
          for (var i = 0; i < 3; i++) {
            coordinator
                .acquire(
                  key,
                  context: const ApiRequestContext(
                    requestClass: ApiRequestClass.bulkTransfer,
                  ),
                )
                .then((permit) {
                  starts.add(time.elapsed);
                  permit.release();
                });
          }
          time.flushMicrotasks();
          expect(starts, [Duration.zero]);
          var interactive = false;
          var otherSite = false;
          coordinator.acquire(key).then((permit) {
            interactive = true;
            permit.release();
          });
          coordinator
              .acquire(
                ApiQuotaKey.fromUri(Uri.parse('https://independent.test')),
                context: const ApiRequestContext(
                  requestClass: ApiRequestClass.bulkTransfer,
                ),
              )
              .then((permit) {
                otherSite = true;
                permit.release();
              });
          time.flushMicrotasks();
          expect(interactive, isTrue);
          expect(otherSite, isTrue);
          time.elapse(interval - const Duration(milliseconds: 1));
          time.flushMicrotasks();
          expect(starts.length, 1);
          time.elapse(const Duration(milliseconds: 1));
          time.flushMicrotasks();
          expect(starts, [Duration.zero, interval]);
          time.elapse(interval);
          time.flushMicrotasks();
          expect(starts.length, 3);
          coordinator.dispose();
        });
      },
    );
  }

  test('Donmai host aliases share admission, cooldowns and queue events', () {
    fakeAsync((time) {
      final now = DateTime.utc(2026, 11, 26);
      final coordinator = ApiRequestCoordinator(
        elapsed: () => time.elapsed,
        now: () => now.add(time.elapsed),
      );
      final main = ApiQuotaKey.fromUri(Uri.https('danbooru.donmai.us'));
      final safe = ApiQuotaKey.fromUri(Uri.https('safebooru.donmai.us'));
      final independent = ApiQuotaKey.fromUri(Uri.https('safebooru.org'));
      expect(main, isNot(safe));
      const bulk = ApiRequestContext(
        requestClass: ApiRequestClass.bulkTransfer,
      );
      final events = <ApiQuotaSnapshot>[];
      coordinator.watch(main).listen(events.add);
      coordinator
          .acquire(main, context: bulk)
          .then((permit) => permit.release());
      var admitted = false;
      coordinator.acquire(safe, context: bulk).then((permit) {
        admitted = true;
        permit.release();
      });
      time.flushMicrotasks();
      expect(admitted, isFalse);
      expect(coordinator.snapshot(main).waiting[ApiWaitReason.bulkPacing], 1);
      expect(events.last.queued, 1);
      expect(events.last.quota, main);
      time.elapse(const Duration(milliseconds: 1250));
      expect(admitted, isTrue);

      final retryAt = coordinator.recordRateLimit(safe, retryAfter: '60');
      expect(coordinator.snapshot(main).retryAt, retryAt);
      expect(coordinator.snapshot(independent).retryAt, isNull);
      coordinator.dispose();
    });
  });

  test('background enrichment uses both the bulk and passive windows', () {
    fakeAsync((time) {
      final coordinator = ApiRequestCoordinator(elapsed: () => time.elapsed);
      final key = ApiQuotaKey.fromUri(Uri.parse('https://api.rule34.xxx'));
      final starts = <Duration>[];
      for (var i = 0; i < 13; i++) {
        coordinator
            .acquire(
              key,
              context: const ApiRequestContext(
                requestClass: ApiRequestClass.automaticBulk,
              ),
            )
            .then((permit) {
              expect(permit.isPassive, isTrue);
              starts.add(time.elapsed);
              permit.release();
            });
      }
      time.flushMicrotasks();
      expect(starts, [Duration.zero]);
      time.elapse(const Duration(seconds: 59));
      expect(starts, [
        for (var i = 0; i < 12; i++) Duration(seconds: i * 2),
      ]);
      expect(coordinator.snapshot(key).waiting[ApiWaitReason.passiveBudget], 1);
      time.elapse(const Duration(seconds: 1));
      expect(starts.last, const Duration(minutes: 1));
      expect(coordinator.snapshot(key).queued, 0);
      coordinator.dispose();
    });
  });

  test('expired admission is separate from live-owner cancellation', () {
    fakeAsync((time) {
      final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
      final key = ApiQuotaKey.fromUri(Uri.parse('https://budget.test'));
      final held = <ApiRequestPermit>[];
      for (var i = 0; i < 4; i++) {
        c.acquire(key).then(held.add);
      }
      time.flushMicrotasks();
      var admit = true;
      Object? failure;
      c
          .acquire(
            key,
            context: ApiRequestContext(
              canStart: () => true,
              canAdmit: () => admit,
            ),
          )
          .then(
            (p) => p.release(),
            onError: (Object e) {
              failure = e;
            },
          );
      time.flushMicrotasks();
      admit = false;
      held.first.release();
      time.flushMicrotasks();
      expect(
        failure,
        isA<DioException>().having(
          (e) => e.error,
          'expired admission',
          isA<ApiAdmissionExpired>(),
        ),
      );
      for (final p in held.skip(1)) {
        p.release();
      }
      c.dispose();
    });
  });

  test(
    'a queued shared request is promoted without changing dispatched accounting',
    () {
      fakeAsync((time) {
        final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
        final key = ApiQuotaKey.fromUri(Uri.parse('https://promotion.test'));
        final heldPassive = <ApiRequestPermit>[];
        for (var i = 0; i < 2; i++) {
          c
              .acquire(
                key,
                context: const ApiRequestContext(
                  requestClass: ApiRequestClass.automatic,
                ),
              )
              .then(heldPassive.add);
        }
        var priority = ApiRequestClass.automatic;
        ApiRequestPermit? joined;
        c
            .acquire(
              key,
              context: ApiRequestContext(requestClassResolver: () => priority),
            )
            .then((p) => joined = p);
        time.flushMicrotasks();
        expect(joined, isNull);
        priority = ApiRequestClass.userInitiated;
        c.refreshAdmissions();
        time.flushMicrotasks();
        expect(joined, isNotNull);
        priority = ApiRequestClass.automatic;
        joined!.release();
        for (final permit in heldPassive) {
          permit.release();
        }
        time.flushMicrotasks();
        expect(c.snapshot(key).inFlight, 0);
        var passiveStarted = false;
        c
            .acquire(
              key,
              context: const ApiRequestContext(
                requestClass: ApiRequestClass.automatic,
              ),
            )
            .then((p) {
              passiveStarted = true;
              p.release();
            });
        time.flushMicrotasks();
        expect(passiveStarted, true);
        c.dispose();
      });
    },
  );

  test(
    'abandoned unknown-origin admission immediately restores its occupied slot',
    () {
      fakeAsync((time) {
        final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
        final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
        final permits = <ApiRequestPermit>[];
        for (var i = 0; i < 4; i++) {
          c.acquire(key).then(permits.add);
        }
        time.flushMicrotasks();
        permits.first.abandon();
        var started = false;
        c.acquire(key).then((p) {
          started = true;
          p.release();
        });
        time.flushMicrotasks();
        expect(started, true);
        c.dispose();
      });
    },
  );

  test(
    'running active work permits bounded passive progress without preemption',
    () {
      fakeAsync((time) {
        final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
        final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
        ApiRequestPermit? passive;
        ApiRequestPermit? active;
        c
            .acquire(
              key,
              context: const ApiRequestContext(
                requestClass: ApiRequestClass.preload,
              ),
            )
            .then((p) => passive = p);
        c.acquire(key).then((p) => active = p);
        var next = false;
        c
            .acquire(
              key,
              context: const ApiRequestContext(
                requestClass: ApiRequestClass.automatic,
              ),
            )
            .then((p) {
              next = true;
              p.release();
            });
        time.flushMicrotasks();
        expect(passive, isNotNull);
        expect(active, isNotNull);
        expect(next, true);
        active!.release();
        time.flushMicrotasks();
        expect(next, true);
        expect(c.snapshot(key).inFlight, 1);
        passive!.release();
        c.dispose();
      });
    },
  );

  test('priority classes keep FIFO even when the transport is saturated', () {
    fakeAsync((time) {
      final c = ApiRequestCoordinator(
        elapsed: () => time.elapsed,
        policy: (_) => ApiQuotaPolicy.buffered(
          sourceWindows: const [
            ApiStartWindow(capacity: 100, duration: Duration(minutes: 1)),
          ],
        ),
      );
      final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
      final permits = <ApiRequestPermit>[];
      for (var i = 0; i < 4; i++) {
        c.acquire(key).then(permits.add);
      }
      final order = <String>[];
      void queue(String name, ApiRequestClass priority) {
        c.acquire(key, context: ApiRequestContext(requestClass: priority)).then(
          (p) {
            order.add(name);
            p.release();
          },
        );
      }

      queue('auto', ApiRequestClass.automatic);
      queue('bulk', ApiRequestClass.bulkTransfer);
      queue('user1', ApiRequestClass.userInitiated);
      queue('interactive', ApiRequestClass.interactive);
      queue('user2', ApiRequestClass.userInitiated);
      time.flushMicrotasks();
      permits.first.release();
      time.flushMicrotasks();
      expect(order, ['interactive', 'user1', 'user2', 'bulk', 'auto']);
      for (final p in permits.skip(1)) {
        p.release();
      }
      time.flushMicrotasks();
      expect(order.last, 'auto');
      c.dispose();
    });
  });

  test('known Derpibooru windows constrain documented search bursts', () {
    fakeAsync((time) {
      final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
      final key = ApiQuotaKey.fromUri(Uri.parse('https://derpibooru.org'));
      var starts = 0;
      for (var i = 0; i < 21; i++) {
        c
            .acquire(
              key,
              descriptor: const ApiRequestDescriptor(
                path: '/api/v1/json/search/images',
              ),
            )
            .then((p) {
              starts++;
              p.release();
            });
      }
      time.flushMicrotasks();
      time.elapse(const Duration(seconds: 9));
      time.flushMicrotasks();
      expect(starts, 20);
      time.elapse(const Duration(seconds: 1));
      time.flushMicrotasks();
      expect(starts, 21);
      c.dispose();
    });
  });

  test(
    'tiny evidenced limits keep a conservative longer window instead of zero capacity',
    () {
      fakeAsync((time) {
        final c = ApiRequestCoordinator(
          elapsed: () => time.elapsed,
          policy: (_) => ApiQuotaPolicy.buffered(
            sourceWindows: const [
              ApiStartWindow(capacity: 1, duration: Duration(seconds: 1)),
            ],
          ),
        );
        final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
        var starts = 0;
        for (var i = 0; i < 2; i++) {
          c.acquire(key).then((p) {
            starts++;
            p.release();
          });
        }
        time.flushMicrotasks();
        expect(starts, 1);
        time.elapse(const Duration(milliseconds: 1249));
        expect(starts, 1);
        time.elapse(const Duration(milliseconds: 1));
        time.flushMicrotasks();
        expect(starts, 2);
        c.dispose();
      });
    },
  );

  test(
    'simultaneous rate failures keep the same fallback episode deadline',
    () {
      fakeAsync((time) {
        final wall = DateTime.utc(2026);
        final c = ApiRequestCoordinator(
          elapsed: () => time.elapsed,
          now: () => wall.add(time.elapsed),
          jitter: () => 0,
        );
        final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
        expect(c.recordRateLimit(key), wall.add(const Duration(seconds: 30)));
        time.elapse(const Duration(seconds: 1));
        expect(c.recordRateLimit(key), wall.add(const Duration(seconds: 30)));
        time.elapse(const Duration(seconds: 29));
        expect(c.recordRateLimit(key), wall.add(const Duration(seconds: 150)));
        c.dispose();
      });
    },
  );

  test(
    'server dates and fallback steps retain scope and gradually clear penalties',
    () {
      fakeAsync((time) {
        final wall = DateTime.utc(2026);
        final c = ApiRequestCoordinator(
          elapsed: () => time.elapsed,
          now: () => wall.add(time.elapsed),
          jitter: () => 0,
        );
        final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
        for (final seconds in [30, 120, 600, 1800]) {
          expect(
            c.recordRateLimit(key).difference(wall.add(time.elapsed)),
            Duration(seconds: seconds),
          );
          time.elapse(Duration(seconds: seconds));
        }
        c.recordSuccess(key);
        expect(
          c.recordRateLimit(key).difference(wall.add(time.elapsed)),
          const Duration(minutes: 10),
        );
        c.dispose();
        final dates = ApiRequestCoordinator(
          elapsed: () => time.elapsed,
          now: () => wall,
          jitter: () => 0,
        );
        expect(
          dates.recordRateLimit(
            key,
            retryAfter: 'Thu, 01 Jan 2026 00:02:00 GMT',
          ),
          wall.add(const Duration(minutes: 2)),
        );
        // Concurrent failures in the same episode cannot shorten the deadline.
        expect(
          dates.recordRateLimit(key, retryAfter: '1'),
          wall.add(const Duration(minutes: 2)),
        );
        dates.dispose();
      });
    },
  );

  test(
    'shares four permits across callers on one origin without a guessed rate',
    () {
      fakeAsync((time) {
        final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
        final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test/path'));
        final permits = <ApiRequestPermit>[];
        for (var i = 0; i < 5; i++) {
          c.acquire(key).then(permits.add);
        }
        time.flushMicrotasks();
        expect(permits.length, 4);
        permits.first.release();
        time.flushMicrotasks();
        expect(permits.length, 5);
        c.dispose();
      });
    },
  );

  test(
    'caps passive work and starts active work before queued passive FIFO',
    () {
      fakeAsync((time) {
        final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
        final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
        final order = <String>[];
        for (var i = 0; i < 13; i++) {
          c
              .acquire(
                key,
                context: const ApiRequestContext(
                  requestClass: ApiRequestClass.automatic,
                ),
              )
              .then((p) {
                order.add('passive$i');
                p.release();
              });
        }
        time.flushMicrotasks();
        c.acquire(key).then((p) {
          order.add('active');
          p.release();
        });
        time.elapse(const Duration(seconds: 4));
        time.flushMicrotasks();
        expect(order.where((s) => s.startsWith('passive')).length, 12);
        expect(order.last, 'active');
        time.elapse(const Duration(seconds: 56));
        time.flushMicrotasks();
        expect(order.last, 'passive12');
        expect(order.indexOf('active'), lessThan(order.indexOf('passive12')));
        c.dispose();
      });
    },
  );

  test(
    'cancelled queued requests consume no capacity and other origins continue',
    () {
      fakeAsync((time) {
        final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
        final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
        for (var i = 0; i < 4; i++) {
          c.acquire(key);
        }
        final token = CancelToken();
        Object? error;
        c
            .acquire(key, context: ApiRequestContext(cancelToken: token))
            .then(
              (_) {},
              onError: (Object e) {
                error = e;
              },
            );
        token.cancel();
        var otherStarted = false;
        c
            .acquire(ApiQuotaKey.fromUri(Uri.parse('https://other.test')))
            .then((_) => otherStarted = true);
        time.flushMicrotasks();
        expect(error, isA<DioException>());
        expect(otherStarted, true);
        expect(c.snapshot(key).queued, 0);
        c.dispose();
      });
    },
  );

  test('cooldown rejects queued manual work and never replays it later', () {
    fakeAsync((time) {
      final wall = DateTime.utc(2026);
      final c = ApiRequestCoordinator(
        elapsed: () => time.elapsed,
        now: () => wall.add(time.elapsed),
        jitter: () => 0,
      );
      final key = ApiQuotaKey.fromUri(Uri.parse('https://site.test'));
      for (var i = 0; i < 4; i++) {
        c.acquire(key);
      }
      ApiCooldownException? error;
      c
          .acquire(key)
          .then(
            (_) {},
            onError: (Object e) {
              error = e as ApiCooldownException;
            },
          );
      c.recordRateLimit(key, retryAfter: '120');
      time.flushMicrotasks();
      expect(error?.retryAt, wall.add(const Duration(minutes: 2)));
      time.elapse(const Duration(minutes: 3));
      expect(c.snapshot(key).queued, 0);
      c.dispose();
    });
  });

  test(
    'actual origins include effective ports and known sites use stricter policies',
    () {
      fakeAsync((time) {
        expect(
          ApiQuotaKey.fromUri(Uri.parse('HTTPS://SITE.test:443/a')),
          ApiQuotaKey.fromUri(Uri.parse('https://site.test/b')),
        );
        expect(
          ApiQuotaKey.fromUri(Uri.parse('https://site.test:444')),
          isNot(ApiQuotaKey.fromUri(Uri.parse('https://site.test'))),
        );
        final c = ApiRequestCoordinator(elapsed: () => time.elapsed);
        var starts = 0;
        final key = ApiQuotaKey.fromUri(Uri.parse('https://e621.net'));
        for (var i = 0; i < 2; i++) {
          c.acquire(key).then((p) {
            starts++;
            p.release();
          });
        }
        time.flushMicrotasks();
        expect(starts, 1);
        time.elapse(const Duration(seconds: 1));
        time.flushMicrotasks();
        expect(starts, 2);
        c.dispose();
      });
    },
  );
}
