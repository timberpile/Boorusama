import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:boorusama/core/backups/mitemite/protocol.dart';
import 'package:boorusama/core/backups/mitemite/providers.dart';
import 'package:boorusama/core/backups/mitemite/seen_state.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_details_page.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_group_browser_page.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/services/bookmark_seen_projection.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_scroll_view.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_search_bar.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_seen_filter.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/posts/listing/src/widgets/default_image_grid_item.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import 'support/app_flow_finders.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const _root = '11111111-1111-4111-8111-111111111111';
const _publisher = '22222222-2222-4222-8222-222222222222';
const _child = '44444444-4444-4444-8444-444444444444';
const _local = '66666666-6666-4666-8666-666666666666';
const _childSource = '55555555-5555-4555-8555-555555555555';
const _source = '33333333-3333-4333-8333-333333333333';
const _evidenceDirectory = String.fromEnvironment(
  'BOOKMARK_READ_FILTER_EVIDENCE',
);

class _Library extends BookmarkLibraryNotifier {
  final initial = Completer<BookmarkLibraryState>();

  @override
  Future<BookmarkLibraryState> build() => initial.future;

  void publish(BookmarkLibraryState library) => state = AsyncData(library);

  BookmarkLibraryState get snapshot => state.requireValue;
}

void main() {
  if (_evidenceDirectory.isNotEmpty) {
    setUpAll(() async {
      final roboto = FontLoader('Roboto');
      for (final weight in ['Regular', 'Medium', 'Bold']) {
        roboto.addFont(
          File(
            '.fvm/flutter_sdk/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
          ).readAsBytes().then(ByteData.sublistView),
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
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
      }
    });
  }
  for (final subtree in [false, true]) {
    testWidgets(
      'received read selector survives empty results, subtree=$subtree',
      (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final backend = FakeBooruBackend();
        final library = _Library();
        var syncServiceRequests = 0;
        final harness = await HeadlessAppHarness.mount(
          tester,
          booruBackend: backend,
          phone: TestPhone.smallPortrait,
          additionalOverrides: [
            bookmarkProvider.overrideWith(() => library),
            // The browser watches presentation metadata such as aliases.
            currentMiteMiteServiceProvider.overrideWithValue(null),
            miteMiteServiceProvider.overrideWith((_) {
              syncServiceRequests++;
              throw StateError(
                'Browsing and filtering must not start MiteMite',
              );
            }),
          ],
        );
        await harness.pumpUntilFound(tester, postTile(101));
        final browseRequests = backend.requests.length;
        final evidenceKey = GlobalKey();
        Navigator.of(tester.element(postTile(101))).push(
          MaterialPageRoute<void>(
            builder: (_) => RepaintBoundary(
              key: evidenceKey,
              child: const BookmarkGroupBrowserPage(groupId: _root),
            ),
          ),
        );
        final page = find.byType(BookmarkGroupBrowserPage);
        final timeline = find.byType(BookmarkScrollView);
        final selector = find.byType(BookmarkSeenFilterButton);
        await harness.pumpUntilFound(tester, page);
        await harness.settle(tester);
        expect(timeline, findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        final post = TestPost(
          id: 101,
          origin: postOriginFromConfig(backend.config),
        );
        final date = DateTime.utc(2026);
        final bookmark = PostBookmark.fromSnapshot(
          id: 1,
          createdAt: date,
          updatedAt: date,
          snapshot: StoredPostSnapshot(
            origin: post.origin.toSnapshot(),
            common: const {},
            custom: const {},
            codecVersion: 1,
          ),
          post: post,
          postId: post.id,
        );
        final remainingPost = TestPost(id: 102, origin: post.origin);
        final remainingBookmark = bookmark.copyWith(
          id: 2,
          post: remainingPost,
        );
        final collection = SyncCollectionId(
          publisher: _publisher,
          kind: 'bookmarks',
          source: _source,
        );
        final member = syncBookmarkMemberKey(bookmark);
        BookmarkLibraryState snapshot(
          int revision, {
          bool empty = false,
          bool seen = false,
          bool available = true,
          bool received = true,
          bool includeChild = true,
          bool retainLocally = false,
          bool includeRemaining = false,
        }) {
          final reading = SyncGroupSeenState.empty(collection).applyMembership(
            revision: revision,
            members: {
              if (!empty) member,
              if (includeRemaining) syncBookmarkMemberKey(remainingBookmark),
            },
          );
          final digest = 'a' * 64;
          return BookmarkLibraryState(
            bookmarks: [
              if (!empty || retainLocally) bookmark,
              if (includeRemaining) remainingBookmark,
            ],
            groups: [
              BookmarkGroup(
                id: _root,
                name: 'Received bookmarks',
                bookmarkIds: {
                  if (!empty) bookmark.id,
                  if (includeRemaining) remainingBookmark.id,
                },
                addedAt: {if (!empty) bookmark.id: date},
              ),
              if (subtree && includeChild)
                BookmarkGroup(
                  id: _child,
                  name: 'Received child',
                  bookmarkIds: const {},
                  parentGroupId: _root,
                ),
              if (!empty || retainLocally)
                BookmarkGroup(
                  id: _local,
                  name: 'Local copy',
                  bookmarkIds: {bookmark.id},
                ),
            ],
            revision: revision,
            mirrors: BookmarkMirrorState(
              epoch: revision,
              owners: {
                if (received)
                  _root: BookmarkMirrorOwner(
                    publisher: _publisher,
                    source: _source,
                    revision: revision,
                    payloadDigest: digest,
                    groupDigest: digest,
                    reading: !available
                        ? const {}
                        : (seen ? reading.markSeen({member}) : reading)
                              .toJson(),
                  ),
                if (received && subtree && includeChild)
                  _child: BookmarkMirrorOwner(
                    publisher: _publisher,
                    source: _childSource,
                    parentSource: _source,
                    revision: revision,
                    payloadDigest: digest,
                    groupDigest: digest,
                    reading: SyncGroupSeenState.empty(
                      SyncCollectionId(
                        publisher: _publisher,
                        kind: 'bookmarks',
                        source: _childSource,
                      ),
                    ).applyMembership(revision: revision, members: {}).toJson(),
                  ),
              },
            ),
          );
        }

        library.initial.complete(snapshot(1, empty: true));
        await harness.settle(tester);
        if (subtree) {
          await tester.tap(find.byKey(const Key('bookmark-group-view-mode')));
          await harness.settle(tester);
        }
        expect(selector.hitTestable(), findsOneWidget);
        expect(
          tester.widget<BookmarkScrollView>(timeline).view,
          subtree ? BookmarkView.subtree(_root) : BookmarkView.group(_root),
        );
        expect(find.byType(NoDataBox), findsOneWidget);

        final unseen = snapshot(2);
        library.publish(unseen);
        await harness.settle(tester);
        expect(selector.hitTestable(), findsOneWidget);
        expect(
          tester.widget<BookmarkSeenFilterButton>(selector).value,
          BookmarkSeenFilter.all,
        );
        expect(find.byType(BookmarkSeenIndicator), findsOneWidget);

        final translations = tester.element(selector).t.mitemite;
        Future<void> select(String label) async {
          await tester.ensureVisible(selector);
          await harness.settle(tester);
          await tester.tap(selector.hitTestable());
          await harness.settle(tester);
          final option = find.descendant(
            of: find.byType(KurumiPopupMenuItem),
            matching: find.text(label),
          );
          expect(option.hitTestable(), findsOneWidget);
          await tester.tap(option);
          await harness.settle(tester);
        }

        await select(translations.seen);
        expect(find.byType(NoDataBox), findsOneWidget);
        expect(
          tester.widget<BookmarkSeenFilterButton>(selector).value,
          BookmarkSeenFilter.seen,
        );
        expect(library.snapshot, same(unseen));

        final emptyMessage = find.text(
          tester.element(selector).t.generic.errors.no_data,
        );
        await tester.drag(find.byType(NoDataBox), const Offset(0, -180));
        await harness.settle(tester);
        expect(emptyMessage.hitTestable(), findsOneWidget);
        await tester.drag(find.byType(NoDataBox), const Offset(0, 180));
        await harness.settle(tester);
        expect(selector.hitTestable(), findsOneWidget);

        final seen = snapshot(3, seen: true);
        library.publish(seen);
        await harness.settle(tester);
        expect(
          tester.widget<BookmarkSeenFilterButton>(selector).value,
          BookmarkSeenFilter.seen,
        );
        expect(find.byType(BookmarkSeenIndicator), findsOneWidget);
        final searchField = find.descendant(
          of: find.byType(BookmarkSearchBar),
          matching: find.byType(TextField),
        );
        await tester.tap(searchField);
        await harness.settle(tester);
        expect(harness.keyboard.isShown, isTrue);
        await tester.enterText(searchField, 'absent_fixture_tag');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await harness.settle(tester);
        expect(harness.keyboard.isShown, isFalse);
        expect(find.byType(NoDataBox), findsOneWidget);
        expect(
          tester.widget<BookmarkSeenFilterButton>(selector).value,
          BookmarkSeenFilter.seen,
        );
        await tester.tap(
          find.byTooltip(
            tester.element(searchField).t.search.remove_all_selected,
          ),
        );
        await harness.settle(tester);
        expect(find.byType(BookmarkSeenIndicator), findsOneWidget);
        await select(translations.seen_filter_all);
        expect(selector.hitTestable(), findsOneWidget);
        await select(translations.unseen);
        expect(find.byType(NoDataBox), findsOneWidget);
        expect(library.snapshot, same(seen));
        await select(translations.seen_filter_all);

        library.publish(snapshot(4, available: false));
        await harness.settle(tester);
        expect(selector, findsNothing);
        expect(find.byType(BookmarkSeenIndicator), findsNothing);
        expect(find.byType(NoDataBox), findsNothing);

        final item = find.descendant(
          of: timeline,
          matching: find.byType(DefaultImageGridItem<Post>),
        );
        expect(item.hitTestable(), findsOneWidget);
        library.publish(snapshot(5, includeRemaining: true));
        await harness.settle(tester);
        expect(item, findsNWidgets(2));
        library.publish(
          snapshot(6, empty: true, retainLocally: true, includeRemaining: true),
        );
        await tester.pump();
        expect(item.hitTestable(), findsOneWidget);
        expect(
          find.descendant(of: timeline, matching: postTile(remainingPost.id)),
          findsOneWidget,
        );
        await harness.settle(tester);
        final previousTap = tester
            .widget<DefaultImageGridItem<Post>>(item)
            .onTap!;
        final empty = snapshot(
          7,
          empty: true,
          includeChild: false,
          retainLocally: true,
        );
        library.publish(empty);
        await tester.pump();
        expect(item, findsNothing, reason: 'First frame after the commit');
        expect(selector.hitTestable(), findsOneWidget);
        expect(library.snapshot.localBookmarkIds, contains(bookmark.id));
        previousTap();
        await tester.pump();
        expect(find.byType(BookmarkDetailsPage), findsNothing);
        await harness.settle(tester);
        expect(
          tester.widget<BookmarkSeenFilterButton>(selector).value,
          BookmarkSeenFilter.all,
        );
        expect(find.byType(NoDataBox), findsOneWidget);
        expect(
          tester.widget<BookmarkScrollView>(timeline).view,
          subtree ? BookmarkView.subtree(_root) : BookmarkView.group(_root),
        );
        await select(translations.unseen);
        expect(find.byType(NoDataBox), findsOneWidget);
        if (_evidenceDirectory.isNotEmpty) {
          final boundary =
              evidenceKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            try {
              final png = (await image.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              File(
                '$_evidenceDirectory/received-read-filter-${subtree ? 'subtree' : 'direct'}-empty.png',
              ).writeAsBytesSync(png.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          });
        }

        await select(translations.seen_filter_all);
        await harness.pumpUntilFound(tester, selector.hitTestable());
        expect(
          tester.widget<BookmarkSeenFilterButton>(selector).value,
          BookmarkSeenFilter.all,
        );
        expect(find.byType(NoDataBox), findsOneWidget);
        expect(library.snapshot, same(empty));
        library.publish(snapshot(8, empty: true, received: false));
        await harness.settle(tester);
        expect(selector, findsNothing);
        expect(find.byType(BookmarkSeenIndicator), findsNothing);
        expect(find.byType(NoDataBox), findsNothing);
        expect(timeline, findsNothing);
        await tester.tap(find.byType(BackButton));
        await harness.settle(tester);
        expect(page, findsOneWidget);
        final groupCard = find.byKey(const ValueKey(('bookmark-card', _root)));
        expect(groupCard.hitTestable(), findsOneWidget);
        await tester.tap(groupCard);
        await harness.settle(tester);
        expect(find.byType(BackButton).hitTestable(), findsOneWidget);
        expect(timeline, findsNothing);
        expect(backend.requests, hasLength(browseRequests));
        expect(syncServiceRequests, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
