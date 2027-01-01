// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../booru/types.dart';
import '../../../content/groups/group_capability.dart';
import '../../../posts/favorites/src/types/native_favorite_selection.dart';
import 'booru_builder.dart';
import 'booru_engine.dart';
import 'booru_favorites.dart';
import 'booru_repository.dart';

class BooruComponents {
  const BooruComponents({
    required this.parser,
    required this.createBuilder,
    required this.createRepository,
    required this.favorites,
    this.createGroupCapability,
    this.favoriteSelection,
  });

  final BooruParser parser;
  final BooruBuilder Function() createBuilder;
  final BooruRepository Function(Ref ref) createRepository;
  final BooruFavoritesRegistration favorites;
  final NativeFavoriteSelectionAdapter? favoriteSelection;
  final BooruGroupCapability Function(Ref ref)? createGroupCapability;
}

class BooruRegistry {
  final Map<BooruType, BooruComponents> _components = {};

  Iterable<BooruType> get types => _components.keys;

  BooruFavoritesRegistration? getFavorites(BooruType type) =>
      _components[type]?.favorites;

  NativeFavoriteSelectionAdapter? getFavoriteSelection(BooruType type) =>
      _components[type]?.favoriteSelection;

  void register(BooruType booruType, BooruComponents components) {
    _components[booruType] = components;
  }

  BooruParser? getParser(BooruType booruType) {
    return _components[booruType]?.parser;
  }

  BooruEngine createEngine(Booru booru, Ref ref) {
    final type = booru.type;
    final components = _components[type];

    if (components == null) {
      throw Exception('No components registered for booru type: ${booru.type}');
    }

    return BooruEngine(
      booru: booru,
      builder: components.createBuilder(),
      repository: components.createRepository(ref),
      groupCapability: components.createGroupCapability?.call(ref),
    );
  }

  Booru parseFromConfig(String name) {
    final type = _findBooruType(name);

    if (type == BooruType.unknown) {
      throw Exception('Unknown booru: $name');
    }

    final components = _components[type];
    if (components == null) {
      throw Exception('No components registered for booru type: $type');
    }

    return components.parser.parse();
  }

  BooruType _findBooruType(String name) {
    for (final entry in _components.entries) {
      if (entry.key.yamlName == name) {
        return entry.key;
      }
    }
    return BooruType.unknown;
  }
}
