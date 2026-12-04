import 'dart:async';

import 'package:boorusama/core/local_media/local_media_library.dart';
import 'package:boorusama/core/local_media/local_media_providers.dart';
import 'package:boorusama/core/debug/src/logging/app_logger.dart';
import 'package:boorusama/foundation/filesystem.dart';
import 'package:boorusama/foundation/loggers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:boorusama/core/bookmarks/types.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/src/gen/strings.g.dart' show TranslationProvider;
import 'package:oktoast/oktoast.dart';
import 'package:kurumi/kurumi.dart';

import 'package:boorusama/core/backups/export_import/clipboard/export_clipboard_service.dart';
import 'package:boorusama/core/backups/export_import/export/export_flow_notifier.dart';
import 'package:boorusama/core/backups/export_import/export/export_flow_page.dart';
import 'package:boorusama/core/backups/export_import/models/export_item_presentation.dart';
import 'package:boorusama/core/backups/export_import/models/export_selection.dart';
import 'package:boorusama/core/backups/export_import/models/export_template.dart';
import 'package:boorusama/core/backups/export_import/models/import_action.dart';
import 'package:boorusama/core/backups/export_import/sources/export_import_source.dart';
import 'package:boorusama/core/backups/export_import/widgets/selection_tree.dart';
import 'package:boorusama/core/backups/sources/providers.dart';

void main() {
  const descriptor = ExportSelectionDescriptor.collection(
    id: 'bookmarks',
    childIds: {'one', 'two'},
  );

  test('legacy templates resolve No Group to the real Default group', () {
    final container = ProviderContainer(
      overrides: [
        loggerProvider.overrideWithValue(AppLogger()),
        exportImportSourcesProvider.overrideWithValue(const []),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(exportFlowProvider.notifier);
    notifier.applyTemplate(
      ExportTemplate(
        id: 'legacy',
        name: 'Legacy',
        selection: ExportSelection.custom(const {
          'bookmarks': ExportNodeSelection.explicit('bookmarks', {'ungrouped'}),
        }),
        itemRecommendedActions: const {
          'bookmarks': {'ungrouped': ImportAction.update},
        },
      ),
    );
    final state = container.read(exportFlowProvider);
    expect(state.nodes['bookmarks']!.childIds, {
      'group:$defaultBookmarkGroupId',
    });
    expect(state.itemRecommendedActions['bookmarks'], {
      'group:$defaultBookmarkGroupId': ImportAction.merge,
    });
    expect(state.loadedTemplateId, 'legacy');
    expect(notifier.hasUnsavedTemplateEdits, isFalse);
  });

  testWidgets(
    'leaf sibling drag retains explicit membership and cascading parent semantics',
    (tester) async {
      const tree = ExportSelectionDescriptor.collection(
        id: 'bookmarks',
        childIds: {'one', 'two', 'three'},
      );
      final ids = <String>{'one'};
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => ExportSelectionTree(
              descriptors: const [tree],
              selections: {
                'bookmarks': ExportNodeSelection.explicit('bookmarks', ids),
              },
              onToggleSource: (_) =>
                  fail('leaf drag toggled a cascading parent'),
              onToggleNode: (_, node) => setState(() {
                if (!ids.add(node.id)) ids.remove(node.id);
              }),
              sourceLabel: (_) => 'Bookmarks',
              presentation: const ExportSelectionPresentation(items: {}),
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('two')),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 10));
      await gesture.moveTo(tester.getCenter(find.text('three')));
      await tester.pump();
      expect(ids, {'one', 'two', 'three'});
      expect(find.text('All Current'), findsOneWidget);
      expect(find.text('All, Including Future Items'), findsNothing);
      await gesture.moveTo(tester.getCenter(find.text('two')));
      await tester.pump();
      expect(ids, {'one', 'two'});
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<Checkbox>(find.byType(Checkbox).first).value,
        isNull,
      );
    },
  );

  testWidgets('partially selected collections show an indeterminate parent', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        ExportSelectionTree(
          descriptors: const [descriptor],
          selections: const {
            'bookmarks': ExportNodeSelection.explicit('bookmarks', {'one'}),
          },
          onToggleSource: (_) {},
          onToggleNode: (_, _) {},
          sourceLabel: (_) => 'Bookmark groups',
          presentation: const ExportSelectionPresentation(items: {}),
        ),
      ),
    );

    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isNull);
  });

  const cases = [
    (
      selection: ExportNodeSelection.all('bookmarks'),
      label: 'All, Including Future Items',
    ),
    (
      selection: ExportNodeSelection.explicit('bookmarks', {'one', 'two'}),
      label: 'All Current',
    ),
  ];
  for (final c in cases) {
    testWidgets('distinguishes ${c.label.toLowerCase()} selection', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          ExportSelectionTree(
            descriptors: const [descriptor],
            selections: {'bookmarks': c.selection},
            onToggleSource: (_) {},
            onToggleNode: (_, _) {},
            sourceLabel: (_) => 'Bookmark groups',
            presentation: const ExportSelectionPresentation(items: {}),
          ),
        ),
      );

      expect(find.text(c.label), findsOneWidget);
      expect(
        tester.widget<Checkbox>(find.byType(Checkbox).first).value,
        true,
      );
    });
  }

  testWidgets('explicit child selection shows a useful selected count', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        ExportSelectionTree(
          descriptors: const [descriptor],
          selections: const {
            'bookmarks': ExportNodeSelection.explicit('bookmarks', {'one'}),
          },
          onToggleSource: (_) {},
          onToggleNode: (_, _) {},
          sourceLabel: (_) => 'Bookmark groups',
          presentation: const ExportSelectionPresentation(items: {}),
        ),
      ),
    );

    expect(find.text('1 of 2 selected'), findsOneWidget);
  });

  testWidgets('leaf categories do not expose expansion semantics', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        ExportSelectionTree(
          descriptors: const [
            ExportSelectionDescriptor.leaf(id: 'settings'),
          ],
          selections: const {},
          onToggleSource: (_) {},
          onToggleNode: (_, _) {},
          sourceLabel: (_) => 'Settings',
          presentation: const ExportSelectionPresentation(items: {}),
        ),
      ),
    );

    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.byType(CheckboxListTile), findsOneWidget);
  });

  testWidgets('tree rows use compact and consistent indentation', (
    tester,
  ) async {
    const nested = ExportSelectionDescriptor.collection(
      id: 'pinned_searches',
      children: [
        ExportSelectionNode(
          id: 'folder:one',
          children: [
            ExportSelectionNode(id: 'search:one'),
            ExportSelectionNode(
              id: 'folder:two',
              children: [ExportSelectionNode(id: 'search:two')],
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      _app(
        ExportSelectionTree(
          descriptors: const [
            ExportSelectionDescriptor.leaf(id: 'settings'),
            nested,
          ],
          selections: const {
            'settings': ExportNodeSelection.leaf('settings'),
            'pinned_searches': ExportNodeSelection.explicit(
              'pinned_searches',
              {'search:one', 'search:two'},
            ),
          },
          onToggleSource: (_) {},
          onToggleNode: (_, _) {},
          sourceLabel: (id) => id,
          presentation: const ExportSelectionPresentation(items: {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    double checkboxX(String key) {
      final tileFinder = find.byKey(ValueKey(key));
      final tile = tester.widget(tileFinder);
      return switch (tile) {
        ExpansionTile(:final leading) =>
          tester.getTopLeft(find.byWidget(leading!)).dx,
        CheckboxListTile() =>
          tester
              .getTopLeft(
                find
                    .descendant(
                      of: tileFinder,
                      matching: find.byType(Checkbox),
                    )
                    .first,
              )
              .dx,
        _ => throw StateError('Unsupported tile ${tile.runtimeType}'),
      };
    }

    final rootLeafX = checkboxX('settings');
    final rootCollectionX = checkboxX('pinned_searches');
    final firstLevelCollectionX = checkboxX('pinned_searches:folder:one');
    final secondLevelLeafX = checkboxX('pinned_searches:search:one');
    final secondLevelCollectionX = checkboxX('pinned_searches:folder:two');
    final thirdLevelLeafX = checkboxX('pinned_searches:search:two');

    expect(rootCollectionX, rootLeafX);
    expect(secondLevelCollectionX, secondLevelLeafX);
    expect(
      tester.getTopLeft(find.text('pinned_searches')).dx,
      tester.getTopLeft(find.text('settings')).dx,
    );
    expect(
      tester.getTopLeft(find.text('folder:two')).dx,
      tester.getTopLeft(find.text('search:one')).dx,
    );
    expect(firstLevelCollectionX - rootCollectionX, 8);
    expect(secondLevelCollectionX - firstLevelCollectionX, 8);
    expect(thirdLevelLeafX - secondLevelCollectionX, 8);
  });

  testWidgets('empty dynamic folders retain expansion semantics', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        ExportSelectionTree(
          descriptors: const [
            ExportSelectionDescriptor.collection(
              id: 'pinned_searches',
              children: [
                ExportSelectionNode(
                  id: 'folder:empty',
                  canHaveChildren: true,
                ),
              ],
            ),
          ],
          selections: const {},
          onToggleSource: (_) {},
          onToggleNode: (_, _) {},
          sourceLabel: (_) => 'Topics',
          presentation: const ExportSelectionPresentation(
            items: {
              'folder:empty': ExportItemPresentation(label: 'Empty folder'),
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Topics'));
    await tester.pumpAndSettle();
    expect(find.byType(ExpansionTile), findsNWidgets(2));
    expect(find.text('Empty folder'), findsOneWidget);
  });

  testWidgets('recursive collections expose partial state at every depth', (
    tester,
  ) async {
    const recursive = ExportSelectionDescriptor.collection(
      id: 'pinned_searches',
      children: [
        ExportSelectionNode(
          id: 'folder:top',
          children: [
            ExportSelectionNode(
              id: 'folder:nested',
              children: [
                ExportSelectionNode(
                  id: 'folder:deep',
                  children: [
                    ExportSelectionNode(id: 'search:selected'),
                    ExportSelectionNode(id: 'search:other'),
                  ],
                ),
              ],
            ),
            ExportSelectionNode(id: 'search:outside'),
          ],
        ),
      ],
    );
    const presentation = ExportSelectionPresentation(
      items: {
        'folder:top': ExportItemPresentation(label: 'Top'),
        'folder:nested': ExportItemPresentation(label: 'Nested'),
        'folder:deep': ExportItemPresentation(label: 'Deep'),
        'search:selected': ExportItemPresentation(label: 'Selected'),
        'search:other': ExportItemPresentation(label: 'Other'),
        'search:outside': ExportItemPresentation(label: 'Outside'),
      },
    );

    await tester.pumpWidget(
      _app(
        ExportSelectionTree(
          descriptors: const [recursive],
          selections: const {
            'pinned_searches': ExportNodeSelection.explicit(
              'pinned_searches',
              {'search:selected'},
            ),
          },
          onToggleSource: (_) {},
          onToggleNode: (_, _) {},
          sourceLabel: (_) => 'Topics',
          presentation: presentation,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Top'), findsOneWidget);
    expect(find.text('Nested'), findsOneWidget);
    expect(find.text('Deep'), findsOneWidget);
    expect(find.text('Selected'), findsOneWidget);
    expect(find.text('1 of 3 selected'), findsNWidgets(2));
    expect(find.text('1 of 2 selected'), findsNWidgets(2));
    expect(
      tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .take(4)
          .map(
            (checkbox) => checkbox.value,
          ),
      everyElement(isNull),
    );
  });

  testWidgets('container IDs and explicit leaves retain distinct summaries', (
    tester,
  ) async {
    const nested = ExportSelectionDescriptor.collection(
      id: 'bookmarks',
      children: [
        ExportSelectionNode(
          id: 'group:one',
          children: [
            ExportSelectionNode(id: 'bookmark:a'),
            ExportSelectionNode(id: 'bookmark:b'),
          ],
        ),
      ],
    );

    Future<void> pump(Set<String> ids) => tester.pumpWidget(
      _app(
        ExportSelectionTree(
          descriptors: const [nested],
          selections: {
            'bookmarks': ExportNodeSelection.explicit('bookmarks', ids),
          },
          onToggleSource: (_) {},
          onToggleNode: (_, _) {},
          sourceLabel: (_) => 'Bookmark groups',
          presentation: const ExportSelectionPresentation(items: {}),
        ),
      ),
    );

    await pump({'bookmark:a', 'bookmark:b'});
    await tester.pumpAndSettle();
    expect(find.text('All Current'), findsNWidgets(2));

    await pump({'group:one'});
    await tester.pumpAndSettle();
    expect(find.text('All, Including Future Items'), findsOneWidget);
    expect(find.text('All Current'), findsOneWidget);
  });

  testWidgets('searches and feeds show subdued trailing profile names', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const descriptors = [
      ExportSelectionDescriptor.collection(
        id: 'pinned_searches',
        children: [
          ExportSelectionNode(
            id: 'folder:one',
            children: [ExportSelectionNode(id: 'search:one')],
          ),
        ],
      ),
      ExportSelectionDescriptor.collection(
        id: 'following_feeds',
        children: [ExportSelectionNode(id: 'feed:one')],
      ),
    ];
    const presentation = ExportSelectionPresentation(
      items: {
        'folder:one': ExportItemPresentation(label: 'Folder'),
        'search:one': ExportItemPresentation(
          label: 'Landscape',
          trailingLabel: 'A very long profile name that must fit',
        ),
        'feed:one': ExportItemPresentation(
          label: 'Landscape',
          trailingLabel: 'Another very long profile name that must fit',
        ),
      },
    );

    await tester.pumpWidget(
      _app(
        ExportSelectionTree(
          descriptors: descriptors,
          selections: const {
            'pinned_searches': ExportNodeSelection.all('pinned_searches'),
            'following_feeds': ExportNodeSelection.all('following_feeds'),
          },
          onToggleSource: (_) {},
          onToggleNode: (_, _) {},
          sourceLabel: (id) => id,
          presentation: presentation,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Folder'));
    await tester.pumpAndSettle();
    expect(find.text('Landscape'), findsNWidgets(2));
    final profileTexts =
        [
          'A very long profile name that must fit',
          'Another very long profile name that must fit',
        ].map(
          (label) => tester.widget<Text>(find.text(label)),
        );
    final expectedColor = Theme.of(
      tester.element(find.text('A very long profile name that must fit')),
    ).colorScheme.onSurfaceVariant.withValues(alpha: 0.72);
    expect(
      profileTexts.map((text) => text.style?.color),
      everyElement(expectedColor),
    );
    expect(
      profileTexts.map((text) => text.style?.fontSize),
      everyElement(
        Theme.of(
          tester.element(find.text('A very long profile name that must fit')),
        ).textTheme.bodySmall?.fontSize,
      ),
    );
    expect(profileTexts.map((text) => text.maxLines), everyElement(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Local Media is explicit in each manual export type', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          loggerProvider.overrideWithValue(AppLogger()),
          localMediaAvailableProvider.overrideWithValue(true),
          localMediaArchiveSizeProvider.overrideWith((_) => 2048),
          exportImportSourcesProvider.overrideWithValue(const [_FakeSource()]),
          exportSelectionPresentationProvider.overrideWithValue(
            const ExportSelectionPresentation(items: {}),
          ),
          exportTemplatesProvider.overrideWith(_FakeTemplatesNotifier.new),
        ],
        child: TranslationProvider(
          child: const MaterialApp(home: ExportFlowPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ExportFlowPage)),
    );
    expect(container.read(exportFlowProvider).includesLocalMedia, isFalse);
    await tester.tap(find.text('Include Local Media'));
    await tester.pumpAndSettle();
    expect(container.read(exportFlowProvider).includesLocalMedia, isTrue);
    expect(find.textContaining('Estimated size'), findsNothing);
    expect(
      container
          .read(exportSourceCatalogProvider)
          .selectionDescriptors
          .map((descriptor) => descriptor.id),
      isNot(contains(localMediaBackupSourceId)),
    );

    await tester.tap(find.text('Custom Export'));
    await tester.pumpAndSettle();
    expect(container.read(exportFlowProvider).includesLocalMedia, isFalse);
    final mediaCheckbox = find.widgetWithText(CheckboxListTile, 'Local Media');
    await tester.ensureVisible(mediaCheckbox);
    await tester.tap(mediaCheckbox);
    await tester.pumpAndSettle();
    expect(container.read(exportFlowProvider).includesLocalMedia, isTrue);
    final list = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    final estimate = find.text('Estimated size · 2.0 KB');
    final create = find.byKey(const ValueKey('create-custom-export'));
    await tester.scrollUntilVisible(create, 250, scrollable: list);
    expect(estimate, findsOneWidget);
    final settings = find.widgetWithText(CheckboxListTile, 'Settings');
    await tester.scrollUntilVisible(settings, -200, scrollable: list);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(create, 250, scrollable: list);
    expect(estimate, findsNothing);
    final mediaEstimate = find.text('Estimated Local Media size · 2.0 KB');
    expect(mediaEstimate, findsOneWidget);

    await tester.scrollUntilVisible(mediaCheckbox, -200, scrollable: list);
    await tester.tap(mediaCheckbox);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(create, 250, scrollable: list);
    expect(mediaEstimate, findsNothing);

    final mediaType = find.widgetWithText(
      RadioListTile<ManualExportType>,
      'Local Media',
    );
    await tester.scrollUntilVisible(
      mediaType,
      -250,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(mediaType);
    await tester.pumpAndSettle();
    expect(
      container.read(exportFlowProvider).type,
      ManualExportType.localMedia,
    );
    await tester.scrollUntilVisible(estimate, 200, scrollable: list);
    expect(estimate, findsOneWidget);
    expect(container.read(exportFlowProvider).includeCredentials, isFalse);
  });

  testWidgets('saving a template returns to the export form without errors', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          loggerProvider.overrideWithValue(AppLogger()),
          exportImportSourcesProvider.overrideWithValue(const [_FakeSource()]),
          exportSelectionPresentationProvider.overrideWithValue(
            const ExportSelectionPresentation(items: {}),
          ),
          exportTemplatesProvider.overrideWith(_FakeTemplatesNotifier.new),
        ],
        child: OKToast(
          child: TranslationProvider(
            child: const MaterialApp(home: ExportFlowPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Custom Export'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    final patternField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == 'Export file name (optional)',
    );
    final formScrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      patternField,
      350,
      scrollable: formScrollable,
    );
    expect(tester.widget<TextField>(patternField).controller!.text, isEmpty);
    expect(
      tester.widget<TextField>(patternField).decoration!.hintText,
      'boorusama-{timestamp}',
    );
    await tester.enterText(patternField, 'favorites-{date:yyyy-MM-dd}');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Save as Template'),
      500,
      scrollable: formScrollable,
    );
    await tester.tap(find.text('Save as Template'));
    await tester.pumpAndSettle();
    final dialog = find.byType(KurumiDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('Save as Template')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Cancel')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Save')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Save only')),
      findsNothing,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Save & export')),
      findsNothing,
    );
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      'QA bookmarks',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('QA bookmarks'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ExportFlowPage)),
    );
    final template = container
        .read(exportTemplatesProvider)
        .valueOrNull!
        .single;
    expect(template.fileNamePattern, 'favorites-{date:yyyy-MM-dd}');
    container
        .read(exportFlowProvider.notifier)
        .setFileNamePattern('other-{timestamp}');
    await tester.pumpAndSettle();
    container.read(exportFlowProvider.notifier).applyTemplate(template);
    await tester.pumpAndSettle();
    expect(
      container.read(exportFlowProvider).fileNamePattern,
      'favorites-{date:yyyy-MM-dd}',
    );
    expect(find.text('Saved on this device only.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('updating replaces the confirmed template and saves the draft', (
    tester,
  ) async {
    final first = _savedTemplate('first', 'Work backup');
    final second = _savedTemplate('second', 'Personal backup');
    final templates = _FakeTemplatesNotifier([first, second]);
    final container = await _pumpTemplateEditor(tester, templates);
    await tester.tap(_templateChip('first'));
    await tester.pumpAndSettle();
    expect(tester.widget<InputChip>(_templateChip('first')).selected, isTrue);

    final flow = container.read(exportFlowProvider.notifier);
    flow
      ..toggleSource(const _FakeCollectionSource().selectionDescriptor)
      ..toggleSource(const _FakeSource('profiles').selectionDescriptor)
      ..setIncludeCredentials(true)
      ..setFileNamePattern('work-{date:yyyy-MM-dd}')
      ..setItemRecommendedAction('bookmarks', 'one', ImportAction.skip);
    await tester.pumpAndSettle();

    await _tapExportAction(tester, 'Update Template');
    expect(
      _dialogText(
        'Replace the saved settings for “Work backup” with your current settings?',
      ),
      findsOneWidget,
    );
    await tester.tap(_dialogText('Cancel'));
    await tester.pumpAndSettle();
    expect(templates.items, [first, second]);
    expect(flow.hasUnsavedTemplateEdits, isTrue);

    templates.failNextWrite = true;
    await _tapExportAction(tester, 'Update Template');
    await tester.tap(_dialogText('Update'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not save the template. Try again.'),
      findsOneWidget,
    );
    expect(templates.items, [first, second]);
    expect(flow.hasUnsavedTemplateEdits, isTrue);

    await _tapExportAction(tester, 'Update Template');
    await tester.tap(_dialogText('Update'));
    await tester.pumpAndSettle();
    expect(templates.items, hasLength(2));
    expect(templates.items[1], second);
    final updated = templates.items.first;
    expect(updated.id, 'first');
    expect(updated.name, 'Work backup');
    expect(updated.selection.nodes, const {
      'settings': ExportNodeSelection.leaf('settings'),
      'bookmarks': ExportNodeSelection.all('bookmarks'),
      'profiles': ExportNodeSelection.leaf('profiles'),
    });
    expect(updated.fileNamePattern, 'work-{date:yyyy-MM-dd}');
    expect(updated.includeCredentials, isTrue);
    expect(updated.recommendedActions, first.recommendedActions);
    expect(updated.itemRecommendedActions, const {
      'bookmarks': {'one': ImportAction.skip},
    });
    expect(flow.hasUnsavedTemplateEdits, isFalse);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets(
    'New Template retains the name on failure and accepts duplicates',
    (
      tester,
    ) async {
      final original = _savedTemplate('original', 'Work backup');
      final templates = _FakeTemplatesNotifier([original]);
      final container = await _pumpTemplateEditor(tester, templates);
      await tester.tap(_templateChip('original'));
      await tester.pumpAndSettle();
      final flow = container.read(exportFlowProvider.notifier);
      flow.setFileNamePattern('copy-{timestamp}');
      await tester.pumpAndSettle();

      await _tapExportAction(tester, 'New Template');
      expect(_dialogText('New Template'), findsOneWidget);
      final nameField = find.descendant(
        of: find.byType(KurumiDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(nameField, original.name);
      await tester.pumpAndSettle();
      templates.failNextWrite = true;
      await tester.tap(_dialogText('Save'));
      await tester.pumpAndSettle();
      expect(
        _dialogText('Could not save the template. Try again.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(nameField).controller!.text,
        original.name,
      );
      expect(templates.items, [original]);
      expect(container.read(exportFlowProvider).loadedTemplateId, original.id);
      expect(flow.hasUnsavedTemplateEdits, isTrue);

      await tester.tap(_dialogText('Save'));
      await tester.pumpAndSettle();
      expect(templates.items, hasLength(2));
      expect(templates.items.first, original);
      final copy = templates.items.last;
      expect(copy.id, isNot(original.id));
      expect(copy.name, original.name);
      expect(copy.fileNamePattern, 'copy-{timestamp}');
      expect(container.read(exportFlowProvider).loadedTemplateId, copy.id);
      expect(flow.hasUnsavedTemplateEdits, isFalse);
      expect(find.byType(KurumiDialog), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 4));
    },
  );

  testWidgets('switching a dirty draft requires explicit confirmation', (
    tester,
  ) async {
    final first = _savedTemplate('first', 'First');
    final second = _savedTemplate('second', 'Second');
    final templates = _FakeTemplatesNotifier([first, second]);
    final container = await _pumpTemplateEditor(tester, templates);
    final flow = container.read(exportFlowProvider.notifier);
    await tester.tap(_templateChip('first'));
    await tester.pumpAndSettle();
    await tester.tap(_templateChip('second'));
    await tester.pumpAndSettle();
    expect(find.byType(KurumiDialog), findsNothing);
    expect(container.read(exportFlowProvider).loadedTemplateId, second.id);

    flow.setFileNamePattern('unsaved-{timestamp}');
    await tester.pumpAndSettle();
    await tester.tap(_templateChip('second'));
    await tester.pumpAndSettle();
    expect(find.byType(KurumiDialog), findsNothing);
    await tester.tap(_templateChip('first'));
    await tester.pumpAndSettle();
    expect(
      _dialogText('Discard your unsaved edits and load “First”?'),
      findsOneWidget,
    );
    await tester.tap(_dialogText('Cancel'));
    await tester.pumpAndSettle();
    final draft = container.read(exportFlowProvider);
    expect(draft.loadedTemplateId, second.id);
    expect(draft.fileNamePattern, 'unsaved-{timestamp}');

    await tester.tap(_templateChip('first'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Switch Template'),
    );
    await tester.pumpAndSettle();
    expect(container.read(exportFlowProvider).loadedTemplateId, first.id);
    expect(
      container.read(exportFlowProvider).fileNamePattern,
      first.fileNamePattern,
    );
    expect(templates.items, [first, second]);
  });

  for (final deletedWhileFull in [false, true]) {
    testWidgets(
      'switching export modes preserves the custom draft (template deleted: $deletedWhileFull)',
      (tester) async {
        final original = _savedTemplate('original', 'Work backup');
        final templates = _FakeTemplatesNotifier([original]);
        final container = await _pumpTemplateEditor(tester, templates);
        await tester.tap(_templateChip(original.id));
        await tester.pumpAndSettle();
        final flow = container.read(exportFlowProvider.notifier);
        flow
          ..toggleSource(const _FakeSource('profiles').selectionDescriptor)
          ..setIncludeCredentials(true)
          ..setFileNamePattern('custom-{timestamp}')
          ..setItemRecommendedAction('profiles', 'one', ImportAction.skip);
        await tester.pumpAndSettle();
        final draft = container.read(exportFlowProvider);

        await tester.tap(find.text('Full Export'));
        await tester.pumpAndSettle();
        final full = container.read(exportFlowProvider);
        expect(full.isFull, isTrue);
        expect(full.includeCredentials, isTrue);
        expect(full.recommendedActions, isEmpty);
        expect(full.itemRecommendedActions, isEmpty);
        flow.setFileNamePattern('full-{timestamp}');
        if (deletedWhileFull) await templates.delete(original.id);
        await tester.pumpAndSettle();

        flow.useType(ManualExportType.localMedia);
        await tester.pumpAndSettle();
        final media = container.read(exportFlowProvider);
        expect(media.type, ManualExportType.localMedia);
        expect(media.includeCredentials, isFalse);

        await tester.tap(find.text('Custom Export'));
        await tester.pumpAndSettle();
        final restored = container.read(exportFlowProvider);
        expect(
          restored.loadedTemplateId,
          deletedWhileFull ? null : original.id,
        );
        expect(restored.nodes, draft.nodes);
        expect(restored.includeCredentials, draft.includeCredentials);
        expect(restored.fileNamePattern, draft.fileNamePattern);
        expect(restored.recommendedActions, draft.recommendedActions);
        expect(restored.itemRecommendedActions, draft.itemRecommendedActions);
        expect(flow.hasUnsavedTemplateEdits, isTrue);
        expect(templates.items, deletedWhileFull ? isEmpty : [original]);
      },
    );
  }

  testWidgets('only a successful delete detaches the active template', (
    tester,
  ) async {
    final original = _savedTemplate('original', 'Work backup');
    final templates = _FakeTemplatesNotifier([original]);
    final container = await _pumpTemplateEditor(tester, templates);
    await tester.tap(_templateChip('original'));
    await tester.pumpAndSettle();
    container.read(exportFlowProvider.notifier).setFileNamePattern('draft');
    await tester.pumpAndSettle();

    templates.failNextWrite = true;
    await tester.tap(find.byTooltip('Delete Template'));
    await tester.pumpAndSettle();
    expect(_dialogText('Delete Template'), findsOneWidget);
    expect(
      _dialogText('Delete “Work backup” from saved templates?'),
      findsOneWidget,
    );
    expect(templates.items, [original]);
    await tester.tap(_dialogText('Cancel'));
    await tester.pumpAndSettle();
    expect(templates.items, [original]);
    expect(container.read(exportFlowProvider).loadedTemplateId, original.id);
    expect(container.read(exportFlowProvider).fileNamePattern, 'draft');

    await tester.tap(find.byTooltip('Delete Template'));
    await tester.pumpAndSettle();
    await tester.tap(_dialogText('Delete'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not delete the template. Try again.'),
      findsOneWidget,
    );
    expect(templates.items, [original]);
    expect(container.read(exportFlowProvider).loadedTemplateId, original.id);

    await tester.tap(find.byTooltip('Delete Template'));
    await tester.pumpAndSettle();
    await tester.tap(_dialogText('Delete'));
    await tester.pumpAndSettle();
    expect(templates.items, isEmpty);
    final draft = container.read(exportFlowProvider);
    expect(draft.loadedTemplateId, isNull);
    expect(draft.fileNamePattern, 'draft');
    expect(draft.nodes, original.selection.nodes);
    expect(draft.recommendedActions, original.recommendedActions);
    await _tapExportAction(tester, 'Save as Template');
    expect(_dialogText('Save as Template'), findsOneWidget);
    await tester.tap(_dialogText('Cancel'));
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('a template deleted during update confirmation stays deleted', (
    tester,
  ) async {
    final original = _savedTemplate('original', 'Work backup');
    final templates = _FakeTemplatesNotifier([original]);
    final container = await _pumpTemplateEditor(tester, templates);
    await tester.tap(_templateChip('original'));
    await tester.pumpAndSettle();
    container.read(exportFlowProvider.notifier).setFileNamePattern('draft');
    await tester.pumpAndSettle();

    await _tapExportAction(tester, 'Update Template');
    await templates.delete(original.id);
    await tester.pumpAndSettle();
    await tester.tap(_dialogText('Update'));
    await tester.pumpAndSettle();
    expect(find.text('This template is no longer available.'), findsOneWidget);
    expect(templates.items, isEmpty);
    expect(container.read(exportFlowProvider).fileNamePattern, 'draft');
    expect(container.read(exportFlowProvider).loadedTemplateId, isNull);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('suggested actions use the standard settings selector', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          loggerProvider.overrideWithValue(AppLogger()),
          exportImportSourcesProvider.overrideWithValue(
            const [_FakeCollectionSource()],
          ),
          exportSelectionPresentationProvider.overrideWithValue(
            const ExportSelectionPresentation(
              items: {
                'one': ExportItemPresentation(label: 'Favorites'),
              },
            ),
          ),
          exportTemplatesProvider.overrideWith(_FakeTemplatesNotifier.new),
        ],
        child: TranslationProvider(
          child: const MaterialApp(home: ExportFlowPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Custom Export'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suggested Import Behavior'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('recommendation:bookmarks')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DropdownButton<ImportAction?>), findsNothing);
    expect(
      find.byWidgetPredicate((widget) => widget is KurumiSettingsTile),
      findsOneWidget,
    );
  });

  testWidgets(
    'suggested actions reveal selected items through their hierarchy',
    (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loggerProvider.overrideWithValue(AppLogger()),
            exportImportSourcesProvider.overrideWithValue(
              const [_FakeFollowingTopicSource()],
            ),
            exportSelectionPresentationProvider.overrideWithValue(
              const ExportSelectionPresentation(
                items: {
                  'folder:one': ExportItemPresentation(label: 'Landscapes'),
                  'search:one': ExportItemPresentation(
                    label: 'Blue sky',
                    trailingLabel: 'Profile A',
                  ),
                  'search:two': ExportItemPresentation(
                    label: 'Sunset',
                    trailingLabel: 'Profile B',
                  ),
                },
              ),
            ),
            exportTemplatesProvider.overrideWith(_FakeTemplatesNotifier.new),
          ],
          child: TranslationProvider(
            child: const MaterialApp(home: ExportFlowPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Custom Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suggested Import Behavior'));
      await tester.pumpAndSettle();

      final recommendations = find.byKey(
        const ValueKey('recommendation:pinned_searches'),
      );
      expect(
        find.descendant(
          of: recommendations,
          matching: find.text('Landscapes'),
        ),
        findsNothing,
      );
      await tester.tap(recommendations);
      await tester.pumpAndSettle();
      final folder = find.descendant(
        of: recommendations,
        matching: find.text('Landscapes'),
      );
      expect(folder, findsOneWidget);
      expect(
        find.descendant(of: recommendations, matching: find.text('Blue sky')),
        findsNothing,
      );

      await tester.tap(folder);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: recommendations, matching: find.text('Blue sky')),
        findsWidgets,
      );
      expect(
        find.descendant(of: recommendations, matching: find.text('Sunset')),
        findsWidgets,
      );
      expect(
        find.descendant(of: recommendations, matching: find.text('Profile A')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: recommendations, matching: find.text('Profile B')),
        findsOneWidget,
      );
    },
  );

  testWidgets('ready exports summarize the selection and allow editing', (
    tester,
  ) async {
    var edited = false;
    await tester.pumpWidget(
      _app(
        ExportReadySummary(
          state: const ExportFlowState(
            isFull: false,
            nodes: {
              'bookmarks': ExportNodeSelection.explicit('bookmarks', {'one'}),
            },
            includeCredentials: false,
            status: ExportFlowStatus.ready,
            packagePath: '/tmp/test.bsexport',
          ),
          descriptors: const [descriptor],
          sourceLabel: (_) => 'Bookmark groups',
          onEdit: () => edited = true,
        ),
      ),
    );

    expect(find.text('Custom Export'), findsOneWidget);
    expect(find.text('Bookmark groups · 1 selected'), findsOneWidget);
    await tester.tap(find.text('Edit Selection'));
    expect(edited, true);
  });

  testWidgets('ready summary preserves dynamic-all and leaf meaning', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        ExportReadySummary(
          state: const ExportFlowState(
            isFull: false,
            nodes: {
              'bookmarks': ExportNodeSelection.all('bookmarks'),
              'settings': ExportNodeSelection.leaf('settings'),
            },
            includeCredentials: false,
            status: ExportFlowStatus.ready,
            packagePath: '/tmp/test.bsexport',
          ),
          descriptors: const [
            descriptor,
            ExportSelectionDescriptor.leaf(id: 'settings'),
          ],
          sourceLabel: (id) => switch (id) {
            'bookmarks' => 'Bookmark groups',
            _ => 'Settings',
          },
          onEdit: () {},
        ),
      ),
    );

    expect(
      find.text('Bookmark groups · All, Including Future Items'),
      findsOneWidget,
    );
    expect(find.text('Settings · Selected'), findsOneWidget);
  });

  testWidgets('copying a full export requires confirmation every time', (
    tester,
  ) async {
    final clipboard = _ExportCopyClipboard();
    await _pumpReadyExport(tester, clipboard: clipboard, sensitive: true);
    final copy = find.text('Copy as Base64');

    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(find.text('Copy export with credentials?'), findsOneWidget);
    expect(find.textContaining('Base64 is not encryption'), findsOneWidget);
    expect(clipboard.writes, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(clipboard.writes, isEmpty);

    await tester.tap(copy);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Copy'));
    await tester.pumpAndSettle();
    expect(clipboard.writes, [
      (text: '${kExportClipboardPrefix}AAEC', sensitive: true),
    ]);

    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(find.text('Copy export with credentials?'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(clipboard.writes, hasLength(1));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('credential-free copy has no confirmation', (tester) async {
    final clipboard = _ExportCopyClipboard();
    await _pumpReadyExport(tester, clipboard: clipboard, sensitive: false);

    await tester.tap(find.text('Copy as Base64'));
    await tester.pumpAndSettle();
    expect(find.text('Copy export with credentials?'), findsNothing);
    expect(clipboard.writes.single.sensitive, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('leaving the completion page cancels a pending clipboard write', (
    tester,
  ) async {
    final clipboard = _ExportCopyClipboard();
    final readStarted = Completer<void>();
    final contents = Completer<Uint8List>();
    await _pumpReadyExport(
      tester,
      clipboard: clipboard,
      sensitive: true,
      fs: _SmallExportFile(() {
        readStarted.complete();
        return contents.future;
      }),
    );
    await tester.tap(find.text('Copy as Base64'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Copy'));
    await tester.pumpAndSettle();
    expect(readStarted.isCompleted, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    contents.complete(Uint8List.fromList([0, 1, 2]));
    await tester.pumpAndSettle();
    expect(clipboard.writes, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('clipboard errors show only safe feedback', (tester) async {
    const marker = 'synthetic-sensitive-error-details';
    final debugMessages = <String>[];
    final previousDebugPrint = debugPrint;
    final logger = AppLogger();
    addTearDown(logger.dispose);
    final clipboard = _ExportCopyClipboard(error: StateError(marker));
    debugPrint = (message, {wrapWidth}) {
      if (message != null) debugMessages.add(message);
    };
    try {
      await _pumpReadyExport(
        tester,
        clipboard: clipboard,
        sensitive: true,
        logger: logger,
      );

      await tester.tap(find.text('Copy as Base64'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Copy'));
      await tester.pump();
      await tester.pump();

      expect(
        find.text('Could not copy the export. Try again.'),
        findsOneWidget,
      );
      expect(find.textContaining(marker), findsNothing);
      expect(debugMessages.join('\n'), isNot(contains(marker)));
      expect(logger.logs, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
    } finally {
      debugPrint = previousDebugPrint;
    }
  });
}

Widget _app(Widget child) => TranslationProvider(
  child: MaterialApp(home: Scaffold(body: child)),
);

Future<ProviderContainer> _pumpTemplateEditor(
  WidgetTester tester,
  _FakeTemplatesNotifier templates,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        loggerProvider.overrideWithValue(AppLogger()),
        exportImportSourcesProvider.overrideWithValue(
          const [
            _FakeSource(),
            _FakeCollectionSource(),
            _FakeSource('profiles'),
          ],
        ),
        exportSelectionPresentationProvider.overrideWithValue(
          const ExportSelectionPresentation(items: {}),
        ),
        exportTemplatesProvider.overrideWith(() => templates),
      ],
      child: OKToast(
        child: TranslationProvider(
          child: const MaterialApp(home: ExportFlowPage()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Custom Export'));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(ExportFlowPage)));
}

Finder _templateChip(String id) => find.byKey(ValueKey(id));

Finder _dialogText(String text) =>
    find.descendant(of: find.byType(KurumiDialog), matching: find.text(text));

Future<void> _tapExportAction(WidgetTester tester, String label) async {
  final action = find.widgetWithText(OutlinedButton, label);
  await tester.scrollUntilVisible(
    action,
    250,
    scrollable: find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
}

ExportTemplate _savedTemplate(String id, String name) => ExportTemplate(
  id: id,
  name: name,
  selection: ExportSelection.custom(const {
    'settings': ExportNodeSelection.leaf('settings'),
  }),
  fileNamePattern: '$id-{timestamp}',
  recommendedActions: const {'settings': ImportAction.merge},
);

Future<void> _pumpReadyExport(
  WidgetTester tester, {
  required _ExportCopyClipboard clipboard,
  required bool sensitive,
  AppLogger? logger,
  AppFileSystem fs = const _SmallExportFile(),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        loggerProvider.overrideWithValue(logger ?? AppLogger()),
        exportImportSourcesProvider.overrideWithValue(const []),
        exportSelectionPresentationProvider.overrideWithValue(
          const ExportSelectionPresentation(items: {}),
        ),
        exportFlowProvider.overrideWith(() => _ReadyExportNotifier(sensitive)),
        exportClipboardServiceProvider.overrideWithValue(
          ExportClipboardService(
            fs: fs,
            clipboard: clipboard,
          ),
        ),
      ],
      child: OKToast(
        child: TranslationProvider(
          child: const MaterialApp(home: ExportFlowPage()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Copy as Base64'));
}

class _ReadyExportNotifier extends ExportFlowNotifier {
  _ReadyExportNotifier(this.sensitive);

  final bool sensitive;

  @override
  ExportFlowState build() => ExportFlowState(
    isFull: sensitive,
    nodes: const {},
    includeCredentials: sensitive,
    status: ExportFlowStatus.ready,
    packagePath: 'fixture.bsexport',
    packageContainsCredentials: sensitive,
  );
}

class _SmallExportFile extends IoFileSystem {
  const _SmallExportFile([this.read]);

  final Future<Uint8List> Function()? read;

  @override
  Future<int> fileSize(String path) async => 3;

  @override
  Future<Uint8List> readBytes(String path) async =>
      read?.call() ?? Uint8List.fromList([0, 1, 2]);
}

class _ExportCopyClipboard implements ExportClipboardPort {
  _ExportCopyClipboard({this.error});

  final Error? error;
  final writes = <({String text, bool sensitive})>[];

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String value, {required bool sensitive}) async {
    if (error case final error?) throw error;
    writes.add((text: value, sensitive: sensitive));
  }
}

class _FakeSource implements ExportImportSource {
  const _FakeSource([this.id = 'settings']);

  @override
  final String id;

  @override
  int get priority => 0;

  @override
  int get schemaVersion => 1;

  @override
  ExportSelectionDescriptor get selectionDescriptor =>
      ExportSelectionDescriptor.leaf(id: id);

  @override
  Future<ExportSourceSnapshot> capture(ExportSourceRequest request) {
    throw UnimplementedError();
  }
}

class _FakeCollectionSource implements ExportImportSource {
  const _FakeCollectionSource();

  @override
  String get id => 'bookmarks';

  @override
  int get priority => 0;

  @override
  int get schemaVersion => 1;

  @override
  ExportSelectionDescriptor get selectionDescriptor =>
      const ExportSelectionDescriptor.collection(
        id: 'bookmarks',
        childIds: {'one'},
      );

  @override
  Future<ExportSourceSnapshot> capture(ExportSourceRequest request) {
    throw UnimplementedError();
  }
}

class _FakeFollowingTopicSource implements ExportImportSource {
  const _FakeFollowingTopicSource();

  @override
  String get id => 'pinned_searches';

  @override
  int get priority => 0;

  @override
  int get schemaVersion => 1;

  @override
  ExportSelectionDescriptor get selectionDescriptor =>
      const ExportSelectionDescriptor.collection(
        id: 'pinned_searches',
        children: [
          ExportSelectionNode(
            id: 'folder:one',
            children: [
              ExportSelectionNode(id: 'search:one'),
              ExportSelectionNode(id: 'search:two'),
            ],
          ),
        ],
      );

  @override
  Future<ExportSourceSnapshot> capture(ExportSourceRequest request) {
    throw UnimplementedError();
  }
}

class _FakeTemplatesNotifier extends ExportTemplatesNotifier {
  _FakeTemplatesNotifier([this.initial = const []]);

  final List<ExportTemplate> initial;
  var failNextWrite = false;

  List<ExportTemplate> get items => state.valueOrNull!;

  @override
  Future<List<ExportTemplate>> build() async => initial;

  @override
  Future<void> save(ExportTemplate template) async {
    _checkWrite();
    state = AsyncData([...items, template]);
  }

  @override
  Future<void> replace(ExportTemplate template) async {
    _checkWrite();
    state = AsyncData([
      for (final item in items)
        if (item.id == template.id) template else item,
    ]);
  }

  @override
  Future<void> delete(String id) async {
    _checkWrite();
    state = AsyncData(items.where((item) => item.id != id).toList());
  }

  void _checkWrite() {
    if (!failNextWrite) return;
    failNextWrite = false;
    throw StateError('Template write failed');
  }
}
