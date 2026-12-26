import 'dart:ui' show PointerDeviceKind;

import 'package:boorusama/core/posts/listing/src/widgets/blacklist_controls.dart';
import 'package:boorusama/core/posts/listing/src/widgets/post_list_configuration_header.dart';
import 'package:boorusama/core/posts/listing/src/widgets/timeline_count.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: BooruLocalization(
          child: MaterialApp(
            builder: (context, child) =>
                // ignore: deprecated_member_use
                MaterialUiCompatibilityBridge(
                  child: KurumiTheme(
                    data: KurumiThemeData.fromMaterial(Theme.of(context)),
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(scale),
                      ),
                      child: child!,
                    ),
                  ),
                ),
            home: Scaffold(
              body: Align(alignment: Alignment.topLeft, child: child),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final size in [1, 31]) {
    testWidgets('locked rules do not block restore with $size restrictions', (
      tester,
    ) async {
      var restored = false;
      Future<void> showRules(bool personal) => pump(
        tester,
        BlacklistControls(
          axis: Axis.horizontal,
          lockedTags: {for (var i = 0; i < size; i++) 'm$i'},
          hiddenTags: [
            for (var i = 0; i < size; i++)
              (name: 'm$i', count: 1, active: true),
            if (personal) (name: 'personal', count: 1, active: false),
          ],
          onChanged: (_, _) => fail('locked rule toggled'),
          onEnableAll: () => restored = true,
          onDisableAll: () => fail('only locked rules are active'),
        ),
      );
      await showRules(true);
      expect(find.text('Reset'), findsOneWidget);
      await tester.tap(find.text('Reset'));
      expect(restored, isTrue);
      await tester.tap(find.text('m0'), warnIfMissed: false);
      await showRules(false);
      expect(find.text('Pause All'), findsNothing);
      expect(find.text('Reset'), findsNothing);
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('horizontal scrolling leaves overflow fixed at scale $scale', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pump(
        tester,
        PostListConfigurationHeader(
          hiddenCount: 12345,
          postCount: 987654321,
          hasBlacklist: true,
          blacklistControls: const Text('Rules'),
          trailing: IconButton(
            key: const ValueKey('fixed-overflow'),
            tooltip: 'More',
            onPressed: () {},
            icon: const Icon(Icons.more_vert),
          ),
        ),
        scale: scale,
      );
      final before = tester.getTopRight(
        find.byKey(const ValueKey('fixed-overflow')),
      );
      await tester.drag(
        find.byKey(const ValueKey('timeline-toolbar-content')),
        const Offset(-250, 0),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopRight(find.byKey(const ValueKey('fixed-overflow'))),
        before,
      );
      expect(
        find.byKey(const ValueKey('fixed-overflow')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'zero hidden remains actionable and popup does not resize toolbar',
    (tester) async {
      await pump(
        tester,
        const PostListConfigurationHeader(
          hiddenCount: 0,
          postCount: 10,
          hasBlacklist: true,
          blacklistControls: Text('Temporarily revealed rule'),
        ),
      );
      final toolbar = find.byType(PostListConfigurationHeader);
      final height = tester.getSize(toolbar).height;
      await tester.tap(find.byKey(const ValueKey('timeline-blacklist-button')));
      await tester.pumpAndSettle();
      expect(find.text('Temporarily revealed rule'), findsOneWidget);
      expect(tester.getSize(toolbar).height, height);
      expect(find.text('0'), findsOneWidget);
      await tester.tapAt(const Offset(310, 500));
      await tester.pumpAndSettle();
      expect(find.text('Temporarily revealed rule'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('no matches keeps count but omits blacklist action', (
    tester,
  ) async {
    await pump(
      tester,
      const PostListConfigurationHeader(
        hiddenCount: 0,
        postCount: 5,
        blacklistControls: SizedBox.shrink(),
      ),
    );
    expect(
      find.byKey(const ValueKey('timeline-blacklist-button')),
      findsNothing,
    );
    expect(find.textContaining('5'), findsOneWidget);
  });

  for (final leaveCount in [
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.tab,
  ]) {
    testWidgets(
      'keyboard ${leaveCount.keyLabel} preserves the hovered neighbor',
      (
        tester,
      ) async {
        await pump(
          tester,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TimelineCount(
                matches: 34,
                scope: 68,
                maxLineBlockHeight: 36,
                maxLineWidth: 250,
                countLabel: (count) => '$count posts',
              ),
              Tooltip(
                message: 'Neighbor detail',
                child: TextButton(
                  onPressed: () {},
                  child: const Text('Neighbor'),
                ),
              ),
            ],
          ),
          scale: 2,
        );
        final countDetail = find.text('34 matches out of 68 in scope');
        final neighborDetail = find.text('Neighbor detail');
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(countDetail, findsOneWidget);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(
          location: tester.getCenter(find.text('Neighbor')),
        );
        addTearDown(mouse.removePointer);
        await tester.pumpAndSettle();
        expect(countDetail, findsNothing);
        expect(neighborDetail, findsOneWidget);
        expect(
          Focus.of(tester.element(find.text('34 posts'))).hasFocus,
          isTrue,
        );
        final handled = await tester.sendKeyDownEvent(leaveCount);
        await tester.sendKeyUpEvent(leaveCount);
        await tester.pumpAndSettle();
        expect(countDetail, findsNothing);
        expect(neighborDetail, findsOneWidget);
        if (leaveCount == LogicalKeyboardKey.escape) {
          expect(handled, isFalse);
        }
      },
    );
  }

  for (final (scope, detail, visible) in [
    (null, '34 posts', '34 posts'),
    (68, '34 matches out of 68 in scope', '34'),
  ]) {
    testWidgets('hovered fitting count exposes one exact label for $detail', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        await pump(
          tester,
          TimelineCount(
            matches: 34,
            scope: scope,
            maxLineBlockHeight: 44,
            maxLineWidth: 250,
            countLabel: (count) => '$count posts',
          ),
        );
        final root = tester
            .binding
            .renderViews
            .single
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!;
        int exposedCopies() {
          var copies = 0;
          final exact = RegExp(RegExp.escape(detail));
          bool visit(SemanticsNode node) {
            final data = node.getSemanticsData();
            if (data.flagsCollection.isHidden) return true;
            if (node.attached &&
                !node.isMergedIntoParent &&
                !node.isInvisible) {
              copies += exact.allMatches(data.label).length;
              copies += exact.allMatches(data.tooltip).length;
            }
            node.visitChildren(visit);
            return true;
          }

          visit(root);
          return copies;
        }

        expect(exposedCopies(), 1);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: tester.getCenter(find.text(visible)));
        addTearDown(mouse.removePointer);
        await tester.pumpAndSettle();
        expect(find.text(detail), findsNWidgets(scope == null ? 2 : 1));
        expect(exposedCopies(), 1);
        await mouse.moveTo(const Offset(400, 200));
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();
        expect(exposedCopies(), 1);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('Escape closes a count tooltip reopened by hover', (
    tester,
  ) async {
    await pump(
      tester,
      TimelineCount(
        matches: 34,
        scope: 68,
        maxLineBlockHeight: 36,
        maxLineWidth: 250,
        countLabel: (count) => '$count posts',
      ),
      scale: 2,
    );
    final visible = find.text('34 posts');
    final detail = find.text('34 matches out of 68 in scope');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(detail, findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(visible));
    addTearDown(mouse.removePointer);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(visible)).hasFocus, isTrue);
    expect(detail, findsOneWidget);
    final handled = await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(detail, findsNothing);
    expect(Focus.of(tester.element(visible)).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    await mouse.moveTo(const Offset(400, 200));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(visible));
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
  });

  testWidgets('Escape cancels a count tooltip queued before the next frame', (
    tester,
  ) async {
    await pump(
      tester,
      TimelineCount(
        matches: 34,
        scope: 68,
        maxLineBlockHeight: 36,
        maxLineWidth: 250,
        countLabel: (count) => '$count posts',
      ),
      scale: 2,
    );
    final visible = find.text('34 posts');
    final detail = find.text('34 matches out of 68 in scope');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(Focus.of(tester.element(visible)).hasFocus, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(detail, findsNothing, reason: 'The next frame has not mounted it.');
    final handled = await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(handled, isTrue);
    final emptyEscape = await tester.sendKeyDownEvent(
      LogicalKeyboardKey.escape,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    expect(emptyEscape, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(detail, findsOneWidget);
  });

  testWidgets('a narrow loaded count keeps its exact qualified detail', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await pump(
        tester,
        TimelineCount(
          matches: null,
          scope: 1000000,
          loaded: 98765,
          maxLineBlockHeight: 36,
          maxLineWidth: 100,
          countLabel: (count) => '$count posts',
        ),
        scale: 2,
      );
      final placeholder = find.text('—');
      expect(placeholder, findsOneWidget);
      expect(tester.getSize(placeholder).width, lessThanOrEqualTo(100));
      expect(
        find.bySemanticsLabel(
          '98,765 loaded. Complete matching count unavailable. 1,000,000 in scope.',
        ),
        findsOneWidget,
      );
    } finally {
      semantics.dispose();
    }
  });
}
