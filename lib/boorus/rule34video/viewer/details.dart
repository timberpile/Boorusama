import 'dart:convert';

import 'package:booru_clients/rule34video.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../core/configs/config/providers.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/content/content_media_access.dart';
import '../../../core/posts/details/types.dart';
import '../../../core/posts/details_parts/widgets.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/search/search/routes.dart';
import '../../../core/search/selected_tags/types.dart';
import '../../../core/tags/categories/types.dart';
import '../../../core/tags/tag/types.dart';
import '../../../core/widgets/date_tooltip.dart';
import '../../../core/widgets/time_pulse.dart';
import '../account/collections_page.dart';
import '../account/member_avatars.dart';
import '../account/member_page.dart';
import '../search/query.dart';
import '../posts.dart';
import 'providers.dart';
import 'related.dart';

class Rule34VideoTagsTile extends ConsumerWidget {
  const Rule34VideoTagsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);
    final config = ref.watchConfig;
    final request = watchRule34VideoViewerRequest(ref, post, config);
    final detail = request == null
        ? null
        : ref.watch(
            rule34VideoViewerProvider(request)
                .select((state) => state.presentation),
          );
    final tags = detail?.groupedTags ?? const [];
    if (tags.isEmpty) {
      return SliverToBoxAdapter(
        child: BasicTagsTile(
          auth: config.auth,
          post: post,
          tags: detail?.tags ?? post.tags,
        ),
      );
    }

    final images = <String, Uri>{};
    TagGroupItem? group(
      Rule34VideoTermKind kind,
      String label,
      TagCategory category,
    ) {
      final items = <Tag>[];
      for (final tag in tags) {
        if (tag.kind != kind) continue;
        final name = tag.id == null
            ? jsonEncode(tag.name)
            : '${kind.name}:#${tag.id}=${jsonEncode(tag.name)}';
        if (tag.image case final image?) images[name] = image;
        items.add(Tag.noCount(name: name, label: tag.name, category: category));
      }
      return items.isEmpty
          ? null
          : TagGroupItem(
              category: category.id,
              groupName: label,
              tags: items,
              order: category.order ?? 0,
            );
    }

    final text = context.t.post.detail;
    return SliverToBoxAdapter(
      child: TagsTile(
        post: post,
        auth: config.auth,
        tags: [
          ?group(
            Rule34VideoTermKind.tag,
            text.widgets.tags,
            TagCategory.general(),
          ),
          ?group(
            Rule34VideoTermKind.character,
            text.tag_group_characters,
            TagCategory.character(),
          ),
          ?group(
            Rule34VideoTermKind.category,
            text.tag_group_categories,
            TagCategory.copyright(),
          ),
          ?group(
            Rule34VideoTermKind.artist,
            text.tag_group_artists,
            TagCategory.artist(),
          ),
        ],
        tagLeadingBuilder: (tag) => switch (images[tag.name]) {
          final image? => ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox.square(
              dimension: 24,
              child: Rule34VideoCollectionImage(
                image,
                fallback: const SizedBox.shrink(),
              ),
            ),
          ),
          null => null,
        },
        blacklistValue: (tag) =>
            normalizeRule34VideoTag(tag.label ?? tag.rawName),
        onTagTap: (tag) => goToSearchPage(
          ref,
          config: config,
          tags: SearchTagSet.fromList([tag.name]),
        ),
      ),
    );
  }
}

class Rule34VideoInfo extends ConsumerWidget {
  const Rule34VideoInfo({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);
    final config = ref.watchConfig;
    final detail = _watchPresentation(ref, post, config);
    final listingTitle = switch (post.booruData) {
      Rule34VideoPostData(:final title) => title,
      _ => '',
    };
    final detailTitle = detail?.item.title.trim() ?? '';
    final title = detailTitle.isEmpty ? listingTitle : detailTitle;
    final artist = detail?.groupedTags.firstWhereOrNull(
      (tag) => tag.kind == Rule34VideoTermKind.artist,
    );
    final date = detail?.metadata.uploadedAt;
    if (title.isEmpty && artist == null && date == null) {
      return const SliverToBoxAdapter();
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title.isNotEmpty)
              Text(
                title,
                style: Kurumi.themeOf(context).textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            if (artist != null || date != null) ...[
              if (title.isNotEmpty) const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (artist != null)
                    TagChip(
                      text: artist.name,
                      auth: config.auth,
                      category: TagCategory.artist().name,
                      showPostCount: false,
                      maxWidth: 210,
                      onTap: () => goToSearchPage(
                        ref,
                        config: config,
                        tags: SearchTagSet.fromList([_artistToken(artist)]),
                      ),
                    ),
                  if (date != null)
                    DateTooltip(
                      date: date,
                      child: TimePulse(
                        initial: date,
                        updateInterval: const Duration(minutes: 1),
                        builder: (context, _) => Text(
                          date.fuzzify(locale: Localizations.localeOf(context)),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Rule34VideoViewerPresentation? _watchPresentation(
  WidgetRef ref,
  Post post,
  BooruConfig config,
) {
  final request = watchRule34VideoViewerRequest(ref, post, config);
  return request == null
      ? null
      : ref.watch(
          rule34VideoViewerProvider(request)
              .select((state) => state.presentation),
        );
}

class Rule34VideoFileDetails extends ConsumerWidget {
  const Rule34VideoFileDetails({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfig;
    final post = InheritedPost.of<Post>(context);
    final metadata = _watchPresentation(ref, post, config)?.metadata;
    return DefaultInheritedFileDetailsSection<Post>(
      uploader: switch (metadata?.uploader) {
        final name? => UploaderFileDetailTile(
          uploaderName: name,
          onViewDetails: switch (metadata?.uploaderId) {
            final id? => () => openRule34VideoMember(context, config, id, name),
            _ => null,
          },
          onSearch: switch (metadata?.uploaderId) {
            final id? => () => openRule34VideoUploader(
              context,
              config,
              name,
              id,
            ),
            _ => null,
          },
        ),
        _ => null,
      },
    );
  }
}

String _artistToken(Rule34VideoDetailTag artist) => switch (artist.id) {
  final id? => rule34VideoEntityToken(artist.kind, id, name: artist.name),
  null => 'artist:${jsonEncode(artist.name)}',
};

class Rule34VideoStats extends ConsumerWidget {
  const Rule34VideoStats({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = InheritedPost.of<Post>(context);
    final request = watchRule34VideoViewerRequest(ref, post, ref.watchConfig);
    if (request == null) return const SliverToBoxAdapter();
    final metadata = ref.watch(
      rule34VideoViewerProvider(request)
          .select((state) => state.presentation?.metadata),
    );
    if (metadata == null) return const SliverToBoxAdapter();
    final text = context.t.post.detail;
    final theme = Kurumi.themeOf(context);
    final locale = Localizations.localeOf(context);
    final facts = [
      if (metadata.views case final views?)
        _VideoFact(
          value: NumberFormat.compact(locale: locale.toString()).format(views),
          label: text.views,
        ),
      if (metadata.likeRatio case final percent?)
        _VideoFact(
          value: NumberFormat.percentPattern(locale.toString()).format(
            percent / 100,
          ),
          label: text.liked,
        ),
    ];
    final description = metadata.description;
    final uploader = metadata.uploader;
    final hasAbout = description != null || uploader != null;
    if (facts.isEmpty && !hasAbout) {
      return const SliverToBoxAdapter();
    }
    return SliverToBoxAdapter(
      child: DetailsWidgetSeparator(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasAbout)
              Padding(
                padding: const EdgeInsets.all(4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text.about, style: theme.textTheme.titleSmall),
                    if (uploader != null) ...[
                      const SizedBox(height: 8),
                      _AboutUploader(
                        key: ValueKey((
                          metadata.uploaderId,
                          uploader,
                          ref.watchConfig.id,
                        )),
                        id: metadata.uploaderId,
                        image: metadata.uploaderAvatar,
                        name: uploader,
                      ),
                    ],
                    if (description != null) ...[
                      const SizedBox(height: 8),
                      Text(description),
                    ],
                  ],
                ),
              ),
            if (facts.isNotEmpty) Wrap(children: facts),
          ],
        ),
      ),
    );
  }
}

class _AboutUploader extends ConsumerWidget {
  const _AboutUploader({
    required this.id,
    required this.name,
    required this.image,
    super.key,
  });
  final Uri? image;
  final int? id;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfig;
    final member = id;
    final access =
        ref.watch(currentContentAccessKeyProvider) ??
        ref.watch(contentProfileAccessProvider(config.id))?.key;
    final current =
        access != null &&
        access.profileId == config.id &&
        ref.watch(contentAccessContextProvider(access))?.config?.auth ==
            config.auth;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Rule34VideoMemberAvatar(
        name: name,
        image: member == null || !current
            ? null
            : image ??
                  ref.watch(
                    rule34VideoAvatarIndexProvider(config.id)
                        .select((index) => index[member]),
                  ),
      ),
      title: Text(name),
      onTap: member == null
          ? null
          : () => openRule34VideoMember(context, config, member, name),
    );
  }
}

class _VideoFact extends StatelessWidget {
  const _VideoFact({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Kurumi.themeOf(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Text.rich(
        TextSpan(
          text: '$value ',
          style: TextStyle(fontWeight: FontWeight.bold, color: colors.primary),
          children: [
            TextSpan(
              text: label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: colors.hintColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
