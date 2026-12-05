import 'package:booru_clients/rule34video.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../core/configs/create/providers.dart';
import '../../../core/http/client/coordination.dart';
import 'client_provider.dart';
import 'automatic_sign_in.dart';
import 'session.dart';

final _sessionCheckProvider = FutureProvider.autoDispose
    .family<void, (String, Rule34VideoSession)>((ref, key) async {
      final (id, session) = key;
      final state = rule34VideoSessionProvider(id);
      final signIn = rule34VideoSignInRevisionProvider(id);
      final revision = ref.read(signIn);
      final token = CancelToken();
      ref.onDispose(token.cancel);
      bool current() =>
          !token.isCancelled &&
          identical(ref.read(state).asData?.value, session) &&
          ref.read(signIn) == revision &&
          ref.read(rule34VideoRecoveryStatusProvider(id)) !=
              Rule34VideoRecoveryStatus.signingIn;
      final client = ref.read(rule34VideoAccountClientProvider(id));
      if (client == null) throw const Rule34VideoAccountIdentityUnavailable();
      await runWithApiRequestContext(
        ApiRequestContext(
          requestClass: ApiRequestClass.userInitiated,
          replaySafety: ApiReplaySafety.safeRead,
          allowCooldownRetry: false,
          cancelToken: token,
          canStart: current,
        ),
        () => client.verifyIdentity(cancelToken: token),
      );
    });

class Rule34VideoAuthView extends ConsumerStatefulWidget {
  const Rule34VideoAuthView({super.key});

  @override
  ConsumerState<Rule34VideoAuthView> createState() =>
      _Rule34VideoAuthViewState();
}

class _Rule34VideoAuthViewState extends ConsumerState<Rule34VideoAuthView> {
  CancelToken? _loginRequest;
  var _busy = false;
  (String, int)? _opened;

  Future<void> _signIn() async {
    if (_busy) return;
    final editId = ref.read(editBooruConfigIdProvider);
    final credentials = await showDialog<Rule34VideoLoginCredentials>(
      context: context,
      builder: (_) => const _Rule34VideoLoginDialog(),
    );
    if (!mounted ||
        credentials == null ||
        ref.read(editBooruConfigIdProvider) != editId) {
      return;
    }
    await _runSignIn(
      (token) => ref
          .read(rule34VideoSessionProvider(editId.id).notifier)
          .signIn(credentials, token),
    );
  }

  Future<void> _retry(String id, {required bool confirmedExpired}) =>
      _runSignIn((token) {
        final session = rule34VideoSessionProvider(id);
        return ref
            .read(session.notifier)
            .recover(
              expected: ref.read(session).asData?.value,
              confirmedExpired: confirmedExpired,
              token: token,
            );
      });

  Future<void> _runSignIn(Future<bool> Function(CancelToken) request) async {
    if (_busy) return;
    final token = _loginRequest = CancelToken();
    setState(() => _busy = true);
    try {
      final success = await request(token);
      if (!success) _showSignInFailure(token);
    } catch (_) {
      _showSignInFailure(token);
    } finally {
      _loginRequest = null;
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showSignInFailure(CancelToken token) {
    if (!mounted || token.isCancelled) return;
    Kurumi.showErrorToast(
      context,
      context.t.booru.authentication.rule34video.failed,
      duration: KurumiDurations.longToast,
    );
  }

  Future<void> _signOut(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(rule34VideoSessionProvider(id).notifier).signOut();
    } catch (_) {
      if (mounted) {
        Kurumi.showErrorToast(
          context,
          context.t.booru.authentication.rule34video.sign_out_failed,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _loginRequest?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = ref.watch(editBooruConfigIdProvider).id;
    final account = ref.watch(rule34VideoCredentialAccountProvider(id));
    final saved = ref.watch(rule34VideoSessionProvider(id));
    final session = saved.asData?.value;
    final recovery = ref.watch(rule34VideoRecoveryStatusProvider(id));
    final expired = ref.watch(rule34VideoSessionExpiredProvider(id));
    final revision = ref.watch(rule34VideoSignInRevisionProvider(id));
    if (_opened?.$1 != id) _opened = (id, revision);
    final signedInHere = revision != _opened?.$2;
    final accountId = account.valueOrNull;
    final text = context.t.booru.authentication.rule34video;
    final renewing = recovery == Rule34VideoRecoveryStatus.signingIn;
    final loading = account.isLoading || saved.isLoading;
    final check =
        !renewing &&
            !_busy &&
            !expired &&
            !signedInHere &&
            accountId != null &&
            session != null &&
            session.accountId == accountId
        ? ref.watch(_sessionCheckProvider((id, session)))
        : null;
    final confirmedExpired =
        expired || check?.error is Rule34VideoSessionExpiredException;
    final enabled = !_busy && !renewing && !loading;
    final status = switch (check) {
      _ when renewing || _loginRequest != null => text.signing_in,
      _ when _busy => text.signing_out,
      _ when loading => text.checking_session,
      _ when confirmedExpired => text.session_expired,
      _ when session == null || accountId == null => text.not_signed_in,
      _ when signedInHere => text.signed_in,
      AsyncLoading() => text.checking_session,
      AsyncData() => text.signed_in,
      _ => text.session_unverified,
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          spacing: 8,
          children: [
            Text(status, style: Theme.of(context).textTheme.titleMedium),
            if (accountId != null) Text(text.user_id(id: accountId)),
            if (accountId == null)
              FilledButton(
                onPressed: enabled ? _signIn : null,
                child: Text(text.sign_in),
              )
            else ...[
              if (recovery == Rule34VideoRecoveryStatus.failed)
                Text(text.failed),
              FilledButton(
                onPressed: enabled
                    ? () => _retry(id, confirmedExpired: confirmedExpired)
                    : null,
                child: Text(text.sign_in_again),
              ),
              OutlinedButton(
                onPressed: enabled ? () => _signOut(id) : null,
                child: Text(text.sign_out),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Rule34VideoLoginDialog extends StatefulWidget {
  const _Rule34VideoLoginDialog();

  @override
  State<_Rule34VideoLoginDialog> createState() =>
      _Rule34VideoLoginDialogState();
}

class _Rule34VideoLoginDialogState extends State<_Rule34VideoLoginDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = context.t.booru.authentication.rule34video;
    return AlertDialog(
      title: Text(text.sign_in),
      content: SingleChildScrollView(
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Text(text.description),
              TextField(
                controller: _username,
                decoration: InputDecoration(
                  labelText: text.username,
                ),
                autofillHints: const [AutofillHints.username],
                textInputAction: TextInputAction.next,
                autocorrect: false,
              ),
              TextField(
                controller: _password,
                decoration: InputDecoration(
                  labelText: context.t.booru.password_label,
                ),
                autofillHints: const [AutofillHints.password],
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t.generic.action.cancel),
        ),
        FilledButton(
          onPressed: () {
            final credentials = Rule34VideoLoginCredentials(
              _username.text.trim(),
              _password.text,
            );
            if (credentials.isValid) Navigator.of(context).pop(credentials);
          },
          child: Text(text.sign_in),
        ),
      ],
    );
  }
}
