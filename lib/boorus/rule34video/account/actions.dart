import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/http/client/coordination.dart';
import 'client_provider.dart';
import 'favorites.dart';
import 'session.dart';
import '../viewer/providers.dart';

@immutable
final class Rule34VideoActionTarget {
  const Rule34VideoActionTarget({
    required this.profile,
    required this.generation,
    required this.postId,
    required this.path,
    this.viewer,
    this.viewerRequest,
    this.canStart,
    this.cancellation,
    this.hasUserDemand,
  });

  final BooruConfig profile;
  final Object generation;
  final int postId;
  final String path;
  final Object? viewer;
  final Rule34VideoViewerRequest? viewerRequest;
  final bool Function()? canStart;
  final CancelToken? cancellation;
  final bool Function()? hasUserDemand;

  @override
  bool operator ==(Object other) =>
      other is Rule34VideoActionTarget &&
      other.profile == profile &&
      identical(other.generation, generation) &&
      other.postId == postId &&
      identical(other.viewer, viewer) &&
      other.viewerRequest == viewerRequest &&
      other.canStart == canStart &&
      identical(other.cancellation, cancellation) &&
      other.hasUserDemand == hasUserDemand;

  @override
  int get hashCode => Object.hash(
    profile,
    generation,
    postId,
    viewer,
    viewerRequest,
    canStart,
    cancellation,
    hasUserDemand,
  );
}

enum Rule34VideoActionOutcome {
  success,
  ignored,
  sessionExpired,
  rejected,
  unavailable,
  unconfirmed,
  cooldown,
}

typedef Rule34VideoActionResult = ({
  Rule34VideoActionOutcome outcome,
  DateTime? retryAt,
});

class Rule34VideoActionState {
  const Rule34VideoActionState({
    this.confirmed,
    this.reading = false,
    this.favoriteBusy = false,
    this.voteBusy = false,
    this.pendingFavorite,
    this.pendingVote,
  });

  final Rule34VideoAccountVideoState? confirmed;
  final bool reading;
  final bool favoriteBusy;
  final bool voteBusy;
  final bool? pendingFavorite;
  final Rule34VideoVote? pendingVote;

  bool? get favorite => pendingFavorite ?? confirmed?.favorite;
  Rule34VideoVote? get vote => pendingVote ?? confirmed?.vote;
  bool get busy => reading || favoriteBusy || voteBusy;
  bool get readRequired =>
      (pendingFavorite != null && !favoriteBusy) ||
      (pendingVote != null && !voteBusy);

  Rule34VideoActionState start({bool? favorite, Rule34VideoVote? vote}) =>
      Rule34VideoActionState(
        confirmed: confirmed,
        reading: reading,
        favoriteBusy: favorite != null || favoriteBusy,
        voteBusy: vote != null || voteBusy,
        pendingFavorite: favorite ?? pendingFavorite,
        pendingVote: vote ?? pendingVote,
      );
}

final rule34VideoActionsProvider =
    AutoDisposeAsyncNotifierProviderFamily<
      Rule34VideoActions,
      Rule34VideoActionState,
      Rule34VideoActionTarget
    >(
      Rule34VideoActions.new,
    );

class Rule34VideoActions
    extends
        AutoDisposeFamilyAsyncNotifier<
          Rule34VideoActionState,
          Rule34VideoActionTarget
        > {
  late Rule34VideoActionTarget _target;
  late CancelToken _route;
  var _suspended = false;
  Rule34VideoAccountVideoState? _lastViewerStatus;
  var _favoriteRevision = 0;
  var _voteRevision = 0;

  @override
  Future<Rule34VideoActionState> build(Rule34VideoActionTarget arg) async {
    _target = arg;
    _suspended = false;
    final route = _route = arg.cancellation ?? CancelToken();
    ref.onDispose(() => _route.cancel());
    final session = ref
        .watch(rule34VideoSessionProvider(arg.profile.id))
        .asData
        ?.value;
    final client = ref.watch(rule34VideoAccountClientProvider(arg.profile.id));
    if (session == null ||
        client == null ||
        session.generation != arg.generation) {
      return const Rule34VideoActionState();
    }
    final savedProfile = booruConfigProvider.select(
      (profiles) => profiles.contains(arg.profile),
    );
    if (!ref.read(savedProfile)) return const Rule34VideoActionState();
    ref.listen(savedProfile, (_, current) {
      if (!current) _route.cancel();
    });
    final request = arg.viewerRequest;
    if (request != null && request.viewer is Rule34VideoViewerCache) {
      final viewer = rule34VideoViewerProvider(request);
      Rule34VideoAccountVideoState? snapshot() =>
          ref.read(viewer.notifier).statusFor(arg.generation);
      // A new detail can update idle controls. Rebuilding the same page or
      // returning from a cover must not undo newer writes or read-backs.
      ref.listen(viewer, (_, _) {
        final next = snapshot();
        if (identical(next, _lastViewerStatus)) return;
        _lastViewerStatus = next;
        final previous = state.valueOrNull;
        if (previous != null &&
            !previous.busy &&
            !previous.readRequired &&
            !(_target.hasUserDemand?.call() ?? false) &&
            _hasScope) {
          state = AsyncData(Rule34VideoActionState(confirmed: next));
        }
      });
      _lastViewerStatus = snapshot();
      return Rule34VideoActionState(confirmed: _lastViewerStatus);
    }
    return Rule34VideoActionState(
      confirmed: await _read(client, session, route, automatic: true),
    );
  }

  bool get current => _isCurrent(_route);

  bool get canMutate {
    if (!current) return false;
    final request = _target.viewerRequest;
    return request == null ||
        request.access == null ||
        ref.read(rule34VideoViewerProvider(request)).presentation != null;
  }

  bool get suspended => _suspended;

  void suspend() {
    if (_suspended) return;
    _suspended = true;
    _route.cancel();
  }

  Future<void> resume({required bool Function() canStart}) async {
    if (state.isLoading) await future;
    if (!_suspended || !canStart() || !_hasScope) return;
    _suspended = false;
    _route = CancelToken();
    final previous = state.valueOrNull;
    if (previous != null) {
      state = AsyncData(
        Rule34VideoActionState(
          confirmed: previous.confirmed,
          pendingFavorite: previous.pendingFavorite,
          pendingVote: previous.pendingVote,
        ),
      );
    }
    if (_target.viewerRequest?.viewer is! Rule34VideoViewerCache) {
      await _refresh(previous?.confirmed, automatic: true);
    }
  }

  bool get _hasScope =>
      ref.read(booruConfigProvider).contains(_target.profile) &&
      ref
              .read(rule34VideoSessionProvider(_target.profile.id))
              .asData
              ?.value
              ?.generation ==
          _target.generation;

  bool _isCurrent(CancelToken token) =>
      identical(token, _route) &&
      !token.isCancelled &&
      _hasScope &&
      (_target.canStart?.call() ?? true);

  Future<Rule34VideoActionResult> refresh() async {
    final last = state.valueOrNull;
    if ((last?.reading ?? false) || !current) {
      return _result(Rule34VideoActionOutcome.ignored);
    }
    return _refresh(last?.confirmed, automatic: false);
  }

  Future<Rule34VideoActionResult> _refresh(
    Rule34VideoAccountVideoState? previous, {
    required bool automatic,
  }) async {
    final route = _route;
    final session = ref
        .read(rule34VideoSessionProvider(_target.profile.id))
        .asData
        ?.value;
    final client = ref.read(
      rule34VideoAccountClientProvider(_target.profile.id),
    );
    if (session == null || client == null) {
      return _result(Rule34VideoActionOutcome.ignored);
    }
    final start = state.valueOrNull ?? const Rule34VideoActionState();
    final favoriteRevision = _favoriteRevision;
    final voteRevision = _voteRevision;
    state = AsyncData(
      Rule34VideoActionState(
        confirmed: previous,
        reading: true,
        favoriteBusy: start.favoriteBusy,
        voteBusy: start.voteBusy,
        pendingFavorite: start.pendingFavorite,
        pendingVote: start.pendingVote,
      ),
    );
    final confirmed = await _read(
      client,
      session,
      route,
      path: previous?.detailPath,
      automatic: automatic,
    );
    if (!_isCurrent(route)) return _result(Rule34VideoActionOutcome.ignored);
    final current = state.requireValue;
    final favorite =
        favoriteRevision == _favoriteRevision && !current.favoriteBusy
        ? confirmed?.favorite
        : null;
    final voteWasRead =
        confirmed != null && voteRevision == _voteRevision && !current.voteBusy;
    final vote = voteWasRead ? confirmed.vote : null;
    final pendingFavorite = favorite == null ? current.pendingFavorite : null;
    final pendingVote = vote == null ? current.pendingVote : null;
    final outcome = switch ((current.pendingFavorite, current.pendingVote)) {
      (final intended?, _) when favorite != null && favorite != intended =>
        Rule34VideoActionOutcome.rejected,
      (_, final intended?) when vote != null && vote != intended =>
        Rule34VideoActionOutcome.rejected,
      _
          when (pendingFavorite != null && !current.favoriteBusy) ||
              (pendingVote != null && !current.voteBusy) ||
              (favorite == null && vote == null) =>
        Rule34VideoActionOutcome.unconfirmed,
      _ => Rule34VideoActionOutcome.success,
    };
    final before = current.confirmed;
    final path = confirmed?.detailPath ?? before?.detailPath;
    _publish(
      Rule34VideoActionState(
        confirmed: path == null
            ? null
            : Rule34VideoAccountVideoState(
                detailPath: path,
                favorite: favorite ?? before?.favorite,
                vote: voteWasRead ? vote : before?.vote,
              ),
        pendingFavorite: pendingFavorite,
        pendingVote: pendingVote,
        favoriteBusy: current.favoriteBusy,
        voteBusy: current.voteBusy,
      ),
    );
    return _result(outcome);
  }

  Future<Rule34VideoActionResult> setFavorite(
    bool selected, {
    bool Function()? canStart,
  }) => _write(favorite: selected, canStart: canStart);

  Future<Rule34VideoActionResult> setVote(Rule34VideoVote selected) =>
      _write(vote: selected);

  Future<Rule34VideoActionResult> _write({
    bool? favorite,
    Rule34VideoVote? vote,
    bool Function()? canStart,
  }) async {
    bool admitted() => canMutate && (canStart?.call() ?? true);
    final last = state.asData?.value;
    final before = last?.confirmed;
    final isFavorite = favorite != null;
    if (last == null ||
        (isFavorite
            ? last.favoriteBusy || last.pendingFavorite != null
            : last.voteBusy || last.pendingVote != null) ||
        before == null ||
        !admitted()) {
      return _result(Rule34VideoActionOutcome.ignored);
    }
    final mayWrite = isFavorite
        ? before.favorite != null && before.favorite != favorite
        : before.vote == Rule34VideoVote.none && vote != Rule34VideoVote.none;
    if (!mayWrite) return _result(Rule34VideoActionOutcome.ignored);

    final route = _route;
    final session = ref
        .read(rule34VideoSessionProvider(_target.profile.id))
        .asData
        ?.value;
    final client = ref.read(
      rule34VideoAccountClientProvider(_target.profile.id),
    );
    if (session == null || client == null) {
      return _result(Rule34VideoActionOutcome.ignored);
    }

    if (isFavorite) {
      _favoriteRevision++;
    } else {
      _voteRevision++;
    }
    state = AsyncData(last.start(favorite: favorite, vote: vote));

    final action = isFavorite ? 'favorite' : 'vote';
    Rule34VideoActionResult finish(
      Rule34VideoActionOutcome outcome, {
      required String stage,
      DateTime? retryAt,
      bool? confirmedFavorite,
      Rule34VideoVote? confirmedVote,
      bool uncertain = false,
      bool voteWasRead = false,
    }) {
      _debugOutcome(action, stage, outcome);
      if (!_isCurrent(route)) return _result(Rule34VideoActionOutcome.ignored);
      final current = state.requireValue;
      final previous = current.confirmed ?? before;
      if (isFavorite) {
        _favoriteRevision++;
      } else {
        _voteRevision++;
      }
      _publish(
        Rule34VideoActionState(
          confirmed: Rule34VideoAccountVideoState(
            detailPath: previous.detailPath,
            favorite: isFavorite
                ? confirmedFavorite ?? previous.favorite
                : previous.favorite,
            vote: isFavorite || (!voteWasRead && confirmedVote == null)
                ? previous.vote
                : confirmedVote,
          ),
          reading: current.reading,
          favoriteBusy: !isFavorite && current.favoriteBusy,
          voteBusy: isFavorite && current.voteBusy,
          pendingFavorite: isFavorite
              ? (uncertain ? favorite : null)
              : current.pendingFavorite,
          pendingVote: isFavorite
              ? current.pendingVote
              : (uncertain ? vote : null),
        ),
      );
      return _result(outcome, retryAt: retryAt);
    }

    Future<void> write() => runWithApiRequestContext(
      ApiRequestContext(
        replaySafety: ApiReplaySafety.mutation,
        cancelToken: route,
        canStart: () => _isCurrent(route) && admitted(),
        allowCooldownRetry: false,
      ),
      () => isFavorite
          ? client.setFavorite(
              _target.postId,
              favorite,
              path: before.detailPath,
              cancelToken: route,
            )
          : client.setVote(
              _target.postId,
              vote!,
              path: before.detailPath,
              cancelToken: route,
            ),
    );
    DateTime? retryAt;
    var attemptedRecovery = false;
    try {
      try {
        await write();
      } on Rule34VideoSessionExpiredException catch (error) {
        attemptedRecovery = error.beforeMutation;
        if (!error.beforeMutation ||
            !await _expire(session, route) ||
            !_isCurrent(route) ||
            !admitted()) {
          rethrow;
        }
        await write();
      }
      return finish(
        Rule34VideoActionOutcome.success,
        confirmedFavorite: favorite,
        confirmedVote: vote,
        stage: 'write',
      );
    } on Rule34VideoSessionExpiredException catch (error) {
      if (error.beforeMutation) {
        return finish(
          Rule34VideoActionOutcome.sessionExpired,
          stage: 'preflight',
        );
      }
      if (!attemptedRecovery) await _expire(session, route);
      // A submitted write is never replayed. Read back once if still current.
    } on Rule34VideoAccountMutationRejectedException {
      return finish(
        Rule34VideoActionOutcome.rejected,
        stage: 'write',
      );
    } on Rule34VideoAccountMutationPreparationException {
      return finish(
        Rule34VideoActionOutcome.unavailable,
        stage: 'preflight',
      );
    } on DioException catch (error) {
      final cause = error.error;
      if (cause is ApiCooldownException) retryAt = cause.retryAt;
      if (error.requestOptions.method != 'POST' ||
          cause is ApiAdmissionExpired ||
          cause is ApiRequestDeferredException ||
          (cause is ApiCooldownException && error.response == null)) {
        return finish(
          retryAt == null
              ? Rule34VideoActionOutcome.unavailable
              : Rule34VideoActionOutcome.cooldown,
          stage: 'admission',
          retryAt: retryAt,
        );
      }
    } catch (_) {
      // Never log raw account responses or exceptions. The write may have
      // reached the site even when its acknowledgement cannot be read.
    }

    if (!_isCurrent(route)) return _result(Rule34VideoActionOutcome.ignored);
    _debugOutcome(action, 'write', Rule34VideoActionOutcome.unconfirmed);
    final after = await _read(
      client,
      session,
      route,
      path: before.detailPath,
      automatic: false,
      recover: false,
    );
    final known = isFavorite ? after?.favorite != null : after?.vote != null;
    final confirmed = isFavorite
        ? after?.favorite == favorite
        : after?.vote == vote;
    return finish(
      confirmed
          ? Rule34VideoActionOutcome.success
          : known
          ? Rule34VideoActionOutcome.rejected
          : Rule34VideoActionOutcome.unconfirmed,
      confirmedFavorite: after?.favorite,
      confirmedVote: after?.vote,
      voteWasRead: after != null,
      stage: 'read-back',
      retryAt: retryAt,
      uncertain: !known,
    );
  }

  void _publish(Rule34VideoActionState updated) {
    final before = state.valueOrNull?.confirmed;
    final after = updated.confirmed;
    state = AsyncData(updated);
    final favorite = after?.favorite;
    if (before != null && favorite != null && favorite != before.favorite) {
      final owner = (
        profileId: _target.profile.id,
        generation: _target.generation,
      );
      final favorites = rule34VideoFavoritesStateProvider(owner);
      if (ref.exists(favorites)) {
        ref
            .read(favorites.notifier)
            .confirm(
              _target.postId,
              favorite,
              refreshList: true,
            );
      }
    }
  }

  static Rule34VideoActionResult _result(
    Rule34VideoActionOutcome outcome, {
    DateTime? retryAt,
  }) => (outcome: outcome, retryAt: retryAt);

  static void _debugOutcome(
    String action,
    String stage,
    Rule34VideoActionOutcome outcome,
  ) {
    if (kDebugMode) {
      debugPrint('Rule34Video account $action $stage: ${outcome.name}');
    }
  }

  Future<Rule34VideoAccountVideoState?> _read(
    Rule34VideoAccountClient client,
    Rule34VideoSession session,
    CancelToken route, {
    required bool automatic,
    String? path,
    bool recover = true,
  }) async {
    if (!_isCurrent(route)) return null;
    try {
      final confirmed = await readRule34VideoStatus(
        client,
        session,
        id: _target.postId,
        path: path ?? _target.path,
        token: route,
        automatic: () => automatic && !(_target.hasUserDemand?.call() ?? false),
        current: () => _isCurrent(route),
      );
      if (confirmed == null || !_isCurrent(route)) return null;
      if (kDebugMode && confirmed.favorite == null && confirmed.vote == null) {
        debugPrint('Rule34Video account state unavailable for this post');
      }
      return confirmed;
    } on Rule34VideoSessionExpiredException {
      _debugOutcome('state', 'read', Rule34VideoActionOutcome.sessionExpired);
      if (recover &&
          await _expire(session, route, automatic: automatic) &&
          _isCurrent(route)) {
        return _read(
          client,
          session,
          route,
          automatic: automatic,
          path: path,
          recover: false,
        );
      }
      return null;
    } on DioException catch (error) {
      _debugOutcome(
        'state',
        'read',
        error.type == DioExceptionType.cancel
            ? Rule34VideoActionOutcome.ignored
            : Rule34VideoActionOutcome.unavailable,
      );
      return null;
    } on FormatException {
      _debugOutcome('state', 'read', Rule34VideoActionOutcome.unconfirmed);
      return null;
    } catch (_) {
      _debugOutcome('state', 'read', Rule34VideoActionOutcome.unavailable);
      return null;
    }
  }

  Future<bool> _expire(
    Rule34VideoSession session,
    CancelToken route, {
    bool automatic = false,
  }) async {
    if (!_isCurrent(route)) return false;
    try {
      return await ref
          .read(rule34VideoSessionProvider(_target.profile.id).notifier)
          .recover(
            expected: session,
            token: route,
            automatic: () =>
                automatic && !(_target.hasUserDemand?.call() ?? false),
          );
    } catch (_) {
      return false;
    }
  }
}
