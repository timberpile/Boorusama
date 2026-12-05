import 'package:boorusama/boorus/rule34video/account/client_provider.dart';

import 'dart:async';

import 'package:boorusama/boorus/rule34video/account/session.dart';
import 'package:boorusama/boorus/rule34video/account/automatic_sign_in.dart';
import 'package:dio/dio.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('adopts only cookie rotations for the session origin', () {
    final jar = Rule34VideoCookieJar(_cookies)
      ..accept([
        'PHPSESSID=updated; Path=/; Secure',
        'csrf_token=updated-csrf; Path=/; Secure',
        'unrelated=ignore; Path=/; Secure',
        '__Host-kt_member_v2=wrong-scope; Path=/private; Secure',
        'csrf_token=wrong-domain; Path=/; Domain=example.invalid',
      ]);
    expect(jar.session?.phpSession, 'updated');
    expect(jar.session?.csrfToken, 'updated-csrf');
    expect(jar.session?.member, _cookies.member);
    expect(jar.header, isNot(contains('unrelated')));
  });

  test('direct sign-in initializes the browser vote cookie once', () {
    final jar = Rule34VideoCookieJar()
      ..accept([
        'PHPSESSID=session-cookie; Path=/; Secure',
        '__Host-kt_member_v2=member-cookie; Path=/; Secure',
      ]);
    expect(jar.session, isNull);
    jar.initializeVoteToken();
    final token = jar.session?.csrfToken;
    expect(token, matches(RegExp(r'^[a-z0-9]{24}$')));
    jar.initializeVoteToken();
    expect(jar.session?.csrfToken, token);
  });

  test(
    'concurrent expiry recovery signs in once and logout forgets the login',
    () async {
      final profile = _profile();
      final credentials = _CredentialStore();
      final sessions = _SessionStore();
      await sessions.save(profile.id, _session('11'));
      final gate = Completer<Rule34VideoSession?>();
      final entered = Completer<void>();
      var attempts = 0;
      final container = ProviderContainer(
        overrides: [
          booruConfigProvider.overrideWith(() => _Profiles([profile])),
          rule34VideoSessionStoreProvider.overrideWithValue(sessions),
          rule34VideoCredentialStoreProvider.overrideWithValue(credentials),
          rule34VideoAutomaticSignInProvider.overrideWithValue((
            login,
            token,
            current,
            expected,
          ) {
            expect(expected, '11');
            expect(current(), isTrue);
            attempts++;
            entered.complete();
            return gate.future;
          }),
        ],
      );
      addTearDown(container.dispose);
      final provider = rule34VideoSessionProvider(profile.id);
      await container.read(provider.future);
      final notifier = container.read(provider.notifier);
      final session = container.read(provider).requireValue!;
      final token = CancelToken();
      final first = notifier.recover(expected: session, token: token);
      final second = notifier.recover(expected: session, token: CancelToken());
      await entered.future;
      token.cancel();
      expect(await first, isFalse);
      gate.complete(Rule34VideoSession(accountId: '11', cookies: _cookies));
      expect(await second, isTrue);
      expect(attempts, 1);
      expect(container.read(provider).requireValue, same(session));
      await notifier.clear(forgetCredentials: true);
      expect(await credentials.load(profile.id), isNull);
    },
  );

  test(
    'manual renewal failure keeps the session until a caller confirms expiry',
    () async {
      final profile = _profile();
      final credentials = _CredentialStore();
      final store = _SessionStore();
      final original = _session('11');
      await store.save(profile.id, original);
      final container = ProviderContainer(
        overrides: [
          booruConfigProvider.overrideWith(() => _Profiles([profile])),
          rule34VideoSessionStoreProvider.overrideWithValue(store),
          rule34VideoCredentialStoreProvider.overrideWithValue(credentials),
          rule34VideoAutomaticSignInProvider.overrideWithValue(
            (_, _, _, _) => Future.value(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final session = rule34VideoSessionProvider(profile.id);
      await container.read(session.future);
      final notifier = container.read(session.notifier);
      expect(
        await notifier.recover(
          expected: original,
          token: CancelToken(),
          confirmedExpired: false,
        ),
        isFalse,
      );
      expect(container.read(session).requireValue, same(original));
      expect(await store.load(profile.id), same(original));
      expect(
        await notifier.recover(expected: original, token: CancelToken()),
        isFalse,
      );
      expect(container.read(session).requireValue, isNull);
      expect(
        container.read(rule34VideoSessionExpiredProvider(profile.id)),
        isTrue,
      );
      expect(await credentials.load(profile.id), isNotNull);
    },
  );

  test('canceling a recovery preserves the previous stored session', () async {
    final profile = _profile();
    final credentials = _CredentialStore();
    final store = _SessionStore();
    await store.save(profile.id, _session('11'));
    final entered = Completer<CancelToken>();
    final reply = Completer<Rule34VideoSession?>();
    final container = ProviderContainer(
      overrides: [
        booruConfigProvider.overrideWith(() => _Profiles([profile])),
        rule34VideoSessionStoreProvider.overrideWithValue(store),
        rule34VideoCredentialStoreProvider.overrideWithValue(credentials),
        rule34VideoAutomaticSignInProvider.overrideWithValue(
          (_, token, _, _) {
            entered.complete(token);
            return reply.future;
          },
        ),
      ],
    );
    addTearDown(container.dispose);
    final provider = rule34VideoSessionProvider(profile.id);
    await container.read(provider.future);
    final controller = container.read(provider.notifier);
    final original = container.read(provider).requireValue!;
    final navigation = CancelToken();
    final recovery = controller.recover(expected: original, token: navigation);
    final transport = await entered.future;
    navigation.cancel();
    expect(await recovery, isFalse);
    expect(transport.isCancelled, isTrue);
    reply.complete(null);
    await container.pump();
    expect(await store.load(profile.id), same(original));
    expect(credentials.saved?.accountId, '11');
    expect(container.read(provider).requireValue, same(original));
  });

  test(
    'cookie-only profiles require credentials before account work',
    () async {
      final profile = _profile();
      final credentials = _CredentialStore()..saved = null;
      final sessions = _SessionStore();
      await sessions.save(profile.id, _session('22'));
      final container = ProviderContainer(
        overrides: [
          booruConfigProvider.overrideWith(() => _Profiles([profile])),
          rule34VideoSessionStoreProvider.overrideWithValue(sessions),
          rule34VideoCredentialStoreProvider.overrideWithValue(credentials),
          rule34VideoAutomaticSignInProvider.overrideWithValue((
            login,
            token,
            current,
            expected,
          ) async {
            expect(expected, isNull);
            expect(current(), isTrue);
            return _session('11');
          }),
        ],
      );
      addTearDown(container.dispose);
      final provider = rule34VideoSessionProvider(profile.id);
      expect(await container.read(provider.future), isNull);
      expect(
        container.read(rule34VideoAccountClientProvider(profile.id)),
        isNull,
      );
      final notifier = container.read(provider.notifier);
      expect(
        await notifier.recover(expected: null, token: CancelToken()),
        isFalse,
      );
      expect((await sessions.load(profile.id))?.accountId, '22');

      expect(await notifier.signIn(_login, CancelToken()), isTrue);
      expect((await credentials.load(profile.id))?.accountId, '11');
      expect((await sessions.load(profile.id))?.accountId, '11');
      expect(container.read(provider).requireValue?.accountId, '11');
    },
  );

  test(
    'failed recovery can still sign out a profile with saved credentials',
    () async {
      final profile = _profile();
      final credentials = _CredentialStore();
      final sessions = _SessionStore();
      final container = ProviderContainer(
        overrides: [
          booruConfigProvider.overrideWith(() => _Profiles([profile])),
          rule34VideoSessionStoreProvider.overrideWithValue(sessions),
          rule34VideoCredentialStoreProvider.overrideWithValue(credentials),
          rule34VideoAutomaticSignInProvider.overrideWithValue(
            (_, _, _, _) async => null,
          ),
        ],
      );
      addTearDown(container.dispose);
      final provider = rule34VideoSessionProvider(profile.id);
      final account = rule34VideoCredentialAccountProvider(profile.id);
      expect(await container.read(provider.future), isNull);
      final notifier = container.read(provider.notifier);
      expect(
        await notifier.recover(expected: null, token: CancelToken()),
        isFalse,
      );
      expect(container.read(account).requireValue, '11');
      expect(
        container.read(rule34VideoRecoveryStatusProvider(profile.id)),
        Rule34VideoRecoveryStatus.failed,
      );
      await notifier.signOut();
      expect(container.read(account).requireValue, isNull);
      expect(await credentials.load(profile.id), isNull);
    },
  );

  test('local sign-out completes while the remote logout is held', () async {
    final profile = _profile();
    final credentials = _CredentialStore();
    final sessions = _SessionStore();
    await sessions.save(profile.id, _session('11'));
    final started = Completer<void>();
    final remote = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        booruConfigProvider.overrideWith(() => _Profiles([profile])),
        rule34VideoSessionStoreProvider.overrideWithValue(sessions),
        rule34VideoCredentialStoreProvider.overrideWithValue(credentials),
        rule34VideoAutomaticSignInProvider.overrideWithValue(
          (_, _, _, _) async => _session('22'),
        ),
        rule34VideoRemoteSignOutProvider.overrideWithValue((
          session,
          current,
        ) async {
          expect(session.accountId, '11');
          expect(current(), isTrue);
          started.complete();
          await remote.future;
        }),
      ],
    );
    addTearDown(container.dispose);
    final provider = rule34VideoSessionProvider(profile.id);
    await container.read(provider.future);
    final notifier = container.read(provider.notifier);
    final logout = notifier.signOut();
    expect(container.read(provider).requireValue, isNull);
    await started.future;
    expect(await sessions.load(profile.id), isNull);
    expect(await credentials.load(profile.id), isNull);
    final laterLogin = notifier.signIn(_login, CancelToken());
    remote.complete();
    await logout;
    expect(await laterLogin, isTrue);
    expect((await sessions.load(profile.id))?.accountId, '22');
  });

  test('equal auth profiles own independent saved sessions', () async {
    final first = _profile();
    final second = BooruConfig.fromJson({
      ...first.toJson(),
      'id': 'f94ced45-935b-4cab-9afe-2b9ab39ee3ef',
    });
    expect(first.auth, second.auth);
    final store = _SessionStore();
    final profiles = _Profiles([first, second]);
    final credentials = _CredentialStore()..saved = null;
    await credentials.save(first.id, _login, '11');
    await credentials.save(second.id, _login, '22');
    await store.save(first.id, _session('11'));
    await store.save(second.id, _session('22'));
    final container = _container(store, profiles, credentials: credentials);
    addTearDown(container.dispose);

    final firstSession = rule34VideoSessionProvider(first.id);
    final secondSession = rule34VideoSessionProvider(second.id);
    expect((await container.read(firstSession.future))?.accountId, '11');
    expect((await container.read(secondSession.future))?.accountId, '22');

    profiles.replace([second]);
    await container.pump();
    expect(container.read(firstSession).asData?.value, isNull);
    expect(await store.load(first.id), isNull);
    expect(container.read(secondSession).requireValue!.accountId, '22');
  });

  test('clear wins over a session load already in flight', () async {
    final profile = _profile();
    final load = Completer<Rule34VideoSession?>();
    final store = _SessionStore(loadOverride: load.future);
    final container = _container(
      store,
      _Profiles([profile]),
      credentials: _CredentialStore(),
    );
    addTearDown(container.dispose);
    final provider = rule34VideoSessionProvider(profile.id);

    expect(container.read(provider).isLoading, isTrue);
    await container.read(provider.notifier).clear();
    load.complete(Rule34VideoSession(accountId: '11', cookies: _cookies));
    await container.pump();
    expect(container.read(provider).requireValue, isNull);
  });

  test('session cookie values cannot add another cookie or header', () {
    for (final invalid in ['member; other=1', 'member\r\nX-Header: 1']) {
      expect(
        () => Rule34VideoSessionCookies(
          member: invalid,
          phpSession: 'session-cookie',
          csrfToken: 'csrf-token',
        ),
        throwsFormatException,
      );
    }
    expect(
      _cookies.cookieHeader,
      '__Host-kt_member_v2=member-cookie; PHPSESSID=session-cookie; '
      'csrf_token=csrf-token',
    );
    expect(_cookies.toString(), 'Rule34VideoSessionCookies');
  });
}

final _cookies = Rule34VideoSessionCookies(
  member: 'member-cookie',
  phpSession: 'session-cookie',
  csrfToken: 'csrf-token',
);

const _login = Rule34VideoLoginCredentials('fixture-user', 'fixture-password');

Rule34VideoSession _session(String id) =>
    Rule34VideoSession(accountId: id, cookies: _cookies);

BooruConfig _profile() => BooruConfig.fromJson({
  ...BooruConfig.defaultConfig(
    booruType: BooruType.rule34video,
    url: 'https://rule34video.com/',
    customDownloadFileNameFormat: null,
  ).toJson(),
  'id': '87121133-d722-44e0-93f4-299488b8a726',
});

ProviderContainer _container(
  _SessionStore store,
  _Profiles profiles, {
  required _CredentialStore credentials,
}) => ProviderContainer(
  overrides: [
    rule34VideoSessionStoreProvider.overrideWithValue(store),
    rule34VideoCredentialStoreProvider.overrideWithValue(
      credentials,
    ),
    booruConfigProvider.overrideWith(() => profiles),
  ],
);

final class _Profiles extends BooruConfigNotifier {
  _Profiles(List<BooruConfig> profiles) : super(initialConfigs: profiles);

  void replace(List<BooruConfig> profiles) => state = profiles;
}

final class _SessionStore implements Rule34VideoSessionStore {
  _SessionStore({this.loadOverride});

  final Future<Rule34VideoSession?>? loadOverride;
  final _sessions = <String, Rule34VideoSession>{};

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSession?> load(String profileId) async =>
      loadOverride == null ? _sessions[profileId] : await loadOverride;

  @override
  Future<void> save(String profileId, Rule34VideoSession session) async {
    _sessions[profileId] = session;
  }

  @override
  Future<void> remove(String profileId) async {
    _sessions.remove(profileId);
  }
}

final class _CredentialStore implements Rule34VideoCredentialStore {
  Rule34VideoSavedLogin? saved = (login: _login, accountId: '11');
  final _profiles = <String, Rule34VideoSavedLogin>{};

  @override
  bool get isAvailable => true;

  @override
  Future<Rule34VideoSavedLogin?> load(String id) async =>
      _profiles[id] ?? saved;

  @override
  Future<void> save(
    String id,
    Rule34VideoLoginCredentials login,
    String accountId,
  ) async {
    _profiles[id] = (login: login, accountId: accountId);
  }

  @override
  Future<void> remove(String id) async {
    _profiles.remove(id);
    saved = null;
  }
}
