import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../providers/bookmark_picker_actions.dart';
import '../types/bookmark_picker_request.dart';
import 'bookmark_group_name_dialog.dart';

/// The creation route owns preparation, cancellation and the group write.
class BookmarkPickerGroupCreation extends ConsumerStatefulWidget {
  const BookmarkPickerGroupCreation({
    required this.request,
    this.parentGroupId,
    this.isOriginActive,
    this.savedTarget,
    super.key,
  });
  final BookmarkPickerRequest request;
  final String? parentGroupId;
  final bool Function()? isOriginActive;
  final BookmarkPickerSavedTarget? savedTarget;
  @override
  ConsumerState<BookmarkPickerGroupCreation> createState() =>
      _BookmarkPickerGroupCreationState();
}

class _BookmarkPickerGroupCreationState
    extends ConsumerState<BookmarkPickerGroupCreation> {
  var _committing = false;
  late final BookmarkPickerActions _actions;
  @override
  void initState() {
    super.initState();
    _actions = BookmarkPickerActions(
      container: ProviderScope.containerOf(context, listen: false),
      request: widget.request,
      savedTarget: widget.savedTarget,
      isActive: () =>
          mounted &&
          (ModalRoute.of(context)?.isCurrent ?? false) &&
          (widget.isOriginActive?.call() ?? true),
    );
  }

  @override
  void dispose() {
    _actions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    watchBookmarkPickerDraft(ref, widget.request);
    return BookmarkGroupNameDialog(
      title: context.t.bookmark.groups.create,
      canDismiss: !_committing,
      onSave: (name) async {
        try {
          await _actions.createGroup(
            name,
            widget.parentGroupId,
            beforeCommit: () => setState(() => _committing = true),
          );
        } finally {
          if (mounted) setState(() => _committing = false);
        }
      },
    );
  }
}
