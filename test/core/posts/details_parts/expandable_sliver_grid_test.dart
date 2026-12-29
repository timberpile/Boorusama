import 'package:boorusama/core/posts/details_parts/src/expandable_sliver_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

void main() {
  testWidgets(
    'a collapsible grid keeps its existing navigation and collapse controls',
    (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        BooruLocalization(
          child: MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  ExpandableSliverGrid(
                    itemCount: 4,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                        ),
                    builder: (_, index) => Text('item $index'),
                    shouldLimit: (_, expanded) => expanded == 0 ? 2 : null,
                    onShowAll: () => opened++,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('View All'), findsNothing);
      await tester.tap(find.text('Show 2 more'));
      await tester.pumpAndSettle();
      expect(find.text('item 3'), findsOneWidget);
      expect(find.text('View All'), findsNothing);
      await tester.tap(find.byTooltip('View All'));
      expect(opened, 1);
      await tester.tap(
        find.textContaining(RegExp('show less', caseSensitive: false)),
      );
      await tester.pumpAndSettle();
      expect(find.text('item 3'), findsNothing);
      expect(find.text('Show 2 more'), findsOneWidget);
      expect(find.byTooltip('View All'), findsNothing);
    },
  );
}
