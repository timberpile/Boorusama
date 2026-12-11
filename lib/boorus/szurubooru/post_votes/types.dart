// Package imports:
import 'package:booru_clients/szurubooru.dart';
import 'package:equatable/equatable.dart';

// Project imports:
import '../../../core/posts/votes/types.dart';

class SzurubooruPostVote extends Equatable implements PostVote {
  const SzurubooruPostVote({
    required this.id,
    required this.postId,
    required this.score,
  });

  const SzurubooruPostVote.local({
    required this.postId,
    required this.score,
  }) : id = kLocalPostVoteId;

  factory SzurubooruPostVote.fromPostDto(
    PostDto post, {
    required int requestedScore,
  }) => SzurubooruPostVote(
    id: post.id ?? kLocalPostVoteId,
    postId: post.id ?? -1,
    score: post.ownScore ?? requestedScore,
  );

  @override
  final int id;
  @override
  final int postId;
  @override
  final int score;

  @override
  List<Object?> get props => [id, postId, score];
}
