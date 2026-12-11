// Package imports:
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../boorus/danbooru/constants.dart';
import '../../../boorus/booru/types.dart';
import '../../../boorus/engine/providers.dart';
import '../../../configs/config/types.dart';
import '../../post/providers.dart';
import 'post_count_repository.dart';

final postCountProvider = FutureProvider.autoDispose
    .family<int?, (BooruConfigSearch, String)>((ref, params) {
      final (config, tags) = params;
      return _countPosts(ref, config, tags.split(' '));
    });

/// A cacheable endpoint estimate scoped to the Search query and grid refresh.
final searchPostCountEstimateProvider = FutureProvider.autoDispose
    .family<int?, (BooruConfigSearch, IList<String>, Object)>((ref, params) {
      final (config, tags, _) = params;
      return _countPosts(ref, config, tags.unlockView, searchEstimate: true);
    });

Future<int?> _countPosts(
  Ref ref,
  BooruConfigSearch config,
  List<String> tags, {
  bool searchEstimate = false,
}) async {
  final fetcher = ref.watch(postCountRepoProvider(config));
  if (fetcher == null) return null;

  final tagComposer = ref.watch(postRepoProvider(config)).tagComposer;
  final composed = tagComposer.compose(tags);
  // The Danbooru listing already asks for an exact parent count.
  if (searchEstimate &&
      config.booruType == BooruType.danbooru &&
      composed.any(danbooruParentSearchTerm.hasMatch)) {
    return null;
  }
  return fetcher.count(composed);
}

final cachedPostCountProvider =
    FutureProvider.family<int?, (BooruConfigSearch, String)>(
      (ref, params) => ref.watch(postCountProvider(params).future),
    );

final emptyPostCountRepoProvider = Provider<PostCountRepository>(
  (ref) => const EmptyPostCountRepository(),
);

final postCountRepoProvider =
    Provider.family<PostCountRepository?, BooruConfigSearch>(
      (ref, config) {
        final repo = ref
            .watch(booruEngineRegistryProvider)
            .getRepository(config.booruType);
        return repo?.postCount(config);
      },
    );
