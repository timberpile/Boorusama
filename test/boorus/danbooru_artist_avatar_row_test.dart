import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:boorusama/boorus/danbooru/artists/commentaries/providers.dart';
import 'package:boorusama/boorus/danbooru/artists/artist/src/pages/artist_page.dart';
import 'package:boorusama/boorus/danbooru/artists/artist/src/providers/artist_notifier.dart';
import 'package:boorusama/boorus/danbooru/artists/artist/src/types/artist.dart';
import 'package:boorusama/boorus/danbooru/artists/artist/src/widgets/artist_identity.dart';
import 'package:boorusama/boorus/danbooru/tags/details/src/artist_tag_cloud.dart';
import 'package:boorusama/boorus/danbooru/wikis/providers.dart';
import 'package:boorusama/boorus/danbooru/wikis/types.dart';
import 'package:boorusama/boorus/danbooru/posts/details/src/artist_avatar.dart';
import 'package:boorusama/boorus/danbooru/posts/details/widgets.dart';
import 'package:boorusama/boorus/danbooru/posts/post/src/danbooru_post_codec.dart';
import 'package:boorusama/boorus/danbooru/posts/post/types.dart';
import 'package:boorusama/boorus/pixiv/public_artist_avatar.dart';
import 'package:boorusama/core/artists/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/persistent/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/widgets.dart';
import 'package:boorusama/core/posts/details/src/widgets/native_metadata_selection.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details_pageview/widgets.dart';
import 'package:boorusama/core/posts/details_parts/src/source_link.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:foundation/foundation.dart' show Either;
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/foundation/url_launcher.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../core/posts/details/progressive_image_test_utils.dart'
    show pumpUntil, portraitPng;
import '../core/search/following_topics/following_topic_test_utils.dart';
import '../core/search/following_topics/topic_test_utils.dart';
import 'danbooru_artist_avatar_test.dart'
    show AvatarFixture, avatarResponse, seedLegacyAvatar;

const _captureDir = String.fromEnvironment('DANBOORU_AVATAR_CAPTURES');
const _captureKey = Key('artist-avatar-review');
const _first = 'studio_moonlight_long_artist_name';
const _second = 'another_artist_long_collaboration_name';
const _source = 'https://www.pixiv.net/en/artworks/42';

final _danbooru = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.danbooru,
    url: 'https://danbooru.donmai.us',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': otherTestProfile.id,
});

void main() {
  late Uint8List avatarBytes;
  setUpAll(() async {
    avatarBytes = await _fixturePortrait();
    if (_captureDir.isEmpty) return;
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
    await (FontLoader('packages/material_symbols_icons/MaterialSymbolsOutlined')
          ..addFont(
            rootBundle.load(
              'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
            ),
          ))
        .load();
  });

  for (final layout in [
    (name: 'standard', width: 390.0, scale: 1.0, multiple: false),
    (name: 'narrow', width: 320.0, scale: 1.0, multiple: true),
    (name: 'enlarged', width: 320.0, scale: 2.0, multiple: true),
  ]) {
    testWidgets(
      'rendered Details artist row and navigation at ${layout.name}',
      (
        tester,
      ) async {
        final cdn = Completer<ResponseBody>();
        final fixture = AvatarFixture(
          response: (request) => request.uri.host == 'i.pximg.net'
              ? cdn.future
              : avatarResponse(request),
        );
        final launcher = _RecordingLauncher();
        final harness = _harness(fixture, launcher);
        addTearDown(harness.dispose);
        _screen(tester, layout.width);
        BooruConfig? artistConfig;
        String? artist;
        final post = _post(1, {
          ' ',
          _first,
          if (layout.multiple) _second,
        }, PostSource.pixiv(42));
        harness.router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, state) => CurrentBooruConfigScope(
                config: _danbooru,
                child: Scaffold(
                  appBar: AppBar(title: const Text('Post Details')),
                  body: CustomScrollView(
                    slivers: [
                      InheritedPost(
                        presentationContext: PostPresentationContext.generic(
                          post,
                        ),
                        child: const DanbooruArtistInfoSection(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/artists',
              builder: (_, state) {
                artist = state.uri.queryParameters[kArtistNameKey];
                artistConfig = state.extra! as BooruConfig;
                return CurrentBooruConfigScope(
                  config: artistConfig!,
                  child: Scaffold(
                    body: DanbooruArtistPage(artistName: artist!),
                  ),
                );
              },
            ),
          ],
        );
        addTearDown(harness.router.dispose);
        await harness.pump(tester, const SizedBox.shrink());
        await tester.runAsync(() async {
          await tester.pumpWidget(
            harness.wrap(
              MaterialApp.router(
                theme: ThemeData(
                  fontFamily: _captureDir.isEmpty ? null : 'Roboto',
                  extensions: const [KurumiExtendedColorScheme()],
                ),
                routerConfig: harness.router,
                builder: (context, child) => themeBuilder(
                  context,
                  RepaintBoundary(
                    key: _captureKey,
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(layout.scale),
                      ),
                      child: child!,
                    ),
                  ),
                ),
              ),
            ),
          );
          await pumpUntil(
            tester,
            () => fixture.paths.length == 3,
            reason: 'avatar CDN request is waiting',
          );
          final row = find.byType(SourceLink);
          final avatar = find.byTooltip(
            layout.multiple ? 'View Artist' : 'View Artist: $_first',
          );
          final rowBefore = tester.getRect(row);
          final avatarBefore = tester.getRect(avatar);
          expect(find.byType(CircleAvatar), findsOneWidget);
          expect(avatarBefore.shortestSide, greaterThanOrEqualTo(48));
          await _capture(tester, '${layout.name}-placeholder');

          // The source is tappable while the avatar request is still in flight.
          await tester.tap(find.text(_source));
          await tester.pump();
          expect(launcher.urls, [Uri.parse(_source)]);
          expect(artist, isNull);

          cdn.complete(ResponseBody.fromBytes(avatarBytes, 200));
          await pumpUntil(
            tester,
            _decodedRow,
            reason: 'decoded Flutter avatar',
          );
          expect(tester.getRect(row), rowBefore);
          expect(tester.getRect(avatar), avatarBefore);
          expect(
            fixture.store.keys.single,
            'danbooru-pixiv-artist-avatar:$_first',
          );
          await _capture(tester, '${layout.name}-loaded');

          await tester.tap(avatar);
          if (layout.multiple) {
            await tester.pumpAndSettle();
            expect(artist, isNull);
            expect(_menuItem(_first).hitTestable(), findsOneWidget);
            expect(_menuItem(_second).hitTestable(), findsOneWidget);
            await _capture(tester, '${layout.name}-chooser');
            await tester.tap(_menuItem(_second));
          }
          await _waitForArtistPage(tester);
          expect(artist, layout.multiple ? _second : _first);
          expect(artistConfig, _danbooru);
          expect(find.byType(ArtistIdentity).hitTestable(), findsOneWidget);
          if (layout.multiple) {
            expect(_personFallback, findsOneWidget);
            expect(_identityImages, findsNothing);
            await _capture(tester, '${layout.name}-other-artist-placeholder');
            harness.router.pop();
            await pumpUntil(
              tester,
              () => avatar.hitTestable().evaluate().isNotEmpty,
              reason: 'return to Details',
            );
            await tester.tap(avatar);
            await tester.pumpAndSettle();
            await tester.tap(_menuItem(_first));
            await _waitForArtistPage(tester);
            expect(artist, _first);
          }
          await pumpUntil(
            tester,
            () => _identityImageWidth == 170,
            reason: 'high resolution portrait on the actual artist page',
          );
          expect(tester.getSize(_identityImages), const Size.square(76));
          await _capture(tester, '${layout.name}-artist-page-loaded');
          expect(
            fixture.paths.where((p) => p.startsWith('/user-profile/')),
            hasLength(1),
          );
          expect(tester.takeException(), isNull);
        });
      },
    );
  }

  testWidgets('late avatar completion stays with its own viewer page', (
    tester,
  ) async {
    final cdn = Completer<ResponseBody>();
    final fixture = AvatarFixture(
      response: (request) {
        if (request.uri.host == 'i.pximg.net') return cdn.future;
        if (request.uri.path == '/ajax/illust/404') {
          return ResponseBody.fromString('unavailable', 404);
        }
        return avatarResponse(request);
      },
    );
    final harness = _harness(fixture, _RecordingLauncher());
    addTearDown(harness.dispose);
    _screen(tester, 390);
    final controller = PostDetailsPageViewController(
      initialPage: 0,
      totalPage: 2,
      checkIfLargeScreen: () => false,
    );
    addTearDown(controller.dispose);
    final posts = [
      _post(1, {_first}, PostSource.pixiv(42)),
      _post(2, {_second}, PostSource.pixiv(404)),
    ];
    await tester.runAsync(() async {
      await harness.pump(
        tester,
        CurrentBooruConfigScope(
          config: _danbooru,
          child: RepaintBoundary(
            key: _captureKey,
            child: Scaffold(
              body: NativeMetadataSelectionScope(
                child: PostDetailsPageView(
                  controller: controller,
                  disableAnimation: true,
                  checkIfLargeScreen: () => false,
                  itemCount: posts.length,
                  occurrenceKeyBuilder: (index) => ('avatar-fixture', index),
                  itemBuilder: (_, _) =>
                      const ColoredBox(color: Color(0xff30384a)),
                  pageWrapperBuilder: (_, index, child) => InheritedPost(
                    key: ValueKey(('post', index)),
                    presentationContext: PostPresentationContext.generic(
                      posts[index],
                    ),
                    child: child,
                  ),
                  detailsSliversBuilder: (_, _) => const [
                    DanbooruArtistInfoSection(),
                    SliverToBoxAdapter(child: SizedBox(height: 700)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await controller.expandToSnapPoint();
      await tester.pumpAndSettle();
      await pumpUntil(
        tester,
        () => fixture.paths.any((p) => p.startsWith('/user-profile/')),
        reason: 'first page CDN request',
      );
      controller.jumpToPage(1);
      await tester.pumpAndSettle();
      await pumpUntil(
        tester,
        () => fixture.paths.contains('/ajax/illust/404'),
        reason: 'next page lookup',
      );
      cdn.complete(ResponseBody.fromBytes(avatarBytes, 200));
      await pumpUntil(
        tester,
        () => fixture.store.length == 1,
        reason: 'late first page success',
      );

      final second = find.byKey(const ValueKey(('post', 1)));
      final secondRow = find.descendant(
        of: second,
        matching: find.byType(SourceLink),
      );
      expect(
        find.descendant(of: secondRow, matching: find.byType(CircleAvatar)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: secondRow, matching: find.byType(Image)),
        findsNothing,
      );
      expect(find.text(_second).hitTestable(), findsOneWidget);
      await _capture(tester, 'viewer-failed-after-page-change');

      controller.jumpToPage(0);
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey(('post', 0)));
      await pumpUntil(
        tester,
        () => _decodedRow(within: first),
        reason: 'returning page paints its own verified avatar',
      );
      expect(
        fixture.paths.where((p) => p.startsWith('/user-profile/')),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final (label, width) in [('compact', 360.0), ('desktop', 1080.0)]) {
    testWidgets('direct Artist Page uses the current visible post in $label', (
      tester,
    ) async {
      final cdn = Completer<ResponseBody>();
      final fixture = AvatarFixture(
        response: (request) => request.uri.host == 'i.pximg.net'
            ? cdn.future
            : avatarResponse(request),
      );
      final other = PostOrigin.fromSource(
        booruType: BooruType.danbooru,
        booruId: BooruType.danbooru.id,
        source: _danbooru.url,
        profileIdHint: testProfile.id,
      );
      final candidate = [
        _post(1, {_first}, PostSource.pixiv(41), origin: other),
        _post(2, {_second, _first}, PostSource.pixiv(43)),
        _post(3, {_first}, PostSource.pixiv(42)),
      ];
      final harness = _harness(fixture, _RecordingLauncher(), posts: candidate);
      addTearDown(harness.dispose);
      _screen(tester, width);
      await tester.runAsync(() async {
        await harness.pump(
          tester,
          CurrentBooruConfigScope(
            config: _danbooru,
            child: const RepaintBoundary(
              key: _captureKey,
              child: Scaffold(body: DanbooruArtistPage(artistName: _first)),
            ),
          ),
        );
        await pumpUntil(
          tester,
          () => fixture.paths.length == 3,
          reason: 'current post avatar fetch',
        );
        expect(_personFallback, findsOneWidget);
        expect(fixture.paths.first, '/ajax/illust/42');
        await _capture(tester, 'direct-$label-placeholder');
        cdn.complete(ResponseBody.fromBytes(avatarBytes, 200));
        await pumpUntil(
          tester,
          () => _identityImageWidth == 170,
          reason: 'direct page displays the decoded portrait',
        );
        expect(tester.getSize(_identityImages), const Size.square(76));
        await _capture(tester, 'direct-$label-loaded');
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('direct Artist Page paints legacy image while upgrade fails', (
    tester,
  ) async {
    final cdn = Completer<ResponseBody>();
    final fixture = AvatarFixture(
      response: (request) => request.uri.host == 'i.pximg.net'
          ? cdn.future
          : avatarResponse(request),
    );
    final harness = _harness(fixture, _RecordingLauncher());
    addTearDown(harness.dispose);
    _screen(tester, 390);
    await tester.runAsync(() async {
      await seedLegacyAvatar(fixture, _first, portraitPng);
      await harness.pump(
        tester,
        CurrentBooruConfigScope(
          config: _danbooru,
          child: const RepaintBoundary(
            key: _captureKey,
            child: Scaffold(body: DanbooruArtistPage(artistName: _first)),
          ),
        ),
      );
      await pumpUntil(
        tester,
        () => fixture.paths.length == 2 && _identityImageWidth == 2,
        reason: 'legacy image while metadata tries the large image',
      );
      expect(fixture.paths.first, '/ajax/user/71');
      final upgrade = harness.container
          .read(danbooruArtistAvatarsProvider)
          .resolve(_first, null);
      cdn.complete(ResponseBody.fromString('unavailable', 404));
      expect(await upgrade, portraitPng);
      await tester.pump();
      expect(_identityImageWidth, 2);
      expect(fixture.paths, hasLength(2));
      await _capture(tester, 'direct-cached-fallback');
      expect(tester.takeException(), isNull);
    });
  });
}

Future<Uint8List> _fixturePortrait() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..scale(170 / 80)
    ..drawColor(const Color(0xff243c64), BlendMode.src)
    ..drawOval(
      const Rect.fromLTWH(13, 51, 54, 45),
      Paint()..color = const Color(0xff79d4ae),
    )
    ..drawCircle(
      const Offset(40, 32),
      18,
      Paint()..color = const Color(0xff6d463c),
    )
    ..drawOval(
      const Rect.fromLTWH(27, 24, 26, 30),
      Paint()..color = const Color(0xfff0b993),
    )
    ..drawOval(
      const Rect.fromLTWH(26, 15, 27, 16),
      Paint()..color = const Color(0xff6d463c),
    );
  // Drawing uses synthetic geometry so captures need no live image or identity.
  final picture = recorder.endRecording();
  final image = await picture.toImage(170, 170);
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

FollowingTopicHarness _harness(
  AvatarFixture fixture,
  _RecordingLauncher launcher, {
  List<Post> posts = const [],
}) => FollowingTopicHarness(
  profiles: [testProfile, _danbooru],
  imageCacheManager: fixture.images,
  overrides: [
    danbooruArtistProvider.overrideWith(_FixtureArtist.new),
    danbooruWikiProvider.overrideWith(_FixtureWiki.new),
    danbooruRelatedTagCloudProvider.overrideWith((_, _) => []),
    originAwarePostRepoProvider.overrideWith(
      (_, _) => TestSearchPostRepository(
        (query, page, limit) async => Either.of(
          PostResult(posts: page == 1 ? posts : [], total: posts.length),
        ),
      ),
    ),
    danbooruArtistCommentaryProvider.overrideWith(
      (_, _) => const ArtistCommentary.empty(),
    ),
    persistentCacheStoreProvider.overrideWithValue(fixture.store),
    pixivPublicArtistAvatarProvider.overrideWithValue(fixture.web),
    externalUrlLauncherProvider.overrideWithValue(launcher),
  ],
);

Post _post(int id, Set<String> tags, PostSource source, {PostOrigin? origin}) =>
    danbooruPostFromRecord(
      DanbooruPostRecord.empty().copyWith(
        id: id,
        artistTags: tags,
        source: source,
      ),
      origin ?? postOriginFromConfig(_danbooru),
    );

Future<void> _waitForArtistPage(WidgetTester tester) => pumpUntil(
  tester,
  () => find.byType(ArtistIdentity).hitTestable().evaluate().isNotEmpty,
  reason: 'Artist Page navigation',
);

Finder get _identityImages => find.descendant(
  of: find.byType(ArtistIdentity),
  matching: find.byType(RawImage),
);

Finder get _personFallback => find.descendant(
  of: find.byType(ArtistIdentity),
  matching: find.byIcon(Symbols.person),
);

int? get _identityImageWidth => _identityImages
    .evaluate()
    .map((element) => (element.widget as RawImage).image?.width)
    .firstOrNull;

class _FixtureArtist extends DanbooruArtistNotifier {
  @override
  DanbooruArtist build(String arg) => DanbooruArtist(
    id: 1,
    createdAt: DateTime(2020),
    updatedAt: DateTime(2021),
    isBanned: false,
    groupName: '',
    isDeleted: false,
    otherNames: const [],
    name: arg,
    urls: const [],
  );
}

class _FixtureWiki extends WikiNotifier {
  @override
  Wiki? build(String arg) => null;
}

Finder _menuItem(String artist) => find.descendant(
  of: find.byType(KurumiPopupMenuItem),
  matching: find.text(artist),
);

bool _decodedRow({Finder? within}) {
  final row = within == null
      ? find.byType(SourceLink)
      : find.descendant(of: within, matching: find.byType(SourceLink));
  return find
      .descendant(of: row, matching: find.byType(RawImage))
      .evaluate()
      .any((element) => (element.widget as RawImage).image != null);
}

void _screen(WidgetTester tester, double width) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 720);
  addTearDown(tester.view.reset);
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  final image = await boundary.toImage();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_captureDir/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
  } finally {
    image.dispose();
  }
}

class _RecordingLauncher implements ExternalUrlLauncher {
  final urls = <Uri>[];

  @override
  Future<bool> launch(
    Uri url, {
    ExternalLaunchMode mode = ExternalLaunchMode.externalApplication,
  }) async {
    urls.add(url);
    return true;
  }
}
