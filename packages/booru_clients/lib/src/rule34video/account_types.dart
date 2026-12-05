enum Rule34VideoVote { none, up, down }

final class Rule34VideoAccountIdentity {
  const Rule34VideoAccountIdentity({required this.accountId});

  final String accountId;
}

final class Rule34VideoAccountVideoState {
  const Rule34VideoAccountVideoState({
    required this.detailPath,
    this.favorite,
    this.vote,
  });

  final String detailPath;

  /// Null means the page did not expose a confirmed account state.
  final bool? favorite;
  final Rule34VideoVote? vote;
}

final class Rule34VideoAccountIdentityUnavailable extends FormatException {
  const Rule34VideoAccountIdentityUnavailable()
    : super('Rule34Video account identity missing');
}

final class Rule34VideoSessionExpiredException implements Exception {
  const Rule34VideoSessionExpiredException({this.beforeMutation = true});

  final bool beforeMutation;

  @override
  String toString() => 'Rule34Video sign-in expired.';
}

final class Rule34VideoAccountMutationRejectedException implements Exception {
  const Rule34VideoAccountMutationRejectedException();

  @override
  String toString() => 'Rule34Video rejected the account action.';
}

/// The site did not provide the security token needed to submit the action.
final class Rule34VideoAccountMutationPreparationException
    extends FormatException {
  const Rule34VideoAccountMutationPreparationException()
    : super('Rule34Video playlist security response invalid');
}
