import 'dart:async';

import 'package:booru_clients/pixiv.dart';
import 'package:boorusama/boorus/pixiv/client_provider.dart';
import 'package:boorusama/boorus/pixiv/works/related_source.dart';
import 'package:boorusama/boorus/pixiv/works/work_mapper.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/content/types.dart';
import 'package:boorusama/core/content/widgets/native_content_grid.dart';
import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'work_test_fixtures.dart';

void main() {
  test('shared preview logs once per failed request, not per reader', () async {
    final access = workAccess();
    final logger = AppLogger();
    addTearDown(logger.dispose);
    var requests = 0;
    final dio = Dio(BaseOptions(baseUrl: kPixivApiBaseUrl));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;
          if (requests <= 2) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
                message: 'private fixture ${options.uri}',
              ),
            );
          } else {
            handler.resolve(
              Response(requestOptions: options, data: {'illusts': []}),
            );
          }
        },
      ),
    );
    final container = ProviderContainer(
      overrides: [
        loggerProvider.overrideWithValue(logger),
        contentAccessContextProvider.overrideWith((_, _) => access),
        contentEffectiveBlacklistProvider.overrideWith(
          (_, _) => const AsyncData(<String>{}),
        ),
        pixivClientProvider.overrideWith(
          (_, _) => PixivClient(accessToken: 'fixture', dio: dio),
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = pixivRelatedFirstPageProvider((
      access: access.key,
      illustId: 42,
    ));
    final first = container.listen(provider, (_, _) {});
    final second = container.listen(provider, (_, _) {});
    for (final attempt in [1, 2]) {
      await expectLater(
        container.read(provider.future),
        throwsA(isA<PixivException>()),
      );
      expect(first.read().hasError, isTrue);
      expect(second.read().hasError, isTrue);
      expect(requests, attempt);
      expect(logger.logs, hasLength(attempt));
      final event = logger.logs.last;
      expect(event.eventId, 'load_related_works_preview');
      expect(event.safeMessage, contains('PixivApiException'));
      expect(event.safeMessage, contains('outcome=retry_available'));
      expect(event.safeMessage, isNot(contains('private fixture')));
      expect(event.safeMessage, isNot(contains('illust_id')));
      expect(event.safeMessage, isNot(contains(access.config!.id)));
      expect(event.sensitiveMessage, isNull);
      container.invalidate(provider);
    }
    expect((await container.read(provider.future)).illusts, isEmpty);
    expect(requests, 3);
    expect(logger.logs, hasLength(2));
  });

  test('revoking the profile cancels an in-flight preview request', () async {
    final access = workAccess();
    final logger = AppLogger();
    addTearDown(logger.dispose);
    final current = StateProvider<ContentAccessContext?>((_) => access);
    final request = Completer<RequestOptions>();
    final reply = Completer<RequestInterceptorHandler>();
    final dio = Dio(BaseOptions(baseUrl: kPixivApiBaseUrl));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          request.complete(options);
          reply.complete(handler);
        },
      ),
    );
    final container = ProviderContainer(
      overrides: [
        loggerProvider.overrideWithValue(logger),
        contentAccessContextProvider.overrideWith(
          (ref, _) => ref.watch(current),
        ),
        contentEffectiveBlacklistProvider.overrideWith(
          (_, _) => const AsyncData(<String>{}),
        ),
        pixivClientProvider.overrideWith(
          (_, _) => PixivClient(accessToken: 'fixture', dio: dio),
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = pixivRelatedFirstPageProvider((
      access: access.key,
      illustId: 42,
    ));
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    final pending = await request.future;

    container.read(current.notifier).state = null;
    await container.pump();
    expect(pending.cancelToken!.isCancelled, isTrue);
    (await reply.future).resolve(
      Response(
        requestOptions: pending,
        data: {
          'illusts': [
            {'id': 1},
          ],
        },
      ),
    );
    await container.pump();
    expect(container.read(provider).hasValue, isFalse);
    expect(container.read(provider).error, isA<StateError>());
    expect(logger.logs, isEmpty);
  });

  test('filters the anchor, muted and hidden Works before deduplication', () {
    final access = workAccess();
    final page = filterPixivRelatedPage(
      PixivRelatedPage([
        work(id: 42),
        work(id: 1, visible: false),
        work(id: 2, muted: true),
        work(
          id: 3,
          tags: [
            {'name': 'blocked'},
          ],
        ),
        work(id: 4),
        work(id: 1),
        work(id: 4),
      ]),
      (access: access.key, illustId: 42),
      access,
      {'blocked'},
    );
    expect(page.illusts.map((dto) => dto.id), [4, 1]);
  });

  test('uses preview data, retries the same cursor, deduplicates and stops a cycle', () async {
    final cursor = await _cursor();
    var loads = 0;
    final session = PixivRelatedSession(
      firstPage: PixivRelatedPage([work(id: 1)], nextCursor: cursor),
      load: (next, _) async {
        loads++;
        if (next == null) return PixivRelatedPage([work(id: 2)]);
        expect(next, cursor);
        if (loads == 1) throw StateError('transient failure');
        return PixivRelatedPage(
          [work(id: 1), work(id: 3)],
          nextCursor: cursor,
        );
      },
    );

    expect((await session.fetch(1)).illusts.single.id, 1);
    expect(loads, 0);
    await expectLater(session.fetch(2), throwsStateError);
    final second = await session.fetch(2);
    expect(second.illusts.single.id, 3);
    expect(second.hasMore, isFalse);
    expect((await session.fetch(3)).illusts, isEmpty);
    expect(loads, 2);
    expect((await session.fetch(1)).illusts.single.id, 2);
    expect(loads, 3);
  });

  test(
    'retry after native page rejection preserves the cursor and unseen Works',
    () async {
      final access = workAccess();
      final first = await _cursor();
      final second = await _cursor(2);
      final requests = <PixivRelatedCursor?>[];
      final session = PixivRelatedSession(
        firstPage: PixivRelatedPage([work(id: 1)], nextCursor: first),
        load: (cursor, _) async {
          requests.add(cursor);
          if (cursor == second) {
            return PixivRelatedPage([
              work(id: 2),
              work(id: 3),
            ], nextCursor: first);
          }
          return PixivRelatedPage([
            work(id: 1),
            work(id: 2),
            if (requests.length == 1) work(id: 9007199254740992),
          ], nextCursor: second);
        },
      );
      final grid = NativeContentController(
        access: access,
        current: () => true,
        fetchPage: (page) async {
          final result = await session.fetch(page);
          return NativeContentPage(
            entries: pixivWorkListingEntries(result, access: access),
            hasMore: result.hasMore,
          );
        },
      );
      addTearDown(grid.dispose);
      await grid.refresh();
      final anchor = grid.viewerEntries.single.occurrenceId;
      await grid.fetchMore();
      expect(grid.errors.value, isA<FormatException>());
      expect(grid.page, 1);
      expect(grid.entries.single.reference.sourceKey, 'work:1');

      await grid.retry();
      expect(grid.errors.value, isNull);
      expect(requests, [first, first]);
      expect(grid.viewerEntries.first.occurrenceId, same(anchor));
      expect(grid.hasMore, isTrue);
      await grid.fetchMore();
      expect(grid.entries.map((entry) => entry.reference.sourceKey), [
        'work:1',
        'work:2',
        'work:3',
      ]);
      expect(grid.hasMore, isFalse);
      await grid.fetchMore();
      expect(requests, [first, first, second]);
    },
  );

  test('discarded continuations cannot advance the session', () async {
    final cursor = await _cursor();
    final token = CancelToken();
    var calls = 0;
    final session = PixivRelatedSession(
      firstPage: PixivRelatedPage([work(id: 1)], nextCursor: cursor),
      load: (next, _) async {
        expect(next, cursor);
        if (calls++ == 0) token.cancel();
        return PixivRelatedPage([work(id: 2)]);
      },
    );
    await session.fetch(1);
    await expectLater(
      runWithApiRequestContext(
        ApiRequestContext(cancelToken: token),
        () => session.fetch(2),
      ),
      throwsStateError,
    );
    expect((await session.fetch(2)).illusts.single.id, 2);
  });

  test('a cancelled refresh cannot discard a pending continuation', () async {
    final cursor = await _cursor();
    final token = CancelToken();
    final session = PixivRelatedSession(
      firstPage: PixivRelatedPage([work(id: 1)], nextCursor: cursor),
      load: (next, _) async {
        if (next == null) token.cancel();
        return PixivRelatedPage([work(id: 1), work(id: 2)]);
      },
    );
    await session.fetch(1);
    await expectLater(
      runWithApiRequestContext(
        ApiRequestContext(cancelToken: token),
        () => session.fetch(1),
      ),
      throwsStateError,
    );
    await expectLater(session.fetch(3), throwsStateError);
    expect((await session.fetch(2)).illusts.single.id, 2);
  });
}

Future<PixivRelatedCursor> _cursor([int viewed = 1]) async {
  final dio = Dio(BaseOptions(baseUrl: kPixivApiBaseUrl));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) => handler.resolve(
        Response(
          requestOptions: options,
          data: {
            'illusts': [],
            'next_url':
                '$kPixivApiBaseUrl/v2/illust/related'
                '?illust_id=42&filter=for_ios&viewed[0]=$viewed',
          },
        ),
      ),
    ),
  );
  final result = await PixivClient(
    accessToken: 'fixture',
    dio: dio,
  ).getRelatedIllusts(illustId: 42);
  return result.nextCursor!;
}
