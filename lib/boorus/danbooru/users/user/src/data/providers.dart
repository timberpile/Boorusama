// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:booru_clients/danbooru.dart';
import 'package:dio/dio.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/http/client/coordination.dart';
import '../../../../../../core/tags/configs/providers.dart';
import '../../../../api_read_authority.dart';
import '../../../../client_provider.dart';
import '../../../../configs/providers.dart';
import '../types/user.dart';
import 'converter.dart';
import 'user_repository.dart';

final danbooruUserRepoProvider =
    Provider.family<DanbooruUserRepository, BooruConfigAuth>((ref, config) {
      return DanbooruUserRepository(
        ref.watch(danbooruClientProvider(config)),
        ref.watch(tagInfoProvider).defaultBlacklistedTags,
      );
    });

final danbooruUserProfileProvider =
    FutureProvider.family<DanbooruUser?, BooruConfigAuth>(
      (ref, config) async {
        final loginDetails = ref.watch(danbooruLoginDetailsProvider(config));
        if (!loginDetails.hasLogin()) return null;

        final profile = await ref.watch(
          _danbooruProfileReadProvider(config).future,
        );
        return profile.user;
      },
    );

typedef _ProfileRead = ({DanbooruUser? user, bool verifiedSelf});

final _danbooruProfileReadProvider =
    FutureProvider.family<_ProfileRead, BooruConfigAuth>(
      (ref, config) => _readProfile(
        ref.watch(danbooruClientProvider(config)),
        config,
      ),
    );

/// A UID lookup and Favorites proof share the same response, but a usable
/// UID alone cannot prove that the private self fields were returned.
void retryFailedDanbooruProfile(
  Ref ref,
  BooruConfigAuth config, {
  bool requireProof = false,
  bool Function()? hasCachedIdentity,
}) {
  final shared = _danbooruProfileReadProvider(config);
  if (!ref.exists(shared)) return;
  final state = ref.read(shared);
  if (state.isLoading) return;
  final value = state.valueOrNull;
  if (state.hasError ||
      value?.user == null ||
      (requireProof && value?.verifiedSelf != true)) {
    if (hasCachedIdentity?.call() != true) ref.invalidate(shared);
  }
}

final danbooruFavoritesSelfProvider =
    Provider.family<DanbooruFavoritesSelf, BooruConfigAuth>((ref, config) {
      final shared = _danbooruProfileReadProvider(config);
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return DanbooruFavoritesSelf._((retry) {
        if (retry) retryFailedDanbooruProfile(ref, config, requireProof: true);
        return runWithApiRequestContext(
          ApiRequestContext(
            requestClass: ApiRequestClass.userInitiated,
            cancelToken: cancel,
            allowCooldownRetry: false,
          ),
          () => ref.read(shared.future),
        );
      });
    });

/// One account proof per auth scope. A failed proof can be retried on refresh.
final class DanbooruFavoritesSelf {
  DanbooruFavoritesSelf._(this._read);
  final Future<_ProfileRead> Function(bool retry) _read;

  Future<bool> verify({required bool retryUnverified}) async {
    try {
      return (await _read(retryUnverified)).verifiedSelf;
    } catch (_) {
      return false;
    }
  }
}

Future<_ProfileRead> _readProfile(
  DanbooruClient client,
  BooruConfigAuth config,
) async {
  var selfFields = false;
  final response = await readDanbooruWithAuthority(
    config,
    '/profile.json',
    fetch: (receive) => client.getProfile(
      onResponse: (raw) {
        receive(raw);
        // Danbooru's UserPolicy exposes these preferences only to self.
        selfFields = switch (raw.data) {
          {'blacklisted_tags': String(), 'enable_private_favorites': bool()} =>
            true,
          _ => false,
        };
      },
    ),
  );
  final profile = response.value;
  if (profile == null || (profile.id ?? 0) <= 0) {
    return (user: null, verifiedSelf: false);
  }
  return (
    user: userDtoToUser(profile),
    verifiedSelf:
        response.verified &&
        selfFields &&
        profile.name?.replaceAll(' ', '_').toLowerCase() ==
            config.login?.replaceAll(' ', '_').toLowerCase(),
  );
}
