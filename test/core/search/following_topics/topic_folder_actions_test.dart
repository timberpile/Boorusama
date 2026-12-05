import 'package:boorusama/core/search/following_topics/src/types/following_mirror_state.dart';
import 'package:boorusama/core/search/following_topics/providers.dart';
import 'package:boorusama/core/search/following_topics/src/pages/following_topics_page.dart';
import 'package:boorusama/core/search/following_topics/src/pages/topic_feeds_page.dart';
import 'package:boorusama/core/search/following_topics/src/widgets/following_topic_folder_card.dart';
import 'package:boorusama/core/search/following_topics/types.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'following_topic_test_utils.dart';

void main() {
  late FollowingTopicHarness harness;
  setUp(() => harness = FollowingTopicHarness());
  tearDown(() => harness.dispose());

  Finder folder(String name) => find.ancestor(
    of: find.text(name),
    matching: find.byType(FollowingTopicFolderCard),
  );

  testWidgets(
    'received folder settings are available on card, folder and feed',
    (tester) async {
      const publisher = '11111111-1111-4111-8111-111111111111';
      const source = '22222222-2222-4222-8222-222222222222';
      const id = '33333333-3333-4333-8333-333333333333';
      const name = 'Received folder';
      await tester.runAsync(() async {
        final received = TopicFolder(
          id: id,
          name: name,
          nameScope: followingFolderNameScope(publisher, null),
          position: 0,
        );
        final mirrors = FollowingMirrorState(
          epoch: 1,
          owners: {
            id: FollowingMirrorOwner(
              publisher: publisher,
              source: source,
              kind: FollowingMirrorKind.folder,
              revision: 1,
              payloadDigest: 'a' * 64,
              descriptorDigest: 'b' * 64,
              definitionDigest: followingDefinitionDigest(
                kind: FollowingMirrorKind.folder,
                parentSource: null,
                position: 0,
                folder: received,
              ),
            ),
          },
          subscriptions: const {
            publisher: {source},
          },
        );
        await harness.organizationBox.putAll({
          'search:sync_mirrors': mirrors.toJson(),
          'search:organization': TopicOrganization(folders: [received])
              .toJson(),
        });
        await harness.container.read(followingTopicsProvider.future);
      });
      await harness.pump(tester, const FollowingTopicsPage());
      expect(find.byTooltip('Open Feed'), findsNothing);
      final cardMenu = find.descendant(
        of: folder(name),
        matching: followingCardMenus(),
      );
      await tester.tap(cardMenu);
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsNothing);
      await tester.tap(find.text('Feed settings'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('500').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await drain(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.text(name));
      await drain(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More').hitTestable().last);
      await tester.pumpAndSettle();
      expect(find.text('Feed settings'), findsOneWidget);
      await tester.tap(find.text('Feed settings'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open Feed').hitTestable());
      await drain(tester);
      await tester.pumpAndSettle();
      expect(find.byType(TopicFeedPage), findsOneWidget);
      expect(
        (await tester.runAsync(harness.repository.getFeeds))!.single.id,
        id,
      );

      await tester.tap(find.byIcon(Icons.more_vert).hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feed settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await drain(tester);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Open Feed').hitTestable(), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final empty in [false, true]) {
    testWidgets(
      'folder feed shortcut opens ${empty ? 'empty' : 'populated'} enabled folder directly at 320px and 2x text',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.runAsync(() async {
          if (!empty) await harness.seed([topicFixture(unreadCount: 0)]);
          await harness.repository.replaceOrganization(
            TopicOrganization(
              folders: [
                TopicFolder(
                  id: 'enabled',
                  name: 'Enabled folder',
                  feedEnabled: true,
                  searchIds: [if (!empty) 'cats'],
                ),
                TopicFolder(id: 'disabled', name: 'Disabled folder'),
              ],
            ),
          );
          await harness.container.read(followingTopicsProvider.future);
        });
        await harness.pump(
          tester,
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: const FollowingTopicsPage(),
            ),
          ),
        );
        expect(find.text('Following Topics'), findsOneWidget);
        final feedButton = find.descendant(
          of: folder('Enabled folder'),
          matching: find.byTooltip('Open Feed'),
        );
        final overflow = find.descendant(
          of: folder('Enabled folder'),
          matching: followingCardMenus(),
        );
        expect(feedButton, findsOneWidget);
        expect(
          find.descendant(
            of: folder('Disabled folder'),
            matching: find.byTooltip('Open Feed'),
          ),
          findsNothing,
        );
        expect(
          tester.getRect(feedButton).right,
          lessThanOrEqualTo(tester.getRect(overflow).left),
        );
        await tester.tap(feedButton);
        await drain(tester);
        await tester.pumpAndSettle();
        expect(find.byType(TopicFeedPage), findsOneWidget);
        expect(find.text('Enabled folder'), findsOneWidget);
        expect(
          (await tester.runAsync(harness.repository.getFeeds))!.single.id,
          'enabled',
        );
        expect(tester.takeException(), isNull);
        await tester.pageBack();
        await tester.pumpAndSettle();
        // Selection mode keeps the feed shortcut from interfering with bulk actions.
        await tester.longPress(folder('Enabled folder'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: folder('Enabled folder'),
            matching: find.byTooltip('Open Feed'),
          ),
          findsNothing,
        );
      },
    );
  }

  testWidgets(
    'alphabetical view orders topics and child folders and preserves manual order',
    (tester) async {
      await tester.runAsync(() async {
        await harness.seed([
          topicFixture(
            id: 'z',
            name: 'Zebra',
            query: 'zebra',
            unreadCount: 0,
          ),
          topicFixture(
            id: 'a',
            name: 'apple',
            query: 'apple',
            position: 1,
            unreadCount: 0,
          ),
        ]);
        await harness.repository.replaceOrganization(
          TopicOrganization(
            folders: [
              TopicFolder(
                id: 'root',
                name: 'Root',
                searchIds: const ['z', 'a'],
              ),
              TopicFolder(id: 'child-z', name: 'Z child', parentId: 'root'),
              TopicFolder(
                id: 'child-a',
                name: 'a child',
                parentId: 'root',
                position: 1,
              ),
            ],
          ),
        );
      });
      await tester.runAsync(
        () => harness.container.read(followingTopicsProvider.future),
      );
      await harness.pump(tester, const FollowingTopicsPage(folderId: 'root'));
      await drain(tester);
      expect(
        tester.getTopLeft(find.text('Zebra')).dy,
        lessThan(tester.getTopLeft(find.text('apple')).dy),
      );
      await tester.tap(find.byTooltip('Sort By'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name'));
      await drain(tester);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('apple')).dy,
        lessThan(tester.getTopLeft(find.text('Zebra')).dy),
      );
      expect(
        tester.getTopLeft(find.text('a child')).dy,
        lessThan(tester.getTopLeft(find.text('Z child')).dy),
      );
      expect(
        (await tester.runAsync(
          harness.repository.getOrganization,
        ))!.folders.singleWhere((f) => f.id == 'root').searchIds,
        ['z', 'a'],
      );
    },
  );
}
