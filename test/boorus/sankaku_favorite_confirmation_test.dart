import 'package:booru_clients/sankaku.dart';
import 'package:boorusama/boorus/sankaku/client_provider.dart';
import 'package:boorusama/boorus/sankaku/favorites/providers.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/core/posts/favorites/types.dart';
import 'package:boorusama/foundation/loggers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Sankaku reports negative acknowledgements and retries the same action',
    () async {
      final auth = BooruConfig.defaultConfig(
        booruType: BooruType.sankaku,
        url: 'https://chan.sankakucomplex.com/',
        customDownloadFileNameFormat: null,
      ).copyWith(login: 'fixture-user', apiKey: 'fixture-key').auth;
      final client = _Client();
      final container = ProviderContainer(
        overrides: [
          loggerProvider.overrideWithValue(AppLogger()),
          sankakuClientProvider(auth).overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(sankakuCanFavoriteProvider(auth)), isTrue);
      final state = sankakuFavoritesProvider(auth);
      final notifier = container.read(state.notifier);
      const id = StringId('fixture');
      await expectLater(
        notifier.add(id),
        throwsA(FavoriteActionFailure.unconfirmed),
      );
      expect(client.calls, ['add']);
      expect(container.read(state)[id], isNull);
      client.confirm = true;
      await notifier.add(id);
      expect(client.calls, ['add', 'add']);
      expect(container.read(state)[id], isTrue);
      client.confirm = false;
      await expectLater(
        notifier.remove(id),
        throwsA(FavoriteActionFailure.unconfirmed),
      );
      expect(container.read(state)[id], isTrue);
      expect(client.calls, ['add', 'add', 'remove']);
      client.confirm = true;
      await notifier.remove(id);
      expect(container.read(state)[id], isFalse);
      expect(client.calls, ['add', 'add', 'remove', 'remove']);
    },
  );
}

class _Client extends Fake implements SankakuClient {
  var confirm = false;
  final calls = <String>[];

  @override
  Future<bool> addToFavorites({required SankakuId postId}) {
    calls.add('add');
    return Future.value(confirm);
  }

  @override
  Future<bool> removeFromFavorites({required SankakuId postId}) {
    calls.add('remove');
    return Future.value(confirm);
  }
}
