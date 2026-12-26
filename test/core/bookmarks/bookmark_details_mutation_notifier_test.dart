import 'package:boorusama/core/bookmarks/src/services/bookmark_library_service.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:boorusama/core/bookmarks/src/providers/bookmark_details_mutation_notifier.dart';
import 'package:boorusama/core/bookmarks/src/providers/bookmark_provider.dart';
import 'package:boorusama/core/bookmarks/src/data/bookmark_convert.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_group.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_library_state.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_target.dart';
import 'package:boorusama/core/bookmarks/src/types/bookmark_mirror_state.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/posts/post/types.dart';

void main() {
  final config = BooruConfig.empty.auth;
  final bookmark = PostBookmark.empty.copyWith(
    originalUrl: 'https://example.com/deferred.jpg',
    sourceUrl: 'https://example.com',
    postId: () => 1,
  );
  final post = bookmark.toPost();
  final library = BookmarkLibraryState(
    bookmarks: [bookmark],
    groups: [
      BookmarkGroup(
        id: defaultBookmarkGroupId,
        name: 'Default',
        bookmarkIds: {bookmark.id},
      ),
    ],
  );

  test(
    'received, ignored and pending groups respect the full Post identity',
    () {
      const received = '11111111-1111-4111-8111-111111111111';
      final other = PostBookmark.empty.copyWith(
        id: 20,
        originalUrl: 'https://other.example.com/deferred.jpg',
        sourceUrl: 'https://other.example.com',
        postId: () => 1,
      );
      final state = BookmarkLibraryState(
        bookmarks: [bookmark, other],
        groups: [
          BookmarkGroup(
            id: received,
            name: 'Received',
            bookmarkIds: {bookmark.id},
          ),
          BookmarkGroup(
            id: defaultBookmarkGroupId,
            name: 'Default',
            bookmarkIds: {bookmark.id, other.id},
          ),
        ],
        mirrors: BookmarkMirrorState(
          epoch: 1,
          owners: {
            received: BookmarkMirrorOwner(
              publisher: '22222222-2222-4222-8222-222222222222',
              source: '33333333-3333-4333-8333-333333333333',
              revision: 1,
              payloadDigest: 'a' * 64,
              groupDigest: 'b' * 64,
            ),
          },
        ),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(bookmarkDetailsMutationProvider.notifier)
        ..begin();
      BookmarkDetailsMutationState current() =>
          container.read(bookmarkDetailsMutationProvider);
      expect(
        current().presentationFor(state, bookmark.uniqueId).namedGroupCount,
        1,
      );
      expect(
        current()
            .presentationFor(
              state,
              bookmark.uniqueId,
              ignoredGroupIds: {defaultBookmarkGroupId},
            )
            .isBookmarked,
        isFalse,
      );
      expect(
        notifier.toggle(config: config, post: post, library: state),
        BookmarkToggleOutcome.removed,
      );
      expect(
        current().presentationFor(state, bookmark.uniqueId).isBookmarked,
        isFalse,
      );
      expect(
        current().presentationFor(state, other.uniqueId).isBookmarked,
        isTrue,
      );
      expect(state.membershipsFor(bookmark.uniqueId), {
        received,
        defaultBookmarkGroupId,
      });
    },
  );

  test(
    'deferred toggles publish their intent and a second tap cancels them',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(
        bookmarkDetailsMutationProvider.notifier,
      );
      notifier.begin();
      final visibleState = container.read(bookmarkDetailsMutationProvider);

      expect(
        notifier.toggle(config: config, post: post, library: library),
        BookmarkToggleOutcome.removed,
      );
      expect(notifier.pending, hasLength(1));
      expect(
        container.read(bookmarkDetailsMutationProvider).isVisible,
        visibleState.isVisible,
      );
      expect(
        container.read(bookmarkDetailsMutationProvider).pending,
        hasLength(1),
      );

      expect(
        notifier.toggle(config: config, post: post, library: library),
        BookmarkToggleOutcome.added,
      );
      expect(notifier.pending, isEmpty);
    },
  );

  test('a second tap also cancels a deferred bookmark addition', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(
      bookmarkDetailsMutationProvider.notifier,
    );
    final emptyLibrary = BookmarkLibraryState(
      bookmarks: const [],
      groups: const [],
    );

    expect(
      notifier.toggle(config: config, post: post, library: emptyLibrary),
      BookmarkToggleOutcome.added,
    );
    expect(notifier.pending, hasLength(1));

    expect(
      notifier.toggle(config: config, post: post, library: emptyLibrary),
      BookmarkToggleOutcome.removed,
    );
    expect(notifier.pending, isEmpty);
  });

  test('toggles for different bookmark groups remain independent', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(
      bookmarkDetailsMutationProvider.notifier,
    );
    const groupAId = '11111111-1111-4111-8111-111111111111';
    const groupBId = '22222222-2222-4222-8222-222222222222';
    final groups = [
      BookmarkGroup(id: groupAId, name: 'A', bookmarkIds: {bookmark.id}),
      BookmarkGroup(id: groupBId, name: 'B', bookmarkIds: const {}),
    ];
    final groupALibrary = BookmarkLibraryState(
      bookmarks: [bookmark],
      groups: groups,
    );
    final groupBLibrary = BookmarkLibraryState(
      bookmarks: [bookmark],
      groups: groups,
    );

    expect(
      notifier.toggle(
        config: config,
        post: post,
        library: groupALibrary,
        target: BookmarkTarget.group(groupAId),
      ),
      BookmarkToggleOutcome.removed,
    );
    expect(
      notifier.toggle(
        config: config,
        post: post,
        library: groupBLibrary,
        target: BookmarkTarget.group(groupBId),
      ),
      BookmarkToggleOutcome.added,
    );
    expect(notifier.pending, hasLength(2));
  });

  test('pending group changes update counts without changing other posts', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(bookmarkDetailsMutationProvider.notifier)
      ..begin();
    const first = '11111111-1111-4111-8111-111111111111';
    const second = '22222222-2222-4222-8222-222222222222';
    final grouped = BookmarkLibraryState(
      bookmarks: [bookmark],
      groups: [
        BookmarkGroup(id: first, name: 'First', bookmarkIds: {bookmark.id}),
        BookmarkGroup(id: second, name: 'Second', bookmarkIds: {bookmark.id}),
      ],
    );
    notifier.toggle(
      config: config,
      post: post,
      library: grouped,
      target: BookmarkTarget.group(first),
    );
    var presentation = container
        .read(bookmarkDetailsMutationProvider)
        .presentationFor(grouped, bookmark.uniqueId);
    expect(presentation.namedGroupCount, 1);
    expect(presentation.isBookmarked, isTrue);
    final otherPost = PostBookmark.empty
        .copyWith(sourceUrl: 'https://example.com', postId: () => 99)
        .toPost();
    expect(
      container
          .read(bookmarkDetailsMutationProvider)
          .presentationFor(
            grouped,
            BookmarkUniqueId.fromPost(otherPost, config.booruIdHint),
          )
          .isBookmarked,
      isFalse,
    );
    final secondTarget = BookmarkLibraryState(
      bookmarks: grouped.items,
      groups: grouped.groups,
    );
    notifier.toggle(
      config: config,
      post: post,
      library: secondTarget,
      target: BookmarkTarget.group(second),
    );
    final ungrouped = BookmarkLibraryState(
      bookmarks: grouped.items,
      groups: grouped.groups,
    );
    presentation = container
        .read(bookmarkDetailsMutationProvider)
        .presentationFor(ungrouped, bookmark.uniqueId);
    expect(presentation.isBookmarked, isFalse);
    expect(presentation.namedGroupCount, 0);
    notifier.toggle(
      config: config,
      post: post,
      library: grouped,
      target: BookmarkTarget.group(first),
    );
    presentation = container
        .read(bookmarkDetailsMutationProvider)
        .presentationFor(grouped, bookmark.uniqueId);
    expect(presentation.namedGroupCount, 1);
    expect(grouped.membershipsFor(bookmark.uniqueId), {first, second});
  });

  test('deferred ungrouped addition and cancellation update presentation', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(bookmarkDetailsMutationProvider.notifier)
      ..begin();
    final empty = BookmarkLibraryState(
      bookmarks: const [],
      groups: const [],
    );
    notifier.toggle(config: config, post: post, library: empty);
    expect(
      container
          .read(bookmarkDetailsMutationProvider)
          .presentationFor(empty, bookmark.uniqueId)
          .isBookmarked,
      isTrue,
    );
    notifier.toggle(config: config, post: post, library: empty);
    expect(
      container
          .read(bookmarkDetailsMutationProvider)
          .presentationFor(empty, bookmark.uniqueId)
          .isBookmarked,
      isFalse,
    );
  });

  test(
    'committing applies every deferred toggle after the viewer closes',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(
        bookmarkDetailsMutationProvider.notifier,
      );
      final target = _RecordingBookmarkNotifier();

      notifier.toggle(config: config, post: post, library: library);
      expect(await notifier.commit(target), isTrue);

      expect(target.posts, [post]);
      expect(notifier.pending, isEmpty);
    },
  );

  test(
    'a failed commit retains its intent and continues later changes',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(
        bookmarkDetailsMutationProvider.notifier,
      );
      final addedBookmark = PostBookmark.empty.copyWith(
        originalUrl: 'https://example.com/added.jpg',
        sourceUrl: 'https://example.com',
        postId: () => 2,
      );
      final addedPost = addedBookmark.toPost();
      final emptyLibrary = BookmarkLibraryState(
        bookmarks: const [],
        groups: const [],
      );
      final target = _RecordingBookmarkNotifier(failingPosts: {post});

      notifier
        ..toggle(config: config, post: post, library: library)
        ..toggle(config: config, post: addedPost, library: emptyLibrary);

      expect(await notifier.commit(target), isFalse);
      expect(target.posts, [post, addedPost]);
      expect(notifier.pending, hasLength(1));
      expect(notifier.pending.values.single.post, post);
    },
  );
}

final class _RecordingBookmarkNotifier extends BookmarkLibraryNotifier {
  _RecordingBookmarkNotifier({this.failingPosts = const {}});

  final posts = <Post>[];
  final Set<Post> failingPosts;

  @override
  FutureOr<BookmarkLibraryState> build() => BookmarkLibraryState(
    bookmarks: const [],
    groups: const [],
  );

  @override
  Future<BookmarkToggleOutcome> setPostTargetMembership(
    BooruConfigAuth config,
    Post post, {
    required BookmarkTarget target,
    required bool bookmarked,
    void Function(BookmarkGroupRemovalResult)? onRemoved,
  }) async {
    posts.add(post);
    if (failingPosts.contains(post)) return BookmarkToggleOutcome.failed;
    return bookmarked
        ? BookmarkToggleOutcome.added
        : BookmarkToggleOutcome.removed;
  }
}
