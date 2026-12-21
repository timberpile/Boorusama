import 'package:boorusama/core/search/following_topics/src/pages/following_topics_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/material.dart';

import 'following_topic_test_utils.dart';

void main() {
  for (final layout in const [
    (name: 'compact with larger text', size: Size(360, 840), scale: 1.3),
    (name: 'wide', size: Size(1024, 800), scale: 1.0),
  ]) {
    testWidgets(
      'Clear keeps topic search focused and scoped until closed (${layout.name})',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = layout.size;
        tester.platformDispatcher.textScaleFactorTestValue = layout.scale;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final harness = FollowingTopicHarness();
        addTearDown(harness.dispose);
        await harness.seed([
          topicFixture(query: 'cat'),
          topicFixture(
            id: 'dogs',
            profileId: otherTestProfile.id,
            name: 'Dogs',
            query: 'dog',
          ),
          topicFixture(
            id: 'birds',
            profileId: otherTestProfile.id,
            name: 'Birds',
            query: 'bird',
            position: 1,
          ),
        ]);
        await harness.pump(tester, const FollowingTopicsPage());

        final search = find.byTooltip('Search');
        final picker = find.byType(DropdownButton<String?>);
        final field = find.byType(EditableText);
        final clear = find.byTooltip('Clear');
        EditableText editor() => tester.widget<EditableText>(field);

        expect(find.text('Cats'), findsOneWidget);
        await tester.tap(search);
        await tester.pumpAndSettle();
        await tester.tap(picker);
        await tester.pumpAndSettle();
        await tester.tap(find.text(otherTestProfile.url).hitTestable());
        await tester.pumpAndSettle();
        expect(find.text('Cats'), findsNothing);
        expect(find.text('Dogs'), findsOneWidget);
        expect(find.text('Birds'), findsOneWidget);

        await tester.enterText(field, 'zzz');
        await tester.pumpAndSettle();
        expect(editor().controller.text, 'zzz');
        expect(find.text('No matching topics'), findsOneWidget);
        final focus = editor().focusNode;
        expect(focus.hasPrimaryFocus, isTrue);

        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(find.text('No matching topics'), findsNothing);
        expect(find.text('Dogs'), findsOneWidget);
        expect(find.text('Birds'), findsOneWidget);
        expect(find.text('Cats'), findsNothing);
        expect(
          tester.widget<DropdownButton<String?>>(picker).value,
          otherTestProfile.id,
        );
        expect(clear, findsNothing);
        expect(editor().controller.text, isEmpty);
        expect(focus.hasPrimaryFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);

        // Send input to the existing client without refocusing the field.
        tester.testTextInput.enterText('dog');
        await tester.pumpAndSettle();
        expect(editor().controller.text, 'dog');
        expect(find.text('Dogs'), findsOneWidget);
        expect(find.text('Birds'), findsNothing);
        expect(clear, findsOneWidget);

        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(field, findsNothing);
        expect(picker, findsNothing);
        expect(find.text('Cats'), findsOneWidget);
        expect(find.text('Birds'), findsOneWidget);

        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(editor().controller.text, isEmpty);
        expect(clear, findsNothing);
        expect(find.text('All Profiles'), findsOneWidget);
        expect(find.text('Cats'), findsOneWidget);
        expect(find.text('Dogs'), findsOneWidget);
        expect(find.text('Birds'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
