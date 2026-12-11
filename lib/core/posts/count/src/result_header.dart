// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../configs/config/providers.dart';
import '../../../search/options/media_filter_query.dart';
import '../../../search/options/media_search_controls.dart';
import '../../filter/src/widgets/media_filter_view.dart';
import '../../listing/providers.dart';
import '../../listing/widgets.dart';
import '../../post/types.dart';
import 'post_count_provider.dart';
import 'result_counter.dart';
import 'search_result_count.dart';

class ResultHeaderWithProvider extends ConsumerWidget {
  const ResultHeaderWithProvider({
    required this.selectedTagsString,
    required this.onRefresh,
    super.key,
    this.cache = false,
    this.fallback = const SizedBox.shrink(),
  });

  final bool cache;
  final String selectedTagsString;
  final Future<void> Function(bool maintainPage)? onRefresh;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watchConfigSearch;
    final params = (config, selectedTagsString);
    final fetcher = ref.watch(postCountRepoProvider(config));

    if (fetcher == null) return fallback;

    final provider = cache
        ? cachedPostCountProvider(params)
        : postCountProvider(params);

    return switch (ref.watch(provider)) {
      AsyncData(value: final count?) => ResultHeader(
        count: count,
        onRefresh: switch (onRefresh) {
          final f? => () => f(true),
          _ => null,
        },
      ),
      AsyncLoading() => const ResultHeader.loading(),
      _ => fallback,
    };
  }
}

class ResultHeaderFromController extends ConsumerWidget {
  const ResultHeaderFromController({
    required this.controller,
    required this.onRefresh,
    super.key,
    this.hasCount = false,
  });

  final bool hasCount;
  final PostGridController<Post> controller;
  final Future<void> Function(bool maintainPage)? onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!hasCount) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.count,
        controller.refreshingNotifier,
      ]),
      builder: (context, _) => switch (controller.count.value) {
        final count? => ResultHeader(
          count: count,
          onRefresh: switch (onRefresh) {
            final f? => () => f(true),
            _ => null,
          },
        ),
        null when controller.refreshing => const ResultHeader.loading(),
        null => const SizedBox.shrink(),
      },
    );
  }
}

class ResultHeader extends StatelessWidget {
  const ResultHeader({
    required this.count,
    super.key,
    this.onRefresh,
  }) : loading = false;

  const ResultHeader.loading({
    super.key,
  }) : count = 0,
       loading = true,
       onRefresh = null;

  final int count;
  final bool loading;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 4,
              ),
              child: ResultCounter(
                count: count,
                loading: loading,
                onRefresh: onRefresh,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Browse shows loaded posts until a wide inline search is applied.
class BrowseGridHeader<T extends Post> extends ConsumerWidget {
  const BrowseGridHeader({
    required this.selectedTags,
    required this.controller,
    required this.useCachedCount,
    this.appliedSearchTags = const [],
    super.key,
  });

  final ValueNotifier<String> selectedTags;
  final PostGridController<T> controller;
  final bool useCachedCount;
  final List<String> appliedSearchTags;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = MediaFilterScope.maybeOf(context);
    final controls = [
      if (media?.collectionControls ?? false) const MediaTimelineControls(),
    ];
    if (appliedSearchTags.isNotEmpty) {
      return PostGridConfigurationHeader<T>(
        controller: controller,
        additionalControls: controls,
        countPopup: SearchResultCount(
          controller: controller,
          requestTags: appliedSearchTags,
          inBrowse: true,
        ),
      );
    }
    final config = ref.watchConfigSearch;
    return LayoutBuilder(
      builder: (context, constraints) => ValueListenableBuilder(
        valueListenable: selectedTags,
        builder: (context, query, _) => Consumer(
          builder: (context, ref, _) {
            final localFilter = media?.localFilter.isActive ?? false;
            final result =
                useCachedCount &&
                    constraints.maxWidth >= 250 &&
                    !localFilter &&
                    ref.watch(postCountRepoProvider(config)) != null
                ? ref.watch(
                    cachedPostCountProvider((
                      config,
                      appendMediaFilterTerms(
                        query,
                        media?.nativeTerms ?? const [],
                      ),
                    )),
                  )
                : null;
            final providerTotal =
                result == null || result.isLoading || result.hasError
                ? null
                : result.asData?.value;
            return ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final ready =
                    controller.hasLoadedPage && !controller.replacingQuery;
                final loaded = ready ? controller.allItems.length : null;
                final total =
                    ready && !localFilter && !controller.hasLocalMediaFilter
                    ? providerTotal ?? controller.count.value
                    : null;
                final strings = context.t.posts.timeline_count;
                return PostGridConfigurationHeader<T>(
                  controller: controller,
                  additionalControls: controls,
                  countPopup: PostGridCountPopup(
                    controller: controller,
                    count: loaded,
                    loading: !ready && controller.errors.value == null,
                    loadingLabel: strings.browse_loading,
                    compactLoadingLabel: strings.browse_loading_compact,
                    details: [
                      if (total case final total?
                          when loaded != null && total > loaded)
                        strings.scope(total: total),
                    ],
                    sections: [
                      if (ready && useCachedCount && (providerTotal ?? 0) > 0)
                        KurumiPopupMenuItem(
                          title: Text(context.t.following_topics.refresh),
                          icon: const Icon(Icons.refresh),
                          onTap: () => controller.refresh(maintainPage: true),
                        ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
