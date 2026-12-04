import '../../../../../foundation/utils/duration_utils.dart';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../foundation/clipboard.dart';
import '../../../../../foundation/display/media_query_utils.dart';
import '../../../../configs/config/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../content/content_media_access.dart';
import '../../../details/types.dart';
import '../../../post/src/data/original_media_size.dart';
import '../../../post/types.dart';
import '../../../rating/types.dart';
import '../_internal/details_widget_frame.dart';
import 'file_detail_tile.dart';

class FileDetailsSection extends StatelessWidget {
  const FileDetailsSection({
    required this.post,
    required this.rating,
    super.key,
    this.uploader,
    this.customDetails,
    this.dateLabel,
    this.initialExpanded = false,
  });

  final Post post;
  final Rating rating;
  final Widget? uploader;
  final List<Widget>? customDetails;
  final String? dateLabel;
  final bool initialExpanded;

  @override
  Widget build(BuildContext context) {
    final apiSize = post.detailFacts.originalByteSize;
    if (apiSize != null ||
        !post.hasOriginalMedia ||
        post.origin.sourceHost.isEmpty ||
        post.detailFacts.originalFormat == null ||
        InheritedPost.maybeOf<Post>(context) != post) {
      return _frame(context, apiSize);
    }
    return Consumer(
      builder: (context, ref, _) {
        final config = ref.watchConfig;
        final access = watchContentMediaAccess(ref, config.auth, post: post);
        final target = access.allowed
            ? OriginalMediaTarget.fromPost(
                post,
                config.auth,
                profileId: access.key?.profileId ?? config.id,
              )
            : null;
        final size = target == null
            ? null
            : ref.watch(
                    originalMediaSizesProvider.select(
                      (sizes) => sizes[target.key],
                    ),
                  ) ??
                  (target.sharedCache
                      ? ref
                            .watch(cachedOriginalMediaSizeProvider(target))
                            .valueOrNull
                      : null);
        return _frame(context, size);
      },
    );
  }

  Widget _frame(BuildContext context, int? size) {
    return DetailsWidgetSeparator(
      child: Theme(
        data: Kurumi.themeOf(context).copyWith(
          listTileTheme: Kurumi.themeOf(context).listTileTheme.copyWith(
            visualDensity: VisualDensity.compact,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
            ),
          ),
          dividerColor: Colors.transparent,
        ),
        child: RemoveLeftPaddingOnLargeScreen(
          child: _buildTile(size),
        ),
      ),
    );
  }

  Widget _buildTile(int? size) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final facts = post.detailFacts;
        final width = facts.originalWidth;
        final height = facts.originalHeight;
        final format = facts.originalFormat;
        final siteId = switch (post.sitePostId?.trim()) {
          null || '' || '0' => null,
          final value => value,
        };
        final summary = [
          if (width != null && height != null)
            '${width.toInt()}x${height.toInt()}',
          if (format != null) format.toUpperCase(),
          if (size != null) Filesize.parse(size, round: 1),
          if (rating != Rating.unknown)
            rating.name.getFirstCharacter().toUpperCase(),
        ].join(' • ');

        final children = [
          if (siteId != null)
            FileDetailTile(
              title: 'ID',
              valueLabel: siteId,
              valueTrailing: FileDetailsInWell(
                borderRadius: BorderRadius.circular(4),
                child: Transform.scale(
                  scale: 0.8,
                  child: const FaIcon(
                    FontAwesomeIcons.copy,
                    size: 20,
                  ),
                ),
                onTap: () {
                  AppClipboard.copyWithDefaultToast(
                    context,
                    siteId,
                  );
                },
              ),
            ),
          if (rating != Rating.unknown)
            FileDetailTile(
              title: context.t.post.detail.rating,
              valueLabel: rating.name.pascalCase,
            ),
          if (size != null)
            FileDetailTile(
              title: context.t.post.detail.size,
              valueLabel: Filesize.parse(size, round: 1),
            ),
          if (width != null && height != null)
            FileDetailTile(
              title: context.t.post.detail.resolution,
              valueLabel: '${width.toInt()}x${height.toInt()}',
            ),
          if (format != null)
            FileDetailTile(
              title: context.t.post.detail.file_format,
              valueLabel: format,
            ),
          if (post.createdAt case final createdAt?)
            FileDetailTile(
              title: dateLabel ?? context.t.post.detail.upload_date,
              valueLabel: createdAt.fuzzify(
                locale: Localizations.localeOf(context),
              ),
            ),
          if (post.isVideo && post.duration > 0)
            FileDetailTile(
              title: context.t.post.detail.duration,
              valueLabel: formatReadableDuration(
                context,
                Duration(seconds: post.duration.toInt()),
              ),
            ),
          ?uploader,
          ...?customDetails,
        ];

        if (children.isEmpty) return const SizedBox.shrink();
        return ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          initiallyExpanded: initialExpanded,
          title: Text(
            context.t.post.detail.file_details,
          ),
          subtitle: summary.isEmpty
              ? null
              : Text(
                  summary,
                  style: TextStyle(
                    color: Kurumi.themeOf(context).colorScheme.hintColor,
                  ),
                ),
          children: constraints.maxWidth < 480
              ? children
              : [
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          children: children.sublist(
                            0,
                            (children.length / 2).ceil(),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: children.sublist(
                            (children.length / 2).ceil(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
        );
      },
    );
  }
}

class UploaderFileDetailTile extends StatelessWidget {
  const UploaderFileDetailTile({
    super.key,
    this.onViewDetails,
    this.onSearch,
    this.textStyle,
    required this.uploaderName,
  });

  final VoidCallback? onViewDetails;
  final VoidCallback? onSearch;
  final String uploaderName;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    if (uploaderName.trim().isEmpty) return const SizedBox.shrink();
    return FileDetailTile(
      title: context.t.post.detail.uploader,
      value: FileDetailsInWell(
        onTap: onViewDetails,
        child: Text(
          uploaderName.replaceAll('_', ' '),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: textStyle,
        ),
      ),
      valueTrailing: onSearch == null
          ? null
          : FileDetailsActionIconButton(onTap: onSearch),
    );
  }
}

class FileDetailsActionIconButton extends StatelessWidget {
  const FileDetailsActionIconButton({
    super.key,
    required this.onTap,
  });

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: FileDetailsInWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Transform.scale(
          scale: 0.8,
          child: const Icon(
            Icons.arrow_forward_ios,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class FileDetailsInWell extends StatelessWidget {
  const FileDetailsInWell({
    super.key,
    this.borderRadius,
    this.onTap,
    required this.child,
  });

  final BorderRadiusGeometry? borderRadius;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: borderRadius ?? const BorderRadius.all(Radius.circular(8)),
    );

    return Material(
      color: Colors.transparent,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: child,
      ),
    );
  }
}
