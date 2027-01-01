import 'package:boorusama/core/bookmarks/src/types/bookmark.dart' show Bookmark;
import 'package:boorusama/boorus/pixiv/works/bookmark_targets.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_group.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_record_fields.dart';
import 'package:boorusama/boorus/pixiv/posts/types.dart';
import 'package:boorusama/boorus/pixiv/works/bookmark_actions.dart';
import 'package:boorusama/boorus/pixiv/works/work_presentation.dart';
import 'package:boorusama/core/bookmarks/providers.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_button_state_provider.dart';
import 'package:boorusama/core/bookmarks/src/widgets/scoped_bookmark_button.dart';
import 'package:boorusama/core/bookmarks/src/types/content_group_bookmark.dart';
import 'package:boorusama/core/bookmarks/src/types/post_bookmark.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_picker.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_group_name_dialog.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/groups/group_capability.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'work_bookmark_widget_fixture.dart';

void main() {
  testWidgets('an unregistered site still allows a local Work bookmark', (
    tester,
  ) async {
    final fixture = await mountWorkBookmarks(
      tester,
      site: 'https://www.pixiv.net.invalid',
    );
    await tester.tap(find.byTooltip('Entire Work'));
    await tester.pumpAndSettle();
    await saveBookmark(tester, fixture);
    final state = fixture.container.read(bookmarkProvider).requireValue;
    expect(state.records.single, isA<ContentGroupBookmark>());
    expect(state.items, isEmpty);
  });

  testWidgets('Page choice and marker both ignore excluded Favorites groups', (
    tester,
  ) async {
    final ignored = StateProvider<Set<String>>((_) => const {});
    final fixture = await mountWorkBookmarks(
      tester,
      overrides: [
        ignoredFavoritesBookmarkGroupsProvider.overrideWith(
          (ref) => ref.watch(ignored),
        ),
      ],
    );
    await tester.longPress(find.byTooltip('Entire Work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Current Page'));
    await tester.pumpAndSettle();
    await saveBookmark(tester, fixture);
    final marker = find.byKey(const ValueKey('pixiv-bookmark-page-marker'));
    expect(marker, findsOneWidget);
    fixture.container.read(ignored.notifier).state = {fixture.destinationId};
    await tester.pumpAndSettle();
    expect(marker, findsNothing);
    await tester.longPress(find.byTooltip('Entire Work'));
    await tester.pumpAndSettle();
    expect(_choiceIcon(tester, 'pixiv-bookmark-page-choice').fill, 0);
    expect(
      fixture.container.read(bookmarkProvider).requireValue.records,
      hasLength(1),
    );
  });

  for (final (whole, direct) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets(
      'received collection Work=$whole direct=$direct follows local save, removal and Undo',
      (tester) async {
        final fixture = await mountWorkBookmarks(tester, directTargets: direct);
        final repo = fixture.repository;
        const received = '11111111-1111-4111-8111-111111111111';
        final at = DateTime.utc(2026);
        final data = fixture.data.value!;
        Bookmark draft() => switch (whole) {
          true => PixivWorkBookmarkTarget(
            access: fixture.access,
            summary: data.summary,
            details: data.details,
          ).draft(currentAccess: fixture.access, at: at),
          false => PixivPageBookmarkTarget(
            access: fixture.access,
            post: data.page!,
          ).draft(currentAccess: fixture.access, at: at),
        };
        await workBookmarkIO(tester, () async {
          final id = (await repo.reserveIds(1)).single;
          final group = BookmarkGroup(
            id: received,
            name: 'Received',
            bookmarkIds: {id},
            addedAt: {id: at},
          );
          final before = await repo.readMirrorState();
          await repo.commitMirrorOrganization(
            expected: before,
            next: BookmarkMirrorState(
              epoch: before.epoch + 1,
              owners: {
                received: BookmarkMirrorOwner(
                  publisher: '22222222-2222-4222-8222-222222222222',
                  source: '33333333-3333-4333-8333-333333333333',
                  revision: 1,
                  payloadDigest: 'a' * 64,
                  groupDigest: bookmarkMirrorGroupDigest(group),
                ),
              },
            ),
            records: [bookmarkWithId(draft(), id)],
            groups: [group],
          );
          await fixture.container.read(bookmarkProvider.notifier).refresh();
        });
        await tester.pumpAndSettle();
        final marker = find.byKey(const ValueKey('pixiv-bookmark-page-marker'));
        void check(bool saved) {
          if (direct) {
            final icons = tester.widgetList<ScopedBookmarkIcon>(
              find.byType(ScopedBookmarkIcon),
            );
            expect(
              icons
                  .singleWhere((i) => i.scope == BookmarkTargetScope.group)
                  .saved,
              whole && saved,
            );
            expect(
              icons
                  .singleWhere((i) => i.scope == BookmarkTargetScope.member)
                  .saved,
              !whole && saved,
            );
          } else {
            expect(_mainIcon(tester).fill, whole && saved ? 1 : 0);
            expect(marker, !whole && saved ? findsOneWidget : findsNothing);
          }
        }

        for (final saved in [false, true]) {
          check(saved);
          if (direct) {
            await tester.tap(
              find.byTooltip(
                whole ? 'Bookmark: Entire Work' : 'Bookmark: Current Page',
              ),
            );
          } else {
            await tester.longPress(find.byTooltip('Entire Work'));
            await tester.pumpAndSettle();
            expect(
              _choiceIcon(tester, 'pixiv-bookmark-work-choice').fill,
              whole && saved ? 1 : 0,
            );
            expect(
              _choiceIcon(tester, 'pixiv-bookmark-page-choice').fill,
              !whole && saved ? 1 : 0,
            );
            await tester.tap(
              find.text(whole ? 'Entire Work' : 'Current Page').last,
            );
          }
          await tester.pumpAndSettle();
          expect(find.text('Received'), findsNothing);
          await saveBookmark(tester, fixture, keepUndo: saved);
        }
        check(false);
        await commitBookmarkInteraction(
          tester,
          fixture,
          () => tester.tap(find.text('Undo')),
        );
        check(true);
        final library = fixture.container.read(bookmarkProvider).requireValue;
        expect(library.membershipsForId(library.records.single.id), {
          received,
          fixture.destinationId,
        });
        expect(library.items, hasLength(whole ? 0 : 1));
      },
    );
  }

  for (final narrow in [false, true]) {
    testWidgets(
      'direct viewer buttons save and remove independent Page and Work targets, narrow=$narrow',
      (tester) async {
        final fixture = await mountWorkBookmarks(
          tester,
          narrow: narrow,
          directTargets: true,
        );
        expect(
          find.byType(ScopedBookmarkButton).hitTestable(),
          findsNWidgets(2),
        );
        await tester.tap(find.byTooltip('Bookmark: Current Page'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<BookmarkGroupPicker>(find.byType(BookmarkGroupPicker))
              .request,
          isA<PostBookmarkPickerRequest>(),
        );
        await saveBookmark(tester, fixture);
        expect(
          fixture.container.read(bookmarkProvider).requireValue.records.single,
          isA<PostBookmark>(),
        );
        ScopedBookmarkIcon icon(BookmarkTargetScope scope) => tester
            .widgetList<ScopedBookmarkIcon>(find.byType(ScopedBookmarkIcon))
            .singleWhere((w) => w.scope == scope);
        expect(icon(BookmarkTargetScope.member).saved, isTrue);
        expect(icon(BookmarkTargetScope.group).saved, isFalse);
        await tester.tap(find.byTooltip('Bookmark: Entire Work'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<BookmarkGroupPicker>(find.byType(BookmarkGroupPicker))
              .request,
          isA<ContentGroupBookmarkPickerRequest>(),
        );
        await saveBookmark(tester, fixture);
        expect(
          fixture.container.read(bookmarkProvider).requireValue.records,
          hasLength(2),
        );
        expect(icon(BookmarkTargetScope.member).saved, isTrue);
        expect(icon(BookmarkTargetScope.group).saved, isTrue);
        await tester.tap(find.byTooltip('Bookmark: Current Page'));
        await tester.pumpAndSettle();
        await saveBookmark(tester, fixture, keepUndo: true);
        expect(
          fixture.container
              .read(bookmarkProvider)
              .requireValue
              .records
              .whereType<PostBookmark>(),
          isEmpty,
        );
        expect(icon(BookmarkTargetScope.member).saved, isFalse);
        expect(icon(BookmarkTargetScope.group).saved, isTrue);
        await commitBookmarkInteraction(
          tester,
          fixture,
          () => tester.tap(find.text('Undo')),
        );
        expect(icon(BookmarkTargetScope.member).saved, isTrue);
        expect(icon(BookmarkTargetScope.group).saved, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'confirming one Page leaves only the Work action and preserves a saved Page, narrow=$narrow',
      (tester) async {
        final fixture = await mountWorkBookmarks(
          tester,
          narrow: narrow,
          directTargets: true,
        );
        fixture.data.value = bookmarkData(
          fixture.access,
          pageCount: null,
          page: 0,
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(ScopedBookmarkButton).hitTestable(),
          findsNWidgets(2),
        );
        await tester.tap(find.byTooltip('Bookmark: Current Page'));
        await tester.pumpAndSettle();
        await saveBookmark(tester, fixture);
        final container = ProviderScope.containerOf(
          tester.element(find.byTooltip('Bookmark: Entire Work')),
          listen: false,
        );
        final page =
            container.read(bookmarkProvider).requireValue.records.single
                as PostBookmark;
        final single = bookmarkData(fixture.access, pageCount: 1, page: 0);
        for (final data in [
          GroupBookmarkPresentationData(
            access: fixture.access,
            summary: single.summary,
          ),
          single,
        ]) {
          fixture.data.value = data;
          await tester.pumpAndSettle();
          expect(find.byTooltip('Bookmark: Current Page'), findsNothing);
          final icon = tester.widget<ScopedBookmarkIcon>(
            find.byType(ScopedBookmarkIcon),
          );
          expect(icon.scope, BookmarkTargetScope.group);
          expect(icon.saved, isFalse);
        }
        await tester.tap(find.byTooltip('Bookmark: Entire Work'));
        await tester.pumpAndSettle();
        await saveBookmark(tester, fixture);
        final library = container.read(bookmarkProvider).requireValue;
        expect(library.records.whereType<PostBookmark>().single, page);
        final work = library.records.whereType<ContentGroupBookmark>().single;
        expect(work.reference, single.summary.reference);
        expect(library.membershipsForId(work.id), {fixture.destinationId});
        expect(library.membershipsForId(page.id), {fixture.destinationId});
        expect(
          tester
              .widget<ScopedBookmarkIcon>(find.byType(ScopedBookmarkIcon))
              .saved,
          isTrue,
        );
      },
    );
    testWidgets(
      'revoked access cannot save an open direct Page picker, narrow=$narrow',
      (tester) async {
        final fixture = await mountWorkBookmarks(
          tester,
          narrow: narrow,
          directTargets: true,
        );
        await tester.tap(find.byTooltip('Bookmark: Current Page'));
        await tester.pumpAndSettle();
        fixture.container.read(fixture.current.notifier).state = null;
        await tester.pumpAndSettle();
        final row = find.byKey(
          ValueKey(('bookmark-picker-group', fixture.destinationId)),
        );
        if (row.evaluate().isNotEmpty) await tester.tap(row);
        await tester.pumpAndSettle();
        expect(
          fixture.container.read(bookmarkProvider).requireValue.records,
          isEmpty,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final narrow in [false, true]) {
    for (final choosePage in [false, true]) {
      testWidgets(
        'production choice to durable picker, Page=$choosePage, narrow=$narrow',
        (tester) async {
          final fixture = await mountWorkBookmarks(tester, narrow: narrow);
          final captured = fixture.data.value!.page;
          await tester.longPress(find.byTooltip('Entire Work'));
          await tester.pumpAndSettle();
          // Real route coverage must retain the owner awaiting this dialog.
          expect(find.byType(PixivWorkBookmarkButton), findsOneWidget);
          expect(find.text('Page fallback'), findsNothing);
          expect(find.byType(KurumiDropdownIcon), findsOneWidget);
          fixture.data.value = bookmarkData(fixture.access, page: 0);
          await tester.pump();
          await tester.tap(
            find.text(choosePage ? 'Current Page' : 'Entire Work'),
          );
          await tester.pumpAndSettle();
          final request = tester
              .widget<BookmarkGroupPicker>(
                find.byType(BookmarkGroupPicker),
              )
              .request;
          if (choosePage) {
            expect((request as PostBookmarkPickerRequest).post, same(captured));
          } else {
            final draft = (request as ContentGroupBookmarkPickerRequest).draft;
            expect(draft.id, 0);
            expect(draft.reference.sourceKey, 'work:120');
            expect(draft.snapshot.details, isNotNull);
          }
          await saveBookmark(tester, fixture);
          final records = (await tester.runAsync(fixture.repository.readAll))!;
          expect(records, hasLength(1));
          final groups = (await tester.runAsync(fixture.groups.getGroups))!;
          expect(
            groups
                .singleWhere((g) => g.id == fixture.destinationId)
                .bookmarkIds,
            {records.single.id},
          );
          if (choosePage) {
            expect(records.single, isA<PostBookmark>());
            final post = (records.single as PostBookmark).post;
            expect(post.illustId, 120);
            expect(post.pageIndex, 2);
          } else {
            expect(records.single, isA<ContentGroupBookmark>());
          }
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('direct tap saves only the Work, narrow=$narrow', (
      tester,
    ) async {
      final fixture = await mountWorkBookmarks(tester, narrow: narrow);
      await tester.tap(find.byTooltip('Entire Work'));
      await tester.pumpAndSettle();
      await saveBookmark(tester, fixture);
      final state = fixture.container.read(bookmarkProvider).requireValue;
      expect(state.records.single, isA<ContentGroupBookmark>());
      expect(state.items, isEmpty);
    });

    testWidgets(
      'new Group handoff retains Work with keyboard, narrow=$narrow',
      (
        tester,
      ) async {
        final fixture = await mountWorkBookmarks(tester, narrow: narrow);
        await tester.tap(find.byTooltip('Entire Work'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('bookmark-picker-create-group')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BookmarkGroupNameDialog), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'Whole artworks');
        tester.view.viewInsets = const FakeViewPadding(bottom: 180);
        await tester.pumpAndSettle();
        await commitBookmarkInteraction(
          tester,
          fixture,
          () => tester.tap(find.text('Save')),
        );
        final state = fixture.container.read(bookmarkProvider).requireValue;
        expect(state.records.single, isA<ContentGroupBookmark>());
        expect(state.items, isEmpty);
        expect(
          state.groups
              .singleWhere((g) => g.name == 'Whole artworks')
              .bookmarkIds,
          {state.records.single.id},
        );
      },
    );
  }

  testWidgets(
    'historical Page-only single Work keeps its marker without implying Work membership',
    (tester) async {
      final fixture = await mountWorkBookmarks(tester);
      fixture.data.value = bookmarkData(fixture.access, page: 0);
      await tester.pumpAndSettle();
      await tester.longPress(find.byTooltip('Entire Work'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Current Page'));
      await tester.pumpAndSettle();
      await saveBookmark(tester, fixture);
      fixture.data.value = bookmarkData(fixture.access, pageCount: 1, page: 0);
      await tester.pumpAndSettle();
      expect(_mainIcon(tester).fill, 0);
      expect(
        find.byKey(const ValueKey('pixiv-bookmark-page-marker')),
        findsOneWidget,
      );
      expect(find.byType(KurumiDropdownIcon), findsNothing);
    },
  );

  testWidgets('confirmed single Page has only the direct Work action', (
    tester,
  ) async {
    final fixture = await mountWorkBookmarks(tester);
    fixture.data.value = bookmarkData(fixture.access, pageCount: 1, page: 0);
    await tester.pumpAndSettle();
    expect(find.byType(KurumiDropdownIcon), findsNothing);
    expect(
      tester
          .widget<KurumiActionIconButton>(
            find.byType(KurumiActionIconButton),
          )
          .onLongPress,
      isNull,
    );
    await tester.tap(find.byTooltip('Entire Work'));
    await tester.pumpAndSettle();
    await saveBookmark(tester, fixture);
    expect(
      fixture.container.read(bookmarkProvider).requireValue.records.single,
      isA<ContentGroupBookmark>(),
    );
  });

  testWidgets('unknown count is not mistaken for a single Page', (
    tester,
  ) async {
    final fixture = await mountWorkBookmarks(tester);
    fixture.data.value = bookmarkData(fixture.access, pageCount: null);
    await tester.pumpAndSettle();
    expect(find.byType(KurumiDropdownIcon), findsOneWidget);
    await tester.longPress(find.byTooltip('Entire Work'));
    await tester.pumpAndSettle();
    expect(find.text('Current Page'), findsOneWidget);
  });

  testWidgets('summary-only or foreign Page is not an actionable choice', (
    tester,
  ) async {
    final fixture = await mountWorkBookmarks(tester);
    for (final foreign in [false, true]) {
      final data = bookmarkData(fixture.access, page: null);
      fixture.data.value = GroupBookmarkPresentationData(
        access: data.access,
        summary: data.summary,
        details: data.details,
        page: foreign ? bookmarkData(fixture.access, id: 121).page : null,
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.byTooltip('Entire Work'));
      await tester.pumpAndSettle();
      expect(find.text('Current Page'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  for (final workSaved in [false, true]) {
    for (final pageSaved in [false, true]) {
      testWidgets('independent states: Work=$workSaved, Page=$pageSaved', (
        tester,
      ) async {
        final fixture = await mountWorkBookmarks(tester);
        if (workSaved) {
          await tester.tap(find.byTooltip('Entire Work'));
          await tester.pumpAndSettle();
          await saveBookmark(tester, fixture);
        }
        if (pageSaved) {
          await tester.longPress(find.byTooltip('Entire Work'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Current Page'));
          await tester.pumpAndSettle();
          await saveBookmark(tester, fixture);
        }
        final before = _mainIcon(tester);
        expect(before.fill, workSaved ? 1 : 0);
        expect(
          find.byKey(const ValueKey('pixiv-bookmark-page-marker')),
          pageSaved ? findsOneWidget : findsNothing,
        );
        fixture.data.value = bookmarkData(fixture.access, page: 0);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pixiv-bookmark-page-marker')),
          findsNothing,
        );
        expect(_mainIcon(tester).fill, workSaved ? 1 : 0);
        fixture.data.value = bookmarkData(fixture.access);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pixiv-bookmark-page-marker')),
          pageSaved ? findsOneWidget : findsNothing,
        );
        await tester.longPress(find.byTooltip('Entire Work'));
        await tester.pumpAndSettle();
        expect(_mainIcon(tester).fill, before.fill);
        expect(_mainIcon(tester).color, before.color);
        expect(
          _choiceIcon(tester, 'pixiv-bookmark-work-choice').fill,
          workSaved ? 1 : 0,
        );
        expect(
          _choiceIcon(tester, 'pixiv-bookmark-page-choice').fill,
          pageSaved ? 1 : 0,
        );
        expect(find.byType(KurumiDropdownIcon), findsOneWidget);
        expect(
          fixture.container.read(bookmarkProvider).requireValue.records.length,
          (workSaved ? 1 : 0) + (pageSaved ? 1 : 0),
        );
      });
    }
  }

  for (final nextSaved in [false, true]) {
    testWidgets('inactive neighbor keeps Work identity, saved=$nextSaved', (
      tester,
    ) async {
      final fixture = await mountWorkBookmarks(tester);
      await tester.tap(find.byTooltip('Entire Work'));
      await tester.pumpAndSettle();
      await saveBookmark(tester, fixture);
      if (nextSaved) {
        fixture.data.value = bookmarkData(fixture.access, id: 121);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Entire Work'));
        await tester.pumpAndSettle();
        await saveBookmark(tester, fixture);
      }
      for (final id in [120, 121, 120, 121]) {
        fixture.active.value = false;
        fixture.data.value = bookmarkData(fixture.access, id: id);
        await tester.pump();
        expect(find.text('Page fallback'), findsNothing);
        expect(_mainIcon(tester).fill, id == 120 || nextSaved ? 1 : 0);
        final preview = _mainIcon(tester);
        fixture.active.value = true;
        await tester.pump();
        expect(_mainIcon(tester).fill, preview.fill);
        expect(_mainIcon(tester).color, preview.color);
      }
    });
  }

  for (final invalidate in [
    'dismiss',
    'work',
    'access',
    'profile',
    'unmount',
  ]) {
    testWidgets('choice rejects $invalidate without writing', (tester) async {
      final fixture = await mountWorkBookmarks(tester);
      await tester.longPress(find.byTooltip('Entire Work'));
      await tester.pumpAndSettle();
      switch (invalidate) {
        case 'dismiss':
          await tester.binding.handlePopRoute();
        case 'work':
          fixture.data.value = bookmarkData(fixture.access, id: 121);
        case 'access':
          fixture.container.read(fixture.current.notifier).state = null;
        case 'profile':
          fixture.container.read(booruConfigProvider.notifier).state = [];
        case 'unmount':
          fixture.data.value = null;
      }
      await tester.pumpAndSettle();
      if (invalidate != 'dismiss') {
        await tester.tap(find.text('Current Page'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(BookmarkGroupPicker), findsNothing);
      expect(await tester.runAsync(fixture.repository.readAll), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dismissed destination picker does not write', (tester) async {
    final fixture = await mountWorkBookmarks(tester);
    await tester.longPress(find.byTooltip('Entire Work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Current Page'));
    await tester.pumpAndSettle();
    expect(find.byType(BookmarkGroupPicker), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await tester.runAsync(fixture.repository.readAll), isEmpty);
  });

  testWidgets('overflow has no duplicate Work or Page bookmark actions', (
    tester,
  ) async {
    final fixture = await mountWorkBookmarks(tester);
    final context = tester.element(find.byType(PixivWorkBookmarkButton));
    expect(
      const PixivWorkPresentation().buildBookmarkMenuButtons(
        context,
        fixture.data.value!,
      ),
      isEmpty,
    );
  });
}

Icon _mainIcon(WidgetTester tester) => tester.widget<Icon>(
  find.descendant(
    of: find.byKey(const ValueKey('pixiv-work-bookmark-trigger')),
    matching: find.byIcon(Symbols.bookmark),
  ),
);

Icon _choiceIcon(WidgetTester tester, String key) => tester.widget<Icon>(
  find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byIcon(Symbols.bookmark),
  ),
);
