// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../core/configs/config/types.dart';
import '../../../../../core/posts/listing/widgets.dart';
import '../../../../../core/posts/post/types.dart';
import '../../../../../core/posts/votes/types.dart';
import '../../../../../core/posts/votes/widgets.dart';
import '../../../../../core/tags/tag/types.dart';
import '../../../configs/providers.dart';
import '../../votes/providers.dart';

class DanbooruTagListPrevewTooltip extends StatelessWidget {
  const DanbooruTagListPrevewTooltip({
    super.key,
    required this.post,
    required this.config,
    required this.child,
  });

  final Post post;
  final BooruConfigAuth config;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PostListPrevewTooltip(
      overlayChildBuilder: (context, adjustedMaxWidth, adjustedMaxHeight) =>
          PostTagPreviewContainer(
            post: post,
            auth: config,
            maxWidth: adjustedMaxWidth,
            maxHeight: adjustedMaxHeight,
            builder: (context, tags) => DanbooruPostPreviewPopover(
              tags: tags,
              auth: config,
              post: post,
            ),
          ),

      child: child,
    );
  }
}

class DanbooruPostPreviewPopover extends ConsumerWidget {
  const DanbooruPostPreviewPopover({
    super.key,
    required this.tags,
    required this.auth,
    required this.post,
  });

  final List<Tag> tags;
  final BooruConfigAuth auth;
  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Kurumi.themeOf(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.listTileTheme.subtitleTextStyle?.color,
      fontSize: 11,
    );

    return PostPreviewPopover(
      tags: tags,
      auth: auth,
      header: DefaultPostPreviewHeader(
        post: post,
        auth: auth,
        style: style,
        extraWidgets: [
          _Votes(
            post: post,
            style: style,
            config: auth,
          ),
        ],
      ),
    );
  }
}

class _Votes extends ConsumerWidget {
  const _Votes({
    required this.post,
    required this.style,
    required this.config,
  });

  final Post post;
  final TextStyle? style;
  final BooruConfigAuth config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasLogin = ref.watch(danbooruLoginDetailsProvider(config)).hasLogin();
    final postVote = ref.watch(danbooruPostVoteProvider((config, post.id)));
    final voteId = postVote?.voteId;

    return Row(
      children: [
        if (hasLogin)
          VotePostButton(
            voteState: postVote?.voteState ?? VoteState.unvote,
            onUpvote: () => ref.danbooruUpvote(post.id),
            onDownvote: () => ref.danbooruDownvote(post.id),
            onRemoveVote: voteId == null
                ? null
                : () => ref.danbooruRemoveVote(post.id, voteId),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(post.score.toString(), style: style),
        ),
      ],
    );
  }
}
