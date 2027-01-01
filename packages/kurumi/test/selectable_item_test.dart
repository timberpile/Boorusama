import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

void main() {
  testWidgets(
    'selection preserves captions and gives preview its own named target',
    (tester) async {
      var previews = 0;
      var toggles = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: GestureDetector(
                onTap: () => toggles++,
                child: KurumiSelectableItem(
                  isInSelectionMode: true,
                  isSelected: true,
                  previewLabel: 'Preview Work 120',
                  onPreview: () => previews++,
                  captionHeight: (_, _) => 80,
                  item: const SizedBox(
                    width: 160,
                    height: 240,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: SizedBox(height: 80, child: Text('Work 120')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final preview = find.byType(IconButton);
      final rect = tester.getRect(preview);
      expect(rect.size, const Size.square(48));
      expect(tester.getSemantics(preview).label, 'Preview Work 120');
      expect(
        tester
            .getBottomRight(find.byKey(const ValueKey('selection-indicator')))
            .dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Work 120')).dy),
      );
      for (final dx in [1.0, 24.0, 47.0]) {
        for (final dy in [1.0, 24.0, 47.0]) {
          await tester.tapAt(rect.topLeft + Offset(dx, dy));
          await tester.pumpAndSettle();
        }
      }
      expect(previews, 9);
      expect(toggles, 0);
      await tester.tap(find.text('Work 120'));
      expect(toggles, 1);
    },
  );
}
