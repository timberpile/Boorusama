import 'dart:math';

import 'package:booru_clients/rule34video.dart';
import 'package:coreutils/coreutils.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/parser.dart';

import '../../../core/configs/config/types.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/http/client/providers.dart';
import 'session.dart';

final class Rule34VideoLoginCredentials {
  const Rule34VideoLoginCredentials(this.username, this.password);

  final String username;
  final String password;

  bool get isValid =>
      username.trim().isNotEmpty &&
      username.length <= 512 &&
      password.isNotEmpty &&
      password.length <= 512;

  @override
  String toString() => 'Rule34VideoLoginCredentials';
}

typedef Rule34VideoSavedLogin = ({
  Rule34VideoLoginCredentials login,
  String accountId,
});

abstract interface class Rule34VideoCredentialStore {
  bool get isAvailable;
  Future<Rule34VideoSavedLogin?> load(String id);
  Future<void> save(
    String id,
    Rule34VideoLoginCredentials login,
    String accountId,
  );
  Future<void> remove(String id);
}

final rule34VideoCredentialStoreProvider = Provider<Rule34VideoCredentialStore>(
  (_) => const _AndroidCredentialStore(),
);

class _AndroidCredentialStore implements Rule34VideoCredentialStore {
  const _AndroidCredentialStore();

  static const _channel = MethodChannel('boorusama/rule34video_session');

  @override
  bool get isAvailable =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<Rule34VideoSavedLogin?> load(String id) async {
    if (!isAvailable) return null;
    final data = await _channel.invokeMapMethod<String, String>(
      'loadCredentials',
      readProfileId(id),
    );
    if (data == null) return null;
    final login = Rule34VideoLoginCredentials(
      data['username'] ?? '',
      data['password'] ?? '',
    );
    final accountId = data['accountId'];
    return login.isValid && accountId != null
        ? (login: login, accountId: accountId)
        : null;
  }

  @override
  Future<void> save(
    String id,
    Rule34VideoLoginCredentials login,
    String accountId,
  ) => _channel.invokeMethod<void>('saveCredentials', {
    'profileId': readProfileId(id),
    'username': login.username,
    'password': login.password,
    'accountId': accountId,
  });

  @override
  Future<void> remove(String id) async {
    if (isAvailable) {
      await _channel.invokeMethod<void>('removeCredentials', readProfileId(id));
    }
  }
}

final rule34VideoCredentialAccountProvider =
    AsyncNotifierProvider.family<Rule34VideoCredentialAccount, String?, String>(
      Rule34VideoCredentialAccount.new,
      dependencies: [rule34VideoCredentialStoreProvider],
    );

/// Keeps only the verified account ID available to UI and transport consumers.
class Rule34VideoCredentialAccount
    extends FamilyAsyncNotifier<String?, String> {
  @override
  Future<String?> build(String id) async {
    final store = ref.watch(rule34VideoCredentialStoreProvider);
    if (!store.isAvailable) return null;
    try {
      return (await store.load(id))?.accountId;
    } catch (_) {
      return null;
    }
  }

  void updateAccount(String? accountId) => state = AsyncData(accountId);
}

const _sessionNames = {
  Rule34VideoSessionCookies.phpSessionName,
  Rule34VideoSessionCookies.memberName,
  Rule34VideoSessionCookies.csrfTokenName,
};

class Rule34VideoCookieJar {
  Rule34VideoCookieJar([Rule34VideoSessionCookies? current])
    : _values = {
        if (current != null) ...{
          Rule34VideoSessionCookies.phpSessionName: current.phpSession,
          Rule34VideoSessionCookies.memberName: current.member,
          Rule34VideoSessionCookies.csrfTokenName: current.csrfToken,
        },
      };

  static final _wireValue = RegExp(
    r'^[\x21\x23-\x2b\x2d-\x3a\x3c-\x5b\x5d-\x7e]{1,4096}$',
  );
  final Map<String, String> _values;

  void accept(
    Iterable<String> values, {
    bool login = false,
    bool defaultPathIsRoot = true,
  }) {
    for (final value in values) {
      final Cookie cookie;
      try {
        cookie = Cookie.fromSetCookieValue(value);
      } on FormatException {
        continue;
      }
      if (!_sessionNames.contains(cookie.name) &&
          !(login && cookie.name == 'kt_acctoken')) {
        continue;
      }

      final domain = cookie.domain?.toLowerCase();
      if ((domain != null &&
              domain != rule34VideoSite.host &&
              domain != '.rule34video.com') ||
          (cookie.path ?? (defaultPathIsRoot ? '/' : '')) != '/' ||
          (cookie.name == Rule34VideoSessionCookies.memberName &&
              (!cookie.secure || domain != null || cookie.path != '/'))) {
        continue;
      }

      final expired =
          cookie.value.isEmpty ||
          (cookie.maxAge != null && cookie.maxAge! <= 0) ||
          (cookie.maxAge == null &&
              (cookie.expires?.isBefore(DateTime.now()) ?? false));
      if (expired) {
        _values.remove(cookie.name);
      } else if (_wireValue.hasMatch(cookie.value)) {
        _values[cookie.name] = cookie.value;
      }
    }
  }

  bool get hasMember =>
      _values.containsKey(Rule34VideoSessionCookies.memberName);
  String get header =>
      _values.entries.map((entry) => '${entry.key}=${entry.value}').join('; ');

  void initializeVoteToken() {
    // The site's script creates this first-party cookie in the browser and
    // submits the same value in the vote form. HTTP login does not issue it.
    _values.putIfAbsent(Rule34VideoSessionCookies.csrfTokenName, () {
      final random = Random.secure();
      return List.generate(
        24,
        (_) => random.nextInt(36).toRadixString(36),
      ).join();
    });
  }

  Rule34VideoSessionCookies? get session {
    final member = _values[Rule34VideoSessionCookies.memberName];
    final php = _values[Rule34VideoSessionCookies.phpSessionName];
    final csrf = _values[Rule34VideoSessionCookies.csrfTokenName];
    return member == null || php == null || csrf == null
        ? null
        : Rule34VideoSessionCookies(
            member: member,
            phpSession: php,
            csrfToken: csrf,
          );
  }
}

final class Rule34VideoSignInDeferred implements Exception {
  const Rule34VideoSignInDeferred();
}

typedef Rule34VideoAutomaticSignIn = Future<Rule34VideoSession?> Function(
  Rule34VideoLoginCredentials login,
  CancelToken token,
  bool Function() current,
  String? expectedAccountId,
);

final rule34VideoAutomaticSignInProvider = Provider<Rule34VideoAutomaticSignIn>(
  (ref) {
    return (login, token, current, expectedAccountId) async {
      if (!login.isValid || !current()) return null;
      final dio = newGenericDio(
        baseUrl: rule34VideoSite.toString(),
        userAgent: ref.read(defaultUserAgentProvider),
        apiCoordinator: ref.read(apiRequestCoordinatorProvider),
      );
      final loginUri = rule34VideoSite.resolve('/login/');
      final cookies = Rule34VideoCookieJar();
      dio.options.followRedirects = false;
      dio.options.extra[privateRequestDiagnosticsKey] = true;
      dio.options.headers['Referer'] = loginUri.toString();
      final options = Options(responseType: ResponseType.plain);
      final caller = ApiRequestContext.current();
      try {
        return await runWithApiRequestContext(
          ApiRequestContext(
            requestClassResolver: () => caller.isPassive
                ? ApiRequestClass.automatic
                : ApiRequestClass.userInitiated,
            cancelToken: token,
            canStart: current,
            allowCooldownRetry: false,
            replaySafety: ApiReplaySafety.mutation,
          ),
          () async {
            final response = await dio.getUri<String>(
              loginUri,
              cancelToken: token,
              options: options.copyWith(
                headers: {
                  'Accept': 'text/html',
                  'X-Requested-With': 'XMLHttpRequest',
                },
              ),
            );
            if (!current()) return null;
            final markup = response.data;
            if (markup == null || markup.length > 300000) return null;
            final form = parse(markup)
                .querySelectorAll('form')
                .where(
                  (form) =>
                      form.querySelector('input[name="username"]') != null &&
                      form.querySelector('input[name="pass"]') != null,
                )
                .singleOrNull;
            if (form == null ||
                form.attributes['method']?.toLowerCase() != 'post' ||
                form.querySelector(
                      '[name="captcha"], [name="cf-turnstile-response"], [name="g-recaptcha-response"], .cf-turnstile, .g-recaptcha',
                    ) !=
                    null) {
              return null;
            }
            if (loginUri.resolve(form.attributes['action'] ?? '') != loginUri) {
              return null;
            }
            final csrf = form
                .querySelector('input[name="remember_me_csrf_token"]')
                ?.attributes['value'];
            final emailLink = form
                .querySelector('input[name="email_link"]')
                ?.attributes['value'];
            if (csrf == null ||
                !Rule34VideoCookieJar._wireValue.hasMatch(csrf)) {
              return null;
            }
            cookies.accept(
              response.headers['set-cookie'] ?? const [],
              login: true,
              defaultPathIsRoot: false,
            );

            final submitted = await dio.postUri<String>(
              loginUri,
              data: {
                'action': 'login',
                'username': login.username,
                'pass': login.password,
                'remember_me': '1',
                'remember_me_csrf_token': csrf,
                if (emailLink == '' || emailLink == '0')
                  'email_link': emailLink,
              },
              cancelToken: token,
              options: options.copyWith(
                contentType: Headers.formUrlEncodedContentType,
                validateStatus: (status) =>
                    status == 200 || status == 302 || status == 303,
                headers: {
                  'Accept': 'text/html, application/json',
                  'Origin': rule34VideoSite.origin,
                  if (cookies.header.isNotEmpty) 'Cookie': cookies.header,
                },
                extra: const {
                  ...stateChangingRequestExtra,
                  privateRequestDiagnosticsKey: true,
                },
              ),
            );
            cookies.accept(
              submitted.headers['set-cookie'] ?? const [],
              login: true,
              defaultPathIsRoot: false,
            );
            if (!current() || !cookies.hasMember) return null;

            // Validate via the normal account identity endpoint. Never follow a
            // form redirect, and keep credentials exclusive to the login POST.
            dio.options.headers['Cookie'] = cookies.header;
            dio.interceptors.add(
              InterceptorsWrapper(
                onResponse: (response, handler) {
                  cookies.accept(
                    response.headers['set-cookie'] ?? const [],
                    login: true,
                  );
                  handler.next(response);
                },
              ),
            );
            final identity = await Rule34VideoAccountClient(
              dio,
              expectedAccountId: expectedAccountId,
            ).identity(cancelToken: token);
            cookies.initializeVoteToken();
            final sessionCookies = cookies.session;
            return current() && sessionCookies != null
                ? Rule34VideoSession(
                    accountId: identity.accountId,
                    cookies: sessionCookies,
                  )
                : null;
          },
        );
      } on DioException catch (error) {
        if (error.error is ApiRequestDeferredException ||
            error.error is ApiCooldownException) {
          throw const Rule34VideoSignInDeferred();
        }
        return null;
      } catch (_) {
        // Credential-bearing requests have no raw errors at the UI boundary.
        return null;
      } finally {
        dio.close(force: true);
      }
    };
  },
);
