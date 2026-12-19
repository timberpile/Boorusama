import 'package:boorusama/core/backups/mitemite/mitemite_icon.dart';
import 'package:boorusama/core/backups/mitemite/protocol.dart';
import 'package:boorusama/core/backups/mitemite/providers.dart';
import 'package:boorusama/core/backups/mitemite/seen_state.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/navigation/page_presentation_profile.dart';
import 'package:boorusama/core/widgets/multi_select_button.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/developer_options/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:foundation/performance.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:selection_mode/selection_mode.dart';
import 'package:boorusama/core/bookmarks/src/services/bookmark_library_service.dart';
import 'package:boorusama/core/cache/misc_data_store.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Tristate;

import 'package:uuid/uuid.dart';
import 'package:oktoast/oktoast.dart';

import 'package:boorusama/core/bookmarks/src/data/bookmark_convert.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_group_browser_page.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_collection_order.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_collection_deletion_summary.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_context_menu_section.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_folder_picker_contents.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_picker.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_local_group_card.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_name_dialog.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_multi_selection.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/groups/folder_tree.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/related/related_posts_order_value.dart';
import 'package:boorusama/core/router.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/material.dart' as legacy;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../application/support/fake_image_dio.dart';
import '../posts/details/progressive_image_test_utils.dart';
import '../../support/legacy_material_test_scope.dart';

void main() {
  testWidgets('only directly published groups show the publication badge', (
    tester,
  ) async {
    await _pump(
      tester,
      _Library(
        _state(
          groups: [
            _group('published-root', 'Shared folder'),
            _group(
              'inherited-child',
              'Included child',
              parent: 'published-root',
            ),
            _group('published-child', 'Shared child', parent: 'published-root'),
          ],
        ),
      ),
      publishedRoots: {_id('published-root'), _id('published-child')},
    );

    Finder badge(Finder surface) =>
        find.descendant(of: surface, matching: find.byTooltip('Published'));
    Finder card(String title) =>
        find.widgetWithText(BookmarkLocalGroupCard, title);
    final appBar = find.byType(AppBar);
    expect(badge(card('Shared folder')), findsOneWidget);
    await tester.tap(_cardInk('Shared folder'));
    await tester.pumpAndSettle();
    expect(badge(appBar), findsOneWidget);
    expect(badge(card('Shared child')), findsOneWidget);
    expect(badge(card('Included child')), findsNothing);

    await _menu(tester, 'Included child');
    expect(find.text('Publish'), findsOneWidget);
    expect(find.text('Via Parent'), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();

    await tester.tap(_cardInk('Included child'));
    await tester.pumpAndSettle();
    expect(badge(appBar), findsNothing);
    await tester.tap(
      find
          .descendant(
            of: appBar,
            matching: find.byType(KurumiPopupMenuButton),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Publish'), findsOneWidget);
    expect(find.text('Via Parent'), findsNothing);
  });

  testWidgets('folder grid keeps its children on scroll and adapts to width', (
    tester,
  ) async {
    await _pump(
      tester,
      _Library(
        _state(
          groups: [
            for (var index = 0; index < 16; index++)
              _group('grid-$index', 'Folder $index'),
          ],
        ),
      ),
      size: const Size(499, 700),
    );
    final allCard = find.widgetWithText(BookmarkLocalGroupCard, 'All');
    final initialCard = tester.widget<BookmarkLocalGroupCard>(allCard);
    final initialTop = tester.getTopLeft(allCard).dy;
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(32);
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(allCard).dy, closeTo(initialTop - 32, .01));
    expect(tester.widget<BookmarkLocalGroupCard>(allCard), same(initialCard));

    position.jumpTo(0);
    for (final (width, columns) in [(499, 2), (500, 3), (849, 3), (850, 4)]) {
      tester.view.physicalSize = Size(width.toDouble(), 700);
      await tester.pumpAndSettle();
      final expectedWidth = (width - 24 - 12 * (columns - 1)) / columns;
      expect(tester.getSize(allCard).width, closeTo(expectedWidth, .01));
    }
  });

  testWidgets('navigation cards check the selection modifier when tapped', (
    tester,
  ) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _pump(tester, _Library(_state()));
    final all = find.text('All');
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(all, findsOneWidget);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(find.text('opened all'), findsOneWidget);
  });

  testWidgets(
    'received device links expose only safe actions at narrow enlarged text',
    (tester) async {
      final received = _group('received', 'Source-owned Group');
      final publisher = _id('publisher');
      final source = _id('source');
      final reading = SyncGroupSeenState.empty(
        SyncCollectionId(
          publisher: publisher,
          kind: 'bookmarks',
          source: source,
        ),
      ).applyMembership(revision: 1, members: {});
      final owner = BookmarkMirrorOwner(
        publisher: publisher,
        source: source,
        revision: 1,
        payloadDigest: 'a' * 64,
        groupDigest: bookmarkMirrorGroupDigest(received),
        reading: reading.toJson(),
      );
      await _pump(
        tester,
        _Library(
          _state(
            groups: [_group('local', 'Local Group'), received],
            mirrors: BookmarkMirrorState(
              epoch: 1,
              owners: {received.id: owner},
              subscriptions: {
                publisher: {source},
              },
              publisherNames: {publisher: 'Other device'},
            ),
          ),
        ),
        size: const Size(320, 900),
        textScale: 1.7,
      );
      expect(find.text('Local'), findsNothing);
      expect(find.text('Other device'), findsOneWidget);
      expect(find.text('Source-owned Group'), findsOneWidget);
      expect(find.byIcon(Icons.move_to_inbox_outlined), findsNothing);
      expect(find.byType(MiteMiteIcon), findsOneWidget);
      final edit = find.byKey(ValueKey(('bookmark-device-edit', publisher)));
      expect(
        find.descendant(of: edit, matching: find.byIcon(Icons.edit_outlined)),
        findsOneWidget,
      );
      expect(tester.getSize(edit), const Size(48, 48));
      expect(
        tester.getCenter(find.text('Other device')).dx,
        lessThan(tester.getCenter(edit).dx),
      );
      await _menu(tester, 'Source-owned Group');
      expect(find.text(Translations().mitemite.copy), findsOneWidget);
      expect(find.text(Translations().mitemite.unsubscribe), findsOneWidget);
      expect(find.text(Translations().mitemite.publish), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'covered browsers defer preview filtering and show current groups when revealed',
    (tester) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      addTearDown(performanceRecorder.clear);
      final library = _Library(_state(groups: [_group('g', 'Before')]));
      await _pump(
        tester,
        library,
        home: ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, enabled, child) =>
              TickerMode(enabled: enabled, child: child!),
          child: const BookmarkGroupBrowserPage(),
        ),
      );
      visible.value = false;
      await tester.pumpAndSettle();
      performanceRecorder.start();
      library.publish(groups: [_group('g', 'After')]);
      await tester.pumpAndSettle();
      final summary = performanceRecorder.snapshot()['summary']! as Map;
      expect(
        (summary['operations'] as List).where(
          (dynamic op) => op['op'] == 'bookmarkSelect',
        ),
        isEmpty,
      );
      expect(find.text('Before'), findsOneWidget);
      expect(find.text('After'), findsNothing);
      visible.value = true;
      await tester.pumpAndSettle();
      expect(find.text('After'), findsOneWidget);
      expect(find.text('Before'), findsNothing);
      final revealed = performanceRecorder.snapshot()['summary']! as Map;
      expect(
        (revealed['operations'] as List).where(
          (dynamic op) => op['op'] == 'bookmarkSelect',
        ),
        isNotEmpty,
      );
    },
  );

  testWidgets('group header shows its ancestor path and opens the ancestor', (
    tester,
  ) async {
    await _pump(
      tester,
      _Library(
        _state(
          groups: [
            _group('artists', 'Artists'),
            _group('portraits', 'Portraits', parent: 'artists'),
            _group('one', 'One', parent: 'portraits'),
          ],
        ),
      ),
      home: BookmarkGroupBrowserPage(groupId: _id('one')),
    );
    expect(find.text('One'), findsOneWidget);
    final title = find.ancestor(
      of: find.text('One'),
      matching: find.byType(KurumiPopupMenuButton),
    );
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Artists'), findsOneWidget);
    expect(find.text('Portraits'), findsOneWidget);
    await tester.tap(find.text('Artists').last);
    await tester.pumpAndSettle();
    expect(find.text('Portraits'), findsOneWidget);
    expect(find.text('One'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a group with children can switch between structure and subtree',
    (
      tester,
    ) async {
      await _pump(
        tester,
        _Library(
          _state(
            groups: [
              _group('root', 'Root'),
              _group('child', 'Child', parent: 'root'),
            ],
          ),
        ),
        home: BookmarkGroupBrowserPage(groupId: _id('root')),
      );
      final mode = find.byKey(const Key('bookmark-group-view-mode'));
      expect(mode, findsOneWidget);
      expect(find.text('Child'), findsOneWidget);
      expect(tester.widget<IconButton>(mode).isSelected, isFalse);
      await tester.tap(mode);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(mode).isSelected, isTrue);
      expect(find.text('Child'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'group creation remains available with narrow width and keyboard',
    (
      tester,
    ) async {
      final library = _Library(_state(groups: [_group('old', 'Other')]));
      await _pump(tester, library, size: const Size(320, 700), textScale: 2);
      await tester.tap(
        find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(KurumiPopupMenuButton),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Group'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(
        find.descendant(
          of: find.byType(BookmarkGroupNameDialog),
          matching: find.byType(TextField),
        ),
        'New group',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(library.library.groups.map((g) => g.name), ['Other', 'New group']);
      expect(find.text('New group'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final count in [1, 2]) {
    testWidgets(
      'duplicates $count selected groups immediately and closes selection',
      (tester) async {
        final originals = [
          for (var i = 0; i < count; i++)
            _group('g$i', 'Saved $i', bookmarks: {1}),
        ];
        final library = _Library(
          _state(groups: originals, bookmarks: [_bookmark]),
        );
        await _pump(tester, library, size: const Size(320, 700), textScale: 2);
        await tester.longPress(find.text('Saved 0'));
        for (var i = 1; i < count; i++) {
          await tester.tap(find.text('Saved $i'));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(MultiSelectButton, 'Duplicate'));
        await tester.pumpAndSettle();
        expect(_alertDialogs(), findsNothing);
        expect(find.byTooltip('Close'), findsNothing);
        expect(library.library.groups.take(count), originals);
        expect(library.library.groups.skip(count).map((g) => g.name), [
          for (var i = 0; i < count; i++) 'Saved $i Copy',
        ]);
        expect(
          library.library.groups
              .skip(count)
              .every((g) => g.bookmarkIds.contains(1)),
          isTrue,
        );
      },
    );
  }

  testWidgets('the ordinary group menu duplicates without a naming dialog', (
    tester,
  ) async {
    final library = _Library(_state(groups: [_group('g', 'Saved')]));
    await _pump(tester, library);
    await _menu(tester, 'Saved');
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(_alertDialogs(), findsNothing);
    expect(library.library.groups.map((g) => g.name), ['Saved', 'Saved Copy']);
  });

  testWidgets('failed duplication retains selection without naming dialogs', (
    tester,
  ) async {
    final library = _Library(_state(groups: [_group('g', 'Saved')]))
      ..failDuplicates = true;
    await _pump(tester, library);
    await tester.longPress(find.text('Saved'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MultiSelectButton, 'Duplicate'));
    await tester.pumpAndSettle();
    expect(find.text('1 item selected'), findsWidgets);
    expect(_alertDialogs(), findsNothing);
    expect(library.library.groups, hasLength(1));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
    'group rename closes selection after save and preserves it after cancellation',
    (tester) async {
      final library = _Library(_state(groups: [_group('g', 'Saved')]));
      await _pump(tester, library);
      await tester.longPress(find.text('Saved'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MultiSelectButton, 'Rename'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('1 item selected'), findsOneWidget);
      await tester.tap(find.widgetWithText(MultiSelectButton, 'Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(BookmarkGroupNameDialog),
          matching: find.byType(TextField),
        ),
        'Renamed',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Renamed'), findsOneWidget);
      expect(find.text('1 item selected'), findsNothing);
    },
  );

  for (final sample in [
    (folders: 0, groups: 2, unique: 0, expected: '• 2 bookmark groups'),
    (
      folders: 1,
      groups: 2,
      unique: 3,
      expected: '• 1 folder\n• 2 bookmark groups\n• 3 unique bookmarks',
    ),
    (folders: 0, groups: 0, unique: 1, expected: '• 1 unique bookmark'),
  ]) {
    testWidgets('deletion summary omits zeros for $sample', (tester) async {
      await _pump(
        tester,
        _Library(_state()),
        size: const Size(320, 700),
        textScale: 2,
        home: legacy.Scaffold(
          body: legacy.AlertDialog(
            scrollable: true,
            content: BookmarkCollectionDeletionSummary(
              folders: sample.folders,
              groups: sample.groups,
              uniqueBookmarks: sample.unique,
            ),
          ),
        ),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(
        find.text('This will permanently delete:\n${sample.expected}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a failed collection move retains its selected targets', (
    tester,
  ) async {
    final library = _Library(
      _state(
        groups: [_group('selected', 'Saved')],
        folders: [
          const CollectionFolder(id: 'destination', name: 'Destination'),
        ],
      ),
    )..failMoves = true;
    await _pump(tester, library);
    await tester.longPress(find.text('Saved'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MultiSelectButton, 'Move'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: _alertDialogs(), matching: find.text('Destination')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move Here').last);
    await tester.pumpAndSettle();
    expect(find.text('1 item selected'), findsOneWidget);
    expect(
      library.library.groups
          .singleWhere((group) => group.id == _id('selected'))
          .parentGroupId,
      isNull,
    );
    dismissAllToast();
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets(
    'selection reuses bookmark previews instead of re-sorting the library',
    (tester) async {
      final bookmarks = [
        for (var i = 1; i <= 3000; i++)
          _bookmark.copyWith(id: i, postId: () => i),
      ];
      await _pump(
        tester,
        _Library(
          _state(
            bookmarks: bookmarks,
            groups: [
              for (var i = 0; i < 20; i++)
                _group(
                  '$i',
                  'Group $i',
                  bookmarks: {for (var id = 1; id <= 3000; id++) id},
                ),
            ],
          ),
        ),
      );
      performanceRecorder.start();
      addTearDown(performanceRecorder.clear);
      final elapsed = Stopwatch()..start();
      await tester.longPress(find.text('Group 0'));
      await tester.pump();
      await tester.tap(find.text('Group 0'));
      await tester.pump();
      elapsed.stop();
      performanceRecorder.stop();
      final summary = performanceRecorder.snapshot()['summary']! as Map;
      final operations = (summary['operations'] as List)
          .where((op) => (op as Map)['op'] == 'bookmarkSelect')
          .toList();
      debugPrint(
        'Bookmark selection sample: ${elapsed.elapsedMilliseconds}ms, operations=$operations',
      );
      expect(operations, isEmpty);
    },
  );

  for (final (width, scale) in [
    (320.0, 1.0),
    (320.0, 2.0),
    (600.0, 2.0),
    (900.0, 2.0),
  ]) {
    testWidgets(
      'group cards stay square and fit titles at $width and ${scale}x',
      (
        tester,
      ) async {
        final titles = [
          'A',
          'B two line title',
          'C three or more lines of bookmark group names',
          "D ${List.filled(12, 'Lesezeichen 日本語').join(' ')}",
          'E' * 100,
        ];
        await _pump(
          tester,
          _Library(
            _state(
              groups: [
                for (var i = 0; i < titles.length; i++) _group('$i', titles[i]),
              ],
            ),
          ),
          size: Size(width, 5000),
          textScale: scale,
        );
        for (final title in titles) {
          final finder = find.text(title);
          final text = tester.widget<Text>(finder);
          expect(text.style!.fontSize, inInclusiveRange(12, 16));
          expect(text.textScaler!.scale(12), 12 * scale);
          final paragraph = tester.renderObject<RenderParagraph>(finder);
          if (text.style!.fontSize! > 12) {
            expect(paragraph.didExceedMaxLines, isFalse);
            expect(text.overflow, TextOverflow.visible);
          } else {
            expect(text.overflow, TextOverflow.ellipsis);
            expect(text.maxLines, greaterThanOrEqualTo(1));
          }
          final card = find
              .ancestor(
                of: finder,
                matching: find.byType(BookmarkLocalGroupCard),
              )
              .first;
          final preview = find.descendant(
            of: card,
            matching: find.byType(BookmarkGroupPreviewGrid),
          );
          expect(
            tester.getRect(preview).contains(tester.getRect(finder).topLeft),
            isTrue,
          );
          expect(
            tester
                .getRect(preview)
                .contains(tester.getRect(finder).bottomRight),
            isTrue,
          );
          expect(
            tester.getRect(card).contains(tester.getRect(finder).bottomLeft),
            isTrue,
          );
        }
        final cards =
            [
              for (final title in titles)
                tester.getRect(
                  find.ancestor(
                    of: find.text(title),
                    matching: find.byType(BookmarkLocalGroupCard),
                  ),
                ),
            ]..sort((a, b) {
              final verticalOrder = a.top.compareTo(b.top);
              return verticalOrder == 0
                  ? a.left.compareTo(b.left)
                  : verticalOrder;
            });
        for (var i = 0; i < cards.length; i++) {
          for (var j = i + 1; j < cards.length; j++) {
            expect(cards[i].overlaps(cards[j]), isFalse);
          }
        }
        for (final card in cards) {
          expect(card.height, closeTo(card.width, 0.001));
          expect(card.size, cards.first.size);
        }
        final rowTops = cards.map((card) => card.top).toSet().toList()..sort();
        for (var i = 1; i < rowTops.length; i++) {
          expect(
            rowTops[i] - rowTops[i - 1],
            closeTo(cards.first.height + 12, .001),
          );
        }
        expect(tester.widget<Text>(find.text('A')).style!.fontSize, 16);
        expect(tester.widget<Text>(find.text(titles.last)).style!.fontSize, 12);
        final longCard = find.ancestor(
          of: find.text(titles.last),
          matching: find.byType(BookmarkLocalGroupCard),
        );
        final menu = find.descendant(
          of: longCard,
          matching: find.byType(KurumiPopupMenuButton),
        );
        expect(
          tester.getRect(menu).overlaps(tester.getRect(find.text(titles.last))),
          isFalse,
        );
        final titleRect = tester.getRect(find.text(titles.last));
        final cardRect = tester.getRect(longCard);
        expect(titleRect.bottom, greaterThan(cardRect.center.dy));
        expect(titleRect.bottom, lessThanOrEqualTo(cardRect.bottom - 8));
        expect(
          tester.getRect(menu).left,
          greaterThanOrEqualTo(titleRect.right),
        );
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expect(find.text('Rename'), findsOneWidget);
        expect(find.text('Duplicate'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);
        expect(find.text('Select'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'preview is uniformly shaded without separate title or menu backgrounds',
    (
      tester,
    ) async {
      final boundaryKey = GlobalKey();
      await _pump(
        tester,
        _Library(_state(groups: [_group('g', 'Saved')])),
        size: const Size(320, 700),
        home: RepaintBoundary(
          key: boundaryKey,
          child: Theme(
            data: ThemeData(scaffoldBackgroundColor: Colors.cyan),
            child: const BookmarkGroupBrowserPage(),
          ),
        ),
      );
      final card = _cardInk('Saved');
      final cardRect = tester.getRect(card);
      final titleRect = tester.getRect(find.text('Saved'));
      final menuRect = tester.getRect(
        find.descendant(
          of: card,
          matching: find.byType(KurumiPopupMenuButton),
        ),
      );
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final origin = tester.getTopLeft(find.byKey(boundaryKey));
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final bytes = (await image.toByteData())!;
          List<int> pixel(Offset point) {
            final local = point - origin;
            final offset =
                (local.dy.floor() * image.width + local.dx.floor()) * 4;
            return [for (var i = 0; i < 4; i++) bytes.getUint8(offset + i)];
          }

          final lowerPreview = pixel(
            cardRect.bottomCenter - const Offset(0, 12),
          );
          expect(lowerPreview[1], inExclusiveRange(0, 188));
          expect(lowerPreview[2], inExclusiveRange(0, 212));
          // The same gradient continues around the text and through the menu's
          // empty touch-target padding, without a separate dark rectangle.
          for (final (point, referenceX) in [
            (titleRect.topLeft + const Offset(2, -4), cardRect.center.dx),
            (menuRect.topRight + const Offset(-2, 20), cardRect.right - 2),
          ]) {
            final actual = pixel(point);
            final backdrop = pixel(Offset(referenceX, point.dy));
            // Allow the soft text shadow's small antialiasing contribution.
            for (var channel = 0; channel < 4; channel++) {
              expect(actual[channel], closeTo(backdrop[channel], 3));
            }
          }
        } finally {
          image.dispose();
        }
      });
      expect(tester.takeException(), isNull);
    },
  );

  test('case-insensitive ordering uses identity to break equal-name ties', () {
    final groups = bookmarkGroupsByName([
      _group('z', 'alpha'),
      _group('a', 'Alpha'),
      _group('b', 'Beta'),
    ]);
    expect(groups.map((g) => g.id).toSet(), {_id('a'), _id('z'), _id('b')});
    expect(groups.take(2).map((g) => g.id), ([_id('a'), _id('z')]..sort()));
    expect(
      bookmarkFoldersByName([
        const CollectionFolder(id: 'z', name: 'alpha'),
        const CollectionFolder(id: 'a', name: 'Alpha', position: 9),
      ]).map((f) => f.id),
      ['a', 'z'],
    );
  });

  test(
    'legacy folder badge helper remains iterative for old compatibility data',
    () {
      final folders = [
        const CollectionFolder(id: 'root', name: 'Artists'),
        for (var i = 0; i < 120; i++)
          CollectionFolder(
            id: 'f$i',
            name: 'Folder',
            parentId: i == 0 ? 'root' : 'f${i - 1}',
          ),
      ];
      BookmarkGroup legacyGroup(String id, String? folderId) => BookmarkGroup(
        id: _id(id),
        name: 'Same',
        bookmarkIds: const {},
        folderId: folderId,
      );
      final groups = [
        legacyGroup('direct', 'root'),
        for (var i = 0; i < 120; i++) legacyGroup('g$i', 'f$i'),
        legacyGroup('outside', null),
      ];
      final counts = bookmarkFolderMembershipCounts(
        folders: folders,
        groups: [...groups, groups.first],
        membershipGroupIds: groups.map((g) => g.id).toSet(),
      );
      expect(counts['root'], 121);
      expect(counts['f119'], 1);
      expect(counts['f0'], 120);
      expect(
        bookmarkFolderMembershipCounts(
          folders: folders,
          groups: groups,
          membershipGroupIds: {},
        ),
        isEmpty,
      );
    },
  );

  for (final (width, textScale) in [(400.0, 1.0), (320.0, 1.8)]) {
    testWidgets(
      'Home keeps All and Default distinct from ordered group cards ($width, $textScale)',
      (tester) async {
        await _pump(
          tester,
          _Library(
            _state(
              groups: [
                BookmarkGroup(
                  id: defaultBookmarkGroupId,
                  name: 'Default',
                  bookmarkIds: const {},
                ),
                _group('first', 'First'),
                _group('second', 'Second', position: 1),
              ],
            ),
          ),
          size: Size(width, 900),
          textScale: textScale,
        );
        expect(find.text('All'), findsOneWidget);
        expect(find.text('Default'), findsOneWidget);
        expect(_above(tester, 'First', 'Second'), isTrue);
        await _menu(tester, 'First');
        expect(find.text('Move'), findsOneWidget);
        expect(find.text('New Folder'), findsNothing);
      },
    );
  }

  testWidgets(
    'Home shortcuts are inaccessible during selection and recover navigation',
    (tester) async {
      final semantics = tester.ensureSemantics();

      final library = _Library(
        _state(
          groups: [
            BookmarkGroup(
              id: defaultBookmarkGroupId,
              name: 'Default',
              bookmarkIds: const {},
            ),
            _group('g', 'Saved'),
          ],
        ),
      );
      final router = await _pump(tester, library);
      await tester.longPress(find.text('Saved'));
      await tester.pumpAndSettle();
      for (final label in ['All', 'Default']) {
        final ink = tester.widget<InkWell>(_cardInk(label));
        expect(ink.onTap, isNull);
        final opacity = tester.widget<Opacity>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Opacity))
              .first,
        );
        expect(opacity.opacity, lessThan(1));
        final node = tester.getSemantics(find.text(label));
        expect(
          node.getSemanticsData().flagsCollection.isEnabled,
          Tristate.isFalse,
        );
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, '/');
        expect(find.text('1 item selected'), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('opened all'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets(
    'creation uses current parent and immediately sorts renamed group cards',
    (tester) async {
      final library = _Library(
        _state(
          folders: [
            const CollectionFolder(id: 'root', name: 'Artists'),
          ],
          groups: [
            _group('a', 'Alpha', parent: 'root'),
            _group('z', 'Zeta', parent: 'root'),
          ],
        ),
      );
      await _pump(tester, library);
      await tester.tap(find.text('Artists'));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Zeta'), findsOneWidget);
      await tester.tap(
        find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(KurumiPopupMenuButton),
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Group'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(BookmarkGroupNameDialog),
          matching: find.byType(TextField),
        ),
        ' Child ',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(library.library.groups.last.parentGroupId, _id('root'));
      await tester.tap(
        find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(KurumiPopupMenuButton),
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Group'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(BookmarkGroupNameDialog),
          matching: find.byType(TextField),
        ),
        ' New ',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(library.library.groups.last.parentGroupId, _id('root'));
      await _menu(tester, 'Zeta');
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(BookmarkGroupNameDialog),
          matching: find.byType(TextField),
        ),
        'Aardvark',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(library.library.groups.last.parentGroupId, _id('root'));
      expect(
        library.library.groups.firstWhere((g) => g.name == 'Aardvark').id,
        _id('z'),
      );
    },
  );

  for (final movingFolder in [false, true]) {
    testWidgets(
      'Move starts in current parent, excludes descendants, and confirms Home ($movingFolder)',
      (tester) async {
        final library = _Library(
          _state(
            folders: [
              const CollectionFolder(id: 'root', name: 'Artists'),
              const CollectionFolder(
                id: 'child',
                name: 'Child',
                parentId: 'root',
              ),
              const CollectionFolder(
                id: 'deep',
                name: 'Deep',
                parentId: 'child',
              ),
            ],
            groups: [_group('g', 'Saved', parent: 'root')],
          ),
        );
        await _pump(tester, library);
        await tester.tap(find.text('Artists'));
        await tester.pumpAndSettle();
        await _menu(tester, movingFolder ? 'Child' : 'Saved');
        await tester.tap(find.text('Move'));
        await tester.pumpAndSettle();
        final dialog = _alertDialogs();
        expect(
          find.descendant(of: dialog, matching: find.text('Artists')),
          findsOneWidget,
        );
        await tester.tap(find.text('Move Here').last);
        expect(library.moves, isEmpty);
        if (movingFolder) {
          expect(
            find.descendant(of: dialog, matching: find.text('Child')),
            findsNothing,
          );
          expect(
            find.descendant(of: dialog, matching: find.text('Deep')),
            findsNothing,
          );
        } else {
          await tester.tap(
            find.descendant(of: dialog, matching: find.text('Child')),
          );
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: dialog, matching: find.text('Deep')),
            findsOneWidget,
          );
        }
        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Home')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Move Here').last);
        await tester.pumpAndSettle();
        expect(library.moves.single.destination, isNull);
        expect(
          library.moves.single.groupIds,
          {movingFolder ? _id('child') : _id('g')},
        );
      },
    );
  }

  testWidgets(
    'mixed selection Move starts in parent and preserves the selected unit',
    (tester) async {
      final library = _Library(
        _state(
          folders: [
            const CollectionFolder(id: 'root', name: 'Artists'),
            const CollectionFolder(
              id: 'child',
              name: 'Child',
              parentId: 'root',
            ),
          ],
          groups: [_group('g', 'Saved', parent: 'root')],
        ),
      );
      await _pump(tester, library);
      await tester.tap(find.text('Artists'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Saved'));
      await tester.tap(find.text('Child'));
      await tester.pumpAndSettle();
      expect(find.text('2 items selected'), findsOneWidget);
      await tester.tap(find.widgetWithText(MultiSelectButton, 'Move'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move Here').last);
      expect(library.moves, isEmpty);
      await tester.tap(
        find.descendant(
          of: _alertDialogs(),
          matching: find.text('Home'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move Here').last);
      await tester.pumpAndSettle();
      expect(library.moves.single.groupIds, {_id('g'), _id('child')});
      expect(library.moves.single.destination, isNull);
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'bookmark menu matches normal context row typography and height at ${scale}x text',
      (tester) async {
        await _pump(
          tester,
          _Library(_state()),
          size: const Size(320, 700),
          textScale: scale,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KurumiContextMenuTile(title: 'Normal', onTap: () {}),
                    BookmarkPickerMenuItem(
                      title: 'Saved',
                      icon: const Icon(Symbols.bookmarks),
                      onTap: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final normal = tester.getSize(find.byType(KurumiContextMenuTile));
        final bookmark = tester.getSize(find.byType(BookmarkPickerMenuItem));
        expect(bookmark.height, normal.height);
        TextStyle? style(String label) => tester
            .widget<RichText>(
              find.descendant(
                of: find.text(label),
                matching: find.byType(RichText),
              ),
            )
            .text
            .style;
        final expected = style('Normal')!;
        final actual = style('Saved')!;
        expect(actual.fontSize, expected.fontSize);
        expect(actual.height, expected.height);
        expect(actual.fontWeight, expected.fontWeight);
        expect(actual.letterSpacing, expected.letterSpacing);
        expect(
          tester.getSize(find.byIcon(Symbols.bookmarks)),
          const Size(20, 20),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'bookmark submenu text spacing matches actual context items at ${scale}x text',
      (tester) async {
        await _pump(
          tester,
          _Library(
            _state(groups: [_group('one', 'One'), _group('two', 'Two')]),
          ),
          home: _Launcher(entry: 'context', post: _bookmark.toPost()),
          size: const Size(320, 700),
          textScale: scale,
        );
        await tester.longPress(find.text('Open picker'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bookmark'));
        await tester.pumpAndSettle();
        final one = tester.getRect(
          find.ancestor(
            of: find.text('One'),
            matching: find.byType(BookmarkPickerSplitRow),
          ),
        );
        final two = tester.getRect(
          find.ancestor(
            of: find.text('Two'),
            matching: find.byType(BookmarkPickerSplitRow),
          ),
        );
        final ordered = [one, two]..sort((a, b) => a.top.compareTo(b.top));
        expect(one.height, greaterThanOrEqualTo(36));
        expect(two.height, greaterThanOrEqualTo(36));
        expect(ordered.last.top, greaterThanOrEqualTo(ordered.first.bottom));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final entry in ['anchored', 'context']) {
    testWidgets('$entry popup uses compact rows and separators at each level', (
      tester,
    ) async {
      final library = _Library(
        _state(
          folders: [
            const CollectionFolder(id: 'root', name: 'Artists'),
            const CollectionFolder(
              id: 'child',
              name: 'Cookie',
              parentId: 'root',
            ),
          ],
          groups: [
            _group('plain', 'Saved'),
            _group('nested', 'Nested', parent: 'root'),
            _group('cookie-leaf', 'Inside Cookie', parent: 'child'),
          ],
        ),
      );
      await _pump(
        tester,
        library,
        home: _Launcher(entry: entry, post: _bookmark.toPost()),
      );
      if (entry == 'context') {
        await tester.longPress(find.text('Open picker'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bookmark'));
      } else {
        await tester.tap(find.text('Open picker'));
      }
      await tester.pumpAndSettle();
      final picker = find.byType(BookmarkFolderPickerContents);
      void expectMenu() {
        expect(
          find.descendant(
            of: picker,
            matching: find.byType(legacy.ListTile),
          ),
          findsNothing,
        );
        final rows = find.descendant(
          of: picker,
          matching: find.byType(BookmarkPickerSplitRow),
        );
        // Existing parent groups retain compact navigation and creation rows.
        final rectangles = <Rect>[];
        for (final row in rows.evaluate()) {
          final item = find.byWidget(row.widget);
          expect(
            find.descendant(
              of: item,
              matching: find.byType(KurumiPopupMenuItem),
            ),
            findsOneWidget,
          );
          rectangles.add(tester.getRect(item));
        }
        if (rectangles.isNotEmpty) {
          expect(rectangles.map((r) => r.height).toSet().length, 1);
        }
        final dividers = find.descendant(
          of: picker,
          matching: find.byType(Divider),
        );
        expect(dividers, findsWidgets);
        for (final divider in tester.widgetList<Divider>(dividers)) {
          expect(divider.height, 4);
          expect(divider.indent, 12);
          expect(divider.endIndent, 12);
        }
        final creation = tester.getRect(
          find.byKey(const ValueKey('bookmark-picker-create-group')),
        );
        final navigation = tester.getRect(
          find.byKey(const ValueKey('bookmark-picker-navigation')),
        );
        expect(creation.center.dy, navigation.center.dy);
        expect(creation.right, navigation.right);
        if (rectangles.isNotEmpty) {
          expect(creation.height, greaterThanOrEqualTo(36));
          expect(navigation.height, greaterThanOrEqualTo(36));
        }
        final back = find.byKey(const ValueKey('bookmark-picker-back'));
        if (back.evaluate().isNotEmpty) {
          final backRect = tester.getRect(back);
          expect(backRect.right, creation.left);
          expect(backRect.height, creation.height);
          final firstEntry = find.descendant(
            of: find.byKey(const ValueKey('bookmark-picker-hierarchy')),
            matching: find.byType(BookmarkPickerMenuItem),
          );
          if (firstEntry.evaluate().isNotEmpty) {
            final entryIcon = find
                .descendant(
                  of: firstEntry.first,
                  matching: find.byWidgetPredicate(
                    (widget) => widget is legacy.Icon,
                  ),
                )
                .first;
            expect(
              tester
                  .getRect(
                    find.descendant(
                      of: back,
                      matching: find.byIcon(Icons.arrow_back),
                    ),
                  )
                  .left,
              tester.getRect(entryIcon).left,
            );
          }
        }
        for (var i = 0; i < dividers.evaluate().length; i++) {
          expect(
            tester.getTopLeft(dividers.at(i)).dy,
            greaterThanOrEqualTo(navigation.bottom),
          );
        }
        expect(
          find.descendant(
            of: picker,
            matching: find.byKey(const ValueKey('bookmark-picker-path')),
          ),
          back.evaluate().isEmpty ? findsNothing : findsOneWidget,
        );
      }

      expectMenu();
      if (entry == 'anchored') {
        expect(find.byType(KurumiAnchor), findsWidgets);
        final bounds = tester.getRect(picker);
        final viewportWidth =
            tester.view.physicalSize.width / tester.view.devicePixelRatio;
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(viewportWidth));
        expect(_alertDialogs(), findsNothing);
      }
      await _openPickerGroup(tester, 'Artists');
      expectMenu();
      await _openPickerGroup(tester, 'Cookie');
      expectMenu();
      await tester.tap(find.byKey(const ValueKey('bookmark-picker-back')));
      await tester.pumpAndSettle();
      expect(find.text('Nested'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'anchored popup scrolls many groups without growing beyond the viewport',
    (tester) async {
      final library = _Library(
        _state(
          groups: [
            for (var i = 0; i < 40; i++)
              _group('g$i', 'Saved ${i.toString().padLeft(2, '0')}'),
          ],
        ),
      );
      await _pump(
        tester,
        library,
        home: _Launcher(entry: 'anchored', post: _bookmark.toPost()),
        size: const Size(320, 700),
        textScale: 2,
      );
      await tester.tap(find.text('Open picker'));
      await tester.pumpAndSettle();
      final picker = find.byType(BookmarkFolderPickerContents);
      final media = MediaQuery.of(tester.element(picker));
      expect(
        tester.getSize(picker).height,
        lessThanOrEqualTo(
          (media.size.height -
                  media.viewInsets.bottom -
                  media.padding.vertical) *
              .75,
        ),
      );
      final bounds = tester.getRect(picker);
      expect(bounds.top, greaterThanOrEqualTo(media.padding.top));
      expect(
        bounds.bottom,
        lessThanOrEqualTo(media.size.height - media.padding.bottom),
      );
      await tester.scrollUntilVisible(
        find.text('Saved 39'),
        150,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('bookmark-picker-hierarchy')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      final savedRow = find.ancestor(
        of: find.text('Saved 39'),
        matching: find.byType(BookmarkPickerSplitRow),
      );
      expect(savedRow.hitTestable(), findsOneWidget);
      final rect = tester.getRect(savedRow);
      await tester.tapAt(Offset(rect.left + rect.width * .4, rect.center.dy));
      await tester.pumpAndSettle();
      expect(library.toggles.single, BookmarkTarget.group(_id('g39')));
      expect(find.text('Open picker'), findsOneWidget);
      expect(find.byType(BookmarkFolderPickerContents), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );

  for (final entry in [
    'dialog',
    'anchored',
    'context',
    'bulk add',
    'bulk remove',
    'legacy add',
    'legacy remove',
  ]) {
    testWidgets(
      '$entry picker navigates nested folders, badges, and repeated leaf names',
      (tester) async {
        final bookmark = _bookmark;
        final library = _Library(
          _state(
            bookmarks: [bookmark],
            folders: [
              const CollectionFolder(id: 'root', name: 'Artists'),
              const CollectionFolder(
                id: 'child',
                name: 'Cookie',
                parentId: 'root',
              ),
              const CollectionFolder(id: 'other', name: 'Empty'),
            ],
            groups: [
              _group('root-group', 'Shared', parent: 'root', bookmarks: {1}),
              _group('deep-group', 'Shared', parent: 'child', bookmarks: {1}),
              _group('plain', 'Other', parent: 'child'),
            ],
          ),
        );
        await _pump(
          tester,
          library,
          home: _Launcher(entry: entry, post: bookmark.toPost()),
        );
        if (entry == 'context') {
          await tester.longPress(find.text('Open picker'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Bookmark'));
        } else {
          await tester.tap(find.text('Open picker'));
        }
        await tester.pumpAndSettle();
        if (entry.startsWith('legacy')) {
          await tester.tap(
            find.text(
              entry == 'legacy add' ? 'Add To' : 'Remove From',
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(find.text('Artists'), findsOneWidget);
        expect(find.text('Shared'), findsNothing);
        expect(find.byType(BookmarkFolderMembershipIcon), findsNothing);
        expect(library.toggles, isEmpty);
        await _openPickerGroup(tester, 'Artists');
        final navigation = tester.getRect(
          find.byKey(const ValueKey('bookmark-picker-navigation')),
        );
        final pathFinder = find.byKey(const ValueKey('bookmark-picker-path'));
        final path = tester.widget<Text>(pathFinder);
        expect(path.data, 'Artists');
        expect(path.maxLines, 1);
        expect(path.overflow, TextOverflow.ellipsis);
        expect(
          path.style?.fontSize,
          Theme.of(tester.element(pathFinder)).textTheme.labelSmall?.fontSize,
        );
        final back = tester.getRect(
          find.byKey(const ValueKey('bookmark-picker-back')),
        );
        expect(back.left, navigation.left);
        expect(back.center.dy, tester.getRect(pathFinder).center.dy);
        final create = find.byKey(
          const ValueKey('bookmark-picker-create-group'),
        );
        if (create.evaluate().isNotEmpty) {
          expect(tester.getRect(create).right, navigation.right);
          expect(tester.getRect(create).center.dy, back.center.dy);
          expect(
            tester.getRect(pathFinder).right,
            lessThanOrEqualTo(tester.getRect(create).left),
          );
        }
        expect(find.text('Home'), findsNothing);
        expect(find.text('Shared'), findsOneWidget);
        final sharedRow = find.ancestor(
          of: find.text('Shared'),
          matching: find.byType(BookmarkPickerSplitRow),
        );
        expect(sharedRow, findsOneWidget);
        expect(find.textContaining('Artists /'), findsNothing);
        await _openPickerGroup(tester, 'Cookie');
        expect(tester.widget<Text>(pathFinder).data, 'Artists / Cookie');
        expect(
          tester
              .getRect(find.byKey(const ValueKey('bookmark-picker-navigation')))
              .height,
          navigation.height,
        );
        expect(find.text('Shared'), findsOneWidget);
        expect(library.toggles, isEmpty);
        // Update the snapshot while the picker stays open, then navigate back.
        library.publish(
          groups: [
            for (final group in library.library.groups)
              group.id == _id('deep-group')
                  ? group.copyWith(bookmarkIds: {})
                  : group,
          ],
        );
        await tester.pumpAndSettle();
        if (entry == 'bulk remove') {
          // Membership changes do not remove the structural path.
          expect(tester.widget<Text>(pathFinder).data, 'Artists');
          expect(
            find.byKey(const ValueKey('bookmark-picker-back')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const ValueKey('bookmark-picker-back')));
          await tester.pumpAndSettle();
        } else {
          final backTarget = tester.getRect(
            find.byKey(const ValueKey('bookmark-picker-back')),
          );
          // The far edge of the path belongs to Back, right up to Group.
          await tester.tapAt(
            Offset(backTarget.right - 2, backTarget.center.dy),
          );
          await tester.pumpAndSettle();
          expect(tester.widget<Text>(pathFinder).data, 'Artists');
          await tester.tap(
            find.byKey(const ValueKey('bookmark-picker-back')),
          );
          await tester.pumpAndSettle();
        }
        expect(find.byType(BookmarkFolderMembershipIcon), findsNothing);
        expect(
          library.library.groupsById[_id('root-group')]!.bookmarkIds,
          {1},
        );
        await _openPickerGroup(tester, 'Artists');
        await tester.tap(find.text('Shared'));
        await tester.pumpAndSettle();
        if (entry.startsWith('bulk')) {
          expect(_Launcher.result?.id, _id('root-group'));
        } else if (entry.startsWith('legacy')) {
          expect(library.legacyGroups.single, _id('root-group'));
        } else {
          expect(
            library.toggles.single,
            BookmarkTarget.group(_id('root-group')),
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      },
    );
  }

  for (final entry in [
    'dialog',
    'anchored',
    'context',
    'bulk add',
    'legacy add',
  ]) {
    testWidgets('$entry creates groups in the currently displayed folder', (
      tester,
    ) async {
      final library = _Library(
        _state(
          folders: [
            const CollectionFolder(id: 'root', name: 'Artists'),
            const CollectionFolder(
              id: 'child',
              name: 'Cookie',
              parentId: 'root',
            ),
          ],
          groups: [_group('existing-child', 'Existing child', parent: 'child')],
          bookmarks: [_bookmark],
        ),
      );
      await _pump(
        tester,
        library,
        home: _Launcher(entry: entry, post: _bookmark.toPost()),
      );
      if (entry == 'context') {
        await tester.longPress(find.text('Open picker'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bookmark'));
      } else {
        await tester.tap(find.text('Open picker'));
      }
      await tester.pumpAndSettle();
      if (entry == 'legacy add') {
        await tester.tap(find.text('Add To'));
        await tester.pumpAndSettle();
      }
      await _openPickerGroup(tester, 'Artists');
      await _openPickerGroup(tester, 'Cookie');
      await _tapPickerCreateGroup(tester);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(BookmarkGroupNameDialog),
          matching: find.byType(TextField),
        ),
        'Nested group',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final created = library.library.groups.singleWhere(
        (group) => group.name == 'Nested group',
      );
      expect(created.parentGroupId, _id('child'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Back cancels creation before closing a retained context picker',
    (
      tester,
    ) async {
      final library = _Library(
        _state(
          groups: [
            _group('parent', 'Artists'),
            _group('child', 'Sketches', parent: 'parent'),
          ],
          bookmarks: [_bookmark],
        ),
      );
      await _pump(
        tester,
        library,
        home: _Launcher(entry: 'context', post: _bookmark.toPost()),
        keepBookmarkPickerOpen: true,
      );
      await tester.longPress(find.text('Open picker'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bookmark'));
      await tester.pumpAndSettle();
      await _openPickerGroup(tester, 'Artists');
      final picker = find.byType(BookmarkGroupPicker);
      final state = tester.state(picker);
      await _tapPickerCreateGroup(tester);
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkGroupNameDialog), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkGroupNameDialog), findsNothing);
      expect(tester.state(picker), same(state));
      expect(
        tester.widget<Text>(find.byKey(const Key('bookmark-picker-path'))).data,
        'Artists',
      );
      expect(library.library.groups, hasLength(2));
    },
  );

  for (final entry in ['anchored', 'dialog']) {
    testWidgets('$entry retains nested layout and focus after creation', (
      tester,
    ) async {
      final library = _Library(
        _state(
          groups: [
            _group('parent', 'Artists'),
            for (var index = 0; index < 12; index++)
              _group('child-$index', 'Sketch $index', parent: 'parent'),
          ],
          bookmarks: [_bookmark],
        ),
      );
      await _pump(
        tester,
        library,
        home: _Launcher(entry: entry, post: _bookmark.toPost()),
        keepBookmarkPickerOpen: true,
        rememberLastBookmarkGroup: true,
        size: const Size(400, 640),
      );
      await tester.tap(find.text('Open picker'));
      await tester.pumpAndSettle();
      await _openPickerGroup(tester, 'Artists');
      final picker = find.byType(BookmarkGroupPicker);
      final pickerState = tester.state(picker);
      final store = ProviderScope.containerOf(
        tester.element(picker),
        listen: false,
      ).read(miscDataStoreProvider);
      final parentPath = jsonEncode([_id('parent')]);
      expect(store.get('bookmarkPickerLastGroupPath'), parentPath);
      final hierarchy = find.byKey(const Key('bookmark-picker-hierarchy'));
      final initialHeight = tester.getSize(hierarchy).height;
      final create = find.descendant(
        of: find.byKey(const Key('bookmark-picker-create-group')),
        matching: find.text('Group'),
      );
      final focus = Focus.of(tester.element(create));
      for (var presses = 0; !focus.hasPrimaryFocus && presses < 16; presses++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(focus.hasPrimaryFocus, isTrue);

      final editor = find.byType(BookmarkGroupNameDialog);
      for (final save in [false, true]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(editor, findsOneWidget);
        await tester.enterText(
          find.descendant(of: editor, matching: find.byType(TextField)),
          'New sketch group',
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 160);
        await tester.pumpAndSettle();
        if (save) {
          await tester.tap(find.text('Save').hitTestable());
        } else {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        }
        await tester.pumpAndSettle();
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();

        expect(editor, findsNothing);
        expect(tester.state(picker), same(pickerState));
        expect(store.get('bookmarkPickerLastGroupPath'), parentPath);
        expect(find.text('Artists'), findsOneWidget);
        expect(tester.getSize(hierarchy).height, closeTo(initialHeight, 0.1));
        expect(focus.hasPrimaryFocus, isTrue);
        final created = library.library.groups.where(
          (group) => group.name == 'New sketch group',
        );
        if (save) {
          expect(created.single.parentGroupId, _id('parent'));
        } else {
          expect(created, isEmpty);
        }
      }
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('bulk picker does not infer membership from descendant groups', (
    tester,
  ) async {
    final library = _Library(
      _state(
        folders: [const CollectionFolder(id: 'f', name: 'Artists')],
        groups: [_group('g', 'Saved', parent: 'f')],
      ),
    );
    await _pump(
      tester,
      library,
      home: _Launcher(entry: 'bulk add', post: _bookmark.toPost(), multi: true),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
    expect(find.byType(BookmarkFolderMembershipIcon), findsNothing);
    expect(find.byType(Badge), findsNothing);
  });

  for (final entry in ['dialog', 'anchored', 'context', 'bulk add']) {
    testWidgets(
      '$entry picker fits narrow width with enlarged text and long names',
      (tester) async {
        const longName = 'A very long literal // folder name for artists';
        final library = _Library(
          _state(
            folders: [
              const CollectionFolder(id: 'root', name: longName),
              const CollectionFolder(
                id: 'child',
                name: 'Nested',
                parentId: 'root',
              ),
            ],
            groups: [
              _group(
                'g',
                'A long group name without a folder prefix',
                parent: 'child',
              ),
            ],
          ),
        );
        await _pump(
          tester,
          library,
          home: _Launcher(entry: entry, post: _bookmark.toPost()),
          size: const Size(320, 700),
          textScale: 2,
        );
        if (entry == 'context') {
          await tester.longPress(find.text('Open picker'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Bookmark'));
        } else {
          await tester.tap(find.text('Open picker'));
        }
        await tester.pumpAndSettle();
        if (entry == 'context') {
          // Context surfaces have tighter horizontal anchoring; verify the
          // longest root target remains visible within the available width.
          expect(find.text(longName), findsOneWidget);
          final row = find.ancestor(
            of: find.text(longName),
            matching: find.byType(BookmarkPickerSplitRow),
          );
          expect(
            MediaQuery.sizeOf(tester.element(row)),
            const Size(320, 700),
          );
          final rect = tester.getRect(row);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(320));
        } else {
          await _openPickerGroup(tester, longName);
          await tester.ensureVisible(find.text('Nested'));
          await tester.pumpAndSettle();
          await _openPickerGroup(tester, 'Nested');
          await tester.scrollUntilVisible(
            find.text('A long group name without a folder prefix'),
            100,
            scrollable: find
                .descendant(
                  of: find.byType(BookmarkFolderPickerContents),
                  matching: find.byType(Scrollable),
                )
                .last,
          );
          expect(
            find.text('A long group name without a folder prefix'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('bookmark-picker-back')),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'naming dialog keeps Save and Cancel usable with keyboard and enlarged text',
    (tester) async {
      final library = _Library(_state());
      await _pump(tester, library, size: const Size(320, 700), textScale: 2);
      await tester.tap(
        find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(KurumiPopupMenuButton),
            )
            .last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Group'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(
        find.descendant(
          of: find.byType(BookmarkGroupNameDialog),
          matching: find.byType(TextField),
        ),
        'Home group',
      );
      await tester.pumpAndSettle();
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      expect(find.text('Save').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(library.library.groups.single.parentGroupId, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'badge caps visual count but exposes full count to accessibility',
    (tester) async {
      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        const BooruLocalization(
          child: MaterialApp(
            home: Scaffold(body: BookmarkFolderMembershipIcon(count: 123)),
          ),
        ),
      );
      expect(find.text('99+'), findsOneWidget);
      expect(
        find.bySemanticsLabel('123 groups contain this bookmark'),
        findsOneWidget,
      );
      await tester.pumpWidget(
        const BooruLocalization(
          child: MaterialApp(
            home: Scaffold(body: BookmarkFolderMembershipIcon(count: 0)),
          ),
        ),
      );
      expect(
        tester.widget<Badge>(find.byType(Badge)).isLabelVisible,
        isFalse,
      );
      semantics.dispose();
    },
  );
}

bool _above(WidgetTester tester, String a, String b) {
  final first = tester.getRect(find.text(a));
  final second = tester.getRect(find.text(b));
  return first.top < second.top ||
      (first.top == second.top && first.left < second.left);
}

Finder _cardInk(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first;

Future<void> _openPickerGroup(WidgetTester tester, String label) async {
  final split = find
      .ancestor(
        of: find.text(label),
        matching: find.byType(BookmarkPickerSplitRow),
      )
      .first;
  final rect = tester.getRect(split);
  await tester.tapAt(Offset(rect.right - 40, rect.center.dy));
  await tester.pumpAndSettle();
}

Future<void> _tapPickerCreateGroup(WidgetTester tester) async {
  final create = find.byKey(const ValueKey('bookmark-picker-create-group'));
  final rect = tester.getRect(create);
  await tester.tapAt(Offset(rect.left + 12, rect.center.dy));
  await tester.pumpAndSettle();
}

Finder _alertDialogs() => find.byWidgetPredicate(
  (widget) => widget.runtimeType.toString() == 'KurumiDialog',
);
Future<void> _menu(WidgetTester tester, String label) async {
  final card = _cardInk(label);
  await tester.tap(
    find.descendant(of: card, matching: find.byType(KurumiPopupMenuButton)),
  );
  await tester.pumpAndSettle();
}

final _config = BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.gelbooruV2,
    url: 'https://gelbooru.example',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '00000000-0000-4000-8000-00000000000c',
});
final _bookmark = PostBookmark.empty.copyWith(
  id: 1,
  postId: () => 42,
  sourceUrl: 'https://gelbooru.example',
  originalUrl: 'https://gelbooru.example/image.jpg',
);
BookmarkGroup _group(
  String id,
  String name, {
  String? parent,
  int position = 0,
  Set<int> bookmarks = const {},
}) => BookmarkGroup(
  id: _id(id),
  name: name,
  bookmarkIds: bookmarks,
  parentGroupId: parent == null ? null : _id(parent),
  position: position,
);
BookmarkLibraryState _state({
  // Legacy folder fixtures are normalized here into ordinary hierarchy nodes.
  // No BookmarkLibraryState in this test receives a separate folder authority.
  List<CollectionFolder> folders = const [],
  List<BookmarkGroup> groups = const [],
  List<PostBookmark> bookmarks = const [],
  BookmarkMirrorState mirrors = const BookmarkMirrorState.empty(),
}) => BookmarkLibraryState(
  mirrors: mirrors,
  bookmarks: bookmarks,
  groups: [
    ...[
      for (final folder in folders)
        BookmarkGroup(
          id: _id(folder.id),
          name: folder.name,
          bookmarkIds: const {},
          parentGroupId: folder.parentId == null ? null : _id(folder.parentId!),
          position: folder.position,
        ),
    ],
    ...groups,
  ],
);

Future<GoRouter> _pump(
  WidgetTester tester,
  _Library library, {
  Widget? home,
  Set<String>? publishedRoots,
  double textScale = 1,
  Size size = const Size(400, 1000),
  bool keepBookmarkPickerOpen = false,
  bool rememberLastBookmarkGroup = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => home ?? const BookmarkGroupBrowserPage(),
      ),
      GoRoute(
        path: '/bookmarks/group',
        builder: (_, state) =>
            Scaffold(body: Text('opened ${state.uri.queryParameters['kind']}')),
      ),
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        bookmarkProvider.overrideWith(() => library),
        if (publishedRoots != null)
          publishedBookmarkRootsProvider.overrideWithValue(publishedRoots),
        booruConfigProvider.overrideWith(
          () => BooruConfigNotifier(initialConfigs: [_config]),
        ),
        firstMatchingConfigByBooruTypeProvider.overrideWith(
          (ref, _) => BooruConfig.empty,
        ),
        pagePresentationProfileProvider.overrideWithValue(null),
        settingsProvider.overrideWithValue(
          Settings.defaultSettings.copyWith(
            keepBookmarkPickerOpen: keepBookmarkPickerOpen,
            rememberLastBookmarkGroup: rememberLastBookmarkGroup,
          ),
        ),
        miscDataStoreProvider.overrideWithValue(_MemoryMiscDataStore()),
        automaticMediaLoadingEnabledProvider.overrideWithValue(false),
        selectionOptionsProvider.overrideWithValue(
          const SelectionOptions(
            behavior: SelectionBehavior.manual,
            dragSelection: DragSelectionOptions(),
            haptics: null,
          ),
        ),
        routerProvider.overrideWithValue(router),
        deterministicFaviconDioOverride(),
        defaultImageCacheManagerProvider.overrideWithValue(TestImageCache({})),
      ],
      child: OKToast(
        child: BooruLocalization(
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: KurumiTheme(
                data: KurumiThemeData.fromMaterial(Theme.of(context)),
                child: LegacyMaterialTestScope(child: child!),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

class _Launcher extends ConsumerWidget {
  const _Launcher({
    required this.entry,
    required this.post,
    this.multi = false,
  });
  final String entry;
  final Post post;
  final bool multi;
  static BookmarkGroupSelectionTarget? result;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final button = ElevatedButton(
      onPressed: () async {
        if (entry == 'dialog') {
          await showBookmarkGroupPicker(
            context,
            config: _config.auth,
            post: post,
          );
        } else if (entry.startsWith('legacy')) {
          await showBookmarkMultiSelectionActions(
            context,
            ref: ref,
            bookmarks: ref.read(bookmarkProvider).requireValue.items,
          );
        } else {
          result = await showBookmarkGroupSelectionDialog(
            context,
            operation: entry == 'bulk remove'
                ? BookmarkMultiSelectionOperation.remove
                : BookmarkMultiSelectionOperation.add,
            posts: [
              post,
              if (multi) _bookmark.copyWith(id: 2, postId: () => 43).toPost(),
            ],
            config: _config.auth,
          );
        }
      },
      child: const Text('Open picker'),
    );
    return Scaffold(
      body: Center(
        child: entry == 'context'
            ? KurumiContextMenu(
                child: button,
                menuItemsBuilder: (_) => [
                  KurumiContextMenuTile(title: 'Normal', onTap: () {}),
                  KurumiContextMenuTile(title: 'Other', onTap: () {}),
                  BookmarkContextMenuSection(post: post, config: _config.auth),
                ],
              )
            : entry == 'anchored'
            ? BookmarkGroupPickerAnchor(
                request: PostBookmarkPickerRequest(
                  config: _config.auth,
                  post: post,
                ),
                builder: (context, show) => ElevatedButton(
                  onPressed: show,
                  child: const Text('Open picker'),
                ),
              )
            : button,
      ),
    );
  }
}

class _Library extends BookmarkLibraryNotifier {
  _Library(this.library);
  BookmarkLibraryState library;
  var failMoves = false;
  var failDuplicates = false;
  final toggles = <BookmarkTarget>[];
  final legacyGroups = <String>[];
  final moves = <({Set<String> groupIds, String? destination})>[];
  @override
  FutureOr<BookmarkLibraryState> build() => library;
  void publish({List<BookmarkGroup>? groups}) {
    library = _state(
      bookmarks: library.items,
      groups: groups ?? library.groups,
    );
    state = AsyncData(library);
  }

  @override
  Future<BookmarkGroup> createGroup(
    String name, {
    String? folderId,
    String? parentGroupId,
  }) async {
    final group = _group(
      'new-${library.groups.length}',
      name,
    ).copyWith(parentGroupId: parentGroupId);
    publish(groups: [...library.groups, group]);
    return group;
  }

  @override
  Future<void> renameGroup(String id, String name) async {
    publish(
      groups: [
        for (final group in library.groups)
          group.id == id ? group.copyWith(name: name) : group,
      ],
    );
  }

  @override
  Future<List<BookmarkGroup>> duplicateGroups(
    Map<String, String> names, {
    required List<BookmarkGroup> expectedGroups,
  }) async {
    if (failDuplicates) throw StateError('Duplicate rejected');
    final copies = [
      for (final group in expectedGroups)
        BookmarkGroup(
          id: _id('copy-${group.id}'),
          name: names[group.id]!,
          bookmarkIds: group.bookmarkIds,
          parentGroupId: group.parentGroupId,
          position: group.position,
        ),
    ];
    publish(groups: [...library.groups, ...copies]);
    return copies;
  }

  @override
  Future<void> moveGroups(
    Set<String> groupIds, {
    required String? parentGroupId,
  }) async {
    if (failMoves) throw StateError('Move rejected');
    moves.add((
      groupIds: Set.of(groupIds),
      destination: parentGroupId,
    ));
    publish(
      groups: [
        for (final g in library.groups)
          groupIds.contains(g.id)
              ? g.copyWith(
                  parentGroupId: parentGroupId,
                  home: parentGroupId == null,
                )
              : g,
      ],
    );
  }

  @override
  Future<void> addExistingBookmarksToGroup(
    Iterable<PostBookmark> bookmarks,
    String groupId, {
    void Function()? onSuccess,
    void Function()? onError,
  }) async {
    legacyGroups.add(groupId);
  }

  @override
  Future<void> removeFromGroup(
    Iterable<PostBookmark> bookmarks,
    String groupId, {
    void Function(BookmarkGroupRemovalResult)? onRemoved,
    void Function()? onSuccess,
    void Function()? onError,
  }) async {
    legacyGroups.add(groupId);
  }

  @override
  Future<({BookmarkGroup group, int addedCount})> createGroupWithPosts(
    String name,
    BooruConfigAuth config,
    Iterable<Post> posts, {
    String? folderId,
    String? parentGroupId,
    List<CollectionBookmark> pools = const [],
    RelatedPostsOrder? initialRelatedOrder,
  }) async {
    final group = await createGroup(
      name,
      parentGroupId: parentGroupId,
    );
    return (group: group, addedCount: posts.length);
  }

  @override
  Future<BookmarkToggleOutcome> togglePostTarget(
    BooruConfigAuth config,
    Post post, {
    BookmarkTarget target = const BookmarkTarget.defaultGroup(),
    void Function(BookmarkGroupRemovalResult)? onRemoved,
  }) async {
    toggles.add(target);
    return BookmarkToggleOutcome.added;
  }
}

class _MemoryMiscDataStore implements MiscDataStore {
  final _values = <String, String>{};
  @override
  String? get(String key) => _values[key];
  @override
  Future<void> put(String key, String value) async => _values[key] = value;
}

String _id(String name) => const Uuid().v5(Namespace.url.value, name);
