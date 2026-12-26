import 'package:boorusama/core/posts/details/types.dart';
import 'package:boorusama/core/posts/details/providers.dart';
import 'package:boorusama/core/posts/listing/src/types/post_action_snapshot.dart';
import 'package:boorusama/core/blacklists/session.dart';
import 'package:boorusama/core/blacklists/viewer_rules.dart';

import 'dart:async';
import 'dart:io';

import 'package:boorusama/core/backups/mitemite/protocol.dart';
import 'package:boorusama/core/backups/mitemite/providers.dart';
import 'package:boorusama/core/backups/mitemite/seen_state.dart';
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/blacklists/types.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_blacklist.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_list_configuration_header.dart';
import 'package:foundation/foundation.dart' show IList;
import 'package:boorusama/core/bookmarks/src/pages/bookmark_group_browser_page.dart';
import 'package:boorusama/core/bookmarks/src/pages/bookmark_details_page.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_read_access.dart';
import 'package:boorusama/core/bookmarks/src/services/bookmark_seen_projection.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/bookmarks/src/widgets/bookmark_seen_filter.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/content/content_access_provider.dart';
import 'package:boorusama/core/images/providers.dart';
import 'package:boorusama/core/posts/listing/src/widgets/blacklist_controls.dart';
import 'package:boorusama/core/posts/listing/src/widgets/timeline_count_popup.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:extended_image/src/image/raw_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../core/posts/details/progressive_image_test_utils.dart' as images;

import 'support/app_flow_finders.dart';
import 'support/blacklist_evidence.dart';
import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

const root = '11111111-1111-4111-8111-111111111111';
const publisher = '22222222-2222-4222-8222-222222222222';
const source = '33333333-3333-4333-8333-333333333333';
const child = '44444444-4444-4444-8444-444444444444';
const other = '55555555-5555-4555-8555-555555555555';

class _Configs extends BooruConfigNotifier {
  _Configs(BooruConfig config) : super(initialConfigs: [config]);
  void replace(BooruConfig other) => state = [other];
}

class Library extends BookmarkLibraryNotifier {
  Library(this.data);
  final BookmarkLibraryState data;
  @override
  Future<BookmarkLibraryState> build() async => data;
  void publish(BookmarkLibraryState next) => state = AsyncData(next);
  BookmarkLibraryState get current => state.requireValue;
}

class _Global extends GlobalBlacklistedTagsNotifier {
  @override
  FutureOr<IList<BlacklistedTag>> build() => IList([
    BlacklistedTag(
      id: 1,
      name: 'fixture_hidden',
      isActive: true,
      createdDate: DateTime.utc(2025),
      updatedDate: DateTime.utc(2025),
    ),
  ]);
}

class _Rules extends BlacklistedTagsNotifier {
  _Rules({this.distinct = false, this.hold});
  final Future<void> Function(BooruConfigFilter)? hold;
  final bool distinct;

  void setAccountRule(String tag) => state = AsyncData(_tags(tag));

  void restrict() => state = AsyncData(
    BlacklistedTagsState(
      tags: {
        ...state.requireValue.tags,
        const BlacklistedTagEntry(
          tag: 'fixture_hidden',
          source: BlacklistSource.mandatory,
        ),
      },
    ),
  );
  @override
  FutureOr<BlacklistedTagsState> build(BooruConfigFilter arg) =>
      hold?.call(arg).then((_) => _tags('fixture_hidden')) ??
      _tags(distinct ? 'red_hair' : 'fixture_hidden');

  BlacklistedTagsState _tags(String accountRule) => BlacklistedTagsState(
    tags: {
      const BlacklistedTagEntry(
        tag: 'fixture_hidden',
        source: BlacklistSource.global,
      ),
      BlacklistedTagEntry(
        tag: accountRule,
        source: BlacklistSource.booruSpecific,
      ),
    },
  );
}

const url = 'https://cdn.donmai.us/sample/offline-fixture.png';

class _Cache extends images.TestImageCache {
  _Cache() : super({url: images.lowerPng});
  @override
  FutureOr<bool> hasValidCache(String key, {Duration? maxAge}) =>
      bytes.containsKey(key);
}

void main() {
  test(
    'overlap, mandatory promotion and restart respect exact reader access',
    () async {
      final backend = FakeBooruBackend();
      final mandatory = StateProvider<bool>((_) => false);
      ProviderContainer launch() {
        final app = ProviderContainer(
          overrides: [
            booruConfigProvider.overrideWith(() => _Configs(backend.config)),
            contentEffectiveBlacklistProvider.overrideWith(
              (_, _) => const AsyncData({'one', 'two'}),
            ),
            blacklistTagEntriesProvider.overrideWith(
              (ref, _) => {
                const BlacklistedTagEntry(
                  tag: 'one',
                  source: BlacklistSource.global,
                ),
                const BlacklistedTagEntry(
                  tag: 'two',
                  source: BlacklistSource.booruSpecific,
                ),
                if (ref.watch(mandatory))
                  const BlacklistedTagEntry(
                    tag: 'one',
                    source: BlacklistSource.mandatory,
                  ),
              },
            ),
          ],
        );
        addTearDown(app.dispose);
        return app;
      }

      final app = launch();
      final key = app
          .read(contentProfileAccessProvider(backend.config.id))!
          .key;
      await app.read(blacklistTagEntriesProvider(backend.config.filter).future);
      final store = app.read(blacklistSessionProvider.notifier);
      final posts = [
        for (final id in [1, 2])
          TestPost(
            id: id,
            origin: postOriginFromConfig(backend.config),
            tags: const {'one', 'two'},
          ),
      ];
      bool visible(int i) => app
          .read(sessionPostVisibilityProvider((access: key, post: posts[i])))
          .requireValue;
      store.pause(key, ['one'], true);
      expect(visible(0), isFalse);
      store.show(key, posts.first, {'one', 'two'});
      expect(visible(0), isTrue);
      expect(visible(1), isFalse);
      expect(
        app
            .read(
              contentPostVisibilityProvider((access: key, post: posts.first)),
            )
            .requireValue,
        isFalse,
      );
      final single = PostActionSnapshot([posts.first], [backend.config]);
      final bulk = PostActionSnapshot(posts, [backend.config]);
      expect(single.canTransfer(app), isFalse);
      expect(bulk.canTransfer(app), isFalse);
      expect(launch().read(blacklistSessionProvider), isEmpty);
      store.reset();
      expect(app.read(blacklistSessionProvider), isEmpty);
      expect(visible(0), isFalse);
      store.pause(key, ['one', 'two'], true);
      expect(visible(1), isTrue);
      expect(bulk.canTransfer(app), isFalse);
      app.read(mandatory.notifier).state = true;
      await app.read(blacklistTagEntriesProvider(backend.config.filter).future);
      expect(visible(1), isFalse);
      final siblings = [
        for (final tag in ['one', 'two'])
          TestPost(
            id: tag == 'one' ? 3 : 4,
            origin: postOriginFromConfig(backend.config),
            tags: {tag},
          ),
      ];
      ViewerRules selected(Post post) => ViewerRules.read(
        app.read,
        key,
        [...siblings, posts.first],
        selected: post,
      )!;
      expect(selected(siblings.last).locked, {'one'});
      expect(selected(siblings.first).canReveal, isFalse);
      expect(selected(posts.first).canReveal, isFalse);
      expect(selected(siblings.last).canReveal, isTrue);
      store.pause(key, ['one'], true);
      expect(app.read(blacklistSessionProvider), isEmpty);
      store.pause(key, ['two'], true);
      expect(selected(siblings.last).canReveal, isFalse);
      expect(app.read(blacklistSessionProvider), isNotEmpty);
      (app.read(booruConfigProvider.notifier) as _Configs).replace(
        backend.configB,
      );
      await app.pump();
      expect(single.isCurrent(app), isFalse);
      expect(app.read(blacklistSessionProvider), isEmpty);
      store.show(key, posts.first, {'two'});
      expect(app.read(blacklistSessionProvider), isEmpty);
    },
  );
  setUpBlacklistEvidence();
  testWidgets(
    'cold local matches stay distinct across readers without starting another account lookup',
    (tester) async {
      final backend = FakeBooruBackend();
      final held = Completer<void>();
      final boundary = GlobalKey();
      final harness = await HeadlessAppHarness.mount(
        tester,
        appWrapper: (app) => RepaintBoundary(key: boundary, child: app),
        booruBackend: backend,
        runtime: backend.createRuntime(
          configs: [backend.config, backend.configB],
        ),
        additionalOverrides: [
          globalBlacklistedTagsProvider.overrideWith(_Global.new),
          blacklistedTagsNotifierProvider.overrideWith(
            () => _Rules(
              hold: (arg) =>
                  arg == backend.configB.filter ? held.future : Future.value(),
            ),
          ),
        ],
      );
      await tester.runAsync(
        () => images.pumpUntil(
          tester,
          () => postTile(101).evaluate().isNotEmpty,
          reason: 'two-site Browse',
        ),
      );
      await harness.settle(tester);
      harness.setViewport(tester, const Size(390, 844));
      await harness.settle(tester);
      final context = tester.element(postTile(101));
      final container = ProviderScope.containerOf(context, listen: false);
      final second = blacklistedTagsNotifierProvider(backend.configB.filter);
      expect(container.exists(second), isFalse);
      final posts = [
        for (final profile in [backend.config, backend.configB])
          TestPost(
            id: 7,
            origin: postOriginFromConfig(profile),
            tags: const {'fixture_hidden', 'fixture', 'hidden'},
          ),
      ];
      final filter = BookmarkBlacklist();
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StatefulBuilder(
            builder: (context, update) => Consumer(
              builder: (context, ref, _) {
                filter.watch(ref, posts);
                filter.beginProjection();
                final visible = posts.where(filter.include).toList();
                return Scaffold(
                  body: Center(
                    child: Column(
                      children: [
                        if (filter.controls(context, () => update(() {}))
                            case final controls?)
                          TimelineBlacklistButton(
                            hiddenCount: filter.hidden,
                            postCount: 2,
                            blacklistControls: controls,
                          ),
                        for (final post in visible)
                          Text(post.origin.sourceHost),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await harness.settle(tester);
      final button = find.byKey(const Key('timeline-blacklist-button'));
      expect(
        find.descendant(of: button, matching: find.text('2')),
        findsOneWidget,
      );
      await tester.tap(button);
      await harness.settle(tester);
      await captureBlacklist(tester, boundary, 'mixed-sites');
      final local = find.text('fixture hidden\nheadless.booru.test');
      final otherSite = find.text('fixture hidden\nheadless-b.booru.test');
      expect(container.exists(second), isFalse);
      Future<void> checkHint(String label, String hint) async {
        final action = find.text(label);
        expect(tester.getSemantics(action).hint, hint);
        await tester.longPress(action);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text(hint), findsOneWidget);
        Tooltip.dismissAllToolTips();
        await harness.settle(tester);
      }

      await checkHint(
        'Pause All',
        'Pause the rules shown here that can be paused.',
      );
      await tester.tap(local);
      await harness.settle(tester);
      await checkHint(
        'Reset',
        'Clear all temporary rule pauses and post reveals across the app. Your saved rules stay the same.',
      );
      expect(filter.hidden, 1);
      expect(container.exists(second), isFalse);
      await tester.tap(otherSite);
      await tester.pump();
      expect(container.exists(second), isTrue);
      await tester.tap(find.text('Reset'));
      held.complete();
      await harness.settle(tester);
      expect(filter.hidden, 2);
      expect(container.read(blacklistSessionProvider), isEmpty);
      for (final chip in [otherSite, local]) {
        await tester.tap(chip);
        await harness.settle(tester);
        expect(filter.hidden, 1);
        expect(
          find.text(posts[chip == local ? 0 : 1].origin.sourceHost),
          findsOneWidget,
        );
        await captureBlacklist(tester, boundary, 'mixed-paused');
        await tester.tap(chip);
        await harness.settle(tester);
        expect(filter.hidden, 2);
      }
      await tester.tap(find.text('Pause All'));
      await harness.settle(tester);
      expect(filter.hidden, 0);
      await tester.tap(find.text('Reset'));
      await harness.settle(tester);
      expect(filter.hidden, 2);
      await tester.binding.handlePopRoute();
      await harness.settle(tester);
      expect(find.text(posts.last.origin.sourceHost), findsNothing);
      final key = container
          .read(contentProfileAccessProvider(backend.configB.id))!
          .key;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: ViewerBlacklist(
              access: key,
              posts: [posts.last],
              selected: posts.last,
              hidden: true,
            ),
          ),
        ),
      );
      await harness.settle(tester);
      await tester.tap(find.text('Show Post'));
      await tester.binding.handlePopRoute();
      await harness.settle(tester);
      expect(find.text(posts.last.origin.sourceHost), findsOneWidget);
      await tester.tap(button);
      await harness.settle(tester);
      await tester.tap(local);
      await harness.settle(tester);
      expect(filter.hidden, 0);
      await tester.tap(find.text('Reset'));
      await harness.settle(tester);
      expect(filter.hidden, 2);
      expect(container.read(blacklistSessionProvider), isEmpty);
      expect(find.text(posts.first.origin.sourceHost), findsNothing);
      await tester.binding.handlePopRoute();
      await harness.settle(tester);

      // Strip membership changes without a new source request.
      final config = backend.config;
      final reader = container
          .read(contentProfileAccessProvider(config.id))!
          .key;
      final sibling = TestPost(
        id: 8,
        origin: posts.first.origin,
        tags: posts.first.tags,
      );
      backend.enqueuePosts(
        page: 1,
        query: 'fixture',
        posts: [posts.first, sibling],
        hasMore: false,
      );
      final strip = detailsPostsProvider((
        config.filter,
        config,
        'fixture',
        postFilterQueryNone,
      ));
      final listener = container.listen(strip, (_, _) {});
      await harness.settle(tester);
      expect(listener.read().requireValue, isEmpty);
      final requests = backend.requests.length;
      final store = container.read(blacklistSessionProvider.notifier);
      store.show(reader, posts.first, {'fixture_hidden'});
      await harness.settle(tester);
      expect(listener.read().requireValue.map((p) => p.id), [7]);
      store.pause(reader, ['fixture_hidden'], true);
      await harness.settle(tester);
      expect(listener.read().requireValue.map((p) => p.id), [7, 8]);
      store.reset();
      await harness.settle(tester);
      expect(listener.read().requireValue, isEmpty);
      expect(backend.requests, hasLength(requests));
      listener.close();
      // A compound rule must remain distinct from the single underscored tag.
      final rules = container.read(
        blacklistedTagsNotifierProvider(backend.config.filter).notifier,
      ) as _Rules;
      rules.setAccountRule('fixture hidden');
      await harness.settle(tester);
      await tester.tap(button);
      await harness.settle(tester);
      await captureBlacklist(tester, boundary, 'spellings');
      final single = find.text('fixture_hidden\nheadless.booru.test');
      expect(single, findsOneWidget);
      expect(filter.hidden, 2);
      await tester.tap(find.text('fixture hidden'));
      await harness.settle(tester);
      expect(
        filter.hidden,
        2,
        reason: 'Policy change revoked the first site exception',
      );
      await tester.tap(single);
      await harness.settle(tester);
      expect(filter.hidden, 1);
      expect(container.exists(second), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (width, scale)
      in Platform.environment.containsKey('BOOKMARK_BLACKLIST_EVIDENCE')
          ? [(390, 1.0)]
          : [(320, 1.0), (800, 1.0), (320, 1.6)]) {
    testWidgets('temporary bookmark exceptions at $width x $scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final backend = FakeBooruBackend();
      final rules = _Rules(distinct: true);
      final profiles = _Configs(backend.config);
      final date = DateTime.utc(2026);
      PostBookmark make(int id) {
        final p = TestPost(
          id: 100 + id,
          thumbnailImageUrl: url,
          originalImageUrl: url,
          sampleImageUrl: url,
          origin: postOriginFromConfig(backend.config),
          tags: id == 1
              ? const {'fixture_hidden', 'red_hair'}
              : const {'other'},
        );
        return PostBookmark.fromSnapshot(
          id: id,
          createdAt: date,
          updatedAt: date,
          snapshot: StoredPostSnapshot(
            origin: p.origin.toSnapshot(),
            common: const {},
            custom: const {},
            codecVersion: 1,
          ),
          post: p,
          postId: p.id,
        );
      }

      final a = make(1);
      final b = make(2);
      final keyA = syncBookmarkMemberKey(a);
      final keyB = syncBookmarkMemberKey(b);
      BookmarkLibraryState snap(
        int rev, {
        bool withdraw = false,
        bool seen = false,
        bool withdrawChild = false,
      }) {
        BookmarkMirrorOwner owner(
          String src,
          Set<String> members,
          Set<String> seen,
        ) {
          final reading = SyncGroupSeenState.empty(
            SyncCollectionId(
              publisher: publisher,
              kind: 'bookmarks',
              source: src,
            ),
          ).applyMembership(revision: rev, members: members);
          return BookmarkMirrorOwner(
            publisher: publisher,
            source: src,
            parentSource: src == source ? null : source,
            revision: rev,
            payloadDigest: 'a' * 64,
            groupDigest: 'a' * 64,
            reading: (seen.isEmpty ? reading : reading.markSeen(seen)).toJson(),
          );
        }

        return BookmarkLibraryState(
          bookmarks: [a, b],
          revision: rev,
          groups: [
            BookmarkGroup(
              id: root,
              name: 'Received',
              bookmarkIds: {if (!withdraw) 1, 2},
            ),
            BookmarkGroup(
              id: child,
              parentGroupId: root,
              name: 'Nested',
              bookmarkIds: {if (!withdrawChild) 1},
            ),
          ],
          mirrors: BookmarkMirrorState(
            epoch: rev,
            owners: {
              root: owner(
                source,
                {if (!withdraw) keyA, keyB},
                {keyB, if (seen) keyA},
              ),
              child: owner(
                other,
                {if (!withdrawChild) keyA},
                {if (!withdrawChild) keyA},
              ),
            },
          ),
        );
      }

      final data = snap(1);
      final library = Library(data);
      expect(syncBookmarkUnseenMembers(data, root), {keyA});
      expect(BookmarkSeenProjection(data, BookmarkView.group(root)).unseenIds, {
        1,
      });
      expect(
        BookmarkSeenProjection(data, BookmarkView.group(child)).unseenIds,
        isEmpty,
      );
      expect(
        BookmarkSeenProjection(data, BookmarkView.subtree(root)).unseenIds,
        {1},
      );
      final boundary = GlobalKey();
      var acknowledgements = 0;
      final harness = await HeadlessAppHarness.mount(
        tester,
        appWrapper: (app) => RepaintBoundary(key: boundary, child: app),
        booruBackend: backend,
        phone: TestPhone.smallPortrait,
        additionalOverrides: [
          bookmarkProvider.overrideWith(() => library),
          booruConfigProvider.overrideWith(() => profiles),
          defaultImageCacheManagerProvider.overrideWithValue(_Cache()),
          blacklistedTagsNotifierProvider.overrideWith(() => rules),
          currentMiteMiteServiceProvider.overrideWithValue(null),
          miteMiteServiceProvider.overrideWith((_) {
            acknowledgements++;
            throw StateError('offline');
          }),
        ],
      );
      Future<void> waitFor(Finder widget) async {
        for (var i = 0; i < 80 && widget.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
        }
        expect(widget, findsWidgets);
        await harness.settle(tester);
      }

      await waitFor(postTile(101));
      harness.setViewport(
        tester,
        Size(width.toDouble(), width == 390 ? 844 : 680),
      );
      await harness.settle(tester);
      final before = backend.requests.length;
      final nav = Navigator.of(tester.element(postTile(101)));
      final dot = find.byKey(const ValueKey('bookmark-unseen-dot'));
      final button = find
          .byKey(const ValueKey('timeline-blacklist-button'))
          .hitTestable();
      final selector = find.byType(BookmarkSeenFilterButton);
      for (final subtree in [false, true]) {
        if (subtree) rules.setAccountRule('fixture_hidden');
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const BookmarkGroupBrowserPage(groupId: root),
          ),
        );
        await harness.settle(tester);
        if (subtree) {
          await tester.tap(find.byKey(const Key('bookmark-group-view-mode')));
          await harness.settle(tester);
        }
        await waitFor(button);

        expect(dot, findsNothing);
        await harness.settle(tester);
        // On a narrow toolbar the trailing end can scroll offscreen.
        await tester.tapAt(
          tester.getRect(selector).centerLeft + const Offset(14, 0),
        );
        await harness.settle(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(KurumiPopupMenuItem),
            matching: find.text('Unseen'),
          ),
        );
        await harness.settle(tester);

        expect(dot, findsNothing);
        expect(
          find.byType(BookmarkSeenIndicator),
          findsNothing,
        );
        expect(library.current, same(data));
        expect(backend.requests, hasLength(before));
        await tester.pump(const Duration(seconds: 1));
        await harness.settle(tester);

        Future<void> capture(String name) async {
          if (subtree &&
              !name.startsWith('mandatory') &&
              name != 'profile' &&
              name != 'overlap') {
            return;
          }
          await captureBlacklist(tester, boundary, '$name-$width-$scale');
        }

        await capture('hidden');
        expect(
          tester
              .widget<TimelineCountPopup>(
                find.byType(TimelineCountPopup).hitTestable(),
              )
              .count,
          0,
        );
        await harness.settle(tester);
        final opener = Focus.of(
          tester.element(
            find.descendant(of: button, matching: find.byType(Text)),
          ),
        );
        opener.requestFocus();
        await tester.pump();
        await tester.tap(button);
        await harness.settle(tester);
        expect(find.byType(BlacklistControls), findsOneWidget);
        await capture(subtree ? 'overlap' : 'rules');
        final local = find.text('fixture hidden');
        expect(local, findsOneWidget);
        if (!subtree) {
          await tester.tap(local);
          await harness.settle(tester);
          expect(dot, findsNothing);
        }
        final reveal = subtree ? find.text('Pause All') : find.text('red hair');
        await tester.ensureVisible(reveal);
        await harness.settle(tester);
        await tester.tap(reveal);
        await harness.settle(tester);
        expect(dot, findsOneWidget);
        await capture('disabled');
        expect(find.text('Reset'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await harness.settle(tester);
        expect(find.byType(BlacklistControls), findsNothing);
        expect(
          opener.hasFocus,
          isTrue,
          reason: 'Back returns focus to the filter button',
        );
        await images.decodePump(tester);
        await capture('revealed');
        final container = ProviderScope.containerOf(
          tester.element(selector),
          listen: false,
        );
        final access = container.read(
          bookmarkReadAccessProvider(BookmarkReaderRequest(a.post.origin)),
        )!;
        expect(
          container
              .read(
                contentPostVisibilityProvider((
                  access: access.key,
                  post: a.post,
                )),
              )
              .requireValue,
          isFalse,
        );
        expect(
          container
              .read(blacklistedTagsNotifierProvider(backend.config.filter))
              .requireValue
              .tags,
          hasLength(2),
        );
        expect(
          tester
              .widgetList<ExtendedRawImage>(
                find.descendant(
                  of: find.byType(BookmarkSeenIndicator),
                  matching: find.byType(ExtendedRawImage),
                ),
              )
              .any((image) => image.image != null),
          isTrue,
        );
        expect(library.current, same(data));
        expect(backend.requests, hasLength(before));
        if (!subtree) {
          expect(
            acknowledgements,
            0,
            reason: 'Opening and revealing are read-only',
          );
          await tester.tap(find.byType(BookmarkSeenIndicator));
          await harness.settle(tester);
          final viewer = find.byType(BookmarkDetailsPage);
          await waitFor(viewer);
          await images.decodePump(tester);
          await capture('viewer');
          await tester.runAsync(
            () => images.waitForPixel(tester, [255, 0, 0, 255], within: viewer),
          );
          expect(
            container
                .read(
                  contentPostVisibilityProvider((
                    access: access.key,
                    post: a.post,
                  )),
                )
                .requireValue,
            isFalse,
          );
          if (width <= 390 && scale == 1) {
            PostDetailsPageViewScope.of(
              tester.element(find.byType(ExtendedRawImage).last),
            ).showAllUI(immediately: true);
            await harness.settle(tester);
            await tester.tap(
              find
                  .byKey(const ValueKey('viewer-blacklist-button'))
                  .hitTestable()
                  .last,
            );
            await harness.settle(tester);
            await tester.tap(find.text('Reset').hitTestable().last);
            await harness.settle(tester);
            await tester.binding.handlePopRoute();
            await harness.settle(tester);
            expect(viewer, findsOneWidget);
            expect(find.text('Hidden by Blacklist'), findsOneWidget);
            await capture('viewer-hidden');
            await tester.tap(find.text('Show Post').hitTestable().last);
            await harness.settle(tester);
            await tester.runAsync(
              () =>
                  images.waitForPixel(tester, [255, 0, 0, 255], within: viewer),
            );
            expect(find.text('Hide Again'), findsNothing);
            await capture('viewer-individual');
          }
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
          expect(viewer, findsNothing);
          expect(dot, findsOneWidget);
          await capture('back');
          nav.push(
            MaterialPageRoute<void>(
              builder: (_) => const BookmarkGroupBrowserPage(groupId: child),
            ),
          );
          await harness.settle(tester);
          await waitFor(button);
          expect(
            find.byType(BookmarkSeenIndicator),
            findsOneWidget,
            reason: 'The same reader keeps its display exception in the child',
          );
          nav.pop();
          await harness.settle(tester);
          expect(dot, findsOneWidget);
        }
        await tester.tap(button);
        await harness.settle(tester);
        await tester.ensureVisible(find.text('Reset'));
        await harness.settle(tester);
        await tester.tap(find.text('Reset'));
        await harness.settle(tester);
        expect(dot, findsNothing);
        await tester.tapAt(const Offset(5, 45));
        await harness.settle(tester);
        expect(find.byType(BlacklistControls), findsNothing);
        expect(library.current, same(data));
        if (subtree) {
          await tester.tap(button);
          await harness.settle(tester);
          await tester.ensureVisible(find.text('Pause All'));
          await harness.settle(tester);
          await tester.tap(find.text('Pause All'));
          await harness.settle(tester);
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
          expect(dot, findsOneWidget);
          final openViewer = find.byType(BookmarkDetailsPage);
          await tester.tap(find.byType(BookmarkSeenIndicator));
          await waitFor(openViewer);
          await tester.runAsync(
            () => images.waitForPixel(tester, [
              255,
              0,
              0,
              255,
            ], within: openViewer),
          );
          if (width == 320 && scale == 1) {
            profiles.replace(backend.configB);
            await harness.settle(tester);
            await images.decodePump(tester);
            await harness.settle(tester);
            await capture('profile');
            expect(openViewer, findsNothing);
            expect(find.text('Choose a Profile'), findsOneWidget);
            expect(find.text('Headless Booru B'), findsOneWidget);
            expect(find.byType(ExtendedRawImage), findsNothing);
            expect(dot, findsNothing);
            expect(library.current, same(data));
            // Removing the active Browse profile has already reset the route.
            continue;
          }
          if (width == 800 || width == 390) {
            rules.restrict();
            await harness.settle(tester);
            await images.decodePump(tester);
            await harness.settle(tester);
            await capture('mandatory');
            expect(
              openViewer,
              findsNothing,
              reason: 'Mandatory denial alone returns to the grid',
            );
            expect(selector, findsOneWidget);
            expect(dot, findsNothing);
            expect(find.byType(BookmarkSeenIndicator), findsNothing);
            expect(library.current, same(data));
            await tester.tap(button);
            await harness.settle(tester);
            await capture('mandatory-rules');
            expect(
              tester
                  .widget<BlacklistControls>(find.byType(BlacklistControls))
                  .lockedTags,
              hasLength(1),
            );
            expect(find.text('Pause All'), findsNothing);
            expect(find.text('Reset'), findsNothing);
            await tester.binding.handlePopRoute();
            await harness.settle(tester);
          }
          expect(syncBookmarkUnseenMembers(data, root), {keyA});
          final next = snap(
            2,
            withdraw: true,
            withdrawChild: scale == 1.6 || width == 390,
          );
          library.publish(next);
          await tester.pump();
          expect(syncBookmarkUnseenMembers(next, root), isEmpty);
          expect(
            dot,
            findsNothing,
            reason: 'withdrawn direct membership, seen child remains',
          );
          await harness.settle(tester);
          expect(
            find.descendant(
              of: openViewer,
              matching: find.byType(ExtendedRawImage),
            ),
            findsNothing,
            reason: 'Revoked media must leave the viewer',
          );
          expect(openViewer, findsNothing);
          expect(library.current, same(next));
          expect(find.byType(BookmarkSeenIndicator), findsNothing);
        } else {
          await tester.tap(button);
          await harness.settle(tester);
          await tester.ensureVisible(find.text('Pause All'));
          await harness.settle(tester);
          await tester.tap(find.text('Pause All'));
          await harness.settle(tester);
          await tester.binding.handlePopRoute();
          await harness.settle(tester);
          expect(dot, findsOneWidget);
          await tester.tap(find.byType(BookmarkSeenIndicator));
          final viewer = find.byType(BookmarkDetailsPage);
          await waitFor(viewer);
          await tester.runAsync(
            () => images.waitForPixel(tester, [255, 0, 0, 255], within: viewer),
          );
          final binding = tester
              .widget<BookmarkDetailsPage>(viewer)
              .entries!
              .single
              .source!;
          expect(binding.displayExceptions!(access.key, a.post), {
            'fixture_hidden',
            'red_hair',
          });
          if (width <= 390 && scale == 1) {
            // Publish the exact Seen-only update made after a successful display.
            library.publish(snap(1, seen: true));
            await harness.settle(tester);
            await images.decodePump(tester);
            await capture('seen');
            expect(binding.displayExceptions!(access.key, a.post), {
              'fixture_hidden',
              'red_hair',
            }, reason: 'Seen alone must not revoke a viewer exception');
            await tester.runAsync(
              () =>
                  images.waitForPixel(tester, [255, 0, 0, 255], within: viewer),
            );
          }
          if (width == 320 && scale == 1) {
            await tester.binding.handlePopRoute();
            await harness.settle(tester);
            expect(viewer, findsNothing);
            expect(dot, findsNothing);
            expect(find.byType(BookmarkSeenIndicator), findsNothing);
          } else {
            // Withdraw only this membership. The nested group keeps the Post.
            final withdrawn = snap(2, withdraw: true);
            library.publish(withdrawn);
            await harness.settle(tester);
            await images.decodePump(tester);
            await harness.settle(tester);
            await capture('withdrawn');
            expect(withdrawn.groupsById[child]!.bookmarkIds, contains(a.id));
            expect(
              container
                  .read(
                    bookmarkReadAccessProvider(
                      BookmarkReaderRequest(a.post.origin),
                    ),
                  )!
                  .key,
              access.key,
            );
            expect(binding.displayExceptions!(access.key, a.post), isEmpty);
            expect(
              viewer,
              findsNothing,
              reason: 'Withdrawn membership alone must retire the visible page',
            );
            expect(selector, findsOneWidget);
            await images.decodePump(tester);
            expect(find.byType(BookmarkSeenIndicator), findsNothing);
          }
          container.read(blacklistSessionProvider.notifier).reset();
          library.publish(data);
          await harness.settle(tester);
        }
        nav.pop();
        await harness.settle(tester);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
