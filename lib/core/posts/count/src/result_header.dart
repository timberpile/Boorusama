// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../configs/config/providers.dart';
import '../../../search/options/media_filter_query.dart';
import '../../filter/src/widgets/media_filter_view.dart';
import '../../listing/providers.dart';
import '../../post/types.dart';
import 'post_count_provider.dart';
import 'result_counter.dart';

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

class SliverResultHeader extends StatelessWidget {
  const SliverResultHeader({
    required this.selectedTagString,
    required this.controller,
    super.key,
  });

  final ValueNotifier<String> selectedTagString;
  final PostGridController controller;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Builder(
        builder: (context) {
          final media = MediaFilterScope.maybeOf(context);
          if (media?.localFilter.isActive ?? false) {
            return const SizedBox.shrink();
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              return constraints.maxWidth < 250
                  ? const SizedBox.shrink()
                  : Row(
                      children: [
                        ValueListenableBuilder(
                          valueListenable: selectedTagString,
                          builder: (context, value, _) =>
                              ResultHeaderWithProvider(
                                cache: true,
                                selectedTagsString: appendMediaFilterTerms(
                                  value,
                                  media?.nativeTerms ?? const [],
                                ),
                                onRefresh: (maintainPage) => controller.refresh(
                                  maintainPage: maintainPage,
                                ),
                              ),
                        ),
                        const Spacer(),
                      ],
                    );
            },
          );
        },
      ),
    );
  }
}
