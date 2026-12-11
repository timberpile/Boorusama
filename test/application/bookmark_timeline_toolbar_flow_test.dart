import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_page.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_view.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_scroll_view.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_search_bar.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_list_controls.dart';
import 'package:boorusama/core/posts/listing/widgets.dart';
import 'package:boorusama/core/posts/listing/src/widgets/timeline_header_sliver.dart';
import 'package:boorusama/core/search/search/widgets.dart';
import 'package:i18n/i18n.dart';

import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';
import 'package:kurumi/kurumi.dart';

import 'support/headless_app_harness.dart';
import 'support/app_flow_finders.dart';
import '../support/fakes/test_post.dart';

void main() {
  for (final (scale, allBookmarks) in [
    (1.0, false),
    (1.0, true),
    (2.0, false),
    (2.0, true),
  ]) {
    testWidgets(
      'Bookmark title, search and filters return together at ${scale}x, all=$allBookmarks',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final harness = await HeadlessAppHarness.mount(
          tester,
          phone: TestPhone.smallPortrait,
        );
        await harness.pumpUntilFound(tester, postTile(101));
        final context = tester.element(postTile(101));
        final notifier = ProviderScope.containerOf(
          context,
          listen: false,
        ).read(bookmarkProvider.notifier);
        final config = harness.booruBackend.config;
        const title = 'Scroll fixture';
        final group = await harness.pumpUntilComplete(
          tester,
          notifier.createGroupWithPosts(
            title,
            config.auth,
            [
              for (var id = 1000; id < 1100; id++)
                TestPost(
                  id: id,
                  origin: postOriginFromConfig(config),
                  tags: {if (id.isEven) 'even'},
                ),
            ],
          ),
        );
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => BookmarkPage(
              title: title,
              view: allBookmarks
                  ? const BookmarkView.all()
                  : BookmarkView.group(group.group.id),
            ),
          ),
        );
        final body = find.byType(BookmarkScrollView);
        await harness.pumpUntilFound(tester, body);
        await harness.settle(tester);
        final back = find.descendant(
          of: find.byType(BookmarkPage),
          matching: find.byType(BackButton),
        );
        final search = find.byType(BookmarkSearchBar);
        final controls = find.byType(BookmarkListControls);
        final header = tester.widget<TimelineHeaderSliver>(
          find
              .ancestor(
                of: search,
                matching: find.byType(TimelineHeaderSliver),
              )
              .first,
        );
        final theme = Theme.of(tester.element(search));
        expect(header.backgroundColor, theme.colorScheme.surface);
        expect(header.backgroundColor!.a, 1);
        expect(
          find.byTooltip(tester.element(search).t.bookmark.pool_filter_help),
          findsNothing,
        );
        final searchSurface = find
            .ancestor(of: search, matching: find.byType(ColoredBox))
            .first;
        final toolbarSurface = find
            .ancestor(of: controls, matching: find.byType(ColoredBox))
            .first;
        expect(
          searchSurface.evaluate().single,
          same(toolbarSurface.evaluate().single),
        );
        expect(
          find.ancestor(of: back, matching: find.byWidget(header)),
          findsOneWidget,
        );
        expect(
          tester
              .widget<BooruSearchBar>(
                find.descendant(
                  of: search,
                  matching: find.byType(BooruSearchBar),
                ),
              )
              .backgroundColor,
          isNull,
        );
        final fieldSurface =
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: find.descendant(
                              of: search,
                              matching: find.byType(KurumiSearchBar),
                            ),
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        expect(
          fieldSurface.color,
          theme.brightness == Brightness.dark
              ? theme.colorScheme.surfaceContainerHigh
              : theme.colorScheme.surfaceContainerHighest,
        );
        expect(fieldSurface.borderRadius, BorderRadius.circular(8));
        expect(back.hitTestable(), findsOneWidget);
        await tester.drag(body, const Offset(0, -800));
        await harness.settle(tester);
        expect(back.hitTestable(), findsNothing);
        expect(search.hitTestable(), findsNothing);
        expect(controls.hitTestable(), findsNothing);
        await tester.drag(body, const Offset(0, 32));
        await harness.settle(tester);
        expect(back.hitTestable(), findsOneWidget);
        expect(search.hitTestable(), findsOneWidget);
        expect(controls.hitTestable(), findsOneWidget);
        final grid = tester.widget<PostGrid<Post>>(
          find.descendant(of: body, matching: find.byType(PostGrid<Post>)),
        );
        final position = grid.scrollController!.position;
        expect(position.pixels, greaterThan(200));
        final drag = await tester.startGesture(tester.getCenter(body));
        await drag.moveBy(const Offset(0, -20));
        await tester.pump();
        final offsets = [
          for (final row in [back, search, controls]) tester.getTopLeft(row).dy,
        ];
        final before = position.pixels;
        for (final (delta, expected) in [(-24.0, -24.0), (12.0, -12.0)]) {
          await drag.moveBy(Offset(0, delta));
          await tester.pump();
          expect(position.pixels - before, closeTo(-expected, .01));
          for (final (index, row) in [back, search, controls].indexed) {
            expect(
              tester.getTopLeft(row).dy - offsets[index],
              closeTo(expected, .01),
            );
          }
        }
        await drag.up();
        await harness.settle(tester);
        expect(position.pixels, greaterThan(200));
        final field = find.descendant(
          of: search,
          matching: find.byType(TextField),
        );
        await tester.tap(field);
        await harness.settle(tester);
        expect(harness.keyboard.isShown, isTrue);
        final count = find.descendant(
          of: controls,
          matching: find.byType(TimelineCountPopup),
        );
        expect(tester.widget<TimelineCountPopup>(count).count, 100);
        await tester.enterText(field, 'even');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await harness.settle(tester);
        final filteredCount = tester.widget<TimelineCountPopup>(count);
        expect(filteredCount.count, 50);
        expect(filteredCount.details, isEmpty);
        expect(find.text('100 in scope'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
