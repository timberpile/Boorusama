// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:foundation/widgets.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

// Project imports:
import '../../../config_widgets/website_logo.dart';
import '../../../configs/config/providers.dart';
import '../../../images/booru_image.dart';
import '../../post/types.dart';
import '../../sources/types.dart';
import '_internal/preview_post_grid.dart';

class SliverRelatedPostsSection<T extends Post> extends ConsumerWidget {
  const SliverRelatedPostsSection({
    required this.posts,
    required this.imageUrl,
    required this.onTap,
    super.key,
    this.onViewAll,
    this.title,
    this.cardBuilder,
    this.previewHeight,
    this.preview,
    this.showWhenEmpty = false,
    this.compact = false,
  });

  final bool compact;
  final List<T> posts;
  final String Function(T) imageUrl;
  final void Function(int index) onTap;
  final void Function()? onViewAll;
  final String? title;
  final Widget Function(T post, VoidCallback onTap)? cardBuilder;
  final double? previewHeight;
  final Widget? preview;
  final bool showWhenEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (posts.isEmpty && (!showWhenEmpty || onViewAll == null)) {
      return const SliverSizedBox();
    }

    final listTile = ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      visualDensity: VisualDensity.compact,
      minVerticalPadding: 0,
      minTileHeight: compact ? 48 : null,
      trailing: onViewAll != null
          ? const Icon(
              Symbols.arrow_right_alt,
            )
          : null,
      title: Text(
        title ?? context.t.post.detail.related_posts,
        style: Kurumi.themeOf(context).textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
    );

    return SliverPadding(
      padding: compact
          ? const EdgeInsets.only(top: 4)
          : const EdgeInsets.symmetric(vertical: 8),
      sliver: SliverList(
        delegate: SliverChildListDelegate([
          Column(
            children: [
              Material(
                color: Colors.transparent,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: compact ? 4 : 8,
                  ),
                  child: onViewAll != null
                      ? InkWell(
                          onTap: onViewAll,
                          customBorder: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: listTile,
                        )
                      : listTile,
                ),
              ),
              if (posts.isNotEmpty)
                preview ??
                    PreviewPostList(
                      posts: posts,
                      imageUrl: imageUrl,
                      cardBuilder: cardBuilder,
                      height: previewHeight,
                      imageBuilder: (post) => Stack(
                        children: [
                          BooruImage(
                            config: ref.watchConfigAuth,
                            aspectRatio: 0.6,
                            imageUrl: imageUrl(post),
                            placeholderUrl: post.thumbnailImageUrl,
                            placeholderAspectRatio: 0.6,
                            fit: BoxFit.cover,
                            imageWidth: post.width,
                            imageHeight: post.height,
                            decodeAtLayoutSize: true,
                          ),
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                post.source.whenWeb(
                                  (source) => Container(
                                    padding: const EdgeInsets.all(4),
                                    margin: const EdgeInsets.all(1),
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: context
                                          .extendedColorScheme
                                          .surfaceContainerOverlay,
                                      borderRadius: const BorderRadius.all(
                                        Radius.circular(4),
                                      ),
                                    ),
                                    child: ConfigAwareWebsiteLogo(
                                      url: source.url,
                                    ),
                                  ),
                                  () => const SizedBox.shrink(),
                                ),
                                if (post.detailFacts.originalByteSize
                                    case final size?)
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    margin: const EdgeInsets.all(1),
                                    decoration: BoxDecoration(
                                      color: context
                                          .extendedColorScheme
                                          .surfaceContainerOverlay,
                                      borderRadius: const BorderRadius.all(
                                        Radius.circular(4),
                                      ),
                                    ),
                                    child: Text(
                                      Filesize.parse(size, round: 1),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: context
                                            .extendedColorScheme
                                            .onSurfaceContainerOverlay,
                                      ),
                                    ),
                                  ),
                                if ((
                                      post.detailFacts.originalWidth,
                                      post.detailFacts.originalHeight,
                                    )
                                    case (final width?, final height?))
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    margin: const EdgeInsets.all(1),
                                    decoration: BoxDecoration(
                                      color: context
                                          .extendedColorScheme
                                          .surfaceContainerOverlay,
                                      borderRadius: const BorderRadius.all(
                                        Radius.circular(4),
                                      ),
                                    ),
                                    child: Text(
                                      '${width.toInt()}x${height.toInt()}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: context
                                            .extendedColorScheme
                                            .onSurfaceContainerOverlay,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      onTap: onTap,
                    ),
            ],
          ),
        ]),
      ),
    );
  }
}
