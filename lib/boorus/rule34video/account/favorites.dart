import 'dart:async';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/errors/types.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/navigation/destination_activity.dart';
import '../../../core/navigation/navigation_profile_picker.dart';
import '../../../core/posts/favorites/widgets.dart';
import '../../../core/posts/favorites/src/widgets/native_favorite_selection.dart';
import '../../../core/posts/post/types.dart';
import '../posts.dart';
import '../rule34video_repository.dart';
import 'client_provider.dart';
import 'session.dart';
import 'automatic_sign_in.dart';

typedef Rule34VideoAccountOwner = ({String profileId, Object generation});

final rule34VideoFavoritesStateProvider = NotifierProvider.autoDispose
    .family<
      Rule34VideoFavoritesState,
      ({int revision, Map<int, bool> confirmed}),
      Rule34VideoAccountOwner
    >(Rule34VideoFavoritesState.new);

class Rule34VideoFavoritesState
    extends
        AutoDisposeFamilyNotifier<
          ({int revision, Map<int, bool> confirmed}),
          Rule34VideoAccountOwner
        > {
  @override
  ({int revision, Map<int, bool> confirmed}) build(
    Rule34VideoAccountOwner owner,
  ) => (revision: 0, confirmed: const {});

  void confirm(int id, bool favorited, {required bool refreshList}) {
    state = (
      revision: state.revision + (refreshList ? 1 : 0),
      confirmed: Map.unmodifiable({...state.confirmed, id: favorited}),
    );
  }
}

class Rule34VideoFavoritesPage extends ConsumerStatefulWidget {
  const Rule34VideoFavoritesPage({super.key});

  @override
  ConsumerState<Rule34VideoFavoritesPage> createState() =>
      _Rule34VideoFavoritesPageState();
}

class _Rule34VideoFavoritesPageState
    extends ConsumerState<Rule34VideoFavoritesPage> {
  final _pending = <CancelToken>{};
  var _active = true;
  Rule34VideoAccountOwner? _gridOwner;
  var _gridRevision = 0;
  String? _autoAttempt;
  var _recovering = false;
  CancelToken? _recoveryToken;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        NavigationActivity.of(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_active) _cancelPending();
  }

  void _cancelPending() {
    for (final token in _pending) {
      token.cancel();
    }
  }

  @override
  void dispose() {
    _cancelPending();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watchConfig;
    final sessionProvider = rule34VideoSessionProvider(profile.id);
    final session = ref.watch(sessionProvider);
    final credentials = ref.watch(
      rule34VideoCredentialAccountProvider(profile.id),
    );
    final accountId = credentials.valueOrNull;
    final savedProfile = booruConfigProvider.select(
      (profiles) => profiles.contains(profile),
    );
    ref.listen(savedProfile, (_, current) {
      if (!current) _cancelPending();
    });
    ref.listen(sessionProvider, (previous, current) {
      if (previous?.asData?.value?.generation !=
          current.asData?.value?.generation) {
        _cancelPending();
      }
    });
    final client = ref.watch(rule34VideoAccountClientProvider(profile.id));
    final signedIn = session.asData?.value;
    if (!ref.watch(savedProfile) ||
        accountId == null ||
        signedIn?.accountId != accountId ||
        client == null) {
      if (_active &&
          !session.isLoading &&
          signedIn == null &&
          accountId != null &&
          _autoAttempt != profile.id) {
        _autoAttempt = profile.id;
        _recovering = true;
        scheduleMicrotask(() => _recover(profile, automatic: true));
      }
      final expired = ref.watch(rule34VideoSessionExpiredProvider(profile.id));
      return _Availability(
        pending: credentials.isLoading || session.isLoading || _recovering,
        expired: expired,
        retry: accountId != null && _active && ref.watch(savedProfile)
            ? () => _recover(profile)
            : null,
      );
    }
    final owner = (profileId: profile.id, generation: signedIn!.generation);
    final revision = ref.watch(
      rule34VideoFavoritesStateProvider(owner)
          .select((state) => state.revision),
    );
    if (owner != _gridOwner ||
        (_active && !nativeFavoriteBatchActive(ref, profile.id))) {
      _gridOwner = owner;
      _gridRevision = revision;
    }
    return NativeFavoriteOwnList(
      profileId: profile.id,
      child: FavoritesPageScaffold(
        key: ValueKey((profile, owner.generation, _gridRevision)),
        fetcher: (page) => _fetchPage(client, profile, signedIn, page),
        favQueryBuilder: null,
      ),
    );
  }

  Future<void> _recover(BooruConfig profile, {bool automatic = false}) async {
    if (!mounted || !_active || ref.readConfig != profile) {
      _recovering = false;
      return;
    }
    if (_recoveryToken != null) return;
    if (!_recovering) setState(() => _recovering = true);
    final token = _recoveryToken = CancelToken();
    _pending.add(token);
    try {
      await ref
          .read(rule34VideoSessionProvider(profile.id).notifier)
          .recover(expected: null, token: token, automatic: () => automatic);
    } finally {
      _pending.remove(token);
      _recoveryToken = null;
      if (token.isCancelled) _autoAttempt = null;
      if (mounted) setState(() => _recovering = false);
    }
  }

  PostsOrError<Post> _fetchPage(
    Rule34VideoAccountClient client,
    BooruConfig profile,
    Rule34VideoSession session,
    int page,
  ) => TaskEither.tryCatch(
    () async {
      final caller = ApiRequestContext.current();
      final cancellation = CancelToken();
      bool isCurrent() =>
          mounted &&
          _active &&
          !cancellation.isCancelled &&
          !(caller.cancelToken?.isCancelled ?? false) &&
          (caller.canStart?.call() ?? true) &&
          ref.read(booruConfigProvider).contains(profile) &&
          ref
                  .read(rule34VideoSessionProvider(profile.id))
                  .asData
                  ?.value
                  ?.generation ==
              session.generation;

      if (caller.isPassive || !isCurrent()) throw RequestCancelledError();
      if (!rule34VideoAllowsExplicit(profile.search.filter)) {
        return PostResult<Post>.empty();
      }
      _pending.add(cancellation);
      unawaited(
        caller.cancelToken?.whenCancel.then<void>((_) => cancellation.cancel()),
      );
      Future<Rule34VideoPage> fetch() => runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.userInitiated,
          replaySafety: ApiReplaySafety.safeRead,
          cancelToken: cancellation,
          canStart: isCurrent,
          allowCooldownRetry: false,
        ),
        () => client.favorites(page: page, cancelToken: cancellation),
      );
      try {
        Rule34VideoPage result;
        try {
          result = await fetch();
        } on Rule34VideoSessionExpiredException {
          if (!isCurrent()) throw RequestCancelledError();
          final recovered = await ref
              .read(rule34VideoSessionProvider(profile.id).notifier)
              .recover(expected: session, token: cancellation);
          if (!recovered || !isCurrent()) throw RequestCancelledError();
          result = await fetch();
        }
        if (!isCurrent()) throw RequestCancelledError();
        return [
          for (final item in result.items)
            rule34VideoPostFromItem(item, profileId: profile.id),
        ].toResult(
          maxPage: page + (result.hasMore ? 1 : 0),
          hasMore: result.hasMore,
        );
      } finally {
        _pending.remove(cancellation);
      }
    },
    (error, _) => switch (error) {
      final RequestCancelledError cancelled => cancelled,
      DioException(type: DioExceptionType.cancel) => RequestCancelledError(),
      DioException(error: ApiCooldownException(:final retryAt)) =>
        RateLimitedError(retryAt),
      _ => AppError(
        type: AppErrorType.loadDataFromServerFailed,
        message: 'Rule34Video Favorites unavailable',
      ),
    },
  );
}

class _Availability extends StatelessWidget {
  const _Availability({
    required this.pending,
    required this.expired,
    this.retry,
  });

  final bool pending;
  final bool expired;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: KurumiAppBar(
      title: Text(context.t.profile.favorites),
      actions: const [NavigationProfilePicker(favorites: true)],
    ),
    body: Center(
      child: pending
          ? const CircularProgressIndicator.adaptive()
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    expired
                        ? context.t.booru.authentication.rule34video.expired
                        : context.t.post.detail.login_required_notice,
                  ),
                  if (retry != null)
                    TextButton(
                      onPressed: retry,
                      child: Text(context.t.generic.action.retry),
                    ),
                ],
              ),
            ),
    ),
  );
}
