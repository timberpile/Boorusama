import 'package:boorusama/core/bookmarks/src/widgets/bookmark_unavailable_details.dart';
import 'package:boorusama/core/posts/details/src/types/post_presentation_fallback_reason.dart';
import 'package:flutter/services.dart';
import 'package:boorusama/core/posts/listing/src/widgets/timeline_count_popup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/src/gen/strings.g.dart' show TranslationProvider;
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

void main() {
  testWidgets(
    'temporary access reasons offer explicit retry and keep per-site counts',
    (tester) async {
      var retries = 0;
      await _pump(
        tester,
        _count(
          BookmarkUnavailableDetails(
            counts: const {'realbooru.com': 2},
            reasons: const {
              PostPresentationFallbackReason.unavailableEngine: 1,
              PostPresentationFallbackReason.refreshFailed: 1,
            },
            onRetry: () => retries++,
          ),
        ),
      );
      final button = find.byType(TimelineCountPopup);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('realbooru.com'), findsOneWidget);
      expect(find.text('No supported public reader.'), findsOneWidget);
      expect(find.text('Access is temporarily unavailable.'), findsOneWidget);
      expect(retries, 0);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(retries, 1);
      expect(find.text('Unavailable posts'), findsNothing);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Unavailable posts'), findsNothing);
      expect(retries, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing-profile popup exposes per-site counts and updates while open',
    (tester) async {
      var counts = const {'rule34.xxx': 2, 'realbooru.com': 1};
      late StateSetter update;
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return _count(BookmarkUnavailableDetails(counts: counts));
          },
        ),
      );
      final semantics = tester.ensureSemantics();
      final button = find.byType(TimelineCountPopup);
      expect(find.bySemanticsLabel('7 posts'), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('rule34.xxx'), findsOneWidget);
      expect(find.text('realbooru.com'), findsOneWidget);
      final total = find.byKey(const ValueKey('bookmark-unavailable-total'));
      final title = find.text('Unavailable posts');
      expect(tester.widget<Text>(total).data, '3');
      expect(tester.getTopLeft(total).dy, tester.getTopLeft(title).dy);
      expect(
        tester.getTopLeft(total).dx,
        greaterThan(tester.getTopLeft(title).dx),
      );
      expect(
        tester.getTopLeft(total).dy,
        lessThan(
          tester.getTopLeft(find.text('A matching profile is required.')).dy,
        ),
      );
      expect(find.text('2'), findsOneWidget);
      expect(find.text('A matching profile is required.'), findsOneWidget);
      expect(
        find.text('These posts are still saved and included in exports.'),
        findsNothing,
      );
      update(() => counts = const {'rule34.xxx': 1});
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(total).data, '1');
      expect(find.text('realbooru.com'), findsNothing);
      update(() => counts = const {});
      await tester.pumpAndSettle();
      expect(button, findsOneWidget);
      expect(find.text('Unavailable posts'), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets('site popup fits narrow width, enlarged text and keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    var retries = 0;
    await _pump(
      tester,
      _count(
        BookmarkUnavailableDetails(
          counts: const {
            'a-very-long-website-name-for-unavailable-bookmarks.example.com':
                12345,
            '': 1,
          },
          reasons: const {PostPresentationFallbackReason.refreshFailed: 1},
          onRetry: () => retries++,
        ),
      ),
      scale: 2,
    );
    await tester.tap(find.byType(TimelineCountPopup));
    await tester.pumpAndSettle();
    expect(find.text('Unknown website'), findsOneWidget);
    expect(find.text('12345'), findsOneWidget);
    final retry = find.text('Retry');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retries, 1);
    expect(retry, findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Widget _count(BookmarkUnavailableDetails details) => TimelineCountPopup(
  count: 7,
  sections: [if (details.total > 0) details],
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double scale = 1,
}) async {
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        builder: (context, child) => KurumiTheme(
          data: KurumiThemeData.fromMaterial(Theme.of(context)),
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
        home: Scaffold(
          body: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
