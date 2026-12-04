import 'package:boorusama/core/navigation/destination_id.dart';
import 'package:boorusama/core/navigation/destination_profile_scope.dart';
import 'package:boorusama/core/navigation/navigation_controller.dart';
import 'package:boorusama/core/navigation/navigation_preferences.dart';
import 'package:boorusama/core/posts/filter/src/types/post_media_filter.dart';
import 'package:boorusama/core/posts/filter/src/widgets/media_filter_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'a retained view can apply a filter after an unfiltered profile switch',
    (tester) async {
      final navigation = _ProfileNavigation();
      late MediaFilterScope current;
      final applied = <PostMediaFilter>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            navigationControllerProvider.overrideWith(() => navigation),
          ],
          child: DestinationScope(
            id: const DestinationId.browse('first'),
            child: MediaFilterView(
              onApplied: applied.add,
              child: Builder(
                builder: (context) {
                  current = MediaFilterScope.maybeOf(context)!;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      final beforeSwitch = current;
      navigation.selectProfile('second');
      await tester.pump();
      navigation.selectProfile('first');
      await tester.pump();

      const filter = PostMediaFilter(minimumSeconds: 60);
      beforeSwitch.change((_) => filter);
      expect(applied, isEmpty);
      current.change((_) => filter);
      await tester.pump();
      expect(applied, [filter]);
      expect(current.filter, filter);
    },
  );
}

class _ProfileNavigation extends NavigationController {
  @override
  NavigationPreferences build() =>
      NavigationPreferences(lastBrowseProfileId: 'first');

  void selectProfile(String id) => state = state.selectBrowse(id);
}
