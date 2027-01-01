import 'package:boorusama/boorus/registry.dart';
import 'package:boorusama/core/boorus/booru/src/loaders.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/providers.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/bookmarks/server_favorites.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/posts/favorites/src/data/providers.dart';
import 'package:boorusama/core/posts/favorites/src/data/repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('actual registered engines and catalog sites declare Favorites', () {
    final registry = createBooruRegistry();
    final db = loadBoorus(registry);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final engines = container.read(
      booruInitEngineProvider((db: db, registry: registry)),
    );

    expect(registry.types, unorderedEquals(db.boorus.keys));
    for (final type in registry.types) {
      final engine = engines.getEngine(type)!;
      final registration = registry.getFavorites(type)!;
      _expectDecision(registration.engine, type.name);
      final hasPage = engine.builder.favoritesPageBuilder != null;
      for (final site in engine.booru.config.sites) {
        final url = site.url.trim();
        final uri = Uri.parse(url);
        final decision = registration.sites[uri.host];
        expect(decision, isNotNull, reason: '$type $url');
        expect(registration.forUrl(url), same(decision));
        _expectDecision(decision!, '$type $url');
        if (decision.read.adapter != null) {
          expect(hasPage, isTrue, reason: '$type $url');
        }
        final auth = _auth(type, url);
        expect(
          container.read(booruFavoritesCapabilityProvider(auth)),
          same(decision),
        );
        expect(
          container.read(serverFavoriteAvailabilityProvider(auth)),
          decision.sync.adapter == null
              ? ServerFavoriteProblem.unsupported
              : null,
          reason: '$type $url',
        );
      }
      // Instantiating builders must not require constructing their HTTP clients.
      if (registration.engine.read.adapter != null) {
        expect(hasPage, isTrue, reason: type.name);
      }
    }
  });

  test('host-specific qualification rejects inherited Favorites support', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    for (final (type, url) in [
      (BooruType.gelbooruV2, 'https://unverified.invalid'),
      (BooruType.gelbooruV2, 'https://hypnohub.net'),
      (BooruType.gelbooruV2, 'https://rule34.xxx.invalid'),
      (BooruType.gelbooruV2, 'https://rule34.xxx:8443'),
      (BooruType.gelbooruV2, 'http://rule34.xxx'),
      (BooruType.gelbooruV2, 'https://name@rule34.xxx'),
      (BooruType.danbooru, 'https://aibooru.online'),
      (BooruType.moebooru, 'https://konachan.com.invalid'),
      (BooruType.nhentai, 'https://nhentai.net/other'),
    ]) {
      final auth = _auth(type, url);
      final capability = container.read(booruFavoritesCapabilityProvider(auth));
      expect(capability.read.support, FavoritesSupport.unverified, reason: url);
      expect(capability.actions.adapter, isNull, reason: url);
      expect(capability.projectsPostActions, isFalse, reason: url);
      expect(
        container.read(serverFavoriteAvailabilityProvider(auth)),
        ServerFavoriteProblem.unsupported,
        reason: url,
      );
    }
  });

  test(
    'native identities and host-specific action exceptions are retained',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      BooruFavoritesCapability capability(BooruType type, String url) =>
          container.read(booruFavoritesCapabilityProvider(_auth(type, url)));

      final gallery = capability(BooruType.nhentai, 'https://nhentai.net/');
      expect(gallery.identity, FavoritesIdentity.gallery);
      expect(gallery.read.adapter, FavoritesAccountGate.nhentaiAccount);
      expect(gallery.sync.support, FavoritesSupport.unverified);
      final video = capability(
        BooruType.rule34video,
        'https://rule34video.com/',
      );
      expect(video.identity, FavoritesIdentity.post);
      expect(video.read.adapter, FavoritesAccountGate.rule34VideoSession);
      expect(video.sync.support, FavoritesSupport.unverified);
      final work = capability(BooruType.pixiv, 'https://pixiv.net/');
      expect(work.identity, FavoritesIdentity.work);
      expect(work.sync.adapter, FavoritesSyncAdapter.pixivWorks);
      expect(work.completeness, FavoritesSnapshotCompleteness.unverified);

      final idol = capability(BooruType.sankaku, 'https://idolcomplex.com/');
      expect(idol.read.adapter, FavoritesAccountGate.sankakuLogin);
      expect(idol.actions.support, FavoritesSupport.unsupported);
    },
  );

  test(
    'an unverified host never reaches the shared action or fetch adapter',
    () {
      final container = ProviderContainer(
        overrides: [
          booruEngineRegistryProvider.overrideWith(
            (_) => throw StateError('Unexpected engine repository access'),
          ),
        ],
      );
      addTearDown(container.dispose);
      final config = BooruConfig.fromJson({
        ...BooruConfig.empty.toJson(),
        'id': '00000000-0000-4000-8000-000000000217',
        'booruId': BooruType.gelbooruV2.id,
        'booruIdHint': BooruType.gelbooruV2.id,
        'url': 'https://unverified.invalid',
        'login': '42',
        'apiKey': 'fixture-key',
      });
      expect(
        container.read(favoriteRepoProvider(config.auth)),
        isA<EmptyFavoriteRepository>(),
      );
      expect(
        () => container.read(serverFavoriteSourceProvider(config)),
        throwsA(
          isA<ServerFavoriteException>().having(
            (e) => e.problem,
            'problem',
            ServerFavoriteProblem.unsupported,
          ),
        ),
      );
    },
  );
}

BooruConfigAuth _auth(BooruType type, String url) => BooruConfigAuth(
  booruId: type.id,
  booruIdHint: type.id,
  url: url,
  login: '42',
  apiKey: 'fixture-key',
  passHash: type == BooruType.pixiv ? '{"userId":"42"}' : null,
  proxySettings: null,
  networkSettings: null,
);

void _expectDecision(BooruFavoritesCapability capability, String name) {
  for (final feature in [
    capability.read,
    capability.actions,
    capability.sync,
  ]) {
    if (feature.support == FavoritesSupport.supported) {
      expect(feature.adapter, isNotNull, reason: name);
    } else {
      expect(feature.reason, isNotEmpty, reason: name);
    }
  }
  expect(capability.completenessReason, isNotEmpty, reason: name);
  expect(
    capability.completeness,
    capability.sync.adapter == null
        ? FavoritesSnapshotCompleteness.unavailable
        : isNot(FavoritesSnapshotCompleteness.unavailable),
    reason: name,
  );
}
