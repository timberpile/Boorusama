import '../../../../../boorus/rule34video/rule34video_repository.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

import '../../../../../boorus/nhentai/galleries/followed_search.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../navigation/destination_activity.dart';
import '../../../../configs/config/types.dart';
import '../../../../images/booru_image.dart';
import '../providers/following_topic_config_provider.dart';
import '../providers/untracked_topic_preview_provider.dart';
import '../types/following_topic.dart';
import '../types/search_refresh.dart';

/// Displays saved previews or loads previews for the visible Topic.
/// Rule34Video can establish its tracking baseline through the shared refresh.
class FollowingTopicPreview extends ConsumerWidget {
  const FollowingTopicPreview({
    required this.topic,
    required this.auth,
    this.fallback,
    super.key,
  });

  final FollowingTopic topic;
  final BooruConfigAuth auth;
  final Widget? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Feed members supply their own snapshot-backed, cache-only preview.
    // Preserve that surface without starting a separate search or image load.
    if (fallback case final preview?) return preview;
    final resolved = ref.watch(followingTopicConfigProvider(topic.id));
    final owner = resolved?.auth == auth ? resolved : null;
    if (auth.booruType == BooruType.rule34video &&
        (owner == null || !rule34VideoAllowsExplicit(owner.search.filter))) {
      return const SizedBox.shrink();
    }
    if (auth.booruType == BooruType.nhentai) {
      if (owner == null ||
          !NavigationActivity.of(context) ||
          !(ModalRoute.isCurrentOf(context) ?? true)) {
        return const SizedBox.shrink();
      }
      final access = ref.watch(nhentaiTopicCoverAccessProvider(owner));
      if (access == null) return const SizedBox.shrink();
      final covers = ref.watch(
        nhentaiTopicCoversProvider((
          access,
          topic.query,
          topic.lastSuccessfulCheckAt,
        )),
      );
      return _images(covers.valueOrNull ?? const []);
    }
    final key = owner == null
        ? null
        : ref.watch(untrackedTopicPreviewKeyProvider((topic, owner)));
    final stored = topic.previews
        .map((preview) => preview.thumbnailUrl)
        .toList();
    if (key == null ||
        (key.baselineTopicId != null &&
            (!NavigationActivity.of(context) ||
                !(ModalRoute.isCurrentOf(context) ?? true)))) {
      return _images(stored);
    }

    final public = key.config.anonymousReadScope != null;
    final previews = ref.watch(untrackedTopicPreviewProvider(key));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        previews.when(
          data: _images,
          loading: () => _images(public ? const [] : stored),
          error: (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _images(public ? const [] : stored),
              // Separate from the existing unsupported-tracking notice.
              Row(
                children: [
                  const Icon(Icons.broken_image_outlined, size: 16),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      context.t.following_topics.preview_error,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        // A locally followed Topic need not have attempted tracking yet.
        // Do not duplicate the card's persisted unsupported notice.
        if (!public &&
            key.baselineTopicId == null &&
            topic.lastErrorKind != SearchRefreshErrorKind.unsupported)
          Text(
            context.t.following_topics.error_unsupported,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }

  Widget _images(List<String> urls) {
    if (urls.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 4),
      child: Row(
        children: [
          for (final url in urls.take(4))
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(1),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: BooruImage(
                    imageUrl: url,
                    config: auth,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          for (var i = urls.length; i < 4; i++) const Spacer(),
        ],
      ),
    );
  }
}
