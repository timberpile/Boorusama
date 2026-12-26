// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../foundation/riverpod/riverpod.dart';
import 'detail_strip.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../settings/providers.dart';
import '../../../post/providers.dart';
import '../../../post/types.dart';
import '../types/media_url_resolver.dart';
import '../types/post_filter_query.dart';

final singlePostDetailsProvider = FutureProvider.autoDispose
    .family<Post?, (PostId, BooruConfig)>((ref, params) async {
      final (id, config) = params;

      final postRepo = OriginAwarePostRepository.fromConfig(
        delegate: ref.watch(postRepoProvider(config.search)),
        config: config,
      );

      final result = await postRepo.getPost(id).run();

      return result.getOrElse((_) => null);
    });

final detailsPostsProvider = FutureProvider.autoDispose
    .family<
      List<Post>,
      (BooruConfigFilter, BooruConfig, String?, PostFilterQuery)
    >((ref, params) async {
      ref.cacheFor(const Duration(seconds: 30));

      final (filter, config, tag, query) = params;

      final posts = await detailStripPosts(
        ref,
        filter,
        config,
        tag,
        raw: true,
        softLimit: null,
      );

      return posts.where(query.shouldInclude).toList();
    });

final mediaUrlResolverProvider =
    Provider.family<MediaUrlResolver, BooruConfigAuth>(
      (ref, config) {
        final resolverProvider =
            ref
                .watch(booruRepoProvider(config))
                ?.mediaUrlResolverProvider(config) ??
            defaultMediaUrlResolverProvider(config);

        // The consumer owns reactive settings, not the engine registry's Ref.
        return ref.watch(resolverProvider);
      },
    );

final defaultMediaUrlResolverProvider =
    Provider.family<MediaUrlResolver, BooruConfigAuth>(
      (ref, config) => DefaultMediaUrlResolver(
        postQuality: ref.watch(
          postQualityProvider(config),
        ),
      ),
    );

final sampleMediaUrlResolverProvider =
    Provider.family<MediaUrlResolver, BooruConfigAuth>(
      (ref, config) => SampleMediaUrlResolver(
        postQuality: ref.watch(postQualityProvider(config)),
      ),
    );
