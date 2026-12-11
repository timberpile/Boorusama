import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/posts/votes/types.dart';
import '../../../core/posts/votes/widgets.dart';
import 'providers.dart';

VotePostButton szurubooruVoteButton(WidgetRef ref, Post post) {
  final config = ref.watchConfigAuth;
  final postVote = ref.watch(szurubooruPostVoteProvider(post.id));
  final notifier = ref.watch(szurubooruPostVotesProvider(config).notifier);

  return VotePostButton(
    voteState: postVote?.voteState ?? VoteState.unvote,
    onUpvote: () => notifier.upvote(post.id),
    onDownvote: () => notifier.downvote(post.id),
    onRemoveVote: () => notifier.removeVote(post.id),
  );
}
