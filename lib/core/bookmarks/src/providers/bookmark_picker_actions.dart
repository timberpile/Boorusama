import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../configs/manage/providers.dart';
import '../../../configs/config/types.dart';
import '../../../content/content_access_provider.dart';
import '../types/bookmark.dart';
import '../types/bookmark_library_state.dart';
import '../types/bookmark_picker_request.dart';
import '../types/bookmark_record_fields.dart';
import '../types/unified_bookmark_store.dart';
import '../services/bookmark_library_service.dart';
import '../types/bookmark_target.dart';
import '../types/pool_bookmark.dart';
import 'bookmark_provider.dart';
import 'pool_bookmark_provider.dart';
import 'related_bookmark_provider.dart';

/// Keep the shared draft alive while a picker or its creation dialog owns it.
/// Preparation never gates opening; a complete draft is needed only for a write.
void watchBookmarkPickerDraft(WidgetRef ref, BookmarkPickerRequest request) {
  final identity = request.collectionIdentity;
  if (identity != null &&
      (ref
              .watch(bookmarkProvider)
              .valueOrNull
              ?.pools
              .any((p) => p.identity == identity) ??
          false)) {
    return;
  }
  switch (request) {
    case RemotePoolBookmarkPickerRequest(:final source, :final pool):
      ref.watch(poolBookmarkDraftProvider((source, pool)));
    case RelatedBookmarkPickerRequest(
      :final source,
      :final family,
      :final cachedMembers,
      :final visibleOrder,
    ):
      ref.watch(
        relatedBookmarkCachedDraftProvider(
          RelatedBookmarkDraftInput(
            config: source,
            family: family,
            cachedMembers: cachedMembers,
            order: visibleOrder,
          ),
        ),
      );
    default:
      break;
  }
}

/// A saved item can lose its local ID when this picker removes its last
/// membership. Keep the removed snapshot so a later save can use the same
/// content, and bind to the new ID if it is restored by Undo or another save.
class BookmarkPickerSavedTarget {
  BookmarkPickerSavedTarget(this._record);

  Bookmark _record;
  Bookmark? _removed;

  void _didRemove(BookmarkGroupRemovalResult removal) {
    _removed = removal.deletedRecords
        .where(
          (record) =>
              record.id == _record.id &&
              bookmarkContentIdentity(record) != null,
        )
        .firstOrNull;
  }

  int recordId(BookmarkLibraryState? library) {
    if (_removed case final removed?) {
      final identity = bookmarkContentIdentity(removed);
      final restored = library?.byId[library.idByContent[identity]];
      if (restored != null &&
          bookmarkEngine(restored) == bookmarkEngine(removed)) {
        _record = restored;
        _removed = null;
      }
    }
    return _record.id;
  }
}

/// One operation owner per picker, transferred explicitly to group creation.
/// The presenter supplies ownership, including the anchor's closing animation.
class BookmarkPickerActions {
  BookmarkPickerActions({
    required this.container,
    required BookmarkPickerRequest request,
    required this.isActive,
    BookmarkPickerSavedTarget? savedTarget,
  }) : savedTarget =
           savedTarget ??
           (request is SavedBookmarkPickerRequest
               ? BookmarkPickerSavedTarget(request.record)
               : null),
       request = switch (request) {
         PostBookmarkPickerRequest(
           :final config,
           :final post,
           :final access,
           source: null,
         ) =>
           PostBookmarkPickerRequest(
             config: config,
             post: post,
             access: access,
             source: container
                 .read(booruConfigProvider)
                 .where((source) => source.auth == config)
                 .firstOrNull,
           ),
         _ => request,
       };
  final ProviderContainer container;
  final BookmarkPickerRequest request;
  final BookmarkPickerSavedTarget? savedTarget;
  final bool Function() isActive;
  var _pending = false;
  var _disposed = false;

  bool get pending => _pending;

  void dispose() => _disposed = true;

  void _checkOwnership() {
    if (_disposed || !isActive()) throw StateError('Bookmark picker dismissed');
    final access = switch (request) {
      ContentGroupBookmarkPickerRequest(:final access) => access,
      PostBookmarkPickerRequest(:final access) => access,
      _ => null,
    };
    if (access != null &&
        container.read(contentAccessContextProvider(access)) == null) {
      throw StateError('Bookmark picker source changed');
    }
    if (request.source case final source?) {
      final public = source.anonymousReadScope;
      if (public != null) {
        if (!public.isCurrent) {
          throw StateError('Bookmark picker source changed');
        }
        final access = container.read(contentAccessContextProvider(public.key));
        if (access == null ||
            access.key.profileId != null ||
            !identical(access.config, source)) {
          throw StateError('Bookmark picker source changed');
        }
      } else if (!container.read(booruConfigProvider).contains(source)) {
        throw StateError('Bookmark picker source changed');
      }
    }
  }

  Future<CollectionBookmark?> _resolveCollection() async {
    _checkOwnership();
    final identity = request.collectionIdentity;
    final saved = container
        .read(bookmarkProvider)
        .valueOrNull
        ?.pools
        .where((p) => p.identity == identity)
        .firstOrNull;
    final draft =
        saved ??
        switch (request) {
          StoredBookmarkPickerRequest(:final collection) => collection,
          RemotePoolBookmarkPickerRequest(:final source, :final pool) =>
            await container.read(
              poolBookmarkDraftProvider((source, pool)).future,
            ),
          RelatedBookmarkPickerRequest(
            :final source,
            :final family,
            :final cachedMembers,
            :final visibleOrder,
          ) =>
            await container.read(
              relatedBookmarkCachedDraftProvider(
                RelatedBookmarkDraftInput(
                  config: source,
                  family: family,
                  cachedMembers: cachedMembers,
                  order: visibleOrder,
                ),
              ).future,
            ),
          PostBookmarkPickerRequest() ||
          SavedBookmarkPickerRequest() ||
          ContentGroupBookmarkPickerRequest() => null,
        };
    _checkOwnership();
    return draft;
  }

  Future<BookmarkToggleOutcome?> toggle(
    String groupId, {
    required void Function(BookmarkGroupRemovalResult) onRemoved,
  }) => withBookmarkCommitGuard(
    () => _toggle(groupId, onRemoved: onRemoved),
    _checkOwnership,
  );

  Future<BookmarkToggleOutcome?> _toggle(
    String groupId, {
    required void Function(BookmarkGroupRemovalResult) onRemoved,
  }) async {
    if (_pending) return null;
    _pending = true;
    try {
      _checkOwnership();
      if (request case ContentGroupBookmarkPickerRequest(:final draft)) {
        return await container
            .read(bookmarkProvider.notifier)
            .toggleContentGroupTarget(
              draft,
              groupId: groupId,
              onRemoved: onRemoved,
              beforeCommit: _checkOwnership,
            );
      }
      if (savedTarget case final target?) {
        final notifier = container.read(bookmarkProvider.notifier);
        target.recordId(container.read(bookmarkProvider).valueOrNull);
        if (target._removed case final removed?) {
          await notifier.addBookmarkDraftsToGroup(
            [removed],
            groupId,
            manual: true,
          );
          return BookmarkToggleOutcome.added;
        }
        return await notifier.toggleSavedBookmarkTarget(
          target._record,
          groupId: groupId,
          onRemoved: (removal) {
            target._didRemove(removal);
            onRemoved(removal);
          },
        );
      }
      final collection = await _resolveCollection();
      _checkOwnership();
      final notifier = container.read(bookmarkProvider.notifier);
      return collection != null
          ? await notifier.togglePoolTarget(
              collection,
              groupId: groupId,
              initialRelatedOrder: switch (request) {
                RelatedBookmarkPickerRequest(:final visibleOrder) =>
                  visibleOrder,
                _ => null,
              },
              onRemoved: onRemoved,
            )
          : await notifier.togglePostTarget(
              request.config,
              (request as PostBookmarkPickerRequest).post,
              target: BookmarkTarget.group(groupId),
              onRemoved: onRemoved,
            );
    } finally {
      _pending = false;
    }
  }

  Future<void> createGroup(
    String name,
    String? parentGroupId, {
    required void Function() beforeCommit,
  }) => withBookmarkCommitGuard(
    () => _createGroup(name, parentGroupId, beforeCommit: beforeCommit),
    _checkOwnership,
  );

  Future<void> _createGroup(
    String name,
    String? parentGroupId, {
    required void Function() beforeCommit,
  }) async {
    if (_pending) return;
    _pending = true;
    try {
      final collection = await _resolveCollection();
      _checkOwnership();
      beforeCommit();
      if (request case ContentGroupBookmarkPickerRequest(:final draft)) {
        await container
            .read(bookmarkProvider.notifier)
            .createGroupWithContentDraft(
              name,
              draft,
              parentGroupId: parentGroupId,
              beforeCommit: _checkOwnership,
            );
        return;
      }
      if (request case PostBookmarkPickerRequest(
        access: final _?,
        :final config,
        :final post,
      )) {
        await container
            .read(bookmarkProvider.notifier)
            .createGroupWithCapturedPost(
              name,
              config,
              post,
              parentGroupId: parentGroupId,
              beforeCommit: _checkOwnership,
            );
        return;
      }
      if (savedTarget case final target?) {
        target.recordId(container.read(bookmarkProvider).valueOrNull);
        final removed = target._removed;
        await container
            .read(bookmarkProvider.notifier)
            .createGroupWithSavedRecords(
              name,
              [if (removed == null) target._record],
              parentGroupId: parentGroupId,
              drafts: [?removed],
            );
        return;
      }
      await container
          .read(bookmarkProvider.notifier)
          .createGroupWithPosts(
            name,
            request.config,
            switch (request) {
              PostBookmarkPickerRequest(:final post) => [post],
              _ => [],
            },
            parentGroupId: parentGroupId,
            pools: [?collection],
            initialRelatedOrder: switch (request) {
              RelatedBookmarkPickerRequest(:final visibleOrder) => visibleOrder,
              _ => null,
            },
          );
    } finally {
      _pending = false;
    }
  }
}
