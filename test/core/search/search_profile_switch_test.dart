import 'package:boorusama/core/search/search/src/widgets/selected_tag_chip.dart';
import 'package:boorusama/core/tags/categories/providers.dart';
import 'package:boorusama/core/tags/tag/providers.dart';
import 'package:boorusama/core/themes/colors/providers.dart';
import 'package:boorusama/core/themes/colors/types.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/boorus/engine/types.dart';
import 'package:boorusama/core/boorus/defaults/src/base_booru_builder.dart';
import 'package:boorusama/core/configs/config/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/configs/manage/widgets.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/search/search/src/pages/search_page.dart';
import 'package:boorusama/core/search/search/src/widgets/raw_search_region.dart';
import 'package:boorusama/core/search/search/src/widgets/search_controller.dart';
import 'package:boorusama/core/search/search/src/widgets/search_page_scaffold.dart';
import 'package:boorusama/core/search/suggestions/providers.dart';
import 'package:boorusama/core/tags/metatag/providers.dart';
import 'package:boorusama/core/tags/metatag/types.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foundation/foundation.dart';
import 'package:kurumi/kurumi.dart';
import 'package:boorusama/foundation/networking.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'following_topics/following_topic_test_utils.dart';

BooruConfig profile(String id, String name, BooruType type, String url) =>
    BooruConfig.fromJson({
      ...BooruConfig.defaultConfig(
        booruType: type,
        url: url,
        customDownloadFileNameFormat: null,
      ).toJson(),
      'id': '00000000-0000-4000-8000-00000000000$id',
      'name': name,
    });

void main() {
  final first = profile('a', 'Shared', BooruType.danbooru, 'https://a.example');
  final sameEngine = profile(
    'b',
    'Shared',
    BooruType.danbooru,
    'https://b.example',
  );
  final otherEngine = profile('c', '', BooruType.gelbooru, 'https://c.example');

  for (final next in [sameEngine, otherEngine]) {
    for (final destinationCategory in ['character', null]) {
      testWidgets(
        'switching results to ${next.url} resolves local category $destinationCategory and retains intent',
        (tester) async {
          final observed = <SearchPageController>[];
          final fetches = <String>[];
          final suggestions = <String>[];
          final lookups = <(BooruConfigAuth, String)>[];
          final harness = FollowingTopicHarness(
            profiles: [first, next],
            booruBuilder: (_) => _SearchBuilder(observed, fetches),
          );
          addTearDown(harness.dispose);
          await harness.pump(
            tester,
            ProviderScope(
              overrides: [
                booruTagTypeProvider.overrideWith(
                  (ref, key) => Future.sync(() {
                    lookups.add(key);
                    return key.$1 == next.auth ? destinationCategory : null;
                  }),
                ),
                tagColorProvider.overrideWith(
                  (ref, key) => key.$2 == 'artist' ? Colors.red : Colors.green,
                ),
                booruChipColorsProvider.overrideWithValue(
                  BooruChipColors.colorScheme(
                    ColorScheme.fromSeed(seedColor: Colors.blue),
                  ),
                ),
                networkStateProvider.overrideWithValue(
                  NetworkDisconnectedState(),
                ),
                metatagExtractorProvider.overrideWith(
                  (ref, config) => _Extractor(config.url),
                ),
                suggestionsNotifierProvider.overrideWith(
                  () => _Suggestions(suggestions),
                ),
              ],
              child: CurrentBooruConfigScope(
                config: first,
                child: const Scaffold(body: SearchPage()),
              ),
            ),
          );
          var controller = observed.last;
          controller.tagsController.addTags([
            TagSearchItem.fromString('-cat', category: 'artist'),
            const TagSearchItem.raw(tag: '(dog ~ bird) rating:safe'),
          ]);
          controller.didSearchOnce.value = true;
          controller.tagString.value = controller.tagsController.rawTagsString;
          await _settle(tester);
          controller.textController.value = const TextEditingValue(
            text: '  pending:term ',
            selection: TextSelection.collapsed(offset: 7),
          );
          await _settle(tester);
          expect(
            tester
                .widget<SelectedTagChip>(find.byType(SelectedTagChip).first)
                .tagColor,
            Colors.red,
          );
          expect(lookups, isEmpty);
          final previous = controller;
          final terms = controller.tagsController.rawTagsString;
          await tester.tap(_searchEditorMenu);
          await _settle(tester);
          await tester.tap(
            find
                .ancestor(
                  of: find.text('Switch Profile'),
                  matching: find.byType(KurumiPopupMenuButton),
                )
                .first,
          );
          await _settle(tester);
          expect(
            find.text('Shared'),
            next.name.isEmpty ? findsOneWidget : findsNWidgets(2),
          );
          await tester.tap(
            next.name.isEmpty ? find.text(next.url) : find.text('Shared').last,
          );
          await _settle(tester);
          controller = observed.last;
          expect(identical(previous, controller), isFalse);
          expect(
            harness.container.read(currentBooruConfigProvider).id,
            next.id,
          );
          expect(controller.tagsController.rawTagsString, terms);
          expect(controller.tagsController.tags.first.category, isNull);
          expect(controller.tagsController.tags.last.isRaw, isTrue);
          expect(lookups, [(next.auth, 'cat')]);
          expect(
            tester
                .widget<SelectedTagChip>(find.byType(SelectedTagChip).first)
                .tagColor,
            destinationCategory == null ? null : Colors.green,
          );
          expect(controller.textController.value.text, '  pending:term ');
          expect(controller.textController.selection.baseOffset, 7);
          expect(controller.didSearchOnce.value, isTrue);
          expect((controller.metatagExtractor! as _Extractor).url, next.url);
          expect(
            identical(controller.metatagExtractor, previous.metatagExtractor),
            isFalse,
          );
          expect(
            fetches.any((e) => e.startsWith('${next.url}|$terms')),
            isTrue,
          );
          expect(suggestions.last, '${next.url}|  pending:term ');
          expect(find.text('Results ${first.url}'), findsNothing);
          expect(find.text('Results ${next.url}'), findsOneWidget);
          expect(find.byType(SearchPage), findsOneWidget);
          final requestCount = fetches.length;
          await tester.tap(_searchEditorMenu);
          await _settle(tester);
          await tester.tap(
            find
                .ancestor(
                  of: find.text('Switch Profile'),
                  matching: find.byType(KurumiPopupMenuButton),
                )
                .first,
          );
          await _settle(tester);
          expect(find.byIcon(Symbols.check), findsOneWidget);
          await tester.tap(
            next.name.isEmpty ? find.text(next.url) : find.text('Shared').last,
          );
          await _settle(tester);
          expect(identical(observed.last, controller), isTrue);
          expect(fetches.length, requestCount);
        },
      );
    }
  }

  testWidgets(
    'single active profile is checked and choosing it keeps controllers and requests',
    (tester) async {
      final observed = <SearchPageController>[];
      final fetches = <String>[];
      final harness = FollowingTopicHarness(
        profiles: [testProfile],
        booruBuilder: (_) => _SearchBuilder(observed, fetches),
      );
      addTearDown(harness.dispose);
      await harness.pump(tester, const Scaffold(body: SearchPage()));
      final controller = observed.last;
      expect(_searchEditorMenu, findsNothing);
      controller.tagsController.addTag(TagSearchItem.fromString('cat'));
      await _settle(tester);
      await tester.tap(_searchEditorMenu);
      await _settle(tester);
      expect(find.text('Clear Tags'), findsOneWidget);
      expect(find.text('Bulk Download'), findsOneWidget);
      await tester.tap(
        find
            .ancestor(
              of: find.text('Switch Profile'),
              matching: find.byType(KurumiPopupMenuButton),
            )
            .first,
      );
      await _settle(tester);
      expect(find.byIcon(Symbols.check), findsOneWidget);
      await tester.tap(find.text(testProfile.url));
      await _settle(tester);
      expect(identical(observed.last, controller), isTrue);
      expect(fetches, ['${testProfile.url}|cat|1']);
      await tester.tap(_searchEditorMenu);
      await _settle(tester);
      await tester.tap(find.text('Clear Tags'));
      await _settle(tester);
      expect(controller.tagsController.tags, isEmpty);
      expect(_searchEditorMenu, findsNothing);
    },
  );

  testWidgets(
    'nested profile menu fits narrow width with enlarged text and keyboard',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final harness = FollowingTopicHarness(
        profiles: [first, sameEngine, otherEngine],
        booruBuilder: (_) => _SearchBuilder([], []),
      );
      addTearDown(harness.dispose);
      // Use the real selected-tag overflow inside the search page.
      await harness.pump(
        tester,
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 800),
            textScaler: TextScaler.linear(2),
            viewInsets: EdgeInsets.only(bottom: 300),
          ),
          child: CurrentBooruConfigScope(
            config: first,
            child: const Scaffold(body: SearchPage()),
          ),
        ),
      );
      final region = tester.widget<DefaultSearchRegion>(
        find.byType(DefaultSearchRegion),
      );
      region.controller.tagsController.addTag(TagSearchItem.fromString('cat'));
      await _settle(tester);
      await tester.tap(_searchEditorMenu);
      await _settle(tester);
      await tester.tap(
        find
            .ancestor(
              of: find.text('Switch Profile'),
              matching: find.byType(KurumiPopupMenuButton),
            )
            .first,
      );
      await _settle(tester);
      expect(find.text('Shared'), findsNWidgets(2));
      expect(find.textContaining('Shared ('), findsNothing);
      expect(find.text(otherEngine.url), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _SearchBuilder extends BaseBooruBuilder {
  _SearchBuilder(this.observed, this.fetches);
  final List<SearchPageController> observed;
  final List<String> fetches;

  @override
  SearchPageBuilder get searchPageBuilder =>
      (context, params) => Consumer(
        builder: (context, ref, _) {
          final config = ref.watchConfig;
          return SearchPageScaffold<Post>(
            params: params,
            fetcher: (page, tags) {
              fetches.add('${config.url}|${tags.rawTagsString}|$page');
              return TaskEither.of(const PostResult(posts: <Post>[], total: 0));
            },
            landingViewBuilder: (_) => const SizedBox.expand(),
            searchRegionBuilder: (posts, controller) {
              observed.add(controller);
              return DefaultSearchRegion(
                controller: controller,
                postController: posts,
              );
            },
            extraHeaders: (_, _) => [
              SliverToBoxAdapter(child: Text('Results ${config.url}')),
            ],
          );
        },
      );
}

class _Suggestions extends SuggestionsNotifier {
  _Suggestions(this.queries);
  final List<String> queries;
  @override
  void getSuggestions(String query) => queries.add('${arg.url}|$query');
}

class _Extractor implements MetatagExtractor {
  _Extractor(this.url);
  final String url;
  @override
  String? fromString(String value) =>
      value.startsWith('rating:') ? 'rating' : null;
  @override
  bool hasMetatag(String query) => fromString(query) != null;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
}

final _searchEditorMenu = find.descendant(
  of: find.byType(RawSearchRegion),
  matching: find.byIcon(Icons.more_vert),
);
