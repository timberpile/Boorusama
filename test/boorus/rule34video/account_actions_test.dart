import 'package:boorusama/boorus/rule34video/account/automatic_sign_in.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:booru_clients/rule34video.dart';
import 'package:boorusama/boorus/rule34video/account/actions.dart';
import 'package:boorusama/boorus/rule34video/account/client_provider.dart';
import 'package:boorusama/boorus/rule34video/account/favorites.dart';
import 'package:boorusama/boorus/rule34video/account/session.dart';
import 'package:boorusama/boorus/rule34video/rule34video.dart';
import 'package:boorusama/boorus/rule34video/client_provider.dart';
import 'package:boorusama/core/widgets/widgets.dart';
import 'package:boorusama/boorus/rule34video/rule34video_builder.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/configs/config/data.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/http/client/coordination.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/navigation/navigation_catalog_provider.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/posts/details_parts/src/toolbars/customizable_post_toolbar.dart';
import 'package:boorusama/core/posts/details_parts/src/toolbars/viewer_toolbar_profile_actions.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

import '../../application/support/app_flow_finders.dart';
import '../../application/support/fake_booru_backend.dart';
import '../../application/support/headless_app_harness.dart';
import '../../support/boorusama_test_runtime.dart';
import '../../support/native_favorite_selection_capture.dart';

final _profile = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.rule34video,
    url: rule34VideoSite.toString(),
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '60520c89-4ffa-4035-9d1c-31adfd93aaf7',
});
const _path = '/video/42/fixture/';

void main() {
  testWidgets('denied automatic status waits for explicit or new session reads', (
    tester,
  ) async {
    final now = tester.binding.clock.now;
    final start = now();
    final coordinator = ApiRequestCoordinator(
      elapsed: () => now().difference(start),
    );
    addTearDown(coordinator.dispose);
    final store = _SessionStore(_testSession());
    final second = Completer<ResponseBody>();
    ResponseBody denied() {
      final body = StreamController<Uint8List>(onCancel: Future<void>.value);
      unawaited(body.close());
      return ResponseBody(body.stream, 403);
    }

    var recover = false;
    final adapter = _Adapter((options, _) {
      if (recover) {
        final response = _accountVideo(
          favorite: true,
          id: int.parse(options.uri.pathSegments[1]),
        );
        final body = StreamController<Uint8List>(onCancel: Future<void>.value);
        unawaited(response.stream.pipe(body));
        return ResponseBody(body.stream, 200, headers: response.headers);
      }
      if (options.uri.path == '/video/43/fixture/') return second.future;
      return denied();
    });
    final container = ProviderContainer(
      overrides: [
        booruConfigProvider.overrideWith(
          () => BooruConfigNotifier(initialConfigs: [_profile]),
        ),
        rule34VideoCredentialStoreProvider.overrideWithValue(
          const _SavedCredentials(),
        ),
        rule34VideoSessionStoreProvider.overrideWithValue(store),
        rule34VideoAccountClientProvider.overrideWith((ref, id) {
          final session = ref.watch(rule34VideoSessionProvider(id)).asData?.value;
          if (session == null) return null;
          final dio = Dio()
            ..httpClientAdapter = createRule34VideoAccountHttpAdapter(
              adapter,
              cookies: session.cookies,
              current: () => identical(store.session, session),
            );
          coordinateApiDio(dio, coordinator);
          ref.onDispose(dio.close);
          return Rule34VideoAccountClient(dio);
        }),
      ],
    );
    addTearDown(container.dispose);
    final sessionProvider = rule34VideoSessionProvider(_profile.id);
    await container.read(sessionProvider.future);
    _Harness open(int id) {
      final provider = rule34VideoActionsProvider(
        Rule34VideoActionTarget(
          profile: _profile,
          generation: store.session!.generation,
          postId: id,
          path: '/video/$id/fixture/',
          viewer: Object(),
        ),
      );
      container.listen(provider, (_, _) {});
      return _Harness(container, provider);
    }

    const gap = Duration(seconds: 2);
    final first = open(42);
    await tester.pump(Duration.zero);
    expect(first.current.confirmed, isNull);
    expect(adapter.requests, hasLength(1));
    first.controller.suspend();
    unawaited(first.controller.resume(canStart: () => true));
    await tester.pump(Duration.zero);
    await tester.pump(gap);
    await tester.pump(Duration.zero);
    final revisit = open(42);
    await tester.pump(gap);
    expect(adapter.requests, hasLength(1));
    expect(first.current.reading, isFalse);
    open(43);
    await tester.pump(Duration.zero);
    expect(adapter.requests.last.uri.path, '/video/43/fixture/');
    open(44);
    await tester.pump(Duration.zero);
    final key = ApiQuotaKey.fromUri(rule34VideoSite);
    expect(coordinator.snapshot(key).queued, 1);
    second.complete(denied());
    await tester.pump(gap);
    open(45);
    await tester.pump(gap);
    expect(coordinator.snapshot(key).queued, 0);
    expect(adapter.requests, hasLength(2));
    recover = true;
    Rule34VideoActionResult? result;
    unawaited(revisit.controller.refresh().then((value) => result = value));
    await tester.pump(Duration.zero);
    expect(adapter.requests, hasLength(3));
    expect(result?.outcome, Rule34VideoActionOutcome.success);
    expect(revisit.current.favorite, isTrue);
    await tester.pump(const Duration(minutes: 1));
    open(43);
    await tester.pump(gap);
    expect(adapter.requests, hasLength(3));
    store.session = _testSession();
    container.invalidate(sessionProvider);
    await container.read(sessionProvider.future);
    final replacement = open(43);
    await tester.pump(Duration.zero);
    expect(replacement.current.favorite, isTrue);
    expect(adapter.requests, hasLength(4));
    expect(adapter.requests.last.uri.path, '/video/43/fixture/');
  });

  testWidgets(
    'Favorites removes selected videos and honors a saved Hide Explicit edit',
    (tester) async {
      await loadNativeFavoriteSelectionCaptureFonts(tester);
      final components = createRule34video();
      final backend = FakeBooruBackend(
        additionalBoorus: {
          BooruType.rule34video: components.parser.parse(),
        },
      );
      backend.registry.register(BooruType.rule34video, components);
      final profile = _profile.toBooruConfigData().toBooruConfig(
        id: _profile.id,
      )!;
      final profiles = [backend.config, profile];
      final favorites = {42, 43, 44};
      final removed = <int>[];
      final adapter = _Adapter((options, _) {
        expect(options.uri.origin, rule34VideoSite.origin);
        if (options.uri.path == rule34VideoPlaylistSecurityPath) {
          return _security();
        }
        if (rule34VideoIdFromPath(options.uri.path) case final id?) {
          if (options.method == 'POST') {
            final form = options.data as Map;
            expect(form['video_id'], '$id');
            expect(form['action'], 'delete_from_favourites');
            expect(favorites.remove(id), isTrue);
            removed.add(id);
            return _json('{"status":"success"}');
          }
          return _accountVideo(favorite: favorites.contains(id), id: id);
        }
        expect(options.uri.path, rule34VideoFavoritePath);
        return ResponseBody.fromString(
          '''
<div class="hd-acct"><a class="hd-acct__who" href="/members/58/">Synthetic member</a></div>
<div id="list_videos_my_favourite_videos_items">
  ${favorites.map((id) => """
  <div class="item ma-v">
    <a class="ma-thumb" href="/video/$id/fixture/"></a>
    <a class="ma-v__t" href="/video/$id/fixture/">Fixture video $id</a>
  </div>
  """).join()}
</div>
''',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        );
      });
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final harness = await HeadlessAppHarness.mount(
        tester,
        booruBackend: backend,
        runtime: backend.createRuntime(
          configs: profiles,
          booruConfigRepository: MemoryBooruConfigRepository(configs: profiles),
        ),
        viewportSize: const Size(320, 800),
        additionalOverrides: [
          rule34VideoCredentialStoreProvider.overrideWithValue(
            const _SavedCredentials(),
          ),
          rule34VideoSessionStoreProvider.overrideWithValue(
            _SessionStore(_testSession()),
          ),
          rule34VideoAccountClientProvider.overrideWith(
            (_, _) => Rule34VideoAccountClient(dio, expectedAccountId: '58'),
          ),
        ],
      );
      await harness.pumpUntilFound(tester, find.byType(AppNavigationShell));
      await harness.settle(tester);
      final ref = tester.element(find.byType(AppNavigationShell)) as WidgetRef;
      final eligible = ref
          .read(navigationCatalogProvider)
          .eligibleFavoritesProfileIds;
      expect(eligible, contains(profile.id));
      expect(
        await ref
            .read(navigationControllerProvider.notifier)
            .selectFavoritesProfile(profile.id, eligible),
        isTrue,
      );
      final page = find.byType(Rule34VideoFavoritesPage);
      final card = find.descendant(
        of: page,
        matching: find.byType(PostGridItem),
      );
      await harness.pumpUntilFound(tester, card);
      expect(adapter.requests, hasLength(1));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await harness.settle(tester);
      Offset cardPoint(int index) =>
          tester.getTopLeft(card.at(index)) + const Offset(24, 24);
      await tester.longPressAt(cardPoint(0));
      await harness.settle(tester);
      final favorite = find.byKey(const Key('native-favorite-selection'));
      expect(favorite, findsOneWidget);
      await tester.tapAt(cardPoint(1));
      await harness.settle(tester);
      for (final (index, id) in [42, 43].indexed) {
        final indicator = find.descendant(
          of: card.at(index),
          matching: find.byKey(const ValueKey('selection-indicator')),
        );
        expect(
          tester.getBottomLeft(indicator).dy,
          lessThanOrEqualTo(
            tester.getTopLeft(find.text('Fixture video $id')).dy,
          ),
        );
        final preview = find.byWidgetPredicate(
          (w) => w is Tooltip && w.message == 'Preview #$id',
        );
        expect(find.bySemanticsLabel('Preview #$id'), findsOneWidget);
        expect(tester.getSize(preview), const Size.square(48));
        expect(preview.hitTestable(), findsOneWidget);
      }
      await captureNativeFavoriteSelection(tester, 'rule34video-selected');
      expect(find.bySemanticsLabel('Unfavorite'), findsOneWidget);
      await tester.tap(favorite);
      await harness.settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(removed, [42, 43]);
      await captureNativeFavoriteSelection(
        tester,
        'rule34video-own-favorites-remove',
      );
      expect(
        adapter.requests.where((r) => r.uri.path == rule34VideoFavoritePath),
        hasLength(2),
      );
      expect(card, findsOneWidget);
      final requestsBeforeEdit = adapter.requests.length;

      final edited = BooruConfig.fromJson({
        ...profile.toJson(),
        'ratingFilter': 'hideExplicit',
      });
      expect(edited.id, profile.id);
      expect(edited.auth, profile.auth);
      await ref
          .read(booruConfigProvider.notifier)
          .update(
            oldConfigId: profile.id,
            booruConfigData: edited.toBooruConfigData(),
          );
      await harness.settle(tester);
      final updatedShell =
          tester.element(find.byType(AppNavigationShell)) as WidgetRef;
      final updated = updatedShell
          .read(booruConfigProvider)
          .singleWhere((candidate) => candidate.id == profile.id);
      expect(updated.ratingFilter, BooruConfigRatingFilter.hideExplicit);
      expect(updated.auth, profile.auth);
      if (page.evaluate().isEmpty) {
        expect(
          await updatedShell
              .read(navigationControllerProvider.notifier)
              .selectFavoritesProfile(profile.id, [profile.id]),
          isTrue,
        );
        await harness.pumpUntilFound(tester, page);
        await harness.settle(tester);
      }
      expect(card, findsNothing);
      expect(adapter.requests, hasLength(requestsBeforeEdit));
    },
  );

  for (final signedIn in [false, true]) {
    testWidgets(
      'Rule34Video Browse selection uses the secure session (signed in: $signedIn)',
      (
        tester,
      ) async {
        await loadNativeFavoriteSelectionCaptureFonts(tester);
        final components = createRule34video();
        final backend = FakeBooruBackend(
          additionalBoorus: {BooruType.rule34video: components.parser.parse()},
        )..registry.register(BooruType.rule34video, components);
        final public = _Adapter((options, _) {
          expect(options.method, 'GET');
          return ResponseBody.fromString(
            '''
<div id="custom_list_videos_latest_videos_list_items">
  <article data-video-card-id="42">
    <a class="th" href="$_path"><span class="thumb_title">Fixture video</span></a>
  </article>
</div>
''',
            200,
            headers: {
              Headers.contentTypeHeader: ['text/html'],
            },
          );
        });
        final account = videoFavoriteSelectionFixture(signedIn: signedIn);
        final publicDio = Dio()..httpClientAdapter = public;
        addTearDown(publicDio.close);
        final harness = await HeadlessAppHarness.mount(
          tester,
          viewportSize: const Size(390, 844),
          booruBackend: backend,
          runtime: backend.createRuntime(configs: [backend.config, _profile]),
          additionalOverrides: [
            rule34VideoClientProvider.overrideWith(
              (_, _) => Rule34VideoClient(publicDio),
            ),
            ...account.overrides,
          ],
        );
        await harness.pumpUntilFound(tester, find.byType(AppNavigationShell));
        final ref =
            tester.element(find.byType(AppNavigationShell)) as WidgetRef;
        expect(
          await ref
              .read(navigationControllerProvider.notifier)
              .selectBrowseProfile(_profile.id),
          isTrue,
        );
        await harness.pumpUntilFound(tester, postTile(42));
        await tester.longPress(postTile(42));
        await harness.settle(tester);
        final favorite = find.byKey(const Key('native-favorite-selection'));
        expect(
          find.byKey(const Key('selection-single-bookmark')),
          findsOneWidget,
        );
        expect(find.byType(MultiSelectionActionBar), findsOneWidget);
        await captureNativeFavoriteSelection(tester, 'video-signed-$signedIn');
        if (signedIn) {
          expect(favorite, findsOneWidget);
          expect(account.requests, isEmpty);
          expect(find.bySemanticsLabel('Favorite'), findsOneWidget);
          await tester.tap(favorite);
          await tester.tap(favorite);
          await harness.settle(tester);
          expect(find.byType(AlertDialog), findsNothing);
          expect(account.added(), isTrue);
          expect(account.requests.map((request) => request.method), [
            'GET',
            'GET',
            'POST',
          ]);
          expect(find.bySemanticsLabel('Unfavorite'), findsOneWidget);
          expect(account.requests, hasLength(3));
          await captureNativeFavoriteSelection(tester, 'video-added');
        } else {
          expect(favorite, findsNothing);
          expect(account.requests, isEmpty);
        }
      },
    );
  }

  test(
    'the toolbar editor offers votes only to the profile with saved credentials',
    () async {
      final otherProfile = BooruConfig.fromJson({
        ..._profile.toJson(),
        'id': 'ee45b848-9791-4aad-86f5-68738e926c4c',
      });
      expect(otherProfile.auth, _profile.auth);
      final builder = Rule34VideoBuilder();
      final container = ProviderContainer(
        overrides: [
          booruConfigProvider.overrideWith(
            () => BooruConfigNotifier(initialConfigs: [_profile, otherProfile]),
          ),
          booruBuilderProvider.overrideWith((ref, config) => builder),
          rule34VideoCredentialStoreProvider.overrideWithValue(
            const _SavedCredentials(),
          ),
          rule34VideoSessionStoreProvider.overrideWithValue(
            _SessionStore(_testSession(), profileId: _profile.id),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(rule34VideoSessionProvider(_profile.id).future);
      await container.read(rule34VideoSessionProvider(otherProfile.id).future);

      final profileActions =
          Provider.family<ViewerToolbarProfileActions, BooruConfig>(
            (ref, profile) =>
                builder.postDetailsUIBuilder.viewerToolbarProfileActions!(
                  ref,
                  profile,
                ),
          );
      final signedIn = container.read(profileActions(_profile));
      expect(signedIn.visibleCount, 7);
      expect(signedIn.actions.take(2), [
        ViewerToolbarAction.favorite,
        ViewerToolbarAction.vote,
      ]);
      final signedOut = container.read(profileActions(otherProfile));
      expect(signedOut.actions, isNot(contains(ViewerToolbarAction.favorite)));
      expect(signedOut.actions, isNot(contains(ViewerToolbarAction.vote)));
    },
  );

  test(
    'a confirmed favorite applies immediately and invalidates favorites',
    () async {
      var writeSeen = false;
      final adapter = _Adapter((options, _) {
        if (options.method == 'POST') {
          writeSeen = true;
          return _json('{"status":"success"}');
        }
        if (options.uri.path == rule34VideoPlaylistSecurityPath) {
          return _security();
        }
        if (writeSeen) fail('A confirmed write must not need a follow-up GET.');
        return _accountVideo(favorite: false, vote: Rule34VideoVote.up);
      });
      final harness = await _Harness.open(adapter);
      final revision = rule34VideoFavoritesStateProvider((
        profileId: _profile.id,
        generation: harness.container
            .read(rule34VideoSessionProvider(_profile.id))
            .requireValue!
            .generation,
      ));
      final listener = harness.container.listen(revision, (_, _) {});
      addTearDown(listener.close);

      expect(
        (await harness.controller.setFavorite(true)).outcome,
        Rule34VideoActionOutcome.success,
      );
      expect(harness.current.confirmed?.favorite, isTrue);
      expect(harness.current.confirmed?.vote, Rule34VideoVote.up);
      expect(harness.container.read(revision).revision, 1);
      expect(harness.container.read(revision).confirmed, {42: true});
      expect(adapter.requests.map((request) => request.method), [
        'GET',
        'GET',
        'POST',
      ]);
    },
  );

  test(
    'two expired favorite preflights roll back and allow a later write',
    () async {
      var preflights = 0;
      final adapter = _Adapter((options, _) {
        if (options.method == 'POST') return _json('{"status":"success"}');
        if (options.uri.path != rule34VideoPlaylistSecurityPath) {
          return _accountVideo(favorite: false);
        }
        return ++preflights <= 2
            ? ResponseBody.fromString('', 401)
            : _security();
      });
      final harness = await _Harness.open(adapter);
      expect(
        (await harness.controller.setFavorite(true)).outcome,
        Rule34VideoActionOutcome.sessionExpired,
      );
      expect(harness.current.favoriteBusy, isFalse);
      expect(harness.current.pendingFavorite, isNull);
      expect(harness.current.favorite, isFalse);
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
      await harness.controller.refresh();
      expect(
        (await harness.controller.setFavorite(true)).outcome,
        Rule34VideoActionOutcome.success,
      );
      expect(harness.current.favorite, isTrue);
    },
  );

  for (final voting in [false, true]) {
    test(
      'an expired submitted ${voting ? 'vote' : 'favorite'} is read back without replay',
      () async {
        var submitted = false;
        final adapter = _Adapter((options, _) {
          if (options.method == 'POST') {
            submitted = true;
            return ResponseBody.fromString('', 401);
          }
          if (options.uri.path == rule34VideoPlaylistSecurityPath) {
            return _security();
          }
          return _accountVideo(
            favorite: !voting && submitted,
            vote: voting && submitted
                ? Rule34VideoVote.up
                : Rule34VideoVote.none,
          );
        });
        final harness = await _Harness.open(adapter);
        final result = voting
            ? await harness.controller.setVote(Rule34VideoVote.up)
            : await harness.controller.setFavorite(true);
        expect(result.outcome, Rule34VideoActionOutcome.success);
        expect(harness.current.busy, isFalse);
        expect(harness.current.readRequired, isFalse);
        expect(harness.current.favorite, !voting);
        expect(
          harness.current.vote,
          voting ? Rule34VideoVote.up : Rule34VideoVote.none,
        );
        expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
        expect(adapter.requests.last.method, 'GET');
      },
    );
  }

  test('a failed account read retains the last vote and a completed read can clear it', () async {
    var phase = 0;
    final adapter = _Adapter(
      (_, _) => switch (phase) {
        0 => _accountVideo(favorite: false, vote: Rule34VideoVote.up),
        1 => ResponseBody.fromString('', 503),
        _ => _accountVideo(favorite: false, vote: null),
      },
    );
    final harness = await _Harness.open(adapter);
    phase = 1;
    await harness.controller.refresh();
    expect(harness.current.confirmed?.vote, Rule34VideoVote.up);
    phase = 2;
    await harness.controller.refresh();
    expect(harness.current.confirmed, isNotNull);
    expect(harness.current.confirmed?.vote, isNull);
  });

  test(
    'a failed favorite preflight leaves the confirmed state intact',
    () async {
      final adapter = _Adapter((options, _) {
        expect(options.method, 'GET');
        return options.uri.path == rule34VideoPlaylistSecurityPath
            ? _json('{"status":"failure"}')
            : _accountVideo(favorite: false);
      });
      final harness = await _Harness.open(adapter);
      expect(
        (await harness.controller.setFavorite(true)).outcome,
        Rule34VideoActionOutcome.unavailable,
      );
      expect(harness.current.confirmed?.favorite, isFalse);
      expect(harness.current.confirmed?.vote, Rule34VideoVote.none);
      expect(adapter.requests.map((request) => request.uri.path), [
        _path,
        rule34VideoPlaylistSecurityPath,
      ]);
    },
  );

  test(
    'an optimistic vote survives uncertainty and rechecks without another POST',
    () async {
      final started = Completer<void>();
      final write = Completer<ResponseBody>();
      var phase = 0;
      final adapter = _Adapter((options, _) {
        if (options.method == 'POST') {
          started.complete();
          return write.future;
        }
        return switch (phase) {
          0 => _accountVideo(favorite: false),
          1 => ResponseBody.fromString('unavailable', 503),
          _ => _accountVideo(favorite: false, vote: Rule34VideoVote.up),
        };
      });
      final harness = await _Harness.open(adapter);
      phase = 1;
      final voting = harness.controller.setVote(Rule34VideoVote.up);
      await started.future;
      expect(harness.current.busy, isTrue);
      expect(harness.current.pendingVote, Rule34VideoVote.up);
      write.complete(_json('{"status":"unknown"}'));
      expect((await voting).outcome, Rule34VideoActionOutcome.unconfirmed);
      expect(harness.current.pendingVote, Rule34VideoVote.up);
      expect(harness.current.readRequired, isTrue);
      expect(
        (await harness.controller.setVote(Rule34VideoVote.up)).outcome,
        Rule34VideoActionOutcome.ignored,
      );
      phase = 2;
      await harness.controller.refresh();
      expect(harness.current.pendingVote, isNull);
      expect(harness.current.confirmed?.vote, Rule34VideoVote.up);
      expect(
        adapter.requests.where((request) => request.method == 'POST'),
        hasLength(1),
      );
    },
  );

  test('a site rejection restores the confirmed favorite', () async {
    final adapter = _Adapter((options, _) {
      if (options.method == 'POST') return _json('{"status":"failure"}');
      if (options.uri.path == rule34VideoPlaylistSecurityPath) {
        return _security();
      }
      return _accountVideo(favorite: false, vote: Rule34VideoVote.up);
    });
    final harness = await _Harness.open(adapter);
    expect(
      (await harness.controller.setFavorite(true)).outcome,
      Rule34VideoActionOutcome.rejected,
    );
    expect(harness.current.confirmed?.favorite, isFalse);
    expect(harness.current.confirmed?.vote, Rule34VideoVote.up);
    expect(adapter.requests.map((request) => request.method), [
      'GET',
      'GET',
      'POST',
    ]);
  });

  test('covering a viewer cancels the write and keeps confirmed controls during refresh', () async {
    final request = Completer<_Write>();
    final refreshStarted = Completer<void>();
    final refreshed = Completer<ResponseBody>();
    final adapter = _Adapter((options, cancel) {
      if (options.method == 'POST') {
        final write = _Write(options: options, cancellation: cancel);
        request.complete(write);
        return write.reply.future;
      }
      if (options.uri.path == rule34VideoPlaylistSecurityPath) {
        return _security();
      }
      if (request.isCompleted) {
        refreshStarted.complete();
        return refreshed.future;
      }
      return _accountVideo(favorite: false, vote: Rule34VideoVote.up);
    });
    final harness = await _Harness.open(adapter);

    final action = harness.controller.setFavorite(true);
    final pending = await request.future;
    harness.controller.suspend();
    await pending.cancellation!.timeout(const Duration(seconds: 10));
    pending.reply.complete(_json('{"status":"success"}'));
    expect((await action).outcome, Rule34VideoActionOutcome.ignored);
    expect(harness.current.confirmed?.favorite, isFalse);
    expect(harness.current.confirmed?.vote, Rule34VideoVote.up);
    expect(adapter.requests, hasLength(3));

    final resume = harness.controller.resume(canStart: () => true);
    await refreshStarted.future;
    expect(harness.current.busy, isTrue);
    expect(harness.current.confirmed?.favorite, isFalse);
    expect(harness.current.confirmed?.vote, Rule34VideoVote.up);
    refreshed.complete(_accountVideo(favorite: true, vote: Rule34VideoVote.up));
    await resume;
    expect(harness.current.busy, isFalse);
    expect(harness.current.confirmed?.favorite, isTrue);
    expect(harness.current.confirmed?.vote, Rule34VideoVote.up);
    expect(adapter.requests, hasLength(4));
  });

  test(
    'favorite projects immediately and its read-back preserves a concurrent vote',
    () async {
      final request = Completer<_Write>();
      var favorite = false;
      final adapter = _Adapter((options, cancel) {
        if (options.method == 'POST') {
          if (options.data case {'action': 'rate'}) {
            return _json('{"status":"success"}');
          }
          expect(options.uri.path, _path);
          final write = _Write(options: options, cancellation: cancel);
          request.complete(write);
          return write.reply.future;
        }
        if (options.uri.path == rule34VideoPlaylistSecurityPath) {
          return _security();
        }
        return _accountVideo(favorite: favorite);
      });
      final harness = await _Harness.open(adapter);
      expect(harness.current.confirmed?.favorite, isFalse);
      expect(harness.current.confirmed?.vote, Rule34VideoVote.none);

      final action = harness.controller.setFavorite(true);
      expect(harness.current.favorite, isTrue);
      expect(harness.current.confirmed?.favorite, isFalse);
      expect(harness.current.voteBusy, isFalse);
      final pending = await request.future;
      expect(pending.options.data, containsPair('action', 'add_to_favourites'));
      expect(harness.current.busy, isTrue);
      expect(
        (await harness.controller.setFavorite(true)).outcome,
        Rule34VideoActionOutcome.ignored,
      );
      expect(
        (await harness.controller.setVote(Rule34VideoVote.up)).outcome,
        Rule34VideoActionOutcome.success,
      );

      favorite = true;
      pending.reply.complete(_json('{"unexpected":"ambiguous fixture"}'));
      expect((await action).outcome, Rule34VideoActionOutcome.success);
      expect(harness.current.confirmed?.favorite, isTrue);
      expect(harness.current.confirmed?.vote, Rule34VideoVote.up);
      expect(
        adapter.requests.map((request) => (request.method, request.uri.path)),
        [
          ('GET', _path),
          ('GET', rule34VideoPlaylistSecurityPath),
          ('POST', _path),
          ('POST', _path),
          ('GET', _path),
        ],
      );
    },
  );

  test(
    'an unknown favorite read-back needs an explicit retry without erasing the vote',
    () async {
      var writeSeen = false;
      var unknown = false;
      final adapter = _Adapter((options, _) {
        if (options.method == 'POST') {
          expect(writeSeen, isFalse);
          writeSeen = true;
          unknown = true;
          return _json('{"status":"unclear"}');
        }
        if (options.uri.path == rule34VideoPlaylistSecurityPath) {
          return _security();
        }
        return _accountVideo(
          favorite: unknown ? null : false,
          vote: unknown ? null : Rule34VideoVote.none,
        );
      });
      final harness = await _Harness.open(adapter);
      expect(
        (await harness.controller.setFavorite(true)).outcome,
        Rule34VideoActionOutcome.unconfirmed,
      );
      expect(harness.current.confirmed?.favorite, isFalse);
      expect(harness.current.favorite, isTrue);
      expect(harness.current.confirmed?.vote, Rule34VideoVote.none);
      expect(
        (await harness.controller.setFavorite(true)).outcome,
        Rule34VideoActionOutcome.ignored,
      );
      expect(
        adapter.requests.where((request) => request.method == 'POST'),
        hasLength(1),
      );

      unknown = false;
      expect(
        (await harness.controller.refresh()).outcome,
        Rule34VideoActionOutcome.rejected,
      );
      expect(harness.current.confirmed?.favorite, isFalse);
      expect(harness.current.confirmed?.vote, Rule34VideoVote.none);
    },
  );

  test(
    'a revoked session cancels a pending vote and discards the late reply',
    () async {
      final request = Completer<_Write>();
      final adapter = _Adapter((options, cancel) {
        if (options.method == 'POST') {
          final write = _Write(options: options, cancellation: cancel);
          request.complete(write);
          return write.reply.future;
        }
        return _accountVideo(favorite: false);
      });
      final harness = await _Harness.open(adapter);
      final action = harness.controller.setVote(Rule34VideoVote.down);
      final pending = await request.future;
      expect(pending.options.data, containsPair('vote', '0'));

      await harness.container
          .read(rule34VideoSessionProvider(_profile.id).notifier)
          .clear();
      await pending.cancellation!.timeout(const Duration(seconds: 10));
      pending.reply.complete(_json('{"status":"success"}'));
      expect((await action).outcome, Rule34VideoActionOutcome.ignored);
      expect(
        (await harness.container.read(harness.provider.future)).confirmed,
        isNull,
      );
      expect(adapter.requests, hasLength(2));
    },
  );

  for (final (selection, wireValue) in [
    (Rule34VideoVote.up, '5'),
    (Rule34VideoVote.down, '0'),
  ]) {
    test('a confirmed ${selection.name} vote cannot be cast again', () async {
      var vote = Rule34VideoVote.none;
      final adapter = _Adapter((options, _) {
        if (options.method == 'POST') {
          expect(options.uri.queryParameters, containsPair('mode', 'async'));
          expect(options.data, containsPair('vote', wireValue));
          vote = selection;
          return _json('{"status":"success"}');
        }
        return _accountVideo(favorite: false, vote: vote);
      });
      final harness = await _Harness.open(adapter);
      expect(
        (await harness.controller.setVote(selection)).outcome,
        Rule34VideoActionOutcome.success,
      );
      expect(harness.current.confirmed?.vote, selection);
      expect(
        (await harness.controller.setVote(Rule34VideoVote.up)).outcome,
        Rule34VideoActionOutcome.ignored,
      );
      expect(
        (await harness.controller.setVote(Rule34VideoVote.down)).outcome,
        Rule34VideoActionOutcome.ignored,
      );
      expect(adapter.requests.map((entry) => entry.method), [
        'GET',
        'POST',
      ]);
    });
  }
}

class _Harness {
  const _Harness(this.container, this.provider);

  final ProviderContainer container;
  final AutoDisposeFamilyAsyncNotifierProvider<
    Rule34VideoActions,
    Rule34VideoActionState,
    Rule34VideoActionTarget
  >
  provider;

  Rule34VideoActions get controller => container.read(provider.notifier);
  Rule34VideoActionState get current => container.read(provider).requireValue;

  static Future<_Harness> open(_Adapter adapter) async {
    final session = _testSession();
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final container = ProviderContainer(
      overrides: [
        booruConfigProvider.overrideWith(
          () => BooruConfigNotifier(initialConfigs: [_profile]),
        ),
        rule34VideoCredentialStoreProvider.overrideWithValue(
          const _SavedCredentials(),
        ),
        rule34VideoAutomaticSignInProvider.overrideWithValue(
          (_, _, _, _) async => _testSession(),
        ),
        rule34VideoSessionStoreProvider.overrideWithValue(
          _SessionStore(session),
        ),
        rule34VideoAccountClientProvider.overrideWith(
          (ref, profileId) => Rule34VideoAccountClient(dio),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(rule34VideoSessionProvider(_profile.id).future);
    final provider = rule34VideoActionsProvider(
      Rule34VideoActionTarget(
        profile: _profile,
        generation: session.generation,
        postId: 42,
        path: _path,
      ),
    );
    final listener = container.listen(provider, (_, _) {});
    addTearDown(listener.close);
    await container.read(provider.future);
    return _Harness(container, provider);
  }
}

// Shared by Browse and mixed saved selections with a Pixiv privacy warning.
({
  BooruConfig profile,
  List<Override> overrides,
  List<RequestOptions> requests,
  bool Function() added,
})
videoFavoriteSelectionFixture({required bool signedIn}) {
  var added = false;
  final account = _Adapter((options, _) {
    if (options.uri.path == rule34VideoPlaylistSecurityPath) {
      return _security();
    }
    expect(options.uri.path, _path);
    if (options.method == 'POST') {
      expect(
        (options.data as Map)['action'],
        added ? 'delete_from_favourites' : 'add_to_favourites',
      );
      added = !added;
      return _json('{"status":"success"}');
    }
    return _accountVideo(favorite: added);
  });
  final accountDio = Dio()..httpClientAdapter = account;
  addTearDown(accountDio.close);

  return (
    profile: _profile,
    requests: account.requests,
    added: () => added,
    overrides: [
      rule34VideoCredentialStoreProvider.overrideWithValue(
        const _SavedCredentials(),
      ),
      rule34VideoSessionStoreProvider.overrideWithValue(
        _SessionStore(signedIn ? _testSession() : null),
      ),
      rule34VideoAutomaticSignInProvider.overrideWithValue(
        (_, _, _, _) async => throw StateError('Unexpected automatic sign-in'),
      ),
      rule34VideoAccountClientProvider.overrideWith(
        (ref, id) =>
            ref.watch(rule34VideoSessionProvider(id)).asData?.value == null
            ? null
            : Rule34VideoAccountClient(
                accountDio,
                expectedAccountId: '58',
              ),
      ),
    ],
  );
}

Rule34VideoSession _testSession() => Rule34VideoSession(
  accountId: '58',
  cookies: Rule34VideoSessionCookies(
    member: 'synthetic-member',
    phpSession: 'synthetic-session',
    csrfToken: 'synthetic-csrf',
  ),
);

class _Write {
  _Write({required this.options, required this.cancellation});

  final RequestOptions options;
  final Future<void>? cancellation;
  final reply = Completer<ResponseBody>();
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

  final FutureOr<ResponseBody> Function(RequestOptions, Future<void>?) respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

class _SessionStore implements Rule34VideoSessionStore {
  _SessionStore(this.session, {this.profileId});

  final String? profileId;
  Rule34VideoSession? session;

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSession?> load(String profileId) async =>
      this.profileId == null || profileId == this.profileId ? session : null;

  @override
  Future<void> save(String profileId, Rule34VideoSession session) async =>
      this.session = session;

  @override
  Future<void> remove(String profileId) async => session = null;
}

ResponseBody _json(String text) => ResponseBody.fromString(
  text,
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

ResponseBody _security() => _json(
  '{"status":"success","csrf_token":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}',
);

ResponseBody _accountVideo({
  required bool? favorite,
  int id = 42,
  Rule34VideoVote? vote = Rule34VideoVote.none,
}) => ResponseBody.fromString(
  '''
<link rel="canonical" href="https://rule34video.com/video/$id/fixture/">
<div class="hd-acct"><a class="hd-acct__who" href="/members/58/">Synthetic member</a></div>
<div class="vp-actions">
  <div class="${favorite == false ? '' : 'hidden'}"><a class="button_fav" data-video-id="$id" data-fav-type="0" href="#add_to_fav">Add</a></div>
  <div class="${(favorite ?? false) ? '' : 'hidden'}"><a class="delete button_fav" data-video-id="$id" data-fav-type="0" href="#delete">Delete</a></div>
  <a class="button_rate rate-like ${vote == Rule34VideoVote.up ? 'voted' : ''}" data-video-id="$id" data-vote="5">Like</a>
  ${vote == null ? '' : '<a class="button_rate rate-dislike ${vote == Rule34VideoVote.down ? 'voted' : ''}" data-video-id="$id" data-vote="0">Dislike</a>'}
</div>
'''.replaceAll('42', '$id'),
  200,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
  },
);

class _SavedCredentials implements Rule34VideoCredentialStore {
  const _SavedCredentials();

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSavedLogin?> load(String id) async => id == _profile.id
      ? (
          login: const Rule34VideoLoginCredentials('fixture', 'fixture-secret'),
          accountId: '58',
        )
      : null;

  @override
  Future<void> remove(String id) => Future.value();

  @override
  Future<void> save(
    String id,
    Rule34VideoLoginCredentials login,
    String accountId,
  ) => throw UnsupportedError('Credentials are unavailable in this fixture.');
}
