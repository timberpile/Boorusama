import 'package:foundation/performance.dart';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:collection/collection.dart' show SetEquality, MapEquality;
import 'package:uuid/uuid.dart';

// Project imports:
import '../../../../foundation/cooperative_work.dart';
import '../../../content/types.dart';
import '../../../boorus/booru/types.dart';
import '../../../posts/post/types.dart';
import '../data/hive/unified_bookmark_repository.dart';
import '../../../posts/related/related_posts_order_value.dart';
import '../types/content_group_bookmark.dart';
import '../types/legacy_group_bookmark.dart';
import '../types/stored_group_snapshot.dart';
import '../types/bookmark.dart';
import '../types/bookmark_mirror_state.dart';
import '../types/pool_bookmark_repository.dart';
import '../types/pool_bookmark.dart';
import '../../../groups/folder_tree.dart';
import '../types/bookmark_group.dart';
import '../types/bookmark_group_tree.dart';
import '../types/bookmark_group_repository.dart';
import '../types/bookmark_library_state.dart';
import '../types/bookmark_repository.dart';
import '../types/bookmark_record_fields.dart';
import '../types/unified_bookmark_store.dart';

part 'bookmark_library_records.dart';
part 'bookmark_hierarchy_undo.dart';

class BookmarkGroupRemovalResult extends Equatable {
  const BookmarkGroupRemovalResult({
    required this.removedCount,
    this.deletedBookmarks = const [],
    this.removedBookmarks = const [],
    this.groupId,
    this.removedPools = const [],
    this.addedAt = const {},
    this.removedRecords = const [],
    this.deletedRecords = const [],
    this.recordAddedAt = const {},
  });

  final List<Bookmark> removedRecords;
  final List<Bookmark> deletedRecords;
  final Map<int, DateTime> recordAddedAt;
  final List<CollectionBookmark> removedPools;
  final Map<BookmarkUniqueId, DateTime> addedAt;
  final List<PostBookmark> deletedBookmarks;
  final List<PostBookmark> removedBookmarks;
  final String? groupId;
  int get deletedCount =>
      removedRecords.isEmpty ? deletedBookmarks.length : deletedRecords.length;
  final int removedCount;

  @override
  List<Object?> get props => [
    groupId,
    removedBookmarks,
    deletedBookmarks,
    removedPools,
    addedAt,
    removedCount,
    removedRecords,
    deletedRecords,
    recordAddedAt,
  ];
}

class BookmarkLibraryRollbackException implements Exception {
  const BookmarkLibraryRollbackException({
    required this.operationError,
    required this.rollbackErrors,
  });

  final Object operationError;
  final List<Object> rollbackErrors;
}

typedef BookmarkDraftSaveResult = ({
  int addedCount,
  List<Bookmark> createdRecords,
});

class BookmarkWriteDestinationChanged implements Exception {
  const BookmarkWriteDestinationChanged();
}

typedef ProcessedLookupBookmarks = ({
  String groupId,
  Set<int> ids,
  Set<int> temporaryIds,
  bool pruneWhenEmpty,
});

typedef BookmarkGroupWriteMember = ({Bookmark record, bool isDraft});

enum BookmarkLibraryLoadPhase { reading, preparing, indexing, publishing }

typedef BookmarkLibraryProgress = void Function(
  BookmarkLibraryLoadPhase phase,
  int completed,
  int? total,
);

class BookmarkLibraryService {
  const BookmarkLibraryService({
    required this.bookmarkRepository,
    required this.groupRepository,
    required this.imageUrlResolver,
    this.readMutationSnapshot,
  });

  final BookmarkRepository bookmarkRepository;
  final BookmarkGroupRepository groupRepository;
  final ImageUrlResolver Function(int? booruId) imageUrlResolver;

  /// Supplied only inside the notifier's exclusive mutation boundary. Standalone
  /// services continue to load and repair before destructive collection edits.
  final Future<BookmarkLibraryState> Function()? readMutationSnapshot;

  Future<BookmarkLibraryState> _snapshotForMutation() =>
      readMutationSnapshot?.call() ?? load();

  UnifiedBookmarkStore? get unifiedStore =>
      groupRepository is UnifiedBookmarkOrganization
      ? unifiedBookmarkStorage(bookmarkRepository)
      : null;

  /// Draft/file IDs never select a local slot. Saving performs no metadata or
  /// member requests and keeps a previously saved observation unchanged.
  /// Importers can supply per-draft local addition times for new memberships.
  Future<BookmarkDraftSaveResult> saveDraftsToGroup(
    Iterable<Bookmark> drafts,
    String groupId, {
    Iterable<Bookmark> savedRecords = const [],
    bool useDraftMembershipDates = false,
  }) {
    if (unifiedStore == null) {
      throw StateError('Unified Bookmark storage unavailable');
    }
    return _saveUnifiedDrafts(
      drafts,
      groupId,
      savedRecords,
      useDraftMembershipDates: useDraftMembershipDates,
    );
  }

  /// Writes result memberships and consumes source memberships atomically.
  /// A saved record must still own its ID, including ID zero.
  /// Returns the IDs allocated by this write.
  Future<List<int>> writeGroupBatch({
    required List<BookmarkGroup> newGroups,
    required Map<String, String?> existingParents,
    required Map<String, List<BookmarkGroupWriteMember>> members,
    ProcessedLookupBookmarks? processed,
  }) => _writeGroupBatch(newGroups, existingParents, members, processed);

  Future<({BookmarkGroup group, int addedCount})> createGroupWithSavedRecords(
    String name,
    Iterable<Bookmark> records, {
    String? folderId,
    String? parentGroupId,
    Iterable<Bookmark> drafts = const [],
    void Function()? beforeCommit,
  }) => _scope(() async {
    final store =
        unifiedStore ??
        (throw StateError('Unified Bookmark storage unavailable'));
    final normalized = name.trim();
    if (normalized.isEmpty) throw const FormatException('Empty Group name');
    if (folderId != null && parentGroupId != null) {
      throw ArgumentError('Choose one parent Group');
    }
    final aliases = await groupRepository.getLegacyFolderGroupIds();
    final parent = parentGroupId ?? aliases[folderId] ?? folderId;
    final groups = await groupRepository.getGroups();
    if (parent != null && !groups.any((group) => group.id == parent)) {
      throw const FormatException('Unknown parent Group');
    }
    final members = <int>{};
    for (final frozen in records) {
      final current = await store.read(frozen.id);
      if (current == null || !_sameTarget(current, frozen)) {
        throw StateError('Saved Bookmark changed before the action completed');
      }
      members.add(current.id);
    }
    final writes = <Bookmark>[];
    final identities = <Object>{};
    for (final draft in drafts) {
      final candidate = store.normalizeRecord(bookmarkWithId(draft, 0));
      final identity = bookmarkContentIdentity(candidate);
      if (identity != null && !identities.add(identity)) continue;
      final existing = identity == null
          ? null
          : await store.lookupContent(
              identity,
              engine: bookmarkEngine(candidate),
            );
      if (existing != null) {
        store.normalizeRecord(candidate, previous: existing);
        members.add(existing.id);
      } else {
        validateBookmarkCommitGuard();
        final id = (await store.reserveIds(1)).single;
        writes.add(bookmarkWithId(candidate, id));
        members.add(id);
      }
    }
    final now = DateTime.now().toUtc();
    final group = BookmarkGroup(
      id: const Uuid().v4().toLowerCase(),
      name: normalized,
      parentGroupId: parent,
      position: groups
          .where((g) => g.parentGroupId == parent)
          .fold(0, (n, g) => g.position >= n ? g.position + 1 : n),
      bookmarkIds: members,
      addedAt: {for (final id in members) id: now},
    );
    beforeCommit?.call();
    await withBookmarkCommitGuard(
      () => store.commitOrganization(records: writes, groups: [group]),
      beforeCommit,
    );
    return (group: group, addedCount: members.length);
  });

  Future<void> setRelatedOrder(int bookmarkId, RelatedPostsOrder order) =>
      _scope(() async {
        final store =
            unifiedStore ??
            (throw StateError('Unified Bookmark storage unavailable'));
        final record = await store.read(bookmarkId);
        final Bookmark updated;
        switch (record) {
          case RelatedBookmark():
            updated = record.copyWith(preferredOrder: () => order);
          case LegacyRelatedGroupBookmark():
            updated = record.copyWith(preferredOrder: () => order);
          default:
            throw StateError('The saved Related family no longer exists');
        }
        if (updated == record) return;
        await store.upsert(updated);
      });

  Future<void> updateGroupSnapshot(
    int bookmarkId,
    StoredGroupSnapshot snapshot, {
    DateTime? observedAt,
    bool authoritative = false,
  }) => _scope(() async {
    final store =
        unifiedStore ??
        (throw StateError('Unified Bookmark storage unavailable'));
    final record = await store.read(bookmarkId);
    if (record is! ContentGroupBookmark) {
      throw StateError('Saved Group is unavailable');
    }
    final previous = record.snapshot;
    var merged = snapshot;
    if (!authoritative) {
      final summary = snapshot.summary.withPreviewTags(
        mergeGroupTagObservation(
          snapshot.summary.previewTags,
          previous.summary.previewTags,
        ),
      );
      final details =
          snapshot.details?.mergeWithPrevious(previous.details) ??
          previous.details;
      final observedTags =
          snapshot.details?.tags ?? snapshot.summary.previewTags;
      final tags = snapshot.details?.tags == null
          ? summary.previewTags
          : details?.tags;
      var index = snapshot.index ?? previous.index;
      if (snapshot.index?.basis == GroupTagIndexBasis.sourceGroup &&
          observedTags != null &&
          tags != null) {
        index = GroupBookmarkIndex(
          tags: {
            for (final tag in tags.values) ...[
              ?tag.name,
              if (tag.displayName?.isNotEmpty ?? false) tag.displayName!,
            ],
          },
          basis: GroupTagIndexBasis.sourceGroup,
          coverage: tags.coverage,
          oldestMemberUpload: index?.oldestMemberUpload,
          newestMemberUpload: index?.newestMemberUpload,
          coverPolicy: index?.coverPolicy,
        );
      }
      merged = StoredGroupSnapshot(
        summary: summary,
        details: details,
        index: index,
      );
    }
    final updated = record.copyWith(
      snapshot: merged,
      observedAt: observedAt ?? DateTime.now(),
    );
    store.normalizeRecord(updated, previous: record);
    await store.upsert(updated);
  });

  Future<T> _scope<T>(Future<T> Function() operation) =>
      unifiedStore?.runReadWriteScope(operation) ?? operation();

  Future<CollectionFolder> createFolder(String name, {String? parentId}) =>
      _scope(() => _createFolder(name, parentId: parentId));
  Future<void> renameFolder(String id, String name) =>
      _scope(() => _renameFolder(id, name));
  Future<void> moveFolderItems({
    Set<String> folderIds = const {},
    Set<String> groupIds = const {},
    required String? destination,
  }) => _scope(
    () => _moveFolderItems(
      folderIds: folderIds,
      groupIds: groupIds,
      destination: destination,
    ),
  );
  Future<BookmarkFolderDeletionPreview> previewDeleteFolder(String id) =>
      _scope(() => _previewDeleteFolder(id));
  Future<void> deleteFolder(BookmarkFolderDeletionPreview expected) =>
      _scope(() => _deleteFolder(expected));
  Future<BookmarkCollectionDeletionPreview> previewDeleteSelection({
    required Set<String> folderIds,
    required Set<String> groupIds,
  }) => _scope(
    () => _previewDeleteSelection(folderIds: folderIds, groupIds: groupIds),
  );
  Future<void> deleteSelection(BookmarkCollectionDeletionPreview expected) =>
      _scope(() => _deleteSelection(expected));
  Future<List<BookmarkGroup>> duplicateGroups(
    Map<String, String> names, {
    required List<BookmarkGroup> expectedGroups,
  }) => _scope(() => _duplicateGroups(names, expectedGroups: expectedGroups));

  Future<BookmarkLibraryState> load({BookmarkLibraryProgress? onProgress}) {
    Future<BookmarkLibraryState> read() => _load(onProgress);
    return unifiedStore?.runReadWriteScope(read) ?? read();
  }

  Future<BookmarkLibraryState> _load(
    BookmarkLibraryProgress? onProgress,
  ) async {
    final performanceSpan = performanceRecorder.begin(
      PerfOperation.bookmarkLibraryLoad,
      PerfSpanKind.asyncWall,
    );
    var performanceFailed = false;
    try {
      final store = unifiedStore;
      onProgress?.call(BookmarkLibraryLoadPhase.reading, 0, null);
      final records = switch (store) {
        BookmarkHiveRepository() => await store.readLibraryRecords(
          onProgress: (done, total) =>
              onProgress?.call(BookmarkLibraryLoadPhase.reading, done, total),
        ),
        null => await bookmarkRepository.getAllBookmarksOrThrow(
          imageUrlResolver: imageUrlResolver,
        ),
        _ => await store.readAll(),
      };
      onProgress?.call(BookmarkLibraryLoadPhase.preparing, 0, null);
      final work = CooperativeWork();
      final ids = <int>{};
      for (final record in records) {
        ids.add(record.id);
        if (work.checkpoint() case final pause?) await pause;
      }
      await groupRepository.repair(validBookmarkIds: ids);
      await ensureDefaultMemberships(records);
      await _initializeMembershipDates(records);
      if (store == null) await repairPoolMemberships();
      final groups = await groupRepository.getGroups();
      final folders = await groupRepository.getFolders();
      FolderTree(folders).validatePlacements([
        for (final g in groups)
          FolderPlacement(
            itemId: g.id,
            folderId: g.folderId,
            position: g.position,
          ),
      ]);
      final aliases = await groupRepository.getLegacyFolderGroupIds();
      if (store == null) {
        return BookmarkLibraryState(
          bookmarks: records.whereType<PostBookmark>().toList(),
          pools: await groupRepository.getPoolBookmarks(),
          groups: groups,
          folders: folders,
          legacyFolderGroupIds: aliases,
        );
      }
      final mirrors = store is BookmarkMirrorReader
          ? await (store as BookmarkMirrorReader).readMirrorState()
          : const BookmarkMirrorState.empty();
      return await BookmarkLibraryState.buildCooperatively(
        records: records,
        mirrors: mirrors,
        revision: await store.readRevision(),
        groups: groups,
        folders: folders,
        legacyFolderGroupIds: aliases,
        onProgress: (done, total) =>
            onProgress?.call(BookmarkLibraryLoadPhase.indexing, done, total),
      );
    } catch (_) {
      performanceFailed = true;
      rethrow;
    } finally {
      performanceSpan.finish(failed: performanceFailed);
    }
  }

  /// Idempotent repair is also used after legacy import and full replacement.
  Future<void> ensureDefaultMemberships(List<Bookmark> bookmarks) async {
    var groups = await groupRepository.getGroups();
    if (!groups.any((g) => g.isDefault)) {
      try {
        await groupRepository.createGroup(
          'Default',
          id: defaultBookmarkGroupId,
        );
      } catch (_) {
        if (await groupRepository.getGroup(defaultBookmarkGroupId) == null) {
          rethrow;
        }
      }
      groups = await groupRepository.getGroups();
    }
    final work = CooperativeWork();
    final members = <int>{};
    for (final group in groups) {
      for (final id in group.bookmarkIds) {
        members.add(id);
        if (work.checkpoint() case final pause?) await pause;
      }
    }
    final missing = <int>{};
    for (final bookmark in bookmarks) {
      if (!members.contains(bookmark.id)) missing.add(bookmark.id);
      if (work.checkpoint() case final pause?) await pause;
    }
    if (missing.isNotEmpty) {
      try {
        await groupRepository.replaceMemberships(
          defaultBookmarkGroupId,
          {
            ...?groups.where((g) => g.isDefault).firstOrNull?.bookmarkIds,
            ...missing,
          },
          addedAt: {
            ...?groups.where((g) => g.isDefault).firstOrNull?.addedAt,
            for (final b in bookmarks)
              if (missing.contains(b.id)) b.id: bookmarkCreatedAt(b),
          },
        );
      } catch (_) {
        final saved = await groupRepository.getGroup(defaultBookmarkGroupId);
        if (saved == null || !saved.bookmarkIds.containsAll(missing)) rethrow;
      }
    }
  }

  Future<void> _initializeMembershipDates(List<Bookmark> bookmarks) async {
    final pending = (await groupRepository.getGroups())
        .where(
          (g) => g.addedAt.length != g.bookmarkIds.length,
        )
        .toList();
    if (pending.isEmpty) return;
    final byId = {for (final b in bookmarks) b.id: b};
    for (final group in pending) {
      await groupRepository.replaceMemberships(
        group.id,
        group.bookmarkIds,
        addedAt: {
          for (final id in group.bookmarkIds)
            if (byId[id] case final b?)
              id: group.addedAt[id] ?? bookmarkCreatedAt(b),
        },
      );
    }
  }

  Future<void> repairPoolMemberships() async {
    final pools = await groupRepository.getPoolBookmarks();
    if (pools.isEmpty) return;
    final validGroups = (await groupRepository.getGroups())
        .map((g) => g.id)
        .toSet();
    var changed = false;
    final repaired = [
      for (final pool in pools)
        (() {
          final memberships = pool.groupIds.intersection(validGroups);
          if (memberships.isEmpty) memberships.add(defaultBookmarkGroupId);
          if (memberships.length == pool.groupIds.length &&
              memberships.containsAll(pool.groupIds)) {
            return pool;
          }
          changed = true;
          return pool.withGroups(
            memberships,
            addedAt: {
              for (final id in memberships)
                id: pool.addedAt[id] ?? pool.createdAt,
            },
          );
        })(),
    ];
    if (changed) await groupRepository.replacePoolBookmarks(repaired);
  }

  Future<CollectionFolder> _createFolder(
    String name, {
    String? parentId,
  }) async {
    if (unifiedStore != null) {
      final aliases = await groupRepository.getLegacyFolderGroupIds();
      final group = await createGroup(
        name,
        parentGroupId: aliases[parentId] ?? parentId,
      );
      return CollectionFolder(
        id: group.id,
        name: group.name,
        parentId: group.parentGroupId,
        position: group.position,
      );
    }
    final folders = await groupRepository.getFolders();
    final tree = FolderTree(folders);
    if (parentId != null && !tree.byId.containsKey(parentId)) {
      throw const FormatException('Unknown parent');
    }
    final folder = CollectionFolder(
      id: const Uuid().v4(),
      name: name.trim(),
      parentId: parentId,
      position: tree.children(parentId).length,
    );
    await groupRepository.replaceFolderOrganization([
      ...folders,
      folder,
    ], await groupRepository.getGroups());
    return folder;
  }

  Future<void> _renameFolder(String id, String name) async {
    if (unifiedStore != null) {
      final aliases = await groupRepository.getLegacyFolderGroupIds();
      await groupRepository.renameGroup(aliases[id] ?? id, name);
      return;
    }
    final folders = await groupRepository.getFolders();
    if (!folders.any((f) => f.id == id)) {
      throw const FormatException('Unknown folder');
    }
    await groupRepository.replaceFolderOrganization([
      for (final f in folders) f.id == id ? f.copyWith(name: name.trim()) : f,
    ], await groupRepository.getGroups());
  }

  Future<void> _moveFolderItems({
    Set<String> folderIds = const {},
    Set<String> groupIds = const {},
    required String? destination,
  }) async {
    if (unifiedStore != null) {
      final aliases = await groupRepository.getLegacyFolderGroupIds();
      return moveGroups(
        {...groupIds, for (final id in folderIds) aliases[id] ?? id},
        parentGroupId: aliases[destination] ?? destination,
      );
    }
    final folders = await groupRepository.getFolders();
    final tree = FolderTree(folders);
    final moved = tree.move(folderIds, destination);
    final groups = await groupRepository.getGroups();
    if (!groups.map((g) => g.id).toSet().containsAll(groupIds)) {
      throw const FormatException('Unknown group');
    }
    if (groupIds.contains(defaultBookmarkGroupId)) {
      throw StateError('Default cannot be moved.');
    }
    final contained = {for (final id in folderIds) ...tree.subtree(id)};
    var position = groups
        .where((g) => g.folderId == destination)
        .fold(0, (n, g) => g.position >= n ? g.position + 1 : n);
    await groupRepository.replaceFolderOrganization(moved, [
      for (final g in groups)
        groupIds.contains(g.id) &&
                !contained.contains(g.folderId) &&
                g.folderId != destination
            ? g.copyWith(
                folderId: destination,
                home: destination == null,
                position: position++,
              )
            : g,
    ]);
  }

  Future<BookmarkFolderDeletionPreview> _previewDeleteFolder(String id) async {
    final snapshot = await _snapshotForMutation();
    return BookmarkFolderDeletionPreview.from(snapshot, id);
  }

  Future<void> _deleteFolder(BookmarkFolderDeletionPreview expected) async {
    final current = await previewDeleteFolder(expected.folderId);
    if (current != expected) throw BookmarkFolderChangedException(current);
    await _deleteCollections(
      current.snapshot,
      current.folderIds,
      current.groupIds,
      current.orphanBookmarkIds,
    );
  }

  Future<BookmarkCollectionDeletionPreview> _previewDeleteSelection({
    required Set<String> folderIds,
    required Set<String> groupIds,
  }) async => BookmarkCollectionDeletionPreview.from(
    await _snapshotForMutation(),
    folderIds: folderIds,
    groupIds: groupIds,
  );

  Future<void> _deleteSelection(
    BookmarkCollectionDeletionPreview expected,
  ) async {
    final current = await previewDeleteSelection(
      folderIds: expected.selectedFolderIds,
      groupIds: expected.selectedGroupIds,
    );
    if (current != expected) throw BookmarkCollectionChangedException(current);
    await _deleteCollections(
      current.snapshot,
      current.folderIds,
      current.groupIds,
      current.orphanBookmarkIds,
    );
  }

  Future<void> _deleteCollections(
    BookmarkLibraryState old,
    Set<String> folderIds,
    Set<String> deletedGroups,
    Set<int> orphanIds,
  ) async {
    final store = unifiedStore;
    if (store != null) {
      await store.commitOrganization(
        removeIds: orphanIds,
        removeGroupIds: deletedGroups,
        groups: old.groupTree.promotedChildrenFor(deletedGroups),
        folders: old.folders
            .where((folder) => !folderIds.contains(folder.id))
            .toList(),
      );
      return;
    }
    final orphans = [for (final id in orphanIds) old.bookmarksById[id]!];
    try {
      for (final id in deletedGroups) {
        await groupRepository.deleteGroup(id);
      }
      if (orphans.isNotEmpty) await bookmarkRepository.removeBookmarks(orphans);
      await groupRepository.replaceFolderOrganization(
        old.folders.where((f) => !folderIds.contains(f.id)).toList(),
        old.groups.where((g) => !deletedGroups.contains(g.id)).toList(),
      );
    } catch (error, stack) {
      final restored = await _restoreBookmarks(orphans);
      final errors = restored.errors;
      try {
        for (final g in _remapGroups(old.groups, restored.ids)) {
          if (await groupRepository.getGroup(g.id) == null) {
            await groupRepository.createGroup(g.name, id: g.id);
          }
          await groupRepository.replaceMemberships(
            g.id,
            g.bookmarkIds,
            addedAt: g.addedAt,
          );
        }
        await groupRepository.replaceFolderOrganization(
          old.folders,
          _remapGroups(old.groups, restored.ids).toList(),
        );
        await groupRepository.replacePoolBookmarks(old.pools);
      } catch (e) {
        errors.add(e);
      }
      _throwWithRollback(error, stack, errors);
    }
  }

  Future<List<BookmarkGroup>> _duplicateGroups(
    Map<String, String> names, {
    required List<BookmarkGroup> expectedGroups,
  }) async {
    final snapshot = await _snapshotForMutation();
    if (names.isEmpty ||
        names.length != expectedGroups.length ||
        !expectedGroups.every(
          (group) =>
              names.containsKey(group.id) &&
              snapshot.groupsById[group.id] == group,
        )) {
      throw StateError('Selected bookmark groups changed');
    }
    if (unifiedStore != null) return _duplicateUnifiedGroups(names, snapshot);
    final created = <BookmarkGroup>[];
    try {
      for (final group in expectedGroups) {
        created.add(await duplicateGroup(group.id, names[group.id]!));
      }
      return List.unmodifiable(created);
    } catch (error, stack) {
      final rollbackErrors = <Object>[];
      for (final group in created.reversed) {
        try {
          await groupRepository.deleteGroup(group.id);
        } catch (failure) {
          rollbackErrors.add(failure);
        }
      }
      _throwWithRollback(error, stack, rollbackErrors);
    }
  }

  Future<PostBookmark> upgradeBookmarkSnapshot({
    required PostBookmark bookmark,
    required Post post,
    required BooruPostDataCodec? dataCodec,
    DateTime? updatedAt,
  }) async {
    final snapshot = const StoredPostCodec().encode(
      post,
      dataCodec: dataCodec,
    );
    final upgraded = PostBookmark.fromSnapshot(
      id: bookmark.id,
      createdAt: bookmark.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      snapshot: snapshot,
      post: post,
      postId: post.id,
      sourceUrl: bookmark.sourceUrl,
    );
    await bookmarkRepository.updateBookmark(upgraded);
    return upgraded;
  }

  Future<bool> addBookmarkToGroup({
    required String groupId,
    PostBookmark? existingBookmark,
    BookmarkUniqueId? createBookmarkIdentity,
    Future<PostBookmark> Function()? createBookmark,
    Future<PostBookmark> Function()? prepareBookmark,
  }) async {
    if (unifiedStore != null) {
      if (existingBookmark != null) {
        return await _addUnifiedMembers([existingBookmark], groupId) > 0;
      }
      if (prepareBookmark == null) {
        throw ArgumentError('A prepared Post draft is required');
      }
      final draft = await prepareBookmark();
      if (draft.uniqueId != createBookmarkIdentity) {
        throw const FormatException('Prepared Post identity changed');
      }
      return (await saveDraftsToGroup([draft], groupId)).addedCount > 0;
    }
    final group = await groupRepository.getGroup(groupId);
    if (group == null) {
      throw StateError('Bookmark group $groupId does not exist.');
    }
    final (:bookmark, :created) = switch ((
      existingBookmark,
      createBookmarkIdentity,
      createBookmark,
    )) {
      (final bookmark?, _, _) => await _resolveStoredBookmark(bookmark),
      (null, final identity?, final creator?) => await _createBookmark(
        identity,
        creator,
      ),
      _ => throw ArgumentError('A bookmark or creator identity is required.'),
    };
    if (group.bookmarkIds.contains(bookmark.id)) return false;

    try {
      await groupRepository.addBookmarks(groupId, {bookmark.id});
      return true;
    } catch (error, stackTrace) {
      final rollbackErrors = await _restoreMemberships([group]);
      if (created) {
        try {
          await bookmarkRepository.removeBookmark(bookmark);
        } catch (rollbackError) {
          rollbackErrors.add(rollbackError);
        }
      }
      _throwWithRollback(error, stackTrace, rollbackErrors);
    }
  }

  Future<BookmarkGroup> duplicateGroup(String groupId, String name) async {
    if (unifiedStore != null) {
      return groupRepository.duplicateGroup(groupId, name: name);
    }
    final source = await groupRepository.getGroup(groupId);
    if (source == null) {
      throw StateError('Bookmark group $groupId does not exist.');
    }
    final pools = await groupRepository.getPoolBookmarks();
    final duplicate = await createGroup(name);
    try {
      final result = await groupRepository.replaceMemberships(
        duplicate.id,
        source.bookmarkIds,
        addedAt: source.addedAt,
      );
      await groupRepository.replacePoolBookmarks([
        for (final pool in pools)
          if (pool.groupIds.contains(source.id))
            pool.withGroups(
              {...pool.groupIds, duplicate.id},
              addedAt: {
                ...pool.addedAt,
                duplicate.id: pool.addedAt[source.id] ?? pool.createdAt,
              },
            )
          else
            pool,
      ]);
      return result;
    } catch (error, stackTrace) {
      final rollbackErrors = <Object>[];
      try {
        await groupRepository.deleteGroup(duplicate.id);
      } catch (rollbackError) {
        rollbackErrors.add(rollbackError);
      }
      _throwWithRollback(error, stackTrace, rollbackErrors);
    }
  }

  Future<int> addBookmarksToGroup(
    Iterable<Bookmark> bookmarks,
    String groupId,
  ) async {
    if (unifiedStore != null) return _addUnifiedMembers(bookmarks, groupId);
    final group = await groupRepository.getGroup(groupId);
    if (group == null) {
      throw StateError('Bookmark group $groupId does not exist.');
    }
    final selected = bookmarks.whereType<PostBookmark>().toList();
    final stored = await bookmarkRepository.getBookmarksByIdentityOrThrow(
      selected.map((b) => b.uniqueId),
      imageUrlResolver: imageUrlResolver,
    );
    final created = <PostBookmark>[];
    try {
      final ids = <int>{};
      for (final snapshot in selected) {
        final existing = stored[snapshot.uniqueId];
        if (existing != null) {
          ids.add(existing.id);
          continue;
        }
        final resolved = await _createBookmark(
          snapshot.uniqueId,
          () async => (await bookmarkRepository.addBookmarkWithBookmarks([
            snapshot,
          ])).single,
        );
        ids.add(resolved.bookmark.id);
        stored[snapshot.uniqueId] = resolved.bookmark;
        if (resolved.created) created.add(resolved.bookmark);
      }
      final addedIds = ids.difference(group.bookmarkIds);
      if (addedIds.isEmpty) return 0;
      await groupRepository.addBookmarks(groupId, addedIds);
      return addedIds.length;
    } catch (error, stackTrace) {
      final errors = await _restoreMemberships([group]);
      try {
        await bookmarkRepository.removeBookmarks(created);
      } catch (e) {
        errors.add(e);
      }
      _throwWithRollback(error, stackTrace, errors);
    }
  }

  Future<BookmarkGroup> createGroup(
    String name, {
    String? parentGroupId,
  }) => _scope(() async {
    final id = const Uuid().v4().toLowerCase();
    final store = unifiedStore;
    if (store != null) {
      final normalized = name.trim();
      if (normalized.isEmpty) throw const FormatException('Empty Group name');
      final groups = await groupRepository.getGroups();
      if (parentGroupId != null &&
          !groups.any((group) => group.id == parentGroupId)) {
        throw StateError('Parent Bookmark Group no longer exists');
      }
      final group = BookmarkGroup(
        id: id,
        name: normalized,
        bookmarkIds: const {},
        parentGroupId: parentGroupId,
        position: groups
            .where((group) => group.parentGroupId == parentGroupId)
            .fold(
              0,
              (n, group) => group.position >= n ? group.position + 1 : n,
            ),
      );
      BookmarkGroupTree([...groups, group]);
      try {
        await store.commitOrganization(groups: [group]);
      } catch (error, stack) {
        // Finish journal replay before deciding whether a committed-then-throw
        // write created this exact group. Never allocate a replacement UUID.
        try {
          if (await groupRepository.getGroup(id) == group) return group;
        } catch (_) {}
        Error.throwWithStackTrace(error, stack);
      }
      return group;
    }
    if (parentGroupId != null) {
      throw StateError('Nested Groups require unified storage');
    }
    try {
      return await groupRepository.createGroup(name, id: id);
    } catch (error, stack) {
      try {
        if (await groupRepository.getGroup(id) case final committed?) {
          return committed;
        }
      } catch (_) {}
      Error.throwWithStackTrace(error, stack);
    }
  });

  Future<void> moveGroups(
    Set<String> groupIds, {
    required String? parentGroupId,
  }) => _scope(() async {
    final store =
        unifiedStore ??
        (throw StateError('Nested Groups require unified storage'));
    final groups = await groupRepository.getGroups();
    final tree = BookmarkGroupTree(groups);
    if (!tree.groupsById.keys.toSet().containsAll(groupIds) ||
        (parentGroupId != null &&
            !tree.groupsById.containsKey(parentGroupId))) {
      throw StateError('Bookmark Group no longer exists');
    }
    if (groupIds.contains(defaultBookmarkGroupId)) {
      throw StateError('Default cannot be moved');
    }
    // One ancestor walk validates the destination against every selected group.
    final destinationPath = parentGroupId == null
        ? const <String>{}
        : {
            parentGroupId,
            ...tree.ancestors(parentGroupId).map((group) => group.id),
          };
    if (groupIds.intersection(destinationPath).isNotEmpty) {
      throw ArgumentError('Cannot move a Group into its descendant');
    }
    final roots = tree.selectionRoots(groupIds);
    var position = tree
        .childrenOf(parentGroupId)
        .fold(0, (n, group) => group.position >= n ? group.position + 1 : n);
    final changed = <BookmarkGroup>[
      for (final group in roots)
        if (group.parentGroupId != parentGroupId)
          group.copyWith(
            parentGroupId: parentGroupId,
            home: parentGroupId == null,
            position: position++,
          ),
    ];
    if (changed.isEmpty) return;
    final changes = {for (final group in changed) group.id: group};
    BookmarkGroupTree([for (final group in groups) changes[group.id] ?? group]);
    await store.commitOrganization(groups: changed);
  });

  Future<BookmarkGroupRemovalResult> removeBookmarksFromGroup(
    Iterable<Bookmark> bookmarks,
    String groupId, {
    Set<String> poolLocalIds = const {},
  }) async {
    if (unifiedStore != null) {
      return _removeUnifiedMembers(bookmarks, groupId, poolLocalIds);
    }
    final pools = poolLocalIds.isEmpty
        ? const <CollectionBookmark>[]
        : await groupRepository.getPoolBookmarks();
    final affectedPools = pools
        .where(
          (p) =>
              poolLocalIds.contains(p.localId) && p.groupIds.contains(groupId),
        )
        .toList();
    final groups = await groupRepository.getGroups();
    final target = groups.where((group) => group.id == groupId).firstOrNull;
    if (target == null) {
      throw StateError('Bookmark group $groupId does not exist.');
    }
    final selected = await bookmarkRepository.getBookmarksByIdentityOrThrow(
      bookmarks.whereType<PostBookmark>().map((b) => b.uniqueId),
      imageUrlResolver: imageUrlResolver,
    );
    final selectedById = {
      for (final bookmark in selected.values) bookmark.id: bookmark,
    };
    final affectedIds = target.bookmarkIds.intersection(
      selectedById.keys.toSet(),
    );
    if (affectedIds.isEmpty && affectedPools.isEmpty) {
      return const BookmarkGroupRemovalResult(
        removedCount: 0,
      );
    }

    final otherMembershipIds = <int>{};
    for (final group in groups.where((group) => group.id != groupId)) {
      otherMembershipIds.addAll(group.bookmarkIds);
    }
    final finalMembershipIds = affectedIds.difference(otherMembershipIds);
    final toDelete = finalMembershipIds.map((id) => selectedById[id]!).toList();

    try {
      if (affectedIds.isNotEmpty) {
        await groupRepository.removeBookmarks(groupId, affectedIds);
      }
    } catch (error, stackTrace) {
      _throwWithRollback(
        error,
        stackTrace,
        await _restoreMemberships([target]),
      );
    }
    try {
      if (toDelete.isNotEmpty) {
        await bookmarkRepository.removeBookmarks(toDelete);
      }
      if (affectedPools.isNotEmpty) {
        await groupRepository.replacePoolBookmarks([
          for (final pool in pools)
            if (!affectedPools.contains(pool))
              pool
            else if (pool.groupIds.difference({groupId}) case final memberships
                when memberships.isNotEmpty)
              pool.withGroups(memberships),
        ]);
      }
    } catch (error, stackTrace) {
      final restored = await _restoreBookmarks(toDelete);
      final rollbackErrors = restored.errors;
      if (affectedPools.isNotEmpty) {
        try {
          await groupRepository.replacePoolBookmarks(pools);
        } catch (e) {
          rollbackErrors.add(e);
        }
      }
      rollbackErrors.addAll(
        await _restoreMemberships(_remapGroups([target], restored.ids)),
      );
      _throwWithRollback(error, stackTrace, rollbackErrors);
    }

    return BookmarkGroupRemovalResult(
      removedCount: affectedIds.length + affectedPools.length,
      removedPools: List.unmodifiable(affectedPools),
      addedAt: {
        for (final id in affectedIds)
          selectedById[id]!.uniqueId:
              target.addedAt[id] ?? selectedById[id]!.createdAt,
      },
      groupId: groupId,
      removedBookmarks: List.unmodifiable(
        affectedIds.map((id) => selectedById[id]!),
      ),
      deletedBookmarks: List.unmodifiable(toDelete),
    );
  }

  Future<void> undoRemoval(BookmarkGroupRemovalResult removal) async {
    if (unifiedStore != null && removal.removedRecords.isNotEmpty) {
      return _undoUnifiedRemoval(removal);
    }
    final groupId = removal.groupId;
    if (groupId == null || removal.removedCount == 0) return;
    final target = await groupRepository.getGroup(groupId);
    if (target == null) throw StateError('The source group no longer exists.');
    final byIdentity = await bookmarkRepository.getBookmarksByIdentityOrThrow(
      removal.removedBookmarks.map((b) => b.uniqueId),
      imageUrlResolver: imageUrlResolver,
    );
    final deleted = removal.deletedBookmarks.map((b) => b.uniqueId).toSet();
    final oldPools = removal.removedPools.isEmpty
        ? const <CollectionBookmark>[]
        : await groupRepository.getPoolBookmarks();
    final created = <PostBookmark>[];
    final members = <int>{};
    try {
      for (final old in removal.removedBookmarks) {
        final existing = byIdentity[old.uniqueId];
        if (existing != null) {
          members.add(existing.id);
        } else if (deleted.contains(old.uniqueId)) {
          final restored = await _createBookmark(
            old.uniqueId,
            () async => (await bookmarkRepository.addBookmarkWithBookmarks([
              old,
            ])).single,
          );
          if (restored.created) created.add(restored.bookmark);
          byIdentity[old.uniqueId] = restored.bookmark;
          members.add(restored.bookmark.id);
        }
      }
      final added = members.difference(target.bookmarkIds);
      if (added.isNotEmpty) {
        await groupRepository.replaceMemberships(
          groupId,
          {
            ...target.bookmarkIds,
            ...added,
          },
          addedAt: {
            ...target.addedAt,
            for (final old in removal.removedBookmarks)
              if (byIdentity[old.uniqueId] case final restored?
                  when added.contains(restored.id))
                restored.id: removal.addedAt[old.uniqueId] ?? old.createdAt,
          },
        );
      }
      if (removal.removedPools.isNotEmpty) {
        final next = {for (final pool in oldPools) pool.identity: pool};
        for (final old in removal.removedPools) {
          final current = next[old.identity];
          next[old.identity] = (current ?? old).withGroups(
            {
              ...?current?.groupIds,
              groupId,
            },
            addedAt: {
              ...?current?.addedAt,
              if (!(current?.groupIds.contains(groupId) ?? false))
                groupId: old.addedAt[groupId] ?? old.createdAt,
            },
          );
        }
        await groupRepository.replacePoolBookmarks(next.values.toList());
      }
    } catch (error, stack) {
      final errors = await _restoreMemberships([target]);
      if (removal.removedPools.isNotEmpty) {
        try {
          await groupRepository.replacePoolBookmarks(oldPools);
        } catch (e) {
          errors.add(e);
        }
      }
      try {
        await bookmarkRepository.removeBookmarks(created);
      } catch (e) {
        errors.add(e);
      }
      _throwWithRollback(error, stack, errors);
    }
  }

  Future<void> deleteBookmarks(Iterable<Bookmark> bookmarks) async {
    if (unifiedStore != null) return _deleteUnifiedRecords(bookmarks);
    final stored = await bookmarkRepository.getBookmarksByIdentityOrThrow(
      bookmarks.whereType<PostBookmark>().map((b) => b.uniqueId),
      imageUrlResolver: imageUrlResolver,
    );
    final bookmarkList = stored.values.toList();
    if (bookmarkList.isEmpty) return;
    final groups = await groupRepository.getGroups();
    final ids = bookmarkList.map((bookmark) => bookmark.id).toSet();
    final affectedGroups = {
      for (final group in groups)
        if (group.bookmarkIds.any(ids.contains)) group.id: group.bookmarkIds,
    };

    try {
      for (final groupId in affectedGroups.keys) {
        await groupRepository.removeBookmarks(groupId, ids);
      }
      await bookmarkRepository.removeBookmarks(bookmarkList);
    } catch (error, stackTrace) {
      final restored = await _restoreBookmarks(bookmarkList);
      final rollbackErrors = restored.errors;
      rollbackErrors.addAll(
        await _restoreMemberships(
          _remapGroups(
            groups.where((group) => affectedGroups.containsKey(group.id)),
            restored.ids,
          ),
        ),
      );
      _throwWithRollback(
        error,
        stackTrace,
        rollbackErrors,
      );
    }
  }

  Future<BookmarkGroupDeletionPreview> deleteGroup(String groupId) async {
    if (unifiedStore != null) return _deleteUnifiedGroup(groupId);
    final state = await _snapshotForMutation();
    final preview = await groupRepository.previewDeleteGroup(groupId);
    try {
      await groupRepository.deleteGroup(groupId);
    } catch (error, stackTrace) {
      BookmarkGroup? remaining;
      try {
        remaining = await groupRepository.getGroup(groupId);
      } catch (_) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      if (remaining != null) Error.throwWithStackTrace(error, stackTrace);
    }
    final orphanBookmarks = preview.orphanBookmarkIds
        .map((id) => state.bookmarksById[id])
        .nonNulls
        .toList();
    try {
      if (orphanBookmarks.isNotEmpty) {
        await bookmarkRepository.removeBookmarks(orphanBookmarks);
      }
    } catch (error, stackTrace) {
      final restored = await _restoreBookmarks(orphanBookmarks);
      final rollbackErrors = restored.errors;
      try {
        await groupRepository.createGroup(
          preview.group.name,
          id: preview.group.id,
        );
      } catch (rollbackError) {
        rollbackErrors.add(rollbackError);
      }
      try {
        await groupRepository.replaceMemberships(
          preview.group.id,
          _remapGroups([preview.group], restored.ids).single.bookmarkIds,
          addedAt: _remapGroups([preview.group], restored.ids).single.addedAt,
        );
      } catch (rollbackError) {
        rollbackErrors.add(rollbackError);
      }
      try {
        await groupRepository.replaceFolderOrganization(
          state.folders,
          _remapGroups(state.groups, restored.ids).toList(),
        );
        await groupRepository.replacePoolBookmarks(state.pools);
      } catch (e) {
        rollbackErrors.add(e);
      }
      _throwWithRollback(error, stackTrace, rollbackErrors);
    }
    return preview;
  }

  Future<List<Object>> _restoreMemberships(
    Iterable<BookmarkGroup> groups,
  ) async {
    final errors = <Object>[];
    for (final group in groups) {
      try {
        await groupRepository.replaceMemberships(
          group.id,
          group.bookmarkIds,
          addedAt: group.addedAt,
        );
      } catch (error) {
        errors.add(error);
      }
    }
    return errors;
  }

  Iterable<BookmarkGroup> _remapGroups(
    Iterable<BookmarkGroup> groups,
    Map<int, int> ids,
  ) => groups.map(
    (group) => group.copyWith(
      bookmarkIds: {for (final id in group.bookmarkIds) ids[id] ?? id},
      addedAt: {
        for (final entry in group.addedAt.entries)
          ids[entry.key] ?? entry.key: entry.value,
      },
    ),
  );

  Future<({List<Object> errors, Map<int, int> ids})> _restoreBookmarks(
    Iterable<PostBookmark> bookmarks,
  ) async {
    final errors = <Object>[];
    final ids = <int, int>{};
    for (final bookmark in bookmarks) {
      try {
        // A committed deletion consumes its ID permanently, including when the
        // writer throws afterwards. Recreate content through the allocator and
        // restore each membership/date under the returned ID.
        final existing = await bookmarkRepository.readStoredBookmark(
          bookmark.id,
          imageUrlResolver: imageUrlResolver,
        );
        final restored = existing is PostBookmark
            ? existing
            : (await bookmarkRepository.addBookmarkWithBookmarks([bookmark]))
                  .single;
        ids[bookmark.id] = restored.id;
        final original = bookmark.copyWith(id: restored.id);
        if (restored != original) {
          await bookmarkRepository.updateBookmark(original);
        }
      } catch (error) {
        errors.add(error);
      }
    }
    return (errors: errors, ids: ids);
  }

  Future<({PostBookmark bookmark, bool created})> _resolveStoredBookmark(
    PostBookmark snapshot,
  ) async {
    final stored = await _findBookmark(snapshot.uniqueId);
    if (stored != null) return (bookmark: stored, created: false);
    return _createBookmark(
      snapshot.uniqueId,
      () async => (await bookmarkRepository.addBookmarkWithBookmarks([
        snapshot,
      ])).single,
    );
  }

  Future<({PostBookmark bookmark, bool created})> _createBookmark(
    BookmarkUniqueId identity,
    Future<PostBookmark> Function() creator,
  ) async {
    try {
      return (bookmark: await creator(), created: true);
    } catch (error, stackTrace) {
      try {
        if (await _findBookmark(identity) case final committed?) {
          return (bookmark: committed, created: true);
        }
      } catch (_) {}
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<PostBookmark?> _findBookmark(BookmarkUniqueId identity) async =>
      (await bookmarkRepository.getBookmarksByIdentityOrThrow(
        [identity],
        imageUrlResolver: imageUrlResolver,
      ))[identity];
}

Never _throwWithRollback(
  Object operationError,
  StackTrace operationStackTrace,
  List<Object> rollbackErrors,
) {
  if (rollbackErrors.isNotEmpty) {
    throw BookmarkLibraryRollbackException(
      operationError: operationError,
      rollbackErrors: List.unmodifiable(rollbackErrors),
    );
  }
  Error.throwWithStackTrace(operationError, operationStackTrace);
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

class BookmarkFolderDeletionPreview extends Equatable {
  BookmarkFolderDeletionPreview.from(this.snapshot, this.folderId) {
    if (snapshot.hasUnifiedRecords && snapshot.folders.isEmpty) {
      final id = snapshot.legacyFolderGroupIds[folderId] ?? folderId;
      if (!snapshot.groupsById.containsKey(id) ||
          id == defaultBookmarkGroupId) {
        throw const FormatException('Unknown local Group deletion');
      }
      folderIds = const {};
      groupIds = {id};
    } else {
      folderIds = FolderTree(snapshot.folders).subtree(folderId);
      groupIds = {
        for (final group in snapshot.groups)
          if (folderIds.contains(group.folderId)) group.id,
      };
    }
    final outside = {
      for (final g in snapshot.groups)
        if (!groupIds.contains(g.id)) ...g.bookmarkIds,
    };
    orphanBookmarkIds =
        {
              for (final g in snapshot.groups)
                if (groupIds.contains(g.id)) ...g.bookmarkIds,
            }
            .difference(outside)
            .intersection(
              (snapshot.hasUnifiedRecords
                      ? snapshot.byId.keys
                      : snapshot.bookmarksById.keys)
                  .toSet(),
            );
  }
  final BookmarkLibraryState snapshot;
  final String folderId;
  late final Set<String> folderIds;
  late final Set<String> groupIds;
  late final Set<int> orphanBookmarkIds;
  Set<String> get orphanPoolIds => {
    if (!snapshot.hasUnifiedRecords)
      for (final pool in snapshot.pools)
        if (pool.groupIds.difference(groupIds).isEmpty) pool.localId,
  };
  @override
  List<Object?> get props => [snapshot, folderId];
}

class BookmarkFolderChangedException implements Exception {
  const BookmarkFolderChangedException(this.preview);
  final BookmarkFolderDeletionPreview preview;
}

/// One preview covers the entire selected collection, including shared orphans.
class BookmarkCollectionDeletionPreview extends Equatable {
  BookmarkCollectionDeletionPreview.from(
    this.snapshot, {
    required Set<String> folderIds,
    required Set<String> groupIds,
  }) : selectedFolderIds = Set.unmodifiable(folderIds),
       selectedGroupIds = Set.unmodifiable(groupIds) {
    if (snapshot.hasUnifiedRecords && snapshot.folders.isEmpty) {
      final selected = {
        ...groupIds,
        for (final id in folderIds) snapshot.legacyFolderGroupIds[id] ?? id,
      };
      if (selected.isEmpty ||
          !snapshot.groupsById.keys.toSet().containsAll(selected)) {
        throw const FormatException('Unknown or empty Group selection');
      }
      if (selected.contains(defaultBookmarkGroupId)) {
        throw StateError('Default cannot be deleted');
      }
      this.folderIds = const {};
      this.groupIds = Set.unmodifiable({
        for (final root in snapshot.groupTree.selectionRoots(selected))
          ...snapshot.groupTree.subtreeIds(root.id),
      });
    } else {
      final tree = FolderTree(snapshot.folders);
      if ((folderIds.isEmpty && groupIds.isEmpty) ||
          !tree.byId.keys.toSet().containsAll(folderIds) ||
          !snapshot.groupsById.keys.toSet().containsAll(groupIds)) {
        throw const FormatException('Unknown or empty collection selection');
      }
      if (groupIds.contains(defaultBookmarkGroupId)) {
        throw StateError('Default cannot be deleted');
      }
      this.folderIds = {for (final id in folderIds) ...tree.subtree(id)};
      this.groupIds = {
        ...groupIds,
        for (final group in snapshot.groups)
          if (this.folderIds.contains(group.folderId) && !group.isDefault)
            group.id,
      };
    }
    final outside = {
      for (final group in snapshot.groups)
        if (!this.groupIds.contains(group.id)) ...group.bookmarkIds,
    };
    orphanBookmarkIds =
        {
              for (final group in snapshot.groups)
                if (this.groupIds.contains(group.id)) ...group.bookmarkIds,
            }
            .difference(outside)
            .intersection(
              (snapshot.hasUnifiedRecords
                      ? snapshot.byId.keys
                      : snapshot.bookmarksById.keys)
                  .toSet(),
            );
  }
  final BookmarkLibraryState snapshot;
  final Set<String> selectedFolderIds;
  final Set<String> selectedGroupIds;
  late final Set<String> folderIds;
  late final Set<String> groupIds;
  late final Set<int> orphanBookmarkIds;
  Set<String> get orphanPoolIds => {
    if (!snapshot.hasUnifiedRecords)
      for (final pool in snapshot.pools)
        if (pool.groupIds.difference(groupIds).isEmpty) pool.localId,
  };
  @override
  List<Object?> get props => [snapshot, selectedFolderIds, selectedGroupIds];
}

class BookmarkCollectionChangedException implements Exception {
  const BookmarkCollectionChangedException(this.preview);
  final BookmarkCollectionDeletionPreview preview;
}
