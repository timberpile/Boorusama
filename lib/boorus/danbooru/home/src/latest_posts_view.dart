// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:kurumi/material.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

// Project imports:
import '../../../../core/announcements/widgets.dart';
import '../../../../core/bookmarks/src/providers/pool_bookmark_provider.dart';
import '../../../../core/configs/config/providers.dart';
import '../../../../core/configs/config/types.dart';
import '../../../../core/home/widgets.dart';
import '../../../../core/posts/count/widgets.dart';
import '../../../../core/posts/listing/widgets.dart';
import '../../../../core/posts/post/providers.dart';
import '../../../../core/posts/post/types.dart';
import '../../../../core/search/search/types.dart';
import '../../../../core/search/selected_tags/providers.dart';
import '../../../../core/search/selected_tags/types.dart';
import '../../../../core/settings/providers.dart';
import '../../../../core/tags/metatag/providers.dart';
import '../../../../core/tags/tag/types.dart';
import '../../../../foundation/display.dart';
import '../../dmails/widgets.dart';
import '../../posts/listing/widgets.dart';
import '../../posts/search/src/widgets/search_series_grid.dart';
import '../../tags/user_metatags/providers.dart';
import 'most_search_tag_list.dart';

class LatestView extends ConsumerStatefulWidget {
  const LatestView({
    super.key,
  });

  @override
  ConsumerState<LatestView> createState() => _LatestViewState();
}

class _LatestViewState extends ConsumerState<LatestView> {
  final _autoScrollController = AutoScrollController();
  final _selectedMostSearchedTag = ValueNotifier('');
  final _series = SearchSeriesIndex();
  var _desktopQuery = SearchTagSet.empty();
  late final SelectedTagController selectedTagController;

  @override
  void initState() {
    super.initState();
    final auth = ref.readConfigAuth;

    selectedTagController = SelectedTagController(
      metatagExtractor: ref.read(metatagExtractorProvider(auth)),
    );
  }

  @override
  void dispose() {
    _autoScrollController.dispose();
    _selectedMostSearchedTag.dispose();
    selectedTagString.dispose();
    _series.dispose();
    selectedTagController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watchConfig;
    final postRepo = ref.watch(originAwarePostRepoProvider(config));
    final searchBarPosition = ref.watch(searchBarPositionProvider);
    final metatagExtractor = ref.watch(
      danbooruMetatagExtractorProvider(config.auth),
    );

    return PostScope<Post>(
      fetcher: (page) => TaskEither(() async {
        final desktop = context.isLargeScreen;
        final query = desktop
            ? _desktopQuery.rawTagsString
            : _selectedMostSearchedTag.value;
        final result =
            await (desktop
                    ? postRepo.getPostsFromController(
                        _desktopQuery,
                        page,
                      )
                    : postRepo.getPosts(
                        _selectedMostSearchedTag.value,
                        page,
                      ))
                .run();
        if (!mounted || ref.readConfig != config) return result;
        final capability = ref.read(poolBookmarkCapabilityProvider(config));
        if (!isExplicitSeriesSearch(query) && capability != null) {
          await result.fold(
            (_) => Future<void>.value(),
            (posts) => _series.loadPage(config, posts.posts, capability),
          );
        }
        return result;
      }),
      builder: (context, controller) => BrowseTimelineHeader(
        searchBar: SliverHomeSearchBar(
          selectedTagController: selectedTagController,
          selectedTagString: selectedTagString,
          onSearch: () {
            _desktopQuery = selectedTagController.tagSet.clone();
            controller.refresh();
          },
        ),
        builder: (context, leadingHeader) => Column(
          children: [
            Expanded(
              child: ValueListenableBuilder<String>(
                valueListenable: context.isLargeScreen
                    ? selectedTagString
                    : _selectedMostSearchedTag,
                builder: (context, query, _) => PostGrid<Post>(
                  controller: controller,
                  scrollController: _autoScrollController,
                  showHeaderWhileRefreshing: true,
                  header: BrowseGridHeader(
                    selectedTags: selectedTagString,
                    controller: controller,
                    useCachedCount: context.isLargeScreen,
                    appliedSearchTags: context.isLargeScreen
                        ? _desktopQuery.rawTags
                        : const [],
                  ),
                  gridBuilder: (context, itemBuilder) => SearchSeriesGrid(
                    controller: controller,
                    config: config,
                    query: query,
                    itemBuilder: itemBuilder,
                    index: _series,
                  ),
                  itemBuilder: (context, index, scrollController, hero) =>
                      DanbooruPostListingContextMenu(
                        index: index,
                        controller: controller,
                        child: DefaultDanbooruImageGridItem(
                          index: index,
                          autoScrollController: scrollController,
                          controller: controller,
                        ),
                      ),
                  sliverHeaders: [
                    ?leadingHeader,
                    const SliverAppAnnouncementBanner(),
                    const SliverUnreadMailsBanner(),
                    if (!context.isLargeScreen)
                      SliverToBoxAdapter(
                        child: ValueListenableBuilder<String>(
                          valueListenable: _selectedMostSearchedTag,
                          builder: (context, value, child) => MostSearchTagList(
                            selected: value,
                            onSelected: (search, sel) {
                              _selectedMostSearchedTag.value =
                                  search.rawName == value ? '' : search.rawName;

                              selectedTagString.value = search.rawName;
                              if (sel) {
                                selectedTagController
                                  ..clear()
                                  ..addTag(
                                    TagSearchItem.fromString(
                                      search.rawName,
                                      extractor: metatagExtractor,
                                    ),
                                  );
                              } else {
                                selectedTagController.clear();
                              }
                              controller.refresh();
                              _autoScrollController.jumpTo(0);
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (searchBarPosition == SearchBarPosition.bottom &&
                !context.isLargeScreen)
              Consumer(
                builder: (_, ref, _) {
                  final position = ref.watch(
                    settingsProvider.select(
                      (value) => value.booruConfigSelectorPosition,
                    ),
                  );

                  return SafeArea(
                    top: false,
                    bottom: !position.isBottom,
                    child: SizedBox(
                      height: kToolbarHeight,
                      child: CustomScrollView(
                        slivers: [
                          SliverHomeSearchBar(
                            primary: false,
                            selectedTagController: selectedTagController,
                            selectedTagString: selectedTagString,
                            onSearch: () {
                              controller.refresh();
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  var selectedTagString = ValueNotifier('');
}
