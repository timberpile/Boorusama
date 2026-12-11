import 'dart:ui' show SemanticsAction;

import 'package:boorusama/core/artists/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/posts/sources/types.dart';
import 'package:boorusama/core/search/following_topics/providers.dart';
import 'package:boorusama/core/search/following_topics/src/types/topic_feed.dart';
import 'package:boorusama/core/search/following_topics/src/types/topic_organization.dart';
import 'package:boorusama/core/search/following_topics/src/types/following_topic.dart';
import 'package:boorusama/core/search/following_topics/src/widgets/topic_follow_control.dart';
import 'package:boorusama/core/posts/details_parts/src/source_link.dart';
import 'package:boorusama/boorus/danbooru/posts/details/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_symbols_icons/symbols.dart';

void main() {
  setUpAll(() => ensureI18nInitialized('en-US'));

  const colors = (
    primary: Color(0xffa82753),
    onPrimary: Color(0xfffff2e9),
    surfaceContainerHighest: Color(0xffe1e7e8),
    onSurfaceVariant: Color(0xff39484a),
  );
  final colorScheme =
      ColorScheme.fromSeed(
        seedColor: colors.primary,
      ).copyWith(
        primary: colors.primary,
        onPrimary: colors.onPrimary,
        surfaceContainerHighest: colors.surfaceContainerHighest,
        onSurfaceVariant: colors.onSurfaceVariant,
      );

  final cases = [
    (artistTags: <String>{}, followQuery: null),
    (artistTags: <String>{'artist_one'}, followQuery: 'artist_one'),
    (
      artistTags: <String>{'artist_one', 'artist_two'},
      followQuery: null,
    ),
  ];

  for (final testCase in cases) {
    testWidgets(
      'shows Follow only for one artist tag (${testCase.artistTags.length})',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentReadOnlyBooruConfigProvider.overrideWithValue(
                BooruConfig.empty,
              ),
              currentReadOnlyBooruConfigAuthProvider.overrideWithValue(
                BooruConfig.empty.auth,
              ),
              booruConfigProvider.overrideWith(
                () => BooruConfigNotifier(
                  initialConfigs: const [BooruConfig.empty],
                ),
              ),
              followingTopicTrackingSupportedProvider.overrideWith(
                (ref, config) => true,
              ),
              followingTopicsProvider.overrideWith(
                _TestFollowingTopicsNotifier.new,
              ),
            ],
            child: BooruLocalization(
              child: MaterialApp(
                builder: (context, child) => KurumiTheme(
                  data: KurumiThemeData.fromMaterial(Theme.of(context)),
                  child: child!,
                ),
                home: Scaffold(
                  body: DanbooruArtistInfo(
                    commentary: const ArtistCommentary.description(
                      'Artist commentary',
                    ),
                    artistTags: testCase.artistTags,
                    source: RawWebSource(
                      faviconUrl: null,
                      url: 'https://source.example/post',
                      uri: Uri.parse('https://source.example/post'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        if (testCase.followQuery case final query?) {
          expect(find.byType(FollowTopicButton), findsOneWidget);
          expect(find.text('Follow'), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (widget) => widget is FollowTopicButton && widget.query == query,
            ),
            findsOneWidget,
          );
        } else {
          expect(find.byType(FollowTopicButton), findsNothing);
          expect(find.text('Follow'), findsNothing);
        }
        if (testCase.artistTags.isNotEmpty) {
          expect(find.text(testCase.artistTags.join(' ')), findsOneWidget);
          expect(find.text('https://source.example/post'), findsOneWidget);
        }
        expect(find.text('Artist commentary'), findsOneWidget);
      },
    );
  }

  final visualCases = [
    (
      label: 'Follow',
      isFollowing: false,
      background: colors.primary,
      foreground: colors.onPrimary,
    ),
    (
      label: 'Following',
      isFollowing: true,
      background: colorScheme.secondaryContainer,
      foreground: colorScheme.onSecondaryContainer,
    ),
  ];

  for (final testCase in visualCases) {
    testWidgets(
      'shows an accessible ${testCase.label} pill using theme colors',
      (tester) async {
        final semantics = tester.ensureSemantics();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentReadOnlyBooruConfigProvider.overrideWithValue(
                BooruConfig.empty,
              ),
              currentReadOnlyBooruConfigAuthProvider.overrideWithValue(
                BooruConfig.empty.auth,
              ),
              booruConfigProvider.overrideWith(
                () => BooruConfigNotifier(
                  initialConfigs: const [BooruConfig.empty],
                ),
              ),
              followingTopicTrackingSupportedProvider.overrideWith(
                (ref, config) => true,
              ),
              followingTopicsProvider.overrideWith(
                () => _TestFollowingTopicsNotifier(
                  following: testCase.isFollowing,
                ),
              ),
            ],
            child: BooruLocalization(
              child: MaterialApp(
                theme: ThemeData(colorScheme: colorScheme),
                builder: (context, child) => KurumiTheme(
                  data: KurumiThemeData.fromMaterial(Theme.of(context)),
                  child: child!,
                ),
                home: Scaffold(
                  body: DanbooruArtistInfo(
                    commentary: const ArtistCommentary.description(
                      'Artist commentary',
                    ),
                    artistTags: const {'artist_one'},
                    source: RawWebSource(
                      faviconUrl: null,
                      url: 'https://source.example/post',
                      uri: Uri.parse('https://source.example/post'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final label = find.text(testCase.label);
        expect(label, findsOneWidget);
        expect(find.byIcon(Symbols.rss_feed), findsOneWidget);
        final semanticLabel = testCase.isFollowing
            ? '${testCase.label}, 1'
            : testCase.label;
        final semanticsTarget = find.bySemanticsLabel(
          RegExp(RegExp.escape(semanticLabel)),
        );
        expect(semanticsTarget, findsWidgets);
        expect(
          tester
              .getSemantics(semanticsTarget.first)
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
        );

        final pill = find
            .ancestor(
              of: label,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Material &&
                    widget.shape is RoundedRectangleBorder,
              ),
            )
            .first;
        final pillMaterial = tester.widget<Material>(pill);
        expect(pillMaterial.color, testCase.background);
        expect(
          (pillMaterial.shape! as RoundedRectangleBorder).borderRadius,
          BorderRadius.circular(12),
        );
        expect(
          DefaultTextStyle.of(tester.element(label)).style.color,
          testCase.foreground,
        );
        // The compact visible fill and padded input target are independent.
        expect(tester.getRect(pill).height, 36);
        final button = tester.widget<FilledButton>(find.byType(FilledButton));
        expect(button.style!.tapTargetSize, MaterialTapTargetSize.padded);
        expect(
          tester.getSize(find.byType(FilledButton)).height,
          greaterThanOrEqualTo(48),
        );
        semantics.dispose();

        await tester.tap(label);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Follow'), findsWidgets);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('artist_one'),
          ),
          findsOneWidget,
        );
        expect(find.byType(Checkbox), findsOneWidget);
        expect(find.byType(CheckboxListTile), findsNothing);
      },
    );
  }

  final geometryCases = [
    (name: 'narrow width', width: 320.0, textScale: 1.0),
    (name: 'enlarged text', width: 400.0, textScale: 2.0),
  ];

  for (final testCase in geometryCases) {
    testWidgets(
      'keeps Follow in the artist row at ${testCase.name}',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentReadOnlyBooruConfigProvider.overrideWithValue(
                BooruConfig.empty,
              ),
              currentReadOnlyBooruConfigAuthProvider.overrideWithValue(
                BooruConfig.empty.auth,
              ),
              followingTopicTrackingSupportedProvider.overrideWith(
                (ref, config) => true,
              ),
              followingTopicsProvider.overrideWith(
                _TestFollowingTopicsNotifier.new,
              ),
            ],
            child: BooruLocalization(
              child: MaterialApp(
                builder: (context, child) => KurumiTheme(
                  data: KurumiThemeData.fromMaterial(Theme.of(context)),
                  child: child!,
                ),
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: testCase.width,
                      child: MediaQuery(
                        data: MediaQueryData(
                          size: Size(testCase.width, 720),
                          textScaler: TextScaler.linear(testCase.textScale),
                        ),
                        child: const DanbooruArtistInfo(
                          commentary: ArtistCommentary(
                            originalTitle: 'Original title',
                            originalDescription: 'Original commentary',
                            translatedTitle: 'Translated title',
                            translatedDescription: 'Translated commentary',
                          ),
                          artistTags: {'artist_one'},
                          source: NonWebSource('original source'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final artistTile = tester.getRect(find.byType(SourceLink));
        final followButton = tester.getRect(find.byType(FollowTopicButton));
        expect(artistTile.overlaps(followButton), isTrue);
        expect(find.byIcon(Symbols.keyboard_arrow_down), findsOneWidget);
        expect(find.byIcon(Symbols.rss_feed), findsOneWidget);
        expect(
          followButton.overlaps(
            tester.getRect(find.byIcon(Symbols.keyboard_arrow_down)),
          ),
          isFalse,
        );
        expect(followButton.height, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _TestFollowingTopicsNotifier extends FollowingTopicsNotifier {
  _TestFollowingTopicsNotifier({this.following = false});

  final bool following;

  @override
  Future<FollowingTopicsState> build() async => FollowingTopicsState(
    topics: following
        ? [
            FollowingTopic.create(
              id: 'artist-search',
              profileId: BooruConfig.empty.id,
              query: 'artist_one',
              name: null,
              position: 0,
              createdAt: DateTime.utc(2026),
            ),
          ]
        : const [],
    feeds: following
        ? [
            TopicFeed(
              id: 'artist-feed',
              profileId: BooruConfig.empty.id,
              name: 'Artists',
              sourceIds: const ['artist-search'],
            ),
          ]
        : const [],
    refreshingIds: const {},
    batchCompleted: 0,
    batchTotal: 0,
    organization: TopicOrganization(
      folders: const [],
      homeSearchIds: following ? const ['artist-search'] : const [],
    ),
  );
}
