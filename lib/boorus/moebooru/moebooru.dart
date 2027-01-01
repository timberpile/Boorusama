// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../core/boorus/booru/providers.dart';
import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'moebooru_builder.dart';
import 'moebooru_repository.dart';

BooruComponents createMoebooru() => BooruComponents(
  favorites: _favoritesRegistration,
  parser: MoebooruParser(),
  createBuilder: MoebooruBuilder.new,
  createRepository: (ref) => MoebooruRepository(ref: ref),
);

final moebooruProvider = Provider<Moebooru>((ref) {
  final booruDb = ref.watch(booruDbProvider);
  final booru = booruDb.getBooru(BooruType.moebooru) as Moebooru?;

  if (booru == null) {
    throw Exception('Booru not found for type: ${BooruType.moebooru}');
  }

  return booru;
});

typedef MoebooruSite = ({
  String url,
  String? postRequestUrl,
  String salt,
  String? version,
  NetworkProtocol? overrideProtocol,
});

final class Moebooru extends Booru {
  const Moebooru({
    required super.config,
    required List<MoebooruSite> sites,
  }) : _sites = sites;

  final List<MoebooruSite> _sites;

  String? getSalt(String url) =>
      _sites.firstWhereOrNull((e) => url.contains(e.url))?.salt;

  String? getVersion(String url) =>
      _sites.firstWhereOrNull((e) => url.contains(e.url))?.version;

  String? getPostRequestUrl(String url) =>
      _sites.firstWhereOrNull((e) => url.contains(e.url))?.postRequestUrl;

  bool supportsFavorite(String url) =>
      _favoritesRegistration.forUrl(url).actions.adapter != null;

  @override
  NetworkProtocol? getSiteProtocol(String url) =>
      _sites.firstWhereOrNull((e) => url.contains(e.url))?.overrideProtocol ??
      super.getSiteProtocol(url);
}

class MoebooruParser extends BooruParser {
  @override
  Booru parse() {
    const config = BooruYamlConfigs.moebooru;
    final sites = <MoebooruSite>[];

    for (final siteConfig in config.sites) {
      final url = siteConfig.url;
      final salt = siteConfig.metadata['salt'] as String;
      final version = siteConfig.metadata['version'] as String?;
      final postRequestUrl = siteConfig.metadata['post-request-url'] as String?;
      final overrideProtocol = siteConfig.metadata['protocol'];

      sites.add(
        (
          url: url,
          salt: salt,
          postRequestUrl: postRequestUrl,
          version: version,
          overrideProtocol: overrideProtocol != null
              ? parseProtocol(overrideProtocol)
              : null,
        ),
      );
    }

    return Moebooru(
      config: config,
      sites: sites,
    );
  }
}

final _favorites = BooruFavoritesCapability.additivePosts(
  adapter: FavoritesSyncAdapter.moebooruPosts,
  completenessReason:
      'Vote search does not prove exhaustion of authenticated Favorites.',
  actionAdapter: FavoritesActionAdapter.engine,
);

final _favoritesRegistration = BooruFavoritesRegistration(
  engine: _favorites,
  sites: {
    for (final site in BooruYamlConfigs.moebooru.sites)
      if (site.metadata['favorite-support'] case final bool supported)
        Uri.parse(site.url).host: supported
            ? _favorites
            : BooruFavoritesCapability.unsupported(
                'The site catalog explicitly disables Favorites.',
              ),
    if (BooruYamlConfigs.moebooru.sites.any(
      (site) =>
          site.metadata['post-request-url'] == 'https://www.sakugabooru.com/' &&
          site.metadata['favorite-support'] == true,
    ))
      'www.sakugabooru.com': _favorites,
  },
);
