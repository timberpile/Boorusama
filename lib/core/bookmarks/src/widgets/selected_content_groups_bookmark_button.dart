import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../configs/config/types.dart';
import '../../../content/content_access_provider.dart';
import '../../../content/groups/group_capability.dart';
import '../../../navigation/app_navigation.dart';
import '../../../navigation/destination_activity.dart';
import '../../../selection/collection_selection_bar.dart';
import '../../../widgets/multi_select_button.dart';
import '../../providers.dart';
import '../types/content_group_bookmark.dart';
import 'bookmark_group_picker.dart';
import 'bookmark_multi_selection.dart';

class SelectedContentGroupsBookmarkButton extends ConsumerWidget {
  const SelectedContentGroupsBookmarkButton({
    required this.groups,
    required this.supports,
    required this.request,
    this.showBulkMembershipActions = false,
    super.key,
  });
  final List<GroupBookmarkPresentationData> groups;
  final bool showBulkMembershipActions;
  final bool Function(GroupBookmarkPresentationData) supports;
  final ContentGroupBookmarkPickerRequest Function(
    ProviderContainer,
    GroupBookmarkPresentationData,
  )
  request;

  bool _valid(
    ProviderContainer container,
    List<GroupBookmarkPresentationData> groups,
  ) {
    if (groups.isEmpty) return false;
    final checkedAccess = Set<Object>.identity();
    for (final data in groups) {
      if (!supports(data) || !data.access.accepts(data.summary.reference)) {
        return false;
      }
      if (checkedAccess.add(data.access)) {
        final current = container.read(
          contentAccessContextProvider(data.access.key),
        );
        if (current == null || !data.access.hasSameAuthorization(current)) {
          return false;
        }
      }
    }
    return true;
  }

  Future<void> _select(
    BuildContext context,
    BuildContext owner,
    ProviderContainer container,
    BookmarkMultiSelectionOperation operation,
  ) async {
    final captured = List<GroupBookmarkPresentationData>.unmodifiable(groups);
    if (!NavigationActivity.of(context)) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    void validate() {
      if (!owner.mounted || !_valid(container, captured)) {
        throw StateError('Selected group access changed');
      }
    }

    try {
      validate();
      if (captured.length == 1) {
        await showBookmarkPickerDialog(
          context,
          request: request(container, captured.single),
        );
        return;
      }
      final drafts = List<ContentGroupBookmark>.unmodifiable([
        for (final data in captured) request(container, data).draft,
      ]);
      final target = await showBookmarkGroupSelectionDialog(
        context,
        operation: operation,
        posts: const [],
        config: captured.first.access.config!.auth,
        contentDrafts: drafts,
        beforeCommit: validate,
      );
      if (target == null) return;
      if (target.appliedCount == null) validate();
      final notifier = container.read(bookmarkProvider.notifier);
      if (operation == BookmarkMultiSelectionOperation.remove) {
        final library = container.read(bookmarkProvider).requireValue;
        final records = [
          for (final draft in drafts)
            if (library.byId[library.idByContent[draft.reference.identity]]
                case final ContentGroupBookmark saved
                when saved.reference.engine == draft.reference.engine)
              saved,
        ];
        final result = await notifier.removeSavedRecordsFromGroup(
          records,
          target.id!,
          beforeCommit: validate,
        );
        if (navigator.mounted) {
          notifier.showRemovalUndo(navigator.context, result);
        }
        return;
      }
      final count =
          target.appliedCount ??
          await notifier.addContentGroupDraftsToGroup(
            drafts,
            target.id!,
            beforeCommit: validate,
          );
      if (showBulkMembershipActions && navigator.mounted) {
        final feedback =
            container.read(appNavigationProvider).feedbackKey.currentContext ??
            navigator.context;
        if (!feedback.mounted) return;
        Kurumi.showSuccessToast(
          feedback,
          feedback.t.bookmark.bulk.add_success
              .replaceAll('{0}', '$count')
              .replaceAll('{1}', target.name),
        );
      }
    } catch (_) {
      if (context.mounted) {
        Kurumi.showErrorToast(
          context,
          context.t.bookmark.groups.operation_failed,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    for (final key in groups.map((data) => data.access.key).toSet()) {
      ref.watch(contentAccessContextProvider(key));
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final valid = _valid(container, groups);
    final allSaved =
        valid &&
        ref.watch(
          bookmarkProvider.select((state) {
            final library = state.valueOrNull;
            return library != null &&
                groups.every((data) {
                  final id =
                      library.idByContent[data.summary.reference.identity];
                  return id != null &&
                      library
                          .membershipsForId(id)
                          .any(
                            (groupId) => !library.mirrors.isReceived(groupId),
                          );
                });
          }),
        );
    final icon = Icon(Symbols.bookmark, fill: allSaved ? 1 : 0);
    final label = context.t.post.action.bookmark;
    final dispatch = context
        .findAncestorWidgetOfExactType<CollectionSelectionBar>()
        ?.dispatch;
    void start(BookmarkMultiSelectionOperation operation) {
      if (!context.mounted || !(dispatch?.current() ?? true)) return;
      _select(context, dispatch?.owner ?? context, container, operation);
    }

    void add() => start(BookmarkMultiSelectionOperation.add);
    if (showBulkMembershipActions && groups.length > 1) {
      final strings = context.t.bookmark.bulk;
      return MultiSelectPopupButton(
        icon: icon,
        wrapLabel: true,
        name: label,
        enabled: valid,
        items: [
          KurumiPopupMenuItem(
            title: Text(strings.add),
            trailing: const Icon(Icons.chevron_right),
            onTap: add,
          ),
          KurumiPopupMenuItem(
            title: Text(strings.remove),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => start(BookmarkMultiSelectionOperation.remove),
          ),
        ],
      );
    }
    return MultiSelectButton(
      icon: icon,
      wrapLabel: true,
      name: label,
      onPressed: valid ? add : null,
    );
  }
}
