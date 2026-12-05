import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../boorus/booru/types.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../http/client/coordination.dart';
import '../post/providers.dart';
import '../post/types.dart';
import 'boorusama_post_link.dart';

/// Fetch through the recipient's profile, not an HTTP client built from the URI.
final linkedPostProvider = FutureProvider.autoDispose
    .family<Post?, (BoorusamaPostLink, BooruConfig)>((ref, request) async {
      final (link, config) = request;
      if (link.matchingProfiles([config]).isEmpty) return null;
      final cancellation = config.auth.booruType == BooruType.rule34video
          ? CancelToken()
          : null;
      if (cancellation != null) {
        final savedProfile = booruConfigProvider.select(
          (profiles) => profiles.contains(config),
        );
        if (!ref.read(savedProfile)) return null;
        ref.listen(savedProfile, (_, saved) {
          if (!saved) cancellation.cancel();
        });
        ref.onDispose(cancellation.cancel);
      }
      final fetch = ref
          .watch(originAwarePostRepoProvider(config))
          .getPost(link.postId)
          .run;
      final result = cancellation == null
          ? await fetch()
          : await runWithApiRequestContext(
              ApiRequestContext(
                requestClass: ApiRequestClass.userInitiated,
                cancelToken: cancellation,
              ),
              fetch,
            );
      if (cancellation?.isCancelled ?? false) return null;
      return result.fold(
        (error) => throw error,
        (post) => post != null && link.matches(post) ? post : null,
      );
    });
