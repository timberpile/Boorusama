import 'dart:async';

import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/errors/types.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/navigation/destination_activity.dart';
import '../../../core/navigation/destination_profile_scope.dart';
import 'automatic_sign_in.dart';
import 'client_provider.dart';
import 'session.dart';

final rule34VideoSubscriptionsRevisionProvider =
    StateProvider.family<int, String>(
      (_, _) => 0,
    );

class Rule34VideoAccountPage extends ConsumerStatefulWidget {
  const Rule34VideoAccountPage({
    required this.title,
    required this.builder,
    this.accountId,
    super.key,
  });

  final String title;
  final String? accountId;
  final Widget Function(BuildContext, Rule34VideoAccountAccess) builder;

  @override
  ConsumerState<Rule34VideoAccountPage> createState() => _AccountPageState();
}

class Rule34VideoAccountAccess {
  Rule34VideoAccountAccess({
    required this.profile,
    required this.accountId,
    required this.client,
    required this.isCurrent,
    required this.onExpired,
    this.registerRead,
  });

  final BooruConfig profile;
  final String accountId;
  final Rule34VideoAccountClient client;
  final bool Function({bool allowPopup}) isCurrent;
  final Future<bool> Function(CancelToken) onExpired;
  final VoidCallback Function(CancelToken)? registerRead;

  bool current({bool allowPopup = false}) => isCurrent(allowPopup: allowPopup);

  Future<T> read<T>(
    Future<T> Function(Rule34VideoAccountClient, CancelToken) read, {
    CancelToken? cancelToken,
    bool allowPopup = false,
  }) async {
    final caller = ApiRequestContext.current();
    final token = cancelToken ?? CancelToken();
    bool allowed() =>
        current(allowPopup: allowPopup) &&
        !token.isCancelled &&
        !(caller.cancelToken?.isCancelled ?? false) &&
        (caller.canStart?.call() ?? true) &&
        (caller.canAdmit?.call() ?? true);
    if (caller.isPassive || !allowed()) throw RequestCancelledError();
    final callerToken = caller.cancelToken;
    if (callerToken != null && !identical(callerToken, token)) {
      unawaited(callerToken.whenCancel.then<void>((_) => token.cancel()));
    }
    final unregister = registerRead?.call(token);
    Future<T> fetch() => runWithApiRequestContext(
      ApiRequestContext(
        requestClass: ApiRequestClass.userInitiated,
        replaySafety: ApiReplaySafety.safeRead,
        allowCooldownRetry: false,
        cancelToken: token,
        canStart: allowed,
      ),
      () => read(client, token),
    );
    try {
      final T value;
      try {
        value = await fetch();
      } on Rule34VideoSessionExpiredException {
        if (!allowed() || !await onExpired(token) || !allowed()) rethrow;
        final retry = await fetch();
        if (!allowed()) throw RequestCancelledError();
        return retry;
      }
      if (!allowed()) throw RequestCancelledError();
      return value;
    } finally {
      unregister?.call();
    }
  }
}

class _AccountPageState extends ConsumerState<Rule34VideoAccountPage> {
  CancelToken? _recovery;
  final _reads = <CancelToken>{};
  (String, String)? _attempted;
  var _active = false;
  var _selected = false;
  var _onlyPopupsAbove = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final selected = DestinationScope.maybeOf(context)?.active ?? true;
    if (_selected != selected) {
      _attempted = null;
      _selected = selected;
    }
    _active = NavigationActivity.of(context);
    _onlyPopupsAbove = NavigationActivity.selectionChromeOf(context);
    if (!_active && !_onlyPopupsAbove) {
      _recovery?.cancel();
      for (final token in _reads) {
        token.cancel();
      }
    }
  }

  @override
  void dispose() {
    _recovery?.cancel();
    for (final token in _reads) {
      token.cancel();
    }
    super.dispose();
  }

  Future<void> _recover(
    BooruConfig profile,
    Rule34VideoSession? expected, {
    (String, String)? automaticAttempt,
  }) async {
    if (!mounted ||
        !_active ||
        ref.readConfig != profile ||
        _recovery != null ||
        (automaticAttempt != null && automaticAttempt == _attempted)) {
      return;
    }
    if (automaticAttempt != null) _attempted = automaticAttempt;
    final token = CancelToken();
    setState(() => _recovery = token);
    try {
      await ref
          .read(rule34VideoSessionProvider(profile.id).notifier)
          .recover(
            expected: expected,
            token: token,
            automatic: () => automaticAttempt != null,
          );
    } finally {
      _recovery = null;
      if (token.isCancelled) _attempted = null;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watchConfig;
    final sessionProvider = rule34VideoSessionProvider(profile.id);
    final sessionState = ref.watch(sessionProvider);
    final session = sessionState.asData?.value;
    final credentialProvider = rule34VideoCredentialAccountProvider(profile.id);
    final credentials = ref.watch(credentialProvider);
    final account = credentials.valueOrNull;
    final eligible =
        account != null &&
        (widget.accountId == null || widget.accountId == account);
    final client = ref.watch(rule34VideoAccountClientProvider(profile.id));
    final savedProfile = booruConfigProvider.select(
      (profiles) => profiles.contains(profile),
    );
    final saved = ref.watch(savedProfile);
    if (saved &&
        eligible &&
        session != null &&
        session.accountId == account &&
        client != null) {
      bool current({bool allowPopup = false}) =>
          mounted &&
          (_active || (allowPopup && _onlyPopupsAbove)) &&
          ref.readConfig == profile &&
          ref.read(savedProfile) &&
          ref.read(credentialProvider).valueOrNull == account &&
          ref.read(sessionProvider).asData?.value?.generation ==
              session.generation;
      return KeyedSubtree(
        key: ValueKey((profile, session.generation)),
        child: widget.builder(
          context,
          Rule34VideoAccountAccess(
            profile: profile,
            accountId: session.accountId,
            client: client,
            isCurrent: current,
            registerRead: (token) {
              _reads.add(token);
              return () => _reads.remove(token);
            },
            onExpired: (token) async {
              final attempt = (profile.id, account);
              _attempted = attempt;
              final renewed = await ref
                  .read(sessionProvider.notifier)
                  .recover(expected: session, token: token);
              if (token.isCancelled && _attempted == attempt) _attempted = null;
              return renewed;
            },
          ),
        ),
      );
    }
    final shouldRecover =
        saved &&
        _active &&
        eligible &&
        session == null &&
        !sessionState.isLoading &&
        _attempted != (profile.id, account) &&
        _recovery == null;
    if (shouldRecover) {
      scheduleMicrotask(
        () => _recover(profile, null, automaticAttempt: (profile.id, account)),
      );
    }
    final expired = ref.watch(rule34VideoSessionExpiredProvider(profile.id));
    return Scaffold(
      appBar: KurumiAppBar(title: Text(widget.title)),
      body: Center(
        child:
            credentials.isLoading ||
                sessionState.isLoading ||
                shouldRecover ||
                _recovery != null
            ? const CircularProgressIndicator.adaptive()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    expired
                        ? context.t.booru.authentication.rule34video.expired
                        : context.t.post.detail.login_required_notice,
                  ),
                  if (eligible && saved)
                    TextButton(
                      onPressed: () => _recover(profile, session),
                      child: Text(context.t.generic.action.retry),
                    ),
                ],
              ),
      ),
    );
  }
}
