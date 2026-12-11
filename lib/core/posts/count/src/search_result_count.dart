import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:intl/intl.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../boorus/booru/types.dart';
import '../../../configs/config/providers.dart';
import '../../../configs/config/types.dart';
import '../../../settings/providers.dart';
import '../../filter/src/types/post_media_filter.dart';
import '../../filter/src/widgets/media_filter_view.dart';
import '../../listing/providers.dart';
import '../../listing/widgets.dart';
import '../../post/types.dart';
import 'post_count_provider.dart';

class SearchResultCount extends ConsumerStatefulWidget {
  const SearchResultCount({
    required this.controller,
    required this.requestTags,
    this.inBrowse = false,
    super.key,
  });

  final PostGridController<Post> controller;
  final List<String> requestTags;
  final bool inBrowse;

  @override
  ConsumerState<SearchResultCount> createState() => _SearchResultCountState();
}

class _SearchResultCountState extends ConsumerState<SearchResultCount> {
  (BooruConfigSearch, IList<String>, Object)? _estimateRequest;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final config = ref.watchConfigSearch;
    final countMethod = config.booruType.postCountMethod;
    final requestTags = widget.requestTags.lock;
    final localMedia =
        MediaFilterScope.maybeOf(context)?.localFilter ??
        const PostMediaFilter();
    final hideSaved = ref.watch(
      settingsProvider.select(
        (settings) => settings.bookmarkFilterType.shouldFilterBookmarks,
      ),
    );
    final locale = Localizations.localeOf(context).toString();
    final number = NumberFormat.decimalPattern(locale);
    final compact = NumberFormat.compact(locale: locale);

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Consumer(
        builder: (context, ref, _) {
          final request = (config, requestTags, controller.refreshIdentity);
          final ready =
              controller.hasLoadedPage &&
              !controller.replacingQuery &&
              controller.projectsMediaFilter(localMedia);
          // Include controller.hasLocalBookmarkFilter when #102 lands.
          final explicitLocalFilter = localMedia.isActive || hideSaved;
          final loaded = ready ? controller.visibleCount : null;
          final candidate = controller.exactResultCount;
          // A blacklist can hide posts on later pages even if it matches none
          // here. Site estimates describe the query before app visibility rules.
          final exact =
              loaded != null &&
                  !explicitLocalFilter &&
                  !controller.activeFilters.value.containsValue(true) &&
                  candidate != null &&
                  candidate >= loaded
              ? candidate
              : null;
          final supportsTotal = countMethod != PostCountMethod.notSupported;
          final rawTotal = supportsTotal ? controller.count.value : null;
          final canEstimate = !explicitLocalFilter && (loaded ?? 0) > 0;
          if (countMethod == PostCountMethod.endpoint &&
              canEstimate &&
              exact == null &&
              rawTotal == null) {
            _estimateRequest = request;
          }
          // Keep the observation through filter changes and paging. An explicit
          // refresh changes the key even when the profile and tags stay put.
          final response = _estimateRequest == request
              ? ref.watch(searchPostCountEstimateProvider(request))
              : null;
          final endpoint = switch (response) {
            AsyncData(:final value, isLoading: false, hasError: false) => value,
            _ => null,
          };
          final siteTotal = rawTotal ?? endpoint;
          final estimate =
              exact == null &&
                  canEstimate &&
                  loaded != null &&
                  siteTotal != null &&
                  siteTotal > loaded &&
                  siteTotal >= controller.allItems.length
              ? siteTotal
              : null;
          final total = exact ?? estimate;
          final strings = context.t.posts.timeline_count;

          return PostGridCountPopup(
            controller: controller,
            count: total ?? loaded,
            siteEstimate: estimate != null,
            loading: !ready && controller.errors.value == null,
            loadingLabel: widget.inBrowse ? strings.browse_loading : null,
            compactLoadingLabel: widget.inBrowse
                ? strings.browse_loading_compact
                : null,
            label: (n) =>
                strings.search_posts(n: n, formatted: number.format(n)),
            compactLabel: estimate == null
                ? null
                : (n) =>
                      strings.search_posts(n: n, formatted: compact.format(n)),
            details: [
              if (total != null && loaded != null && loaded != total)
                strings.loaded_posts(
                  n: loaded,
                  formatted: number.format(loaded),
                ),
            ],
            sections: [
              if (widget.inBrowse && ready && (total ?? 0) > 0)
                KurumiPopupMenuItem(
                  title: Text(context.t.following_topics.refresh),
                  icon: const Icon(Icons.refresh),
                  onTap: () => controller.refresh(maintainPage: true),
                ),
            ],
          );
        },
      ),
    );
  }
}
