import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat, SemanticsAction, Tristate;

import 'package:booru_clients/szurubooru.dart' as szuru;
import 'package:boorusama/boorus/danbooru/posts/details/src/widgets/danbooru_post_action_toolbar.dart';
import 'package:boorusama/boorus/danbooru/posts/listing/src/danbooru_post_preview.dart';
import 'package:boorusama/boorus/danbooru/posts/votes/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/votes/src/post_vote.dart';
import 'package:boorusama/boorus/danbooru/posts/votes/src/post_vote_repository.dart';
import 'package:boorusama/boorus/szurubooru/client_provider.dart';
import 'package:boorusama/boorus/szurubooru/post_votes/providers.dart';
import 'package:boorusama/boorus/szurubooru/posts/parser.dart';
import 'package:boorusama/boorus/szurubooru/posts/widgets.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/widgets.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details/widgets.dart';
import 'package:boorusama/core/posts/details_parts/src/toolbars/customizable_post_toolbar.dart';
import 'package:boorusama/core/posts/details_parts/src/toolbars/post_vote_toolbar_button.dart';
import 'package:boorusama/core/posts/favorites/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/votes/types.dart';
import 'package:boorusama/core/posts/votes/widgets.dart';
import 'package:boorusama/core/settings/src/types/settings.dart';
import 'package:boorusama/core/themes/colors/src/colors.dart';
import 'package:boorusama/core/widgets/adaptive_button_row.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart' show KurumiDurations, KurumiPopupMenuItem;
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../support/fakes/test_post.dart';
import '../../search/following_topics/following_topic_test_utils.dart';

const _captures = String.fromEnvironment('VOTE_REVIEW_CAPTURES');
const _captureKey = ValueKey('vote-capture');
final _post = TestPost(id: 42);
final _vote = find.byType(VotePostButton);
const _configuredMore = Key('viewer-toolbar-more');

void main() {
  for (final engine in [BooruType.danbooru, BooruType.szurubooru]) {
    testWidgets('${engine.name}: six tap and hold transitions', (tester) async {
      final fixture = await _mount(tester, engine);
      void expectVote(VoteState expected) {
        expect(tester.widget<VotePostButton>(_vote).voteState, expected);
        expect(tester.getSize(_vote), const Size.square(48));
        final up = tester.widget<Icon>(
          find.descendant(
            of: _vote,
            matching: find.byIcon(Symbols.arrow_upward),
          ),
        );
        final down = tester.widget<Icon>(
          find.descendant(
            of: _vote,
            matching: find.byIcon(Symbols.arrow_downward),
          ),
        );
        expect(up.size, greaterThan(down.size!));
        expect(up.color != null, expected.isUpvoted);
        expect(down.color != null, expected.isDownvoted);
      }

      expectVote(VoteState.unvote);
      await _capture(tester, '${engine.name}-unvoted-320');
      for (final (hold, expected, call) in const [
        (true, VoteState.downvoted, 'down'),
        (false, VoteState.unvote, 'remove'),
        (false, VoteState.upvoted, 'up'),
        (false, VoteState.unvote, 'remove'),
        (false, VoteState.upvoted, 'up'),
        (true, VoteState.downvoted, 'down'),
        (true, VoteState.unvote, 'remove'),
      ]) {
        final before = fixture.calls.length;
        if (hold) {
          await tester.longPress(_vote);
        } else {
          await tester.tap(_vote);
        }
        await tester.pumpAndSettle();
        expect(fixture.calls.skip(before), [call]);
        expectVote(expected);
        await _capture(tester, '${engine.name}-${expected.name}-320');
        await tester.pump(KurumiDurations.shortToast);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('${engine.name}: More exposes both directions at 2x', (
      tester,
    ) async {
      final fixture = await _mount(
        tester,
        engine,
        layout: ViewerToolbarLayout.tryParse({
          'version': 1,
          'toolbar': ['bookmark'],
          'more': ['upvote', 'downvote'],
        }),
        textScale: 2,
      );
      expect(_vote, findsNothing);
      Future<void> open() async {
        await tester.tap(find.byKey(_configuredMore));
        await tester.pumpAndSettle();
      }

      SemanticsNode expectVoteRow(String label, {required bool selected}) {
        final row = tester.getRect(find.text(label));
        expect(row.top, greaterThanOrEqualTo(0));
        expect(row.bottom, lessThanOrEqualTo(560));
        expect(row.left, greaterThanOrEqualTo(0));
        expect(row.right, lessThanOrEqualTo(320));
        final item = find.ancestor(
          of: find.text(label),
          matching: find.byType(KurumiPopupMenuItem),
        );
        final icon = tester.widget<Icon>(
          find.descendant(of: item, matching: find.byType(Icon)),
        );
        expect(icon.color != null, selected);
        final node = tester.semantics
            .simulatedAccessibilityTraversal()
            .singleWhere(
              (node) => node.getSemanticsData().label == label,
            );
        final data = node.getSemanticsData();
        expect(data.flagsCollection.isButton, isTrue, reason: label);
        expect(data.flagsCollection.isEnabled, Tristate.isTrue);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
        expect(tester.getSemantics(item), same(node));
        return node;
      }

      await open();
      final up = expectVoteRow('Upvote', selected: false);
      final down = expectVoteRow('Downvote', selected: false);
      await _capture(tester, '${engine.name}-more-unvoted-320-2x', [up, down]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Downvote'), findsNothing);
      expect(fixture.calls, isEmpty);

      await open();
      final downvote = expectVoteRow('Downvote', selected: false);
      downvote.owner!.performAction(downvote.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(fixture.calls, ['down']);
      expect(find.text('Downvote'), findsNothing);

      await open();
      final switchUp = expectVoteRow('Upvote', selected: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final removeDown = expectVoteRow('Remove downvote', selected: true);
      expect(
        removeDown.getSemanticsData().flagsCollection.isFocused,
        Tristate.isTrue,
      );
      await _capture(tester, '${engine.name}-more-downvoted-320-2x', [
        switchUp,
        removeDown,
      ]);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(fixture.calls, ['down', 'remove']);
      expect(find.text('Remove downvote'), findsNothing);

      await open();
      await tester.tap(find.text('Upvote'));
      await tester.pumpAndSettle();
      expect(fixture.calls, ['down', 'remove', 'up']);
      await open();
      final removeUp = expectVoteRow('Remove upvote', selected: true);
      final switchDown = expectVoteRow('Downvote', selected: false);
      await _capture(tester, '${engine.name}-more-upvoted-320-2x', [
        removeUp,
        switchDown,
      ]);
      removeUp.owner!.performAction(removeUp.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(fixture.calls, ['down', 'remove', 'up', 'remove']);
      expect(find.text('Remove upvote'), findsNothing);

      await open();
      await tester.tap(find.text('Downvote'));
      await tester.pumpAndSettle();
      await open();
      expectVoteRow('Remove downvote', selected: true);
      final changeToUp = expectVoteRow('Upvote', selected: false);
      changeToUp.owner!.performAction(changeToUp.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      await open();
      expectVoteRow('Remove upvote', selected: true);
      await tester.tap(find.text('Downvote'));
      await tester.pumpAndSettle();
      expect(fixture.calls, [
        'down',
        'remove',
        'up',
        'remove',
        'down',
        'up',
        'down',
      ]);
      await tester.pump(KurumiDurations.shortToast);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('${engine.name}: signed-out viewer offers no voting', (
      tester,
    ) async {
      final fixture = await _mount(tester, engine, signedIn: false);
      expect(_vote, findsNothing);
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      expect(find.text('Upvote'), findsNothing);
      expect(find.text('Downvote'), findsNothing);
      expect(fixture.calls, isEmpty);
    });
  }

  testWidgets('Danbooru preview taps remove the current vote or upvote', (
    tester,
  ) async {
    final fixture = await _mount(tester, BooruType.danbooru, preview: true);
    await tester.longPress(_vote);
    await tester.pumpAndSettle();
    expect(tester.widget<VotePostButton>(_vote).voteState, VoteState.downvoted);

    for (final (call, state) in const [
      ('remove', VoteState.unvote),
      ('up', VoteState.upvoted),
      ('remove', VoteState.unvote),
    ]) {
      final before = fixture.calls.length;
      await tester.tap(_vote);
      await tester.pumpAndSettle();
      expect(fixture.calls.skip(before), [call]);
      expect(tester.widget<VotePostButton>(_vote).voteState, state);
    }
    await tester.pump(KurumiDurations.shortToast);
    await tester.pumpAndSettle();
  });

  testWidgets('a rejected Danbooru direction clears its optimistic vote', (
    tester,
  ) async {
    final fixture = await _mount(tester, BooruType.danbooru);
    final heldReply = fixture.danbooru.deferNextWrite();
    await tester.longPress(_vote);
    await tester.pump();
    expect(fixture.calls, ['down']);
    expect(tester.widget<VotePostButton>(_vote).voteState, VoteState.downvoted);
    heldReply.complete(null);
    await tester.pumpAndSettle();
    expect(tester.widget<VotePostButton>(_vote).voteState, VoteState.unvote);
    expect(fixture.calls, ['down']);
    await tester.pump(KurumiDurations.shortToast);
    await tester.pumpAndSettle();
  });

  testWidgets('Szurubooru downvote and removal retain favorite coupling', (
    tester,
  ) async {
    final fixture = await _mount(tester, BooruType.szurubooru);
    final favorites = fixture.harness.container.read(
      favoritesProvider(fixture.profile.auth).notifier,
    );
    final favorite = fixture.harness.container.read;
    favorites.observeFavorites({_post.id: true}, favorites.beginRead());
    final provider = favoriteProvider((fixture.profile.auth, _post.id));
    expect(favorite(provider), isTrue);
    await tester.longPress(_vote);
    await tester.pumpAndSettle();
    expect(favorite(provider), isFalse);
    await tester.tap(_vote);
    await tester.pumpAndSettle();
    await tester.tap(_vote);
    await tester.pumpAndSettle();
    favorites.observeFavorites({_post.id: true}, favorites.beginRead());
    expect(favorite(provider), isTrue);
    await tester.tap(_vote);
    await tester.pumpAndSettle();
    expect(favorite(provider), isFalse);
    expect(fixture.calls, ['down', 'remove', 'up', 'remove']);
  });

  testWidgets('Szurubooru reads the account vote independently of score', (
    tester,
  ) async {
    final fixture = await _mount(tester, BooruType.szurubooru);
    final notifier = fixture.harness.container.read(
      szurubooruPostVotesProvider(fixture.profile.auth).notifier,
    );
    final metadataOnly = postDtoToPost(
      szuru.PostDto(id: _post.id, score: 73),
      null,
      null,
    );
    await notifier.getVotes([metadataOnly]);
    await tester.pump();
    expect(tester.widget<VotePostButton>(_vote).voteState, VoteState.unvote);
    final voted = postDtoToPost(
      szuru.PostDto(id: _post.id, score: 72, ownScore: -1),
      null,
      null,
    );
    await notifier.getVotes([voted]);
    await tester.pump();
    expect(voted.score, 72);
    expect(tester.widget<VotePostButton>(_vote).voteState, VoteState.downvoted);
    await tester.longPress(_vote);
    await tester.pumpAndSettle();
    await notifier.getVotes([voted]);
    await tester.pump();
    expect(tester.widget<VotePostButton>(_vote).voteState, VoteState.unvote);
    expect(fixture.calls, ['remove']);
  });

  testWidgets('the pinned button supports keyboard and semantic activation', (
    tester,
  ) async {
    final fixture = await _mount(
      tester,
      BooruType.danbooru,
      layout: ViewerToolbarLayout(toolbar: const [ViewerToolbarAction.vote]),
      width: 600,
      textScale: 2,
    );
    final voteSemantics = find.bySemanticsLabel(RegExp('^Vote\nTap'));
    expect(voteSemantics, findsOneWidget);
    final data = tester.getSemantics(voteSemantics).getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    expect(data.hasAction(SemanticsAction.customAction), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await _capture(tester, 'danbooru-focus-600-2x');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(fixture.calls, ['up', 'down']);
    final selected = find.bySemanticsLabel(RegExp('^Downvoted\nTap'));
    expect(
      tester.getSemantics(selected).getSemanticsData().label,
      'Downvoted\nTap or Enter: Remove downvote\nHold or Shift+Enter: Remove downvote',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fixture.calls, ['up', 'down', 'remove']);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final node = tester.getSemantics(selected);
    node.owner!.performAction(node.id, SemanticsAction.longPress);
    await tester.pumpAndSettle();
    expect(fixture.calls, ['up', 'down', 'remove', 'down', 'remove']);
    await tester.pump(KurumiDurations.shortToast);
    await tester.pumpAndSettle();
  });

  testWidgets('a pending downvote keeps its labeled hold check', (
    tester,
  ) async {
    var checks = 0;
    final harness = FollowingTopicHarness();
    addTearDown(harness.dispose);
    await harness.pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => Theme(
            data: Theme.of(context).withBoorusamaColors(),
            child: VotePostButton(
              voteState: VoteState.downvoted,
              onUpvote: null,
              onDownvote: null,
              onRemoveVote: null,
              onCheckPendingVote: () => checks++,
              selectedActionLabel: 'Check pending vote',
            ),
          ),
        ),
      ),
    );
    final label = find.bySemanticsLabel(
      'Downvoted\nHold or Shift+Enter: Check pending vote',
    );
    final data = tester.getSemantics(label).getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    await tester.tap(_vote);
    expect(checks, 0);
    await tester.longPress(_vote);
    expect(checks, 1);
  });

  testWidgets(
    'native More expands a displaced vote with ordinary Kurumi rows',
    (
      tester,
    ) async {
      final calls = <String>[];
      final harness = FollowingTopicHarness();
      addTearDown(harness.dispose);
      await harness.pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => CustomizablePostToolbar(
              maxVisibleButtons: 1,
              buttons: [
                PostVoteToolbarButtonData(
                  context,
                  button: VotePostButton(
                    voteState: VoteState.unvote,
                    onUpvote: () => calls.add('up'),
                    onDownvote: () => calls.add('down'),
                    onRemoveVote: () => calls.add('remove'),
                  ),
                ),
                SimpleButtonData(
                  icon: Icons.settings,
                  title: 'Settings',
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(_vote, findsNothing);
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      expect(find.text('Upvote'), findsOneWidget);
      expect(find.text('Downvote'), findsOneWidget);
      await tester.tap(find.text('Downvote'));
      await tester.pumpAndSettle();
      expect(calls, ['down']);
      expect(find.text('Upvote'), findsNothing);
    },
  );
}

Future<
  ({
    List<String> calls,
    _DanbooruVotes danbooru,
    BooruConfig profile,
    FollowingTopicHarness harness,
  })
>
_mount(
  WidgetTester tester,
  BooruType engine, {
  bool signedIn = true,
  bool preview = false,
  ViewerToolbarLayout? layout,
  double width = 320,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 560);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  if (_captures.isNotEmpty) await _loadCaptureFonts(tester);
  final calls = <String>[];
  final danbooru = _DanbooruVotes(calls);
  final szurubooru = szuru.SzurubooruClient(
    baseUrl: 'https://fixture.invalid',
    dio: Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expectSync(request.method, 'PUT');
            expectSync(request.path, '/api/post/${_post.id}/score');
            final score = (request.data as Map)['score'] as int;
            calls.add(switch (score) {
              1 => 'up',
              -1 => 'down',
              _ => 'remove',
            });
            handler.resolve(
              Response(
                requestOptions: request,
                data: {'id': _post.id, 'score': 73 + score, 'ownScore': score},
              ),
            );
          },
        ),
      ),
  );
  final profile =
      BooruConfig.fromJson({
        ...testProfile.toJson(),
        'booruId': engine.id,
        'booruIdHint': engine.id,
        'login': signedIn ? 'fixture' : null,
        'apiKey': signedIn ? 'fixture' : null,
      }).copyWith(
        viewerConfigs: () => ViewerConfigs.undefined().copyWith(
          toolbarLayout: () => layout,
        ),
      );
  final harness = FollowingTopicHarness(
    profiles: [profile],
    overrides: [
      danbooruPostVoteRepoProvider.overrideWith((_, _) => danbooru),
      szurubooruClientProvider.overrideWith((_, _) => szurubooru),
    ],
  );
  addTearDown(harness.dispose);
  await ensureI18nInitialized('en-US');
  await tester.pumpWidget(
    harness.wrap(
      RepaintBoundary(
        key: _captureKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData().withBoorusamaColors(),
          builder: (context, child) => themeBuilder(
            context,
            MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            ),
          ),
          home: CurrentBooruConfigScope(
            config: profile,
            child: preview
                ? Scaffold(
                    body: DanbooruPostPreviewPopover(
                      tags: const [],
                      auth: profile.auth,
                      post: _post,
                    ),
                  )
                : PostDetailsScope<Post>(
                    initialIndex: 0,
                    initialThumbnailUrl: null,
                    posts: [_post],
                    dislclaimer: null,
                    scrollController: null,
                    child: InheritedPost(
                      presentationContext: PostPresentationContext.generic(
                        _post,
                      ),
                      child: Scaffold(
                        body: CustomScrollView(
                          reverse: true,
                          slivers: [
                            if (engine == BooruType.danbooru)
                              DanbooruPostActionToolbar(
                                post: _post,
                                onStartSlideshow: () {},
                              )
                            else
                              const SzurubooruPostActionToolbar(),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (calls: calls, danbooru: danbooru, profile: profile, harness: harness);
}

var _fontsLoaded = false;

Future<void> _loadCaptureFonts(WidgetTester tester) async {
  if (_fontsLoaded) return;
  await tester.runAsync(() async {
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(
        Future.value(
          ByteData.sublistView(
            File(
              '.fvm/flutter_sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
            ).readAsBytesSync(),
          ),
        ),
      );
    }
    await roboto.load();
    for (final (family, asset) in [
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      (
        'packages/material_symbols_icons/MaterialSymbolsOutlined',
        'packages/material_symbols_icons/lib/fonts/MaterialSymbolsOutlined.ttf',
      ),
    ]) {
      final icons = FontLoader(family)..addFont(rootBundle.load(asset));
      await icons.load();
    }
  });
  _fontsLoaded = true;
}

Future<void> _capture(
  WidgetTester tester,
  String name, [
  List<SemanticsNode> nodes = const [],
]) async {
  if (_captures.isEmpty) return;
  final semantics = nodes.map((node) => node.getSemanticsData()).join('\n');
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final png = (await image.toByteData(format: ImageByteFormat.png))!;
    image.dispose();
    await File('$_captures/$name.png').writeAsBytes(png.buffer.asUint8List());
    if (nodes.isNotEmpty) {
      await File('$_captures/$name.txt').writeAsString('$semantics\n');
    }
  });
}

class _DanbooruVotes implements PostVoteRepository {
  _DanbooruVotes(this.calls);

  final List<String> calls;
  Completer<DanbooruPostVote?>? _deferred;

  Completer<DanbooruPostVote?> deferNextWrite() =>
      _deferred = Completer<DanbooruPostVote?>();

  Future<DanbooruPostVote?> _write(int postId, int score) async {
    calls.add(score > 0 ? 'up' : 'down');
    final reply = _deferred;
    _deferred = null;
    if (reply != null) return reply.future;
    return DanbooruPostVote.local(postId: postId, score: score).copyWith(
      voteId: const PostVoteId.fromInt(10),
    );
  }

  @override
  Future<DanbooruPostVote?> upvote(int postId) => _write(postId, 1);

  @override
  Future<DanbooruPostVote?> downvote(int postId) => _write(postId, -1);

  @override
  Future<bool> removeVote(PostVoteId id) async {
    expect(id, const PostVoteId.fromInt(10));
    calls.add('remove');
    return true;
  }

  @override
  Future<List<DanbooruPostVote>> getPostVotes(int postId, {int? page}) async =>
      [];

  @override
  Future<List<DanbooruPostVote>> getPostVotesFromUser(
    List<int> postIds,
    int userId,
  ) async => [];
}
