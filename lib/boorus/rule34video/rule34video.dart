import '../../core/boorus/booru/types.dart';
import '../../core/boorus/engine/types.dart';
import 'rule34video_builder.dart';
import 'rule34video_repository.dart';

import 'account/selection.dart';

BooruComponents createRule34video() => BooruComponents(
  favorites: BooruFavoritesRegistration(
    engine: _favorites,
    sites: {
      'rule34video.com': _favorites,
    },
  ),
  favoriteSelection: rule34VideoFavoriteSelection,
  parser: DefaultBooruParser(config: BooruYamlConfigs.rule34video),
  createBuilder: Rule34VideoBuilder.new,
  createRepository: (ref) => Rule34VideoRepository(ref: ref),
);

final _favorites = BooruFavoritesCapability.accountOnly(
  gate: FavoritesAccountGate.rule34VideoSession,
  actions: const FavoritesFeature.supported(FavoritesActionAdapter.engine),
  syncReason: 'Issue #216 owns the saved-session adapter. The Favorites UI can omit all items under content policy.',
);
