import 'dart:async';

import 'package:dio/dio.dart';

import 'automatic_sign_in.dart';
import 'client_provider.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/http/client/providers.dart';
import '../../../core/http/client/coordination.dart';
import '../client_provider.dart';

final class Rule34VideoSessionCookies {
  Rule34VideoSessionCookies({
    required this.member,
    required this.phpSession,
    required this.csrfToken,
  }) {
    if (!_cookieValue.hasMatch(member) ||
        !_cookieValue.hasMatch(phpSession) ||
        !_cookieValue.hasMatch(csrfToken)) {
      throw const FormatException('Invalid Rule34Video session cookies');
    }
  }

  static const memberName = '__Host-kt_member_v2';
  static const phpSessionName = 'PHPSESSID';
  static const csrfTokenName = 'csrf_token';

  static final _cookieValue = RegExp(
    r'^[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]{1,4096}$',
  );

  final String member;
  final String phpSession;
  final String csrfToken;

  String get cookieHeader =>
      '$memberName=$member; $phpSessionName=$phpSession; '
      '$csrfTokenName=$csrfToken';

  bool matches(Rule34VideoSessionCookies other) =>
      member == other.member &&
      phpSession == other.phpSession &&
      csrfToken == other.csrfToken;

  @override
  String toString() => 'Rule34VideoSessionCookies';
}

final class Rule34VideoSession {
  Rule34VideoSession({
    required this.accountId,
    required Rule34VideoSessionCookies cookies,
  }) : _cookies = cookies {
    if (!_accountId.hasMatch(accountId)) {
      throw const FormatException('Invalid Rule34Video account identity');
    }
  }

  static final _accountId = RegExp(r'^[1-9][0-9]{0,19}$');

  final String accountId;
  Rule34VideoSessionCookies _cookies;
  Rule34VideoSessionCookies get cookies => _cookies;
  final generation = Object();

  @override
  String toString() => 'Rule34VideoSession';
}

abstract interface class Rule34VideoSessionStore {
  bool get isAvailable;
  Future<Rule34VideoSession?> load(String profileId);
  Future<void> save(String profileId, Rule34VideoSession session);
  Future<void> remove(String profileId);
}

final rule34VideoSessionExpiredProvider = StateProvider.family<bool, String>(
  (ref, _) => false,
);

final rule34VideoSessionStoreProvider = Provider<Rule34VideoSessionStore>(
  (_) => const AndroidRule34VideoSessionStore(),
);

final rule34VideoSessionProvider =
    AsyncNotifierProvider.family<
      Rule34VideoSessionNotifier,
      Rule34VideoSession?,
      String
    >(
      Rule34VideoSessionNotifier.new,
      dependencies: [
        booruConfigProvider,
        rule34VideoSessionStoreProvider,
        rule34VideoCredentialAccountProvider,
      ],
    );

enum Rule34VideoRecoveryStatus { idle, signingIn, failed }

final rule34VideoRecoveryStatusProvider =
    StateProvider.family<Rule34VideoRecoveryStatus, String>(
      (_, _) => Rule34VideoRecoveryStatus.idle,
    );

final rule34VideoSignInRevisionProvider = StateProvider.family<int, String>(
  (_, _) => 0,
);

// A public member lookup may outlive either a login or logout.
final rule34VideoReaderRevisionProvider = StateProvider.family<int, String>(
  (_, _) => 0,
);

class _SessionRecovery {
  _SessionRecovery(this.previous);

  final Rule34VideoRecoveryStatus previous;
  final token = CancelToken();
  late final Future<bool> result;
  final waiters = <bool Function()>[];
  var confirmedExpired = false;
  var deferred = false;

  // A tap can join a queued restoration, or leave before admission.
  ApiRequestClass requestClass() => waiters.any((explicit) => explicit())
      ? ApiRequestClass.userInitiated
      : ApiRequestClass.automatic;
}

final class Rule34VideoSessionNotifier
    extends FamilyAsyncNotifier<Rule34VideoSession?, String> {
  var _writes = Future<void>.value();
  var _revision = 0;
  _SessionRecovery? _recovery;

  void _cancelRecovery() {
    _recovery?.token.cancel();
    _recovery = null;
  }

  @override
  FutureOr<Rule34VideoSession?> build(String profileId) {
    final store = ref.watch(rule34VideoSessionStoreProvider);
    if (!store.isAvailable || !isCanonicalProfileId(profileId)) return null;
    final eligibility = booruConfigProvider.select(
      (profiles) => profiles.any(
        (profile) =>
            profile.id == profileId && isRule34VideoProfile(profile.auth),
      ),
    );
    _revision++;
    ref.onDispose(() {
      _revision++;
      _cancelRecovery();
    });
    // The profile may disappear after navigation stops listening to its session.
    ref.listen(eligibility, (previous, eligible) {
      if (eligible) {
        ref.invalidateSelf();
      } else {
        unawaited(clear(forgetCredentials: true).catchError((_) {}));
      }
    });
    if (!ref.read(eligibility)) {
      final credentials = ref.read(rule34VideoCredentialStoreProvider);
      unawaited(
        _serial(() async {
          try {
            await store.remove(profileId);
          } finally {
            await credentials.remove(profileId);
          }
        }).catchError((_) {}),
      );
      return null;
    }
    final revision = _revision;
    return _writes.then((_) async {
      final account = await ref.read(
        rule34VideoCredentialAccountProvider(profileId).future,
      );
      if (account == null) return null;
      final saved = await store.load(profileId);
      return _revision == revision
          ? (saved?.accountId == account ? saved : null)
          : state.asData?.value;
    });
  }

  bool _eligible(String profileId) => ref
      .read(booruConfigProvider)
      .any(
        (profile) =>
            profile.id == profileId && isRule34VideoProfile(profile.auth),
      );

  void _publishSession(Rule34VideoSession session) {
    ref.read(rule34VideoReaderRevisionProvider(arg).notifier).state++;
    state = AsyncData(session);
    _confirmSignIn();
    ref.read(rule34VideoRecoveryStatusProvider(arg).notifier).state =
        Rule34VideoRecoveryStatus.idle;
  }

  void _confirmSignIn() {
    ref.read(rule34VideoSessionExpiredProvider(arg).notifier).state = false;
    ref.read(rule34VideoSignInRevisionProvider(arg).notifier).state++;
  }

  Future<void> rotate(
    Rule34VideoSession expected,
    Rule34VideoSessionCookies cookies,
  ) {
    if (!identical(state.valueOrNull, expected) ||
        !_eligible(arg) ||
        expected.cookies.matches(cookies)) {
      return Future.value();
    }
    final store = ref.read(rule34VideoSessionStoreProvider);
    final id = arg;
    expected._cookies = cookies;
    return _serial(() async {
      if (identical(state.valueOrNull, expected) && _eligible(id)) {
        await store.save(id, expected);
      }
    });
  }

  Future<bool> signIn(
    Rule34VideoLoginCredentials login,
    CancelToken token,
  ) async {
    final revision = _revision;
    final id = arg;
    bool current() =>
        !token.isCancelled && revision == _revision && _eligible(id);
    final store = ref.read(rule34VideoCredentialStoreProvider);
    final sessions = ref.read(rule34VideoSessionStoreProvider);
    if (!store.isAvailable || !sessions.isAvailable || !login.isValid) {
      return false;
    }
    final account = rule34VideoCredentialAccountProvider(id);
    final expected = await ref.read(account.future);
    if (!current()) return false;
    final authenticate = ref.read(rule34VideoAutomaticSignInProvider);
    final signedIn = await authenticate(
      login,
      token,
      current,
      expected,
    ).onError<Rule34VideoSignInDeferred>((_, _) => null);
    if (!current() ||
        signedIn == null ||
        (expected != null && signedIn.accountId != expected)) {
      return false;
    }
    final commitRevision = ++_revision;
    _cancelRecovery();
    bool canCommit() => commitRevision == _revision && _eligible(id);
    var committed = false;
    await _serial(() async {
      if (!canCommit() || token.isCancelled) return;
      await sessions.save(id, signedIn);
      if (!canCommit()) return;
      await store.save(id, login, signedIn.accountId);
      if (!canCommit()) return;
      ref.read(account.notifier).updateAccount(signedIn.accountId);
      _publishSession(signedIn);
      committed = true;
    });
    return committed;
  }

  Future<bool> recover({
    required Rule34VideoSession? expected,
    required CancelToken token,
    bool confirmedExpired = true,
    bool Function()? automatic,
  }) async {
    if (token.isCancelled ||
        !identical(state.valueOrNull, expected) ||
        ref.read(rule34VideoCredentialAccountProvider(arg)).valueOrNull ==
            null ||
        !_eligible(arg)) {
      return false;
    }
    final status = ref.read(rule34VideoRecoveryStatusProvider(arg).notifier);
    bool explicit() => !token.isCancelled && !(automatic?.call() ?? false);
    var attempt = _recovery;
    if (attempt == null || attempt.token.isCancelled) {
      final previous = status.state;
      if (previous == Rule34VideoRecoveryStatus.failed && !explicit()) {
        return false;
      }
      final started = attempt = _recovery = _SessionRecovery(previous);
      status.state = Rule34VideoRecoveryStatus.signingIn;
      started.result = _recover(expected, started)
          .then((success) {
            if (identical(_recovery, started)) {
              status.state = started.deferred || started.token.isCancelled
                  ? previous
                  : success
                  ? Rule34VideoRecoveryStatus.idle
                  : Rule34VideoRecoveryStatus.failed;
            }
            return success;
          })
          .whenComplete(() {
            if (identical(_recovery, started)) _recovery = null;
          });
    }
    attempt.confirmedExpired |= confirmedExpired;
    attempt.waiters.add(explicit);
    if (attempt.waiters.length > 1 && explicit()) {
      ref.read(apiRequestCoordinatorProvider).refreshAdmissions();
    }
    try {
      return await Future.any([
        attempt.result,
        token.whenCancel.then((_) => false),
      ]);
    } finally {
      attempt.waiters.remove(explicit);
      if (attempt.waiters.isEmpty && identical(_recovery, attempt)) {
        attempt.token.cancel();
        _recovery = null;
        status.state = attempt.previous;
      }
    }
  }

  Future<bool> _recover(
    Rule34VideoSession? expected,
    _SessionRecovery attempt,
  ) async {
    final token = attempt.token;
    final id = arg;
    final revision = _revision;
    bool current() =>
        !token.isCancelled &&
        revision == _revision &&
        _eligible(id) &&
        identical(state.valueOrNull, expected);
    final expiry = ref.read(rule34VideoSessionExpiredProvider(id).notifier);
    try {
      final stored = await ref
          .read(rule34VideoCredentialStoreProvider)
          .load(id);
      if (current() &&
          stored != null &&
          stored.accountId ==
              ref.read(rule34VideoCredentialAccountProvider(id)).valueOrNull &&
          (expected == null || expected.accountId == stored.accountId)) {
        final result = await runWithApiRequestContext(
          ApiRequestContext(requestClassResolver: attempt.requestClass),
          () => ref.read(rule34VideoAutomaticSignInProvider)(
            stored.login,
            token,
            current,
            stored.accountId,
          ),
        );
        if (current() &&
            result != null &&
            result.accountId == stored.accountId) {
          if (expected == null) {
            final sessions = ref.read(rule34VideoSessionStoreProvider);
            await _serial(() async {
              if (!current()) return;
              await sessions.save(id, result);
              if (current()) _publishSession(result);
            });
            return identical(state.valueOrNull, result);
          }
          // Renew the same logical account in place so an authorized read or
          // a mutation that has yet to dispatch can continue.
          await rotate(expected, result.cookies);
          if (!current()) return false;
          _confirmSignIn();
          return true;
        }
      }
    } on Rule34VideoSignInDeferred {
      attempt.deferred = true;
      return false;
    } catch (_) {
      // Transport and storage diagnostics must not expose credentials.
    }
    if (current() && expected != null && attempt.confirmedExpired) {
      expiry.state = true;
      final clearing = clear(expected: expected);
      final clearedRevision = _revision;
      try {
        await clearing;
      } catch (_) {
        // The rejected session has already been removed from memory.
      }
      if (_revision == clearedRevision && _eligible(id)) {
        ref.read(rule34VideoRecoveryStatusProvider(id).notifier).state =
            Rule34VideoRecoveryStatus.failed;
      }
    }
    return false;
  }

  Future<void> signOut() {
    final expected = state.valueOrNull;
    final logout = ref.read(rule34VideoRemoteSignOutProvider);
    final local = clear(forgetCredentials: true);
    if (expected == null) return local;
    final revision = _revision;
    return _serial(() async {
      await local;
      if (revision != _revision) return;
      try {
        await logout(expected, () => revision == _revision);
      } catch (_) {
        // Local sign-out is complete even if the site is unavailable.
      }
    });
  }

  Future<void> clear({
    Rule34VideoSession? expected,
    bool forgetCredentials = false,
  }) {
    if (expected != null && !identical(state.valueOrNull, expected)) {
      return Future<void>.value();
    }
    final profileId = arg;
    final store = ref.read(rule34VideoSessionStoreProvider);
    _revision++;
    _cancelRecovery();
    ref.read(rule34VideoReaderRevisionProvider(profileId).notifier).state++;
    state = const AsyncData(null);
    final credentials = ref.read(rule34VideoCredentialStoreProvider);
    if (forgetCredentials) {
      ref
          .read(rule34VideoCredentialAccountProvider(profileId).notifier)
          .updateAccount(null);
      ref.invalidate(rule34VideoSessionExpiredProvider(profileId));
      ref.invalidate(rule34VideoRecoveryStatusProvider(profileId));
    }
    return _serial(() async {
      try {
        await store.remove(profileId);
      } finally {
        if (forgetCredentials) await credentials.remove(profileId);
      }
    });
  }

  Future<void> _serial(Future<void> Function() operation) {
    final result = _writes.then((_) => operation());
    _writes = result.then((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}

final class AndroidRule34VideoSessionStore implements Rule34VideoSessionStore {
  const AndroidRule34VideoSessionStore();

  static const _channel = MethodChannel('boorusama/rule34video_session');

  @override
  bool get isAvailable =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<Rule34VideoSession?> load(String profileId) async {
    final result = await _channel.invokeMapMethod<String, String>(
      'load',
      readProfileId(profileId),
    );
    if (result == null) return null;
    final accountId = result['accountId'];
    final member = result[Rule34VideoSessionCookies.memberName];
    final phpSession = result[Rule34VideoSessionCookies.phpSessionName];
    final csrfToken = result[Rule34VideoSessionCookies.csrfTokenName];
    if (accountId == null ||
        member == null ||
        phpSession == null ||
        csrfToken == null) {
      throw const FormatException('Invalid saved Rule34Video session');
    }
    return Rule34VideoSession(
      accountId: accountId,
      cookies: Rule34VideoSessionCookies(
        member: member,
        phpSession: phpSession,
        csrfToken: csrfToken,
      ),
    );
  }

  @override
  Future<void> save(String profileId, Rule34VideoSession session) =>
      _channel.invokeMethod<void>('save', {
        'profileId': readProfileId(profileId),
        'accountId': session.accountId,
        Rule34VideoSessionCookies.memberName: session.cookies.member,
        Rule34VideoSessionCookies.phpSessionName: session.cookies.phpSession,
        Rule34VideoSessionCookies.csrfTokenName: session.cookies.csrfToken,
      });

  @override
  Future<void> remove(String profileId) =>
      _channel.invokeMethod<void>('remove', readProfileId(profileId));
}
