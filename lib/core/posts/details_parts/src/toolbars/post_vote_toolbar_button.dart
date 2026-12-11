import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../../themes/theme/types.dart';
import '../../../../widgets/adaptive_button_row.dart';
import '../../../votes/types.dart';
import '../../../votes/widgets.dart';
import 'customizable_post_toolbar.dart';

class PostVoteToolbarButtonData extends ViewerToolbarButtonData {
  PostVoteToolbarButtonData(
    BuildContext context, {
    required VotePostButton button,
    super.required,
  }) : super(
         action: ViewerToolbarAction.vote,
         widget: button,
         title: context.t.post.action.vote,
         overflowEntries: [
           ButtonData(
             widget: const SizedBox.shrink(),
             title: button.upvoteActionLabel(context),
             icon: Icon(
               Symbols.arrow_upward,
               color: button.voteState.isUpvoted
                   ? context.colors.upvoteColor
                   : null,
             ),
             onTap: button.upvoteAction,
             enabled: button.upvoteAction != null,
           ),
           ButtonData(
             widget: const SizedBox.shrink(),
             title: button.downvoteActionLabel(context),
             icon: Icon(
               Symbols.arrow_downward,
               color: button.voteState.isDownvoted
                   ? context.colors.downvoteColor
                   : null,
             ),
             onTap: button.downvoteAction,
             enabled: button.downvoteAction != null,
           ),
         ],
       );
}
