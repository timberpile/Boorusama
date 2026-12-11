import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../themes/theme/types.dart';
import 'post_vote.dart';

class VotePostButton extends StatelessWidget {
  const VotePostButton({
    super.key,
    required this.voteState,
    required this.onUpvote,
    required this.onDownvote,
    required this.onRemoveVote,
    this.onCheckPendingVote,
    this.upvoteLabel,
    this.downvoteLabel,
    this.selectedActionLabel,
  });

  final VoteState voteState;
  final VoidCallback? onUpvote;
  final VoidCallback? onDownvote;
  final VoidCallback? onRemoveVote;

  /// Confirms an uncertain vote through its existing direction action.
  final VoidCallback? onCheckPendingVote;
  final String? upvoteLabel;
  final String? downvoteLabel;
  final String? selectedActionLabel;

  VoidCallback? get _selectedVoteAction => onCheckPendingVote ?? onRemoveVote;

  VoidCallback? get upvoteAction =>
      voteState.isUpvoted ? _selectedVoteAction : onUpvote;
  VoidCallback? get downvoteAction =>
      voteState.isDownvoted ? _selectedVoteAction : onDownvote;

  VoidCallback? get tapAction =>
      voteState.isDownvoted ? onRemoveVote : upvoteAction;
  VoidCallback? get holdAction => downvoteAction;

  String upvoteActionLabel(BuildContext context) => voteState.isUpvoted
      ? selectedActionLabel ?? context.t.post.action.remove_upvote
      : upvoteLabel ?? context.t.post.action.upvote;

  String downvoteActionLabel(BuildContext context) => voteState.isDownvoted
      ? selectedActionLabel ?? context.t.post.action.remove_downvote
      : downvoteLabel ?? context.t.post.action.downvote;

  @override
  Widget build(BuildContext context) {
    final strings = context.t.post.action;
    final tap = tapAction;
    final hold = holdAction;
    final tapLabel = voteState.isDownvoted
        ? strings.remove_downvote
        : upvoteActionLabel(context);
    final holdLabel = downvoteActionLabel(context);
    final enabled = tap != null || hold != null;
    final description = [
      switch (voteState) {
        VoteState.unvote => strings.vote,
        VoteState.upvoted => strings.upvoted,
        VoteState.downvoted => strings.downvoted,
      },
      if (tap != null) strings.vote_tap(action: tapLabel),
      if (hold != null) strings.vote_hold(action: holdLabel),
    ].join('\n');

    return KurumiTooltip(
      messageWidget: Text(description),
      child: Semantics(
        button: true,
        enabled: enabled,
        label: description,
        onTap: tap,
        onLongPress: hold,
        customSemanticsActions: hold == null
            ? null
            : {CustomSemanticsAction(label: holdLabel): hold},
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter, shift: true): ?hold,
          },
          child: InkWell(
            excludeFromSemantics: true,
            onTap: tap,
            onLongPress: hold,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: IconTheme.merge(
                  data: IconThemeData(
                    color: enabled ? null : Theme.of(context).disabledColor,
                  ),
                  child: PostVoteIcon(voteState: voteState),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PostVoteIcon extends StatelessWidget {
  const PostVoteIcon({super.key, this.voteState = VoteState.unvote});

  final VoteState voteState;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Icon(
        Symbols.arrow_upward,
        size: 22,
        color: voteState.isUpvoted ? context.colors.upvoteColor : null,
      ),
      Icon(
        Symbols.arrow_downward,
        size: 14,
        color: voteState.isDownvoted ? context.colors.downvoteColor : null,
      ),
    ],
  );
}
