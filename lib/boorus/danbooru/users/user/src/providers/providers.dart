// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../../core/cache/persistent/providers.dart';
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../foundation/riverpod/riverpod.dart';
import '../../../../client_provider.dart';
import '../../../../configs/providers.dart';
import '../data/providers.dart';
import '../types/user.dart';
import 'users_notifier.dart';

class DanbooruUserDetails extends Equatable {
  const DanbooruUserDetails({
    required this.user,
    required this.previousNames,
  });

  final DanbooruUser user;
  final List<String> previousNames;

  @override
  List<Object?> get props => [user, previousNames];
}

String _currentUserIdKey(BooruConfigAuth config) =>
    '_current_uid_${Uri.encodeComponent(config.url)}_${config.login}';

/// Explicit recovery only. Refreshing a failed cold profile also invalidates
/// its dependent identity. A failed /users read keeps the successful UID.
final danbooruRetryCurrentUserProvider =
    Provider.family<Future<UserSelf?> Function(), BooruConfigAuth>((
      ref,
      config,
    ) {
      return () {
        final identity = danbooruCurrentUserProvider(config);
        // A proof-only read can have failed before identity was ever watched.
        // Replace that settled failure before starting a cold identity read.
        final state = ref.exists(identity) ? ref.read(identity) : null;
        if (state == null ||
            (!state.isLoading &&
                (state.hasError ||
                    state.valueOrNull?.matchesLogin(config.login) != true))) {
          retryFailedDanbooruProfile(
            ref,
            config,
            hasCachedIdentity: () {
              final cached = ref
                  .read(persistentCacheStoreProvider)
                  .get(_currentUserIdKey(config));
              return (int.tryParse(cached ?? '') ?? 0) > 0;
            },
          );
          if (!ref.read(identity).isLoading) ref.invalidate(identity);
        }
        return ref.read(identity.future);
      };
    });

final danbooruCurrentUserProvider =
    FutureProvider.family<UserSelf?, BooruConfigAuth>((ref, config) async {
      final loginDetails = ref.watch(danbooruLoginDetailsProvider(config));
      if (!loginDetails.hasLogin()) return null;

      // First, we try to get the user id from the cache
      final miscData = ref.watch(persistentCacheStoreProvider);
      final key = _currentUserIdKey(config);
      final cached = miscData.get(key);
      var id = cached != null ? int.tryParse(cached) : null;

      // If the cached id is null, we need to fetch it from the api
      if (id == null || id <= 0) {
        final user = await ref.watch(
          danbooruUserProfileProvider(config).future,
        );

        id = user?.id;

        // If the id is not null, we cache it
        if (id != null) {
          await miscData.put(key, id.toString());
        }
      }

      // If the id is still null, we can't do anything else here
      if (id == null) return null;

      return ref.watch(danbooruUserRepoProvider(config)).getUserSelfById(id);
    });

final danbooruUserPreviousNamesProvider = FutureProvider.autoDispose
    .family<List<String>, (BooruConfigAuth, int)>((ref, params) async {
      ref.cacheFor(const Duration(minutes: 10));

      final (config, userId) = params;
      final client = ref.watch(danbooruClientProvider(config));
      final requests = await client.getUserNameChangeRequests(userId: userId);

      return requests.map((e) => e.originalName).nonNulls.toList();
    });

final danbooruUserDetailsProvider = FutureProvider.autoDispose
    .family<DanbooruUserDetails, (BooruConfigAuth, int)>((
      ref,
      params,
    ) async {
      final (config, userId) = params;

      final results = await Future.wait([
        ref.watch(danbooruUserProvider(userId).future),
        ref.watch(danbooruUserPreviousNamesProvider((config, userId)).future),
      ]);

      final user = results[0] as DanbooruUser;
      final previousNames = results[1] as List<String>;

      return DanbooruUserDetails(
        user: user,
        previousNames: previousNames,
      );
    });
