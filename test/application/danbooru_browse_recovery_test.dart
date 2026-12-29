import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:boorusama/boorus/danbooru/blacklist/src/providers/blacklisted_tags_notifier.dart';
import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/danbooru.dart';
import 'package:boorusama/boorus/danbooru/posts/post/types.dart'
    show kCensoredTags;
import 'package:boorusama/boorus/danbooru/danbooru_builder.dart';
import 'package:boorusama/boorus/danbooru/home/widgets.dart';
import 'package:boorusama/boorus/danbooru/posts/favorites/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/listing/types.dart';
import 'package:boorusama/boorus/danbooru/posts/post/providers.dart';
import 'package:boorusama/boorus/danbooru/tags/trending/providers.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/cache/persistent/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/search/types.dart';
import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/core/home/widgets.dart';
import 'package:boorusama/core/navigation/app_navigation_shell.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/src/providers/favorites_notifier.dart'
    show favoriteStatusProvider;
import 'package:boorusama/core/posts/listing/providers.dart';
import 'package:boorusama/core/posts/listing/types.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/search/search/src/widgets/search_app_bar.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart'
    show BackButton, MaterialPageRoute, Scaffold;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart' show IconButton;

import '../support/boorusama_test_runtime.dart';
import '../support/fakes/danbooru_api_transport.dart';
import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/fake_image_dio.dart';
import 'support/headless_app_harness.dart';

final _capture = Platform.environment['BOORUSAMA_224_CAPTURE'];
final _android = TargetPlatformVariant.only(TargetPlatform.android);

void main() {
  if (_capture != null) {
    setUpAll(() async {
      for (final (family, file) in [
        ('Roboto', 'Roboto-Regular.ttf'),
        ('MaterialIcons', 'MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(
              File('.fvm/flutter_sdk/bin/cache/artifacts/material_fonts/$file')
                  .readAsBytes()
                  .then(ByteData.sublistView),
            ))
            .load();
      }
      for (final (family, file) in [
        (
          'font_awesome_flutter/FontAwesomeSolid',
          'font_awesome_flutter/lib/fonts/Font-Awesome-7-Free-Solid-900.otf',
        ),
        (
          'material_symbols_icons/MaterialSymbolsOutlined',
          'material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
        ),
      ]) {
        await (FontLoader(
          'packages/$family',
        )..addFont(rootBundle.load('packages/$file'))).load();
      }
    });
  }
  for (final replace in [false, true]) {
    testWidgets(
      'Guest Browse keeps local rules without account reads (replace: $replace)',
      (tester) async {
        final app = _Browse(tester);
        await app.mount(replace: replace, restrictedSite: true, guest: true);
        await app.until(postTile(504).hitTestable());
        expect(postTile(501), findsNothing);
        expect(app.count('/profile.json'), 0);
        expect(app.count('/users/42.json'), 0);
        expect(app.count('/favorites.json'), 0);
      },
      variant: _android,
    );
  }
  testWidgets('Replace applies profile rules during global store failure', (
    tester,
  ) async {
    final app = _Browse(tester);
    await app.mount(replace: true, globalFailure: true);
    await app.until(postTile(502).hitTestable());
    expect(postTile(501), findsNothing);
    expect(app.images, isNot(contains('/0.jpg')));
  }, variant: _android);
  for (final response in [
    'transport',
    'malformed',
    'member',
    'gold',
    'wrong name',
    'missing rules',
  ]) {
    testWidgets('Replace mandatory admission with $response self', (
      tester,
    ) async {
      final browse = _Browse(tester, _Fault.pending);
      await browse.mount(replace: true, warm: true, restrictedSite: true);
      final grid = postController(tester);
      void check() {
        expect(postTile(501), findsNothing);
        expect(postTile(504), findsNothing);
        expect(grid.items.map((p) => p.id), isNot(contains(504)));
        expect(browse.thumbnails.ids, isNot(contains(504)));
        expect(browse.images, isNot(contains('/3.jpg')));
        for (final request in browse.requests) {
          expect(
            request.queryParameters.values.join(' '),
            isNot(contains('504')),
          );
        }
      }

      final exposed = <int>{};
      var allowed = false;
      grid.addListener(() {
        if (!allowed) {
          exposed.addAll(
            grid.items.map((post) => post.id).where((id) => id == 504),
          );
        }
      });
      await browse.until(postTile(502).hitTestable(), onFrame: check);
      await grid.disableTag(kCensoredTags.first);
      await tester.pump();
      expect(exposed, isEmpty);
      expect(browse.thumbnails.ids, contains(502));
      check();
      expect(grid.lockedBlacklistRules, containsAll(kCensoredTags));
      expect(find.byType(HomeSearchBar).hitTestable(), findsOneWidget);
      expect(browse.count('/users/42.json'), 1);
      if (response == 'transport') {
        browse.second.completeError(
          DioException(
            requestOptions: browse.requests.singleWhere(
              (r) => r.path == '/users/42.json',
            ),
            type: DioExceptionType.connectionError,
          ),
        );
      } else if (response == 'malformed') {
        browse.second.complete(const ['invalid']);
      } else {
        final self = browse.user..['level'] = response == 'member' ? 20 : 30;
        if (response == 'wrong name') self['name'] = 'another';
        if (response == 'missing rules') self.remove('blacklisted_tags');
        allowed = response == 'gold';
        browse.second.complete(self);
      }
      if (allowed) {
        await browse.until(postTile(504).hitTestable());
        expect(browse.thumbnails.ids, contains(504));
      } else {
        await browse.harness.settle(tester);
        expect(exposed, isEmpty);
        check();
        expect(postTile(502).hitTestable(), findsOneWidget);
      }
      expect(browse.count('/posts.json'), 1);
    }, variant: _android);
  }
  testWidgets(
    'Merge retries a failed cold profile, keeps posts hidden and returns to the same grid',
    (tester) async {
      final app = _Browse(tester);
      await app.mount();
      final grid = postController(tester);
      final retry = find.text('Retry').hitTestable();
      await app.until(retry);
      expect(app.count('/profile.json'), 1);
      expect(grid.allItems, isEmpty);
      await app.capture('merge-error');
      await tester.tap(retry);
      await tester.pump();
      expect(find.text('Checking filters…'), findsOneWidget);
      expect(retry, findsNothing);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        app.count('/profile.json'),
        2,
        reason: app.requests.map((r) => r.path).join(', '),
      );
      await app.capture('merge-pending');
      app.second.complete(<String, Object>{});
      await app.until(retry);
      expect(
        find.textContaining('Posts are hidden until verification succeeds.'),
        findsOneWidget,
      );
      expect(grid.allItems, isEmpty);
      expect(app.count('/profile.json'), 2);
      await tester.tap(retry);
      await app.until(postTile(503).hitTestable());
      expect(postTile(501), findsNothing);
      expect(postTile(502), findsNothing);
      expect(app.count('/profile.json'), 3);
      expect(app.count('/users/42.json'), 1);
      await app.searchAndReturn(503, 'merge');
      expect(postController(tester), same(grid));
      expect(app.diagnostics, [app.filterError, app.filterError]);
    },
    variant: _android,
  );

  testWidgets('Replace retries only the selected heart after malformed self', (
    tester,
  ) async {
    final app = _Browse(tester, _Fault.malformed);
    await app.mount(replace: true, warm: true);
    final grid = postController(tester);
    final check = _heart(502);
    await app.until(check);
    expect(postTile(501), findsNothing);
    final anchor = tester.getRect(postTile(502));
    await app.capture('replace-error');
    await tester.tap(check);
    await tester.tap(check);
    await tester.pump(const Duration(milliseconds: 50));
    expect(app.count('/users/42.json'), 2);
    expect(_heart(502, waiting: true), findsOneWidget);
    expect(_heart(503), findsOneWidget);
    expect(app.count('/favorites.json'), 0);
    await app.capture('replace-pending');
    app.second.complete(const ['malformed']);
    await app.until(check);
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Couldn’t check favorite status.'), findsOneWidget);
    await app.capture('replace-toast');
    expect(app.diagnostics, ['Favorite status check failed']);
    await tester.pump(const Duration(seconds: 4));
    expect(app.count('/users/42.json'), 2);
    await tester.tap(check);
    await app.until(
      find.descendant(
        of: postTile(502),
        matching: find.byType(KurumiLikeButton),
      ),
    );
    expect(app.count('/users/42.json'), 3);
    expect(app.count('/profile.json'), 0);
    expect(
      app.requests
          .singleWhere((r) => r.path == '/favorites.json')
          .queryParameters['search[post_id]'],
      '502',
    );
    expect(tester.getRect(postTile(502)), anchor);
    await app.searchAndReturn(502, 'replace');
    expect(app.count('/posts.json'), 1);
    expect(postController(tester), same(grid));
  }, variant: _android);

  testWidgets('Merge coalesces rapid Retry and sanitizes transport failures', (
    tester,
  ) async {
    final app = _Browse(tester, _Fault.transport);
    await app.mount();
    final retry = find.text('Retry').hitTestable();
    await app.until(retry);
    expect(
      find.textContaining('Posts are hidden until verification succeeds.'),
      findsOneWidget,
    );
    await tester.tap(retry);
    await tester.tap(retry);
    await tester.pump(const Duration(milliseconds: 50));
    expect(app.count('/profile.json'), 2);
    app.second.complete(<String, Object>{});
    await app.until(retry);
    expect(app.count('/profile.json'), 2);
    expect(app.count('/posts.json'), 2);
    expect(app.diagnostics, [app.filterError, app.filterError]);
    await tester.tap(retry);
    await app.until(postTile(503).hitTestable());
    expect(app.count('/profile.json'), 3);
  }, variant: _android);

  testWidgets(
    'Merge retries only self for absent blacklist and admits a verified empty list',
    (tester) async {
      final app = _Browse(tester, _Fault.missingRules);
      await app.mount();
      final retry = find.text('Retry').hitTestable();
      await app.until(retry);
      expect(postController(tester).allItems, isEmpty);
      await tester.tap(retry);
      await tester.pump(const Duration(milliseconds: 50));
      expect(app.count('/users/42.json'), 2);
      expect(app.count('/profile.json'), 1);
      app.second.complete(app.user..['blacklisted_tags'] = '');
      await app.until(postTile(502).hitTestable());
      expect(postTile(501), findsNothing);
      expect(app.count('/users/42.json'), 2);
      expect(app.count('/profile.json'), 1);
    },
    variant: _android,
  );

  testWidgets(
    'Replace concurrent heart checks share a cold retry without reloading',
    (tester) async {
      final app = _Browse(tester, _Fault.transport);
      await app.mount(replace: true);
      await app.until(_heart(502));
      await tester.tap(_heart(502));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(_heart(503));
      await tester.pump(const Duration(milliseconds: 50));
      for (final id in [502, 503]) {
        expect(
          tester.getSemantics(_heart(id, waiting: true)).label,
          'Checking favorite status',
        );
      }
      expect(app.count('/profile.json'), 2);
      expect(app.count('/favorites.json'), 0);
      app.second.complete(app.user);
      for (final id in [502, 503]) {
        await app.until(
          find.descendant(
            of: postTile(id),
            matching: find.byType(KurumiLikeButton),
          ),
        );
      }
      expect(app.count('/profile.json'), 2);
      expect(app.count('/users/42.json'), 1);
      expect(app.count('/posts.json'), 1);
      expect(
        app.requests
            .where((r) => r.path == '/favorites.json')
            .map((r) => r.queryParameters['search[post_id]']),
        unorderedEquals(['502', '503']),
      );
      expect(app.requests.every((r) => r.method == 'GET'), isTrue);
    },
    variant: _android,
  );

  for (final gate in _CoverGate.values) {
    final replace =
        gate != _CoverGate.mergeProfile && gate != _CoverGate.mergeSelf;
    testWidgets(
      '${gate.name} drops recovery under a root push before the next frame',
      (tester) async {
        final app = _Browse(
          tester,
          gate == _CoverGate.replaceSelf ? _Fault.malformed : _Fault.missingId,
        );
        app.gate = gate;
        await app.mount(replace: replace, warm: gate == _CoverGate.replaceSelf);
        final grid = postController(tester);
        final retry = replace ? _heart(502) : find.text('Retry').hitTestable();
        await app.until(retry);
        final latest = tester.element(find.byType(LatestView));
        final root = Navigator.of(latest, rootNavigator: true);
        final ref = latest as WidgetRef;
        final status = favoriteStatusProvider((app.profile.auth, 502));
        expect(ref.read(status), isNull);
        await tester.tap(retry);
        await app.until(
          replace ? _heart(502, waiting: true) : find.text('Checking filters…'),
        );
        await app.harness.pumpUntil(
          tester,
          () => app.held,
          description: 'held ${gate.name} response',
        );
        final before = app.requests.length;
        final cover = MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Center(child: BackButton())),
        );
        root.push(cover);
        expect(cover.isCurrent, isTrue);
        app.second.complete(app.user);
        await tester.idle();
        void expectWithheld() {
          expect(ref.read(status), isNull);
          if (!replace) expect(grid.allItems, isEmpty);
          expect(
            find.text('Couldn’t check favorite status.', skipOffstage: false),
            findsNothing,
          );
          expect(app.count('/post_votes.json'), 0);
          expect(app.count('/favorites.json'), gate.selected ? 1 : 0);
        }

        expectWithheld();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expectWithheld();
        await tester.tap(find.byType(BackButton).hitTestable());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await app.until(retry);
        expectWithheld();
        expect(postController(tester), same(grid));
        expect(app.requests.skip(before).map((r) => r.path), [
          if (gate == _CoverGate.mergeProfile ||
              gate == _CoverGate.replaceProfile)
            '/users/42.json',
        ]);
        final resumed = app.requests.length;
        await tester.tap(retry);
        await app.until(
          replace
              ? find.descendant(
                  of: postTile(502),
                  matching: find.byType(KurumiLikeButton),
                )
              : postTile(503).hitTestable(),
        );
        final paths = app.requests.skip(resumed).map((r) => r.path);
        expect(paths, isNot(contains('/profile.json')));
        expect(paths, isNot(contains('/users/42.json')));
        expect(paths, contains('/favorites.json'));
        if (replace) {
          expect(app.count('/posts.json'), 1);
          expect(
            app.requests
                .where((r) => r.path == '/favorites.json')
                .map((r) => r.queryParameters['search[post_id]']),
            everyElement('502'),
          );
        } else {
          expect(postTile(501), findsNothing);
          expect(postTile(502), findsNothing);
        }
      },
      variant: _android,
    );
  }

  for (final replace in [false, true]) {
    testWidgets(
      '${replace ? 'Replace' : 'Merge'} recovers a malformed cold profile without passive retries',
      (tester) async {
        final app = _Browse(tester, _Fault.malformed);
        await app.mount(replace: replace);
        final retry = replace ? _heart(502) : find.text('Retry').hitTestable();
        await app.until(retry);
        await tester.pump(const Duration(seconds: 3));
        expect(app.count('/profile.json'), 1);
        await tester.tap(retry);
        await tester.pump(const Duration(milliseconds: 50));
        expect(app.count('/profile.json'), 2);
        app.second.complete(app.user);
        await app.until(
          replace
              ? find.descendant(
                  of: postTile(502),
                  matching: find.byType(KurumiLikeButton),
                )
              : postTile(503).hitTestable(),
        );
        expect(app.count('/users/42.json'), 1);
      },
      variant: _android,
    );
    testWidgets(
      '${replace ? 'Replace' : 'Merge'} profile switch while initial self pending',
      (tester) async {
        final app = _Browse(tester, _Fault.pending);
        await app.mount(replace: replace, warm: true);
        await app.until(
          replace ? _heart(502, waiting: true) : find.text('Checking filters…'),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await app.select(app.other.id);
        await app.until(postTile(702).hitTestable());
        app.second.complete(app.user);
        await app.harness.settle(tester);
        expect(app.count('/favorites.json'), 0);
      },
      variant: _android,
    );
    testWidgets(
      '${replace ? 'Replace' : 'Merge'} rejects a recovery covered by Search and Back',
      (tester) async {
        final app = _Browse(tester);
        await app.mount(replace: replace);
        final retry = replace ? _heart(502) : find.text('Retry').hitTestable();
        await app.until(retry);
        await tester.tap(retry);
        await tester.pump(const Duration(milliseconds: 50));
        expect(app.count('/profile.json'), 2);
        await tester.tap(find.byType(HomeSearchBar).hitTestable().first);
        final back = find.byType(SearchAppBarBackButton).hitTestable();
        await app.until(back);
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(back);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        app.second.complete(app.user);
        await app.until(retry);
        expect(app.count('/favorites.json'), 0);
        expect(find.text('Couldn’t check favorite status.'), findsNothing);
        if (!replace) expect(postController(tester).allItems, isEmpty);
      },
      variant: _android,
    );

    testWidgets(
      '${replace ? 'Replace' : 'Merge'} drops a delayed recovery after a profile round trip',
      (tester) async {
        final app = _Browse(tester);
        await app.mount(replace: replace, warm: true);
        final grid = postController(tester);
        final retry = replace ? _heart(502) : find.text('Retry').hitTestable();
        await app.until(retry);
        await tester.tap(retry);
        await tester.pump(const Duration(milliseconds: 50));
        expect(app.count('/users/42.json'), 2);
        await app.until(
          replace ? _heart(502, waiting: true) : find.text('Checking filters…'),
        );
        await app.select(app.other.id);
        await app.until(postTile(702).hitTestable());
        await app.select(app.profile.id);
        expect(postController(tester), same(grid));
        app.second.complete(app.user);
        await app.harness.settle(tester);
        expect(app.count('/favorites.json'), 0);
        expect(find.text('Couldn’t check favorite status.'), findsNothing);
        expect(retry, findsOneWidget);
        if (!replace) expect(grid.allItems, isEmpty);
        await tester.tap(retry);
        await app.until(
          replace
              ? find.descendant(
                  of: postTile(502),
                  matching: find.byType(KurumiLikeButton),
                )
              : postTile(503).hitTestable(),
        );
        expect(app.count('/users/42.json'), 2);
      },
      variant: _android,
    );
  }
}

Finder _heart(int id, {bool waiting = false}) => find
    .descendant(
      of: postTile(id),
      matching: find.byWidgetPredicate(
        (w) => switch (w) {
          IconButton(icon: Icon(:final semanticLabel)) =>
            semanticLabel ==
                (waiting
                    ? 'Checking favorite status'
                    : 'Check favorite status'),
          _ => false,
        },
      ),
    )
    .hitTestable();

enum _Fault { missingId, transport, pending, malformed, missingRules }

enum _CoverGate {
  mergeProfile,
  mergeSelf,
  replaceProfile,
  replaceSelf,
  favorite,
  favoriteFailure;

  bool get selected => this == favorite || this == favoriteFailure;
}

class _Thumbnails extends DanbooruGridThumbnailUrlGenerator {
  final ids = <int>{};

  @override
  GridThumbnailMedia resolve(
    Post post, {
    required GridThumbnailSettings settings,
  }) {
    ids.add(post.id);
    return super.resolve(post, settings: settings);
  }
}

class _Browse {
  _Browse(this.tester, [this.fault = _Fault.missingId]);
  final thumbnails = _Thumbnails();
  final WidgetTester tester;
  final boundary = GlobalKey();
  final second = Completer<Object>();
  _CoverGate? gate;
  var held = false;
  final requests = <RequestOptions>[];
  int count(String path) => requests.where((r) => r.path == path).length;
  late final HeadlessAppHarness harness;
  late final BooruConfig profile;
  late final BooruConfig other;
  final _Fault fault;
  final filterError =
      'Failed to fetch blacklisted tags: FormatException: Danbooru server blacklist is unavailable';
  Future<void> select(String id) async {
    final shell = tester.element(find.byType(AppNavigationShell)) as WidgetRef;
    expect(
      await harness.pumpUntilComplete(
        tester,
        shell
            .read(navigationControllerProvider.notifier)
            .selectBrowseProfile(id),
      ),
      isTrue,
    );
  }

  Map<String, Object> get user =>
      fixtureDanbooruProfile(42, 'alice')
        ..['blacklisted_tags'] = 'server_hidden';

  final log = AppLogger();
  Iterable<String> get diagnostics => log.logs
      .where(
        (e) => e.serviceName == 'Posts' || e.serviceName == 'Danbooru Browse',
      )
      .map((e) => e.message);
  late final String failedPath;
  final images = <String>[];
  Future<void> mount({
    bool replace = false,
    bool warm = false,
    bool restrictedSite = false,
    bool globalFailure = false,
    bool guest = false,
  }) async {
    final backend = restrictedSite
        ? FakeBooruBackend(primaryUrl: 'https://danbooru.donmai.us')
        : FakeBooruBackend();
    profile = BooruConfig.fromJson({
      ...(guest
              ? backend.config
              : backend.config.copyWith(login: 'alice', apiKey: 'fixture'))
          .toJson(),
      'blacklistedTags': BlacklistConfigs(
        combinationMode: replace
            ? BlacklistCombinationMode.replace.id
            : BlacklistCombinationMode.merge.id,
        blacklistedTags: '["profile_hidden"]',
        enable: true,
      ).toJson(),
    });
    other = backend.configB;
    final profiles = [profile, other];
    final cache = MemoryPersistentCacheStore(suppressChangelog: true);
    failedPath = warm || fault == _Fault.missingRules
        ? '/users/42.json'
        : '/profile.json';
    if (warm) {
      await cache.put(
        '_current_uid_${Uri.encodeComponent(profile.url)}_${profile.login}',
        '42',
      );
    }
    harness = await HeadlessAppHarness.mount(
      tester,
      booruBackend: backend,
      viewportSize: const Size(390, 844),
      appWrapper: (child) => RepaintBoundary(key: boundary, child: child),
      runtime: backend.createRuntime(
        configs: profiles,
        booruConfigRepository: MemoryBooruConfigRepository(configs: profiles),
      ),
      additionalOverrides: [
        if (globalFailure)
          globalBlacklistedTagRepoProvider.overrideWith(
            (_) => Future.error(const FormatException('unavailable')),
          ),
        if (restrictedSite)
          gridThumbnailUrlGeneratorProvider.overrideWith((_, _) => thumbnails),
        if (restrictedSite)
          danbooruProvider.overrideWithValue(
            DanbooruParser().parse() as Danbooru,
          ),
        deterministicImageDioOverride(onRequest: (url) => images.add(url.path)),
        deterministicFaviconDioOverride(),
        booruBuilderProvider.overrideWith((_, _) => DanbooruBuilder()),
        originAwarePostRepoProvider.overrideWith(
          (ref, config) => OriginAwarePostRepository.fromConfig(
            delegate: ref.watch(danbooruPostRepoProvider(config.search)),
            config: config,
          ),
        ),
        favoriteRepoProvider.overrideWith(
          (ref, auth) => ref.watch(danbooruFavoriteRepoProvider(auth)),
        ),
        blacklistTagsRefRepoProvider.overrideWith(
          (ref, auth) => const DanbooruBlacklistTagRepository(),
        ),
        trendingTagsProvider.overrideWith((_, _) => Future.value([])),
        persistentCacheStoreProvider.overrideWithValue(cache),
        loggerProvider.overrideWithValue(log),
        danbooruDioProvider.overrideWith((ref, auth) {
          final dio = fixtureDirectDanbooruDio(auth.url, respond);
          ref.onDispose(() => dio.close(force: true));
          return dio;
        }),
      ],
    );
    await harness.pumpUntilFound(tester, find.byType(LatestView));
  }

  Future<Object> respond(RequestOptions request) async {
    requests.add(request);
    if (gate == _CoverGate.mergeSelf &&
        request.path == '/users/42.json' &&
        count(request.path) == 1) {
      held = true;
      return second.future;
    }
    if ((gate?.selected ?? false) &&
        request.path == '/favorites.json' &&
        count(request.path) == 1) {
      held = true;
      await second.future;
      if (gate == _CoverGate.favoriteFailure) {
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        );
      }
      return [
        {'id': 88, 'user_id': 42, 'post_id': 502},
      ];
    }
    switch (request.path) {
      case '/posts.json':
        final start = request.uri.host == Uri.parse(other.url).host ? 701 : 501;
        final limit = request.queryParameters['limit'] as int;
        return [
          for (var i = 0; i < limit; i++)
            {
              'id': start + i,
              'tag_string': switch (i) {
                0 => 'profile_hidden',
                1 => 'server_hidden',
                3 => kCensoredTags.first,
                _ => 'fixture_post',
              },
              'rating': 'g',
              'image_width': 600,
              'image_height': 400,
              'file_ext': 'jpg',
              'preview_file_url': 'https://media.booru.test/$i.jpg',
              'file_url': 'https://media.booru.test/$i.jpg',
            },
        ];
      case '/profile.json':
      case '/users/42.json':
        if (request.path == failedPath) {
          if (count(request.path) == 1) {
            return switch (fault) {
              _Fault.pending => await second.future,
              _Fault.malformed => const ['malformed'],
              _Fault.missingRules => user..remove('blacklisted_tags'),
              _Fault.transport => throw DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
                message: 'sensitive fixture',
              ),
              _Fault.missingId => user..remove('id'),
            };
          }
          if (count(request.path) == 2 &&
              gate != _CoverGate.mergeSelf &&
              gate?.selected != true) {
            held = true;
            return second.future;
          }
        }
        return user;
      default:
        return const [];
    }
  }

  Future<void> until(Finder finder, {VoidCallback? onFrame}) async {
    for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 40));
      onFrame?.call();
    }
    expect(
      finder,
      findsOneWidget,
      reason: requests.map((r) => r.path).join(', '),
    );
  }

  Future<void> searchAndReturn(int id, String name) async {
    final tile = postTile(id).hitTestable();
    final anchor = tester.getRect(tile);
    await capture('$name-success');
    await tester.tap(find.byType(HomeSearchBar).hitTestable().first);
    final back = find.byType(SearchAppBarBackButton).hitTestable();
    await until(back);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.enterText(
      find.byType(EditableText).hitTestable().first,
      'fixture',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await capture('$name-search');
    await tester.tap(back);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await until(tile);
    expect(tester.getRect(tile), anchor);
    expect(requests.every((r) => r.method == 'GET'), isTrue);
    await capture('$name-return');
  }

  Future<void> capture(String name) async {
    if (_capture == null) return;
    final paint =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await paint.toImage();
      try {
        final data = await image.toByteData(format: ImageByteFormat.png);
        File('$_capture/$name.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }
}
