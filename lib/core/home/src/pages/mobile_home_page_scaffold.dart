// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../foundation/display.dart';

import 'package:kurumi/material.dart';

// Project imports:
import '../../../announcements/widgets.dart';
import '../../../boorus/booru/types.dart';
import '../../../configs/config/providers.dart';
import '../../../posts/count/widgets.dart';
import '../../../posts/listing/widgets.dart';
import '../../../posts/listing/src/widgets/post_grid_controller.dart';
import '../../../posts/post/providers.dart';
import '../../../search/search/types.dart';
import '../../../search/selected_tags/providers.dart';
import '../../../settings/providers.dart';
import '../../../tags/metatag/providers.dart';
import '../widgets/home_search_bar.dart';

class MobileHomePageScaffold extends ConsumerStatefulWidget {
  const MobileHomePageScaffold({
    super.key,
    this.nativeResultBuilder,
    this.preserveOriginalQuery = false,
  });
  final Widget Function(BuildContext, String, List<Widget>)?
  nativeResultBuilder;
  final bool preserveOriginalQuery;

  @override
  ConsumerState<MobileHomePageScaffold> createState() =>
      _MobileHomePageScaffoldState();
}

class _MobileHomePageScaffoldState
    extends ConsumerState<MobileHomePageScaffold> {
  final selectedTagString = ValueNotifier('');
  var _queryRevision = 0;
  late final SelectedTagController selectedTagController;

  @override
  void initState() {
    super.initState();

    selectedTagController = SelectedTagController(
      metatagExtractor: ref.read(metatagExtractorProvider(ref.readConfigAuth)),
      preserveOriginalQuery:
          widget.preserveOriginalQuery ||
          ref.readConfigAuth.booruType == BooruType.rule34video,
    );
  }

  @override
  void dispose() {
    super.dispose();
    selectedTagString.dispose();
    selectedTagController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searchBarPosition = ref.watch(searchBarPositionProvider);
    final largeScreen = context.isLargeScreen;
    Widget body({PostGridController? controller}) {
      void refresh() {
        if (controller != null) {
          controller.refresh();
        } else {
          setState(() => _queryRevision++);
        }
      }

      return BrowseTimelineHeader(
        searchBar: SliverHomeSearchBar(
          selectedTagController: selectedTagController,
          selectedTagString: selectedTagString,
          onSearch: refresh,
        ),
        builder: (context, leadingHeader) {
          final headers = <Widget>[
            ?leadingHeader,
            const SliverAppAnnouncementBanner(),
          ];
          return Column(
            children: [
              Expanded(
                child: controller == null
                    ? KeyedSubtree(
                        key: ValueKey(_queryRevision),
                        child: widget.nativeResultBuilder!(
                          context,
                          selectedTagString.value,
                          headers,
                        ),
                      )
                    : PostGrid(
                        controller: controller,
                        sliverHeaders: headers,
                        showHeaderWhileRefreshing: true,
                        header: BrowseGridHeader(
                          selectedTags: selectedTagString,
                          controller: controller,
                          useCachedCount: largeScreen,
                        ),
                      ),
              ),
              if (searchBarPosition == SearchBarPosition.bottom && !largeScreen)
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
                              onSearch: refresh,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          );
        },
      );
    }

    if (widget.nativeResultBuilder != null) return body();
    final postRepo = ref.watch(originAwarePostRepoProvider(ref.watchConfig));
    return PostScope(
      fetcher: (page) =>
          postRepo.getPostsFromController(selectedTagController.tagSet, page),
      builder: (context, controller) => body(controller: controller),
    );
  }
}
