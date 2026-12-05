import 'dart:async';

import 'package:boorusama/boorus/danbooru/artists/commentaries/providers.dart';
import 'package:boorusama/boorus/danbooru/posts/details/widgets.dart';
import 'package:boorusama/core/artists/types.dart';
import 'package:boorusama/core/posts/details/src/widgets/native_metadata_selection.dart';
import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details_pageview/widgets.dart';
import 'package:boorusama/core/posts/details_parts/widgets.dart';
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:boorusama/foundation/html.dart';
import 'package:boorusama/foundation/url_launcher.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/search/following_topics/following_topic_test_utils.dart';
import '../support/fakes/test_post.dart';

final _longBody = List.filled(30, 'A line of artist commentary.').join('\n');

void main() {
  testWidgets('one formatted description clips at the screen cap and expands', (
    tester,
  ) async {
    final launcher = _RecordingLauncher();
    final harness = FollowingTopicHarness(
      overrides: [externalUrlLauncherProvider.overrideWithValue(launcher)],
    );
    addTearDown(harness.dispose);
    _screen(tester, const Size(400, 800));
    final middle = List.filled(16, 'Extra body line.').join('\n');

    await harness.pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: _artist(
            ArtistCommentary(
              originalTitle: 'Artist title',
              originalDescription:
                  '''
<p><b>Selectable word</b></p>
"Visible link":[https://example.com/visible]
$middle
"Hidden link":[https://example.com/hidden]
<details><summary>Hidden summary</summary>More text</details>
''',
              translatedTitle: '',
              translatedDescription: '',
            ),
          ),
        ),
      ),
    );

    final html = find.byType(AppHtml);
    final htmlElement = tester.element(html);
    final clip = _clipFor(html);
    final fullHeight = tester.getSize(html).height;
    expect(tester.getSize(clip).height, 200);
    expect(fullHeight, greaterThan(200));
    expect(
      tester.getTopLeft(find.text('Show More')).dy,
      greaterThan(tester.getBottomLeft(clip).dy),
    );
    expect(_richText('Artist title').hitTestable(), findsOneWidget);

    final hiddenFocus = Focus.of(tester.element(_richText('Hidden summary')));
    expect(hiddenFocus.canRequestFocus, isFalse);
    hiddenFocus.requestFocus();
    await tester.pump();
    expect(hiddenFocus.hasFocus, isFalse);

    await tester.tapAt(_textPosition(tester, 'Visible link'));
    final hiddenLink = _textPosition(tester, 'Hidden link');
    expect(hiddenLink.dy, greaterThan(tester.getBottomLeft(clip).dy));
    expect(hiddenLink.dy, lessThan(800));
    await tester.tapAt(hiddenLink);
    await tester.pumpAndSettle();
    expect(launcher.urls, [Uri.parse('https://example.com/visible')]);

    await tester.longPressAt(_textPosition(tester, 'Selectable'));
    await tester.pumpAndSettle();
    final region = tester.state<SelectableRegionState>(
      find.byType(SelectableRegion),
    );
    expect(region.selectionEndpoints, hasLength(2));
    region.clearSelection();

    await tester.tap(find.text('Show More'));
    await tester.pumpAndSettle();
    expect(tester.element(html), same(htmlElement));
    expect(tester.getSize(clip).height, fullHeight);
    expect(hiddenFocus.canRequestFocus, isTrue);
    await tester.tapAt(_textPosition(tester, 'Hidden link'));
    await tester.pumpAndSettle();
    expect(launcher.urls.last, Uri.parse('https://example.com/hidden'));

    await tester.tap(find.text('Show Less'));
    await tester.pumpAndSettle();
    expect(tester.element(html), same(htmlElement));
    expect(tester.getSize(clip).height, 200);
    expect(hiddenFocus.canRequestFocus, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short, equal-height and empty HTML keep natural height', (
    tester,
  ) async {
    final harness = FollowingTopicHarness();
    addTearDown(harness.dispose);
    _screen(tester, const Size(400, 800));
    final commentary = ValueNotifier<ArtistCommentary>(
      const ArtistCommentary.description('Short commentary'),
    );
    addTearDown(commentary.dispose);

    await harness.pump(
      tester,
      Scaffold(
        body: ValueListenableBuilder(
          valueListenable: commentary,
          builder: (_, value, _) => _artist(value),
        ),
      ),
    );
    final html = find.byType(AppHtml);
    final clip = _clipFor(html);
    final naturalHeight = tester.getSize(html).height;
    expect(naturalHeight, lessThan(200));
    expect(tester.getSize(clip).height, naturalHeight);
    expect(find.text('Show More'), findsNothing);

    tester.view.physicalSize = Size(400, naturalHeight * 4);
    await tester.pumpAndSettle();
    expect(tester.getSize(clip).height, naturalHeight);
    expect(find.text('Show More'), findsNothing);
    expect(find.text('Show Less'), findsNothing);

    commentary.value = const ArtistCommentary.empty();
    await tester.pumpAndSettle();
    expect(html, findsNothing);
    expect(tester.getSize(find.byType(ArtistSection)).height, 8);
    expect(find.text('Show More'), findsNothing);
  });

  testWidgets('layout and translation changes recalculate overflow', (
    tester,
  ) async {
    final harness = FollowingTopicHarness();
    addTearDown(harness.dispose);
    _screen(tester, const Size(900, 480));
    final scale = ValueNotifier<double>(1);
    addTearDown(scale.dispose);
    await harness.pump(
      tester,
      Builder(
        builder: (context) => ValueListenableBuilder(
          valueListenable: scale,
          builder: (_, value, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(value),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: _artist(
                  ArtistCommentary(
                    originalTitle: 'Original title',
                    originalDescription: _longBody,
                    translatedTitle: 'Translated title',
                    translatedDescription: 'A paragraph with enough words to wrap when text is scaled up.',
                  ),
                  tags: const {'a'},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final clip = _clipFor(find.byType(AppHtml));
    expect(find.text('Show More'), findsNothing);

    tester.view.physicalSize = const Size(320, 480);
    await tester.pumpAndSettle();
    expect(find.text('Show More'), findsOneWidget);
    final narrowHeight = tester.getSize(find.byType(AppHtml)).height;
    scale.value = 2;
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(AppHtml)).height,
      greaterThan(narrowHeight),
    );
    expect(tester.getSize(clip).height, 120);
    final showMore = find.text('Show More');
    await tester.ensureVisible(showMore);
    await tester.pumpAndSettle();
    await tester.tap(showMore);
    await tester.pumpAndSettle();

    await _chooseTranslation(tester, 'Show Original');
    expect(_richText('Original title'), findsOneWidget);
    expect(find.text('Show Less'), findsOneWidget);
    await tester.ensureVisible(find.text('Show Less'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show Less'));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(tester.getSize(clip).height, 200);
    expect(find.text('Show More'), findsOneWidget);
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(tester.getSize(clip).height, 97.5);

    scale.value = 1;
    await tester.pumpAndSettle();
    await _chooseTranslation(tester, 'Show Translated');
    expect(_richText('Translated title'), findsOneWidget);
    expect(find.text('Show More'), findsNothing);
    expect(
      tester.getSize(clip),
      tester.getSize(find.byType(AppHtml)) + const Offset(24, 0),
    );
    expect(tester.takeException(), isNull);
  });

  for (final tagged in [true, false]) {
    testWidgets('deferred translations can be switched (tagged: $tagged)', (
      tester,
    ) async {
      final harness = FollowingTopicHarness();
      addTearDown(harness.dispose);
      _screen(tester, const Size(400, 800));
      final commentary = ValueNotifier<ArtistCommentary>(
        const ArtistCommentary.empty(),
      );
      addTearDown(commentary.dispose);
      await harness.pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: ValueListenableBuilder(
              valueListenable: commentary,
              builder: (_, value, _) =>
                  _artist(value, tags: tagged ? const {'artist'} : const {}),
            ),
          ),
        ),
      );
      expect(find.byType(AppHtml), findsNothing);

      commentary.value = ArtistCommentary(
        originalTitle: 'Original title',
        originalDescription: _longBody,
        translatedTitle: 'Translated title',
        translatedDescription: 'Short translation',
      );
      await tester.pumpAndSettle();
      expect(_richText('Translated title'), findsOneWidget);
      expect(find.text('Show More'), findsNothing);

      await _chooseTranslation(tester, 'Show Original', fromMenu: tagged);
      expect(_richText('Original title'), findsOneWidget);
      expect(find.text('Show More'), findsOneWidget);

      commentary.value = commentary.value.copyWith(
        translatedDescription: 'Updated translation',
      );
      await tester.pumpAndSettle();
      expect(_richText('Original title'), findsOneWidget);
      await _chooseTranslation(tester, 'Show Translated', fromMenu: tagged);
      expect(_richText('Translated title'), findsOneWidget);
      expect(
        find.textContaining('Updated translation', findRichText: true),
        findsWidgets,
      );
      expect(find.text('Show More'), findsNothing);
    });
  }

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'Details lays out async commentary and isolates occurrences (reduceMotion=$reduceMotion)',
      (tester) async {
        final response = Completer<ArtistCommentary>();
        final harness = FollowingTopicHarness(
          overrides: [
            danbooruArtistCommentaryProvider.overrideWith(
              (_, _) => response.future,
            ),
          ],
        );
        addTearDown(harness.dispose);
        _screen(tester, const Size(400, 800));
        final controller = PostDetailsPageViewController(
          initialPage: 0,
          totalPage: 2,
          checkIfLargeScreen: () => false,
          disableAnimation: reduceMotion,
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        });
        final post = TestPost(id: 42);
        await harness.pump(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => KurumiTheme(
                data: KurumiTheme.of(context),
                behavior: KurumiBehaviorData(reduceMotion: reduceMotion),
                child: NativeMetadataSelectionScope(
                  child: PostDetailsPageView(
                    controller: controller,
                    disableAnimation: reduceMotion,
                    checkIfLargeScreen: () => false,
                    itemCount: 2,
                    occurrenceKeyBuilder: (index) => ('commentary', index),
                    itemBuilder: (_, _) => const ColoredBox(color: Colors.blue),
                    pageWrapperBuilder: (_, index, child) => InheritedPost(
                      key: ValueKey(('post', index)),
                      presentationContext: PostPresentationContext.generic(
                        post,
                      ),
                      child: child,
                    ),
                    detailsSliversBuilder: (_, index) => [
                      const DanbooruArtistInfoSection(),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 800,
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Text('Next $index'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        final first = find.byKey(const ValueKey(('post', 0)));
        final second = find.byKey(const ValueKey(('post', 1)));
        final firstMore = _within(first, find.text('Show More'));
        final firstLess = _within(first, find.text('Show Less'));
        await controller.expandToSnapPoint();
        await tester.pumpAndSettle();
        expect(_within(first, find.byType(AppHtml)), findsNothing);

        response.complete(ArtistCommentary.description(_longBody));
        await tester.pumpAndSettle();
        final firstHtml = _within(first, find.byType(AppHtml));
        expect(tester.getSize(_clipFor(firstHtml)).height, 200);
        expect(tester.widget<AppHtml>(firstHtml).selectionRegistrar, isNotNull);
        await tester.ensureVisible(firstMore);
        await tester.pumpAndSettle();
        await tester.tap(firstMore);
        await tester.pumpAndSettle();
        expect(firstLess, findsOneWidget);

        final scroll = tester
            .widget<CustomScrollView>(
              find.byKey(const ValueKey(('viewer-details-scroll', 0))),
            )
            .controller!;
        final beforeDrag = scroll.offset;
        await tester.dragFrom(
          const Offset(200, 520),
          const Offset(0, -450),
        );
        await tester.pumpAndSettle();
        expect(scroll.offset, greaterThan(beforeDrag));
        expect(find.text('Next 0').hitTestable(), findsOneWidget);
        expect(firstLess, findsOneWidget);

        controller.jumpToPage(1);
        await tester.pumpAndSettle();
        expect(controller.page, 1);
        expect(_within(second, find.text('Show More')), findsOneWidget);
        expect(_within(second, find.text('Show Less')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('other providers still use the full description height', (
    tester,
  ) async {
    final harness = FollowingTopicHarness();
    addTearDown(harness.dispose);
    _screen(tester, const Size(400, 800));
    await harness.pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: ArtistSection(
            commentary: ArtistCommentary.description(_longBody),
            artistTags: const {},
            source: PostSource.none(),
          ),
        ),
      ),
    );

    final html = find.byType(AppHtml);
    expect(tester.getSize(html).height, greaterThan(200));
    expect(
      tester.getSize(find.byType(ArtistSection)).height,
      tester.getSize(html).height + 8,
    );
    expect(find.text('Show More'), findsNothing);
  });
}

void _screen(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

DanbooruArtistInfo _artist(
  ArtistCommentary commentary, {
  Set<String> tags = const {},
}) => DanbooruArtistInfo(
  commentary: commentary,
  artistTags: tags,
  source: PostSource.none(),
);

Finder _within(Finder parent, Finder matching) =>
    find.descendant(of: parent, matching: matching);

Finder _clipFor(Finder html) =>
    find.ancestor(of: html, matching: find.byType(ClipRect)).first;

Finder _richText(String text) => find.text(text, findRichText: true);

Offset _textPosition(WidgetTester tester, String text) {
  final paragraph = tester
      .renderObjectList<RenderParagraph>(
        _within(find.byType(AppHtml), find.byType(RichText)),
      )
      .firstWhere((paragraph) => paragraph.text.toPlainText().contains(text));
  final start = paragraph.text.toPlainText().indexOf(text);
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + text.length),
      )
      .first;
  return paragraph.localToGlobal(box.toRect().center);
}

Future<void> _chooseTranslation(
  WidgetTester tester,
  String action, {
  bool fromMenu = true,
}) async {
  if (fromMenu) {
    final menu = find.byIcon(Symbols.keyboard_arrow_down);
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

final class _RecordingLauncher implements ExternalUrlLauncher {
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
