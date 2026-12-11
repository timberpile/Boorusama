import 'dart:ui' show SemanticsAction;
import 'dart:async';

import 'package:flutter/services.dart';

import 'package:boorusama/core/bookmarks/src/types/bookmark_view.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_shuffle_provider.dart';
import 'package:boorusama/core/bookmarks/src/providers/local_providers.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_list_controls.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_unavailable_details.dart';
import 'package:boorusama/core/posts/listing/src/widgets/timeline_count_popup.dart';
import 'package:boorusama/core/themes/colors/src/colors.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';

import '../../application/support/fake_image_dio.dart';
import '../posts/details/progressive_image_test_utils.dart';

const _longSource = 'very-long-source-with-a-full-host-name.example.com';

final _view = StateProvider<BookmarkView>((ref) => const BookmarkView.all());
final _active = StateProvider<bool>((ref) => true);
final _counts = StateProvider<(int?, bool)>((ref) => (12, false));

void main() {
  Future<ProviderContainer> pumpControls(
    WidgetTester tester, {
    List<Override> overrides = const [],
    double scale = 1,
    bool showCount = true,
    int? count = 12,
    bool countLoading = false,
    List<String> sources = const [
      'one.example',
      _longSource,
      '$_longSource.$_longSource',
    ],
    Widget? unavailableDetails,
    Widget? seenFilter,
    TextDirection direction = TextDirection.ltr,
  }) async {
    final container = ProviderContainer(
      overrides: [
        automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        deterministicFaviconDioOverride(),
        defaultImageCacheManagerProvider.overrideWithValue(TestImageCache({})),
        settingsNotifierProvider.overrideWith(
          () => _TestSettingsNotifier(
            Settings.defaultSettings.copyWith(showBookmarkCount: showCount),
          ),
        ),
        availableBooruUrlsProvider.overrideWith(
          (ref) => Future.value(sources),
        ),
        _counts.overrideWith((_) => (count, countLoading)),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: BooruLocalization(
          child: MaterialApp(
            theme: ThemeData(
              extensions: const [KurumiExtendedColorScheme()],
            ).withBoorusamaColors(),
            builder: (context, child) => KurumiTheme(
              data: KurumiThemeData.fromMaterial(Theme.of(context)),
              child: Directionality(
                textDirection: direction,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: child!,
                ),
              ),
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: Consumer(
                  builder: (context, ref, _) {
                    final (count, loading) = ref.watch(_counts);
                    return TickerMode(
                      enabled: ref.watch(_active),
                      child: BookmarkListControls(
                        view: ref.watch(_view),
                        count: count,
                        countLoading: loading,
                        seenFilter: seenFilter,
                        gridConfig: const Icon(Icons.settings),
                        unavailableDetails: unavailableDetails,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'pending and inactive scopes cannot clear a valid carried selection',
    (tester) async {
      final pending = Completer<List<String>>();
      final first = BookmarkView.group('550e8400-e29b-41d4-a716-446655440000');
      final second = BookmarkView.group('550e8400-e29b-41d4-a716-446655440001');
      final container = await pumpControls(
        tester,
        overrides: [
          availableBookmarkViewSourcesProvider.overrideWith(
            (ref, view) =>
                view == second ? pending.future : Future.value(['one.example']),
          ),
        ],
      );
      container.read(_view.notifier).state = first;
      container.read(selectedBooruUrlProvider.notifier).state = 'one.example';
      await tester.pumpAndSettle();
      container.read(_view.notifier).state = second;
      await tester.pump();
      expect(container.read(selectedBooruUrlProvider), 'one.example');
      container.read(_active.notifier).state = false;
      pending.complete(['two.example']);
      await tester.pumpAndSettle();
      expect(container.read(selectedBooruUrlProvider), 'one.example');
      // An obsolete reset scheduled for second must not erase first's choice.
      container.read(_view.notifier).state = first;
      container.read(_active.notifier).state = true;
      await tester.pumpAndSettle();
      expect(container.read(selectedBooruUrlProvider), 'one.example');
      container.read(_view.notifier).state = second;
      await tester.pumpAndSettle();
      expect(container.read(selectedBooruUrlProvider), isNull);
      container.read(_view.notifier).state = first;
      await tester.pumpAndSettle();
      expect(find.text('Source: All'), findsOneWidget);
    },
  );

  testWidgets(
    'a failed scope load cannot confirm that a selected source disappeared',
    (tester) async {
      final pending = Completer<List<String>>();
      final container = await pumpControls(
        tester,
        overrides: [
          availableBookmarkViewSourcesProvider.overrideWith(
            (ref, view) => pending.future,
          ),
        ],
      );
      container.read(selectedBooruUrlProvider.notifier).state = 'one.example';
      pending.completeError(StateError('unavailable library'));
      await tester.pumpAndSettle();
      expect(container.read(selectedBooruUrlProvider), 'one.example');
      expect(find.text('Source: one.example'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final direction in TextDirection.values) {
    for (final hasSeen in [false, true]) {
      testWidgets(
        'automatic separators for present groups with Seen=$hasSeen in $direction',
        (tester) async {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await pumpControls(
            tester,
            direction: direction,
            scale: 2,
            seenFilter: hasSeen ? const Text('Seen control') : null,
          );
          expect(find.byType(VerticalDivider), findsNWidgets(hasSeen ? 3 : 2));
          final controls = <Finder>[
            if (hasSeen) find.text('Seen control'),
            find.text('Newest'),
            find.text('Source: All'),
          ];
          final centers = controls
              .map((finder) => tester.getCenter(finder).dx)
              .toList();
          for (var i = 1; i < centers.length; i++) {
            expect(
              direction == TextDirection.ltr
                  ? centers[i] > centers[i - 1]
                  : centers[i] < centers[i - 1],
              isTrue,
            );
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'count popup exposes unavailable reasons without a second trigger',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpControls(
        tester,
        showCount: false,
        scale: 2,
        unavailableDetails: const BookmarkUnavailableDetails(
          counts: {'rule34.xxx': 2},
        ),
      );
      expect(find.text('12 posts'), findsOneWidget);
      final button = find.byType(TimelineCountPopup);
      expect(button, findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('12 posts'))
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('rule34.xxx'), findsOneWidget);
      expect(find.text('12 posts'), findsOneWidget);
      expect(find.text('A matching profile is required.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets(
    'legacy visibility preference no longer changes the toolbar',
    (tester) async {
      final container = await pumpControls(tester, showCount: false);
      expect(find.text('12 posts'), findsOneWidget);
      expect(find.text('Source: All'), findsOneWidget);
      final notifier = container.read(settingsNotifierProvider.notifier);
      await notifier.updateWith(
        (settings) => settings.copyWith(showBookmarkCount: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('12 posts'), findsOneWidget);
      await notifier.updateWith(
        (settings) => settings.copyWith(showBookmarkCount: false),
      );
      await tester.pumpAndSettle();
      expect(find.text('12 posts'), findsOneWidget);
      expect(find.text('Source: All'), findsOneWidget);
    },
  );

  for (final width in [800.0, 320.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'scrolling keeps complete labels and count before menu at width $width / scale $scale',
        (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final container = await pumpControls(tester, scale: scale);
          container.read(selectedBookmarkSortTypeProvider.notifier).state =
              BookmarkSortType.random;
          await tester.pumpAndSettle();
          container.read(selectedBooruUrlProvider.notifier).state =
              '$_longSource.$_longSource';
          await tester.pumpAndSettle();
          final divider = tester.getRect(find.byType(VerticalDivider).last);
          final sort = tester.getRect(find.text('Random'));
          final shuffle = tester.getRect(find.byType(IconButton));
          final sourceRect = tester.getRect(
            find.text('Source: $_longSource.$_longSource'),
          );
          expect(divider.height, 24);
          expect(divider.left, greaterThanOrEqualTo(sort.right));
          expect(divider.left, greaterThanOrEqualTo(shuffle.right));
          expect(divider.right, lessThanOrEqualTo(sourceRect.left));
          expect(divider.center.dy, closeTo(sourceRect.center.dy, 1));
          final count = find.descendant(
            of: find.byType(TimelineCountPopup),
            matching: find.byType(Text),
          );
          expect(
            tester.widget<Text>(count).data,
            '12 posts',
          );
          final countCenter = tester.getCenter(count);
          final menu = find.byIcon(Icons.settings);
          final menuRect = tester.getRect(menu);
          expect(
            (countCenter.dy - tester.getCenter(menu).dy).abs(),
            lessThanOrEqualTo(1),
          );
          final source = tester.widget<Text>(
            find.text('Source: $_longSource.$_longSource'),
          );
          expect(source.overflow, isNull);
          expect(tester.widget<Text>(count).overflow, isNull);
          final viewport = find.byWidgetPredicate(
            (widget) =>
                widget is SingleChildScrollView &&
                widget.scrollDirection == Axis.horizontal,
          );
          final scrollable = tester.state<ScrollableState>(
            find.descendant(of: viewport, matching: find.byType(Scrollable)),
          );
          expect(scrollable.position.maxScrollExtent, greaterThan(0));
          await tester.drag(viewport, const Offset(-300, 0));
          await tester.pumpAndSettle();
          expect(scrollable.position.pixels, greaterThan(0));
          expect(tester.getRect(menu), menuRect);
          scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(tester.getRect(menu).right, closeTo(width - 8, 0.01));
          expect(
            tester.getRect(count).right,
            lessThan(tester.getRect(menu).left),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final direction in TextDirection.values) {
    testWidgets('leading plain count scrolls out at 320dp / 200% in $direction', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      await pumpControls(tester, scale: 2, count: 100, direction: direction);
      final controls = find.byType(BookmarkListControls);
      final height = tester.getSize(controls).height;
      final menu = find.byIcon(Icons.settings);
      final menuBounds = tester.getRect(menu);
      final viewport = find.descendant(
        of: controls,
        matching: find.byType(SingleChildScrollView),
      );
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: viewport, matching: find.byType(Scrollable)),
          )
          .position;
      final count = find.byType(TimelineCountPopup);
      final text = find.descendant(of: count, matching: find.byType(Text));
      final aperture = tester.getRect(viewport);
      final initial = tester.getRect(text);
      expect(initial.left, greaterThanOrEqualTo(aperture.left));
      expect(initial.right, lessThanOrEqualTo(aperture.right));
      expect(tester.widget<Text>(text).data, '100 posts');
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('100 posts'))
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isFalse,
      );
      await tester.tapAt(initial.center);
      await tester.pumpAndSettle();
      expect(find.text('Unavailable posts'), findsNothing);
      final divider = tester.getRect(find.byType(VerticalDivider).first);
      expect(
        direction == TextDirection.ltr ? divider.left : initial.left,
        greaterThanOrEqualTo(
          direction == TextDirection.ltr ? initial.right : divider.right,
        ),
      );
      for (var drag = 0; drag < 8 && position.extentAfter > .1; drag++) {
        await tester.drag(
          viewport,
          Offset(direction == TextDirection.ltr ? -210 : 210, 0),
        );
        await tester.pumpAndSettle();
      }
      expect(position.pixels, closeTo(position.maxScrollExtent, .1));
      final after = tester.getRect(text);
      expect(
        direction == TextDirection.ltr ? after.right : aperture.right,
        lessThanOrEqualTo(
          direction == TextDirection.ltr ? aperture.left : after.left,
        ),
      );
      expect(tester.getRect(menu), menuBounds);
      expect(tester.getSize(controls).height, height);
      debugPrint(
        'Bookmark 320 / 200 $direction row=$height aperture=$aperture count=$initial then $after overflow=$menuBounds',
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('zero, loading and unavailable counts stay distinct', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await pumpControls(
      tester,
      count: null,
      countLoading: true,
    );
    expect(find.bySemanticsLabel('Counting results'), findsOneWidget);
    container.read(_counts.notifier).state = (null, false);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Count unavailable'), findsOneWidget);
    container.read(_counts.notifier).state = (0, false);
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('0 posts'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('source popup shows full values and All clears the filter', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await pumpControls(tester);
    await _tapFilter(tester, 'Source: All');
    await tester.pumpAndSettle();
    expect(find.text('All'), findsOneWidget);
    expect(find.text(_longSource), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(
      find.ancestor(
        of: find.text(_longSource),
        matching: find.byType(KurumiPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(selectedBooruUrlProvider), _longSource);
    expect(find.bySemanticsLabel('Source: $_longSource'), findsOneWidget);
    final selectedLabel = tester.widget<Text>(
      find.text('Source: $_longSource'),
    );
    expect(selectedLabel.overflow, isNull);
    await _tapFilter(tester, 'Source: $_longSource');
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('All'),
        matching: find.byType(KurumiPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(selectedBooruUrlProvider), isNull);
    semantics.dispose();
  });

  testWidgets('long source menus scroll and mark the current choice', (
    tester,
  ) async {
    final sources = List.generate(30, (i) => 'source-$i.example');
    final container = await pumpControls(tester, sources: sources);
    await _tapFilter(tester, 'Source: All');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    final lastOption = find.ancestor(
      of: find.text(sources.last),
      matching: find.byType(KurumiPopupMenuItem),
    );
    await tester.ensureVisible(lastOption);
    await tester.pumpAndSettle();
    await tester.tap(lastOption);
    await tester.pumpAndSettle();
    expect(container.read(selectedBooruUrlProvider), sources.last);
    expect(find.byType(KurumiPopupMenuItem), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dismissal preserves the source choice', (tester) async {
    final container = await pumpControls(tester);
    container.read(selectedBooruUrlProvider.notifier).state = 'one.example';
    await tester.pumpAndSettle();
    await _tapFilter(tester, 'Source: one.example');
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(790, 590));
    await tester.pumpAndSettle();
    expect(container.read(selectedBooruUrlProvider), 'one.example');
  });

  testWidgets('only the filter bar has a divider', (
    tester,
  ) async {
    await pumpControls(tester);
    await _tapFilter(tester, 'Newest');
    await tester.pumpAndSettle();

    final sortItems = find.byType(KurumiPopupMenuItem);
    expect(sortItems, findsNWidgets(7));
    expect(find.byType(Divider), findsNothing);
    expect(find.byType(VerticalDivider), findsNWidgets(2));
    final divider = tester.getRect(find.byType(VerticalDivider).last);
    expect(
      divider.left,
      greaterThan(tester.getRect(find.text('Newest').first).right),
    );
    expect(
      divider.right,
      lessThan(tester.getRect(find.text('Source: All')).left),
    );

    await tester.tap(sortItems.first);
    await tester.pumpAndSettle();
    await _tapFilter(tester, 'Source: All');
    await tester.pumpAndSettle();
    expect(find.byType(KurumiPopupMenuItem), findsNWidgets(4));
    expect(find.byType(Divider), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sort choices show date source icons with clear semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = await pumpControls(tester);
    expect(find.text('Sort:'), findsOneWidget);
    expect(find.text('Source: All'), findsOneWidget);
    expect(
      tester.getRect(find.text('Sort:')).right,
      lessThan(tester.getRect(find.byIcon(Icons.bookmark_border)).left),
    );
    await _tapFilter(tester, 'Newest');
    await tester.pumpAndSettle();

    final options = find.byType(KurumiPopupMenuItem);
    expect(options, findsNWidgets(7));
    for (final index in [0, 1]) {
      expect(
        find.descendant(
          of: options.at(index),
          matching: find.byIcon(Icons.file_upload_outlined),
        ),
        findsOneWidget,
      );
    }
    for (final index in [2, 3]) {
      expect(
        find.descendant(
          of: options.at(index),
          matching: find.byIcon(Icons.bookmark_border),
        ),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(
        of: options.at(4),
        matching: find.byIcon(Icons.shuffle),
      ),
      findsOneWidget,
    );
    for (final entry in [
      (5, Icons.arrow_downward, 'Score · Descending'),
      (6, Icons.arrow_upward, 'Score · Ascending'),
    ]) {
      expect(
        find.descendant(
          of: options.at(entry.$1),
          matching: find.byIcon(entry.$2),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(entry.$3), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Upload Date: Newest'), findsOneWidget);
    expect(find.bySemanticsLabel('Bookmarks: Oldest'), findsOneWidget);

    await tester.tap(options.first);
    await tester.pumpAndSettle();
    expect(
      container.read(selectedBookmarkSortTypeProvider),
      BookmarkSortType.newestUpload,
    );
    expect(find.byIcon(Icons.file_upload_outlined), findsOneWidget);
    expect(find.text('Sort:'), findsOneWidget);
    await _tapFilter(tester, 'Newest');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(KurumiPopupMenuItem).at(1));
    await tester.pumpAndSettle();
    expect(
      container.read(selectedBookmarkSortTypeProvider),
      BookmarkSortType.oldestUpload,
    );
    semantics.dispose();
  });

  testWidgets('Random shuffles once, reshuffles separately, and sort resets', (
    tester,
  ) async {
    final container = await pumpControls(tester);
    container.read(selectedBooruUrlProvider.notifier).state = 'one.example';
    final seeds = <int?>[];
    final subscription = container.listen(
      bookmarkShuffleProvider,
      (_, next) => seeds.add(next.seed),
    );
    addTearDown(subscription.close);
    expect(find.byTooltip('Shuffle Bookmarks'), findsNothing);
    await _tapFilter(tester, 'Newest');
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('Random'),
        matching: find.byType(KurumiPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();
    expect(seeds, hasLength(1));
    final first = container.read(bookmarkShuffleProvider);
    expect(first.seed, isNotNull);
    await tester.tap(find.byTooltip('Shuffle Bookmarks'));
    await tester.pumpAndSettle();
    final second = container.read(bookmarkShuffleProvider);
    expect(second.seed, isNot(first.seed));
    expect(
      second.applyShuffleToList(
        List.generate(40, (i) => i),
        key: (i) => i.toString(),
      ),
      isNot(
        first.applyShuffleToList(
          List.generate(40, (i) => i),
          key: (i) => i.toString(),
        ),
      ),
    );
    expect(container.read(selectedBooruUrlProvider), 'one.example');
    await _tapFilter(tester, 'Random');
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('Random'),
        matching: find.byType(KurumiPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();
    expect(seeds, hasLength(2));
    await _tapFilter(tester, 'Random');
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('Oldest').last,
        matching: find.byType(KurumiPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(selectedBookmarkSortTypeProvider),
      BookmarkSortType.oldest,
    );
    expect(container.read(bookmarkShuffleProvider).seed, isNull);
    expect(find.byTooltip('Shuffle Bookmarks'), findsNothing);
    await _tapFilter(tester, 'Oldest');
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('Newest').last,
        matching: find.byType(KurumiPopupMenuItem),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(selectedBookmarkSortTypeProvider),
      BookmarkSortType.newest,
    );
  });

  testWidgets(
    'narrow enlarged controls and source popup fit with keyboard',
    (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = await pumpControls(tester, scale: 2);
      container.read(selectedBooruUrlProvider.notifier).state = _longSource;
      container.read(selectedBookmarkSortTypeProvider.notifier).state =
          BookmarkSortType.random;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byTooltip('Shuffle Bookmarks'));
      await tester.tap(find.byTooltip('Shuffle Bookmarks'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await _tapFilter(tester, 'Source: $_longSource');
      await tester.pumpAndSettle();
      expect(find.text(_longSource), findsOneWidget);
      expect(tester.takeException(), isNull);
      final option = find.ancestor(
        of: find.text(_longSource),
        matching: find.byType(KurumiPopupMenuItem),
      );
      await tester.ensureVisible(option);
      await tester.tapAt(tester.getTopLeft(option) + const Offset(12, 12));
      await tester.pumpAndSettle();
      expect(find.text(_longSource), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
      await _tapFilter(tester, 'Random');
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('Oldest').last,
          matching: find.byType(KurumiPopupMenuItem),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(selectedBookmarkSortTypeProvider),
        BookmarkSortType.oldest,
      );
      expect(find.byTooltip('Shuffle Bookmarks'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test('rapid shuffle seeds always change and seeded orders are stable', () {
    var state = const BookmarkShuffleState();
    final items = List.generate(40, (i) => i);
    for (var i = 0; i < 100; i++) {
      final next = state.withNewShuffle();
      expect(next.seed, isNot(state.seed));
      expect(
        next.applyShuffleToList(items, key: (i) => i.toString()),
        next.applyShuffleToList(items, key: (i) => i.toString()),
      );
      final remaining = items.skip(2).toList()..add(100);
      expect(
        next
            .applyShuffleToList(remaining, key: (i) => i.toString())
            .where((i) => i != 100),
        next
            .applyShuffleToList(items, key: (i) => i.toString())
            .where((i) => i >= 2),
      );
      state = next;
    }
  });
}

Future<void> _tapFilter(WidgetTester tester, String label) async {
  final button = find.ancestor(
    of: find.text(label),
    matching: find.byType(KurumiPopupMenuButton),
  );
  await tester.ensureVisible(button);
  await tester.pump();
  final viewport = find.byWidgetPredicate(
    (widget) =>
        widget is SingleChildScrollView &&
        widget.scrollDirection == Axis.horizontal,
  );
  final visible = tester.getRect(button).intersect(tester.getRect(viewport));
  expect(visible.isEmpty, isFalse);
  await tester.tapAt(visible.center);
}

class _TestSettingsNotifier extends SettingsNotifier {
  _TestSettingsNotifier(super.initialSettings);

  @override
  Future<bool> updateWith(Settings Function(Settings) selector) async {
    state = selector(state);
    return true;
  }
}
