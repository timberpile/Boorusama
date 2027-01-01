import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

import '../../../../navigation/page_presentation_profile.dart';
import '../../../../settings/src/types/viewer_toolbar_layout.dart';
import '../../../../widgets/adaptive_button_row.dart';
import '../../../../widgets/booru_menu_button_row.dart';

export '../../../../settings/src/types/viewer_toolbar_layout.dart';

/// Viewer-only identity and menu presentation; other adaptive rows are unchanged.
class ViewerToolbarButtonData extends ButtonData {
  const ViewerToolbarButtonData({
    required this.action,
    required super.widget,
    required super.title,
    super.icon,
    super.onTap,
    super.enabled,
    super.required,
    super.placement,
    super.overflowEntries,
    this.menuBuilder,
    this.legacyMenuActions = const [],
  });

  final ViewerToolbarAction action;

  /// Reuses real action controls, including loading and quality submenus.
  final Widget Function(BuildContext, VoidCallback closeMenu)? menuBuilder;
  final List<ButtonData> legacyMenuActions;
}

class ViewerToolbarSimpleButtonData extends ViewerToolbarButtonData {
  ViewerToolbarSimpleButtonData({
    required super.action,
    required IconData icon,
    required super.title,
    required VoidCallback onPressed,
    super.placement,
    super.required,
  }) : super(
         widget: IconButton(
           tooltip: title,
           icon: Icon(icon),
           onPressed: onPressed,
         ),
         icon: Icon(icon),
         onTap: onPressed,
       );
}

final viewerToolbarLayoutProvider = Provider<ViewerToolbarLayout?>(
  (ref) => ref.watch(
    pagePresentationProfileProvider.select(
      (profile) => profile?.viewerConfigs?.toolbarLayout,
    ),
  ),
  dependencies: [pagePresentationProfileProvider],
);

class CustomizablePostToolbar extends ConsumerWidget {
  const CustomizablePostToolbar({
    required this.buttons,
    this.maxVisibleButtons,
    this.allowCustomization = true,
    super.key,
  });

  final List<ButtonData> buttons;
  final int? maxVisibleButtons;
  final bool allowCustomization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(viewerToolbarLayoutProvider);
    // Group viewers supply required controls beyond the saved action catalog.
    if (layout == null || !allowCustomization) {
      final entries = [
        for (final button in buttons) ...[
          button,
          if (button is ViewerToolbarButtonData) ...button.legacyMenuActions,
        ],
      ];
      Widget row({double? buttonWidth}) => BooruMenuButtonRow(
        crossAxisAlignment: CrossAxisAlignment.start,
        maxVisibleButtons: maxVisibleButtons,
        invokeAfterClose: true,
        buttonWidth: buttonWidth,
        buttons: entries,
      );

      if (!entries.whereType<ViewerToolbarButtonData>().any(
        (entry) => entry.action == ViewerToolbarAction.vote,
      )) {
        if (!entries.whereType<ViewerToolbarButtonData>().any(
          (entry) => entry.action == ViewerToolbarAction.favorite,
        )) {
          return row();
        }
        return LayoutBuilder(
          builder: (_, constraints) {
            final capacity = viewerToolbarCapacity(constraints.maxWidth - 24);
            final fits = capacity >= entries.where((b) => b.required).length;
            return row(buttonWidth: fits && capacity > 0 ? 48 : null);
          },
        );
      }
      return LayoutBuilder(
        builder: (context, constraints) => row(
          buttonWidth: ((constraints.maxWidth - 24) / entries.length).clamp(
            48.0,
            150.0,
          ),
        ),
      );
    }
    return ConfiguredPostToolbar(layout: layout, buttons: buttons);
  }
}

/// Shared with the editor preview. Callers key by post/profile to discard menus
/// belonging to a previous post. Preferences never change while fitting a row.
class ConfiguredPostToolbar extends StatefulWidget {
  const ConfiguredPostToolbar({
    required this.layout,
    required this.buttons,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    super.key,
  });

  final ViewerToolbarLayout layout;
  final List<ButtonData> buttons;
  final EdgeInsetsGeometry padding;

  @override
  State<ConfiguredPostToolbar> createState() => _ConfiguredPostToolbarState();
}

class _ConfiguredPostToolbarState extends State<ConfiguredPostToolbar> {
  final _menu = AnchorController();

  @override
  void didUpdateWidget(ConfiguredPostToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // An open overlay must not retain callbacks or loading/authentication state
    // from a previous engine build, even when the available action IDs match.
    if (oldWidget.layout != widget.layout ||
        oldWidget.buttons != widget.buttons) {
      _menu.hide();
    }
  }

  @override
  void dispose() {
    _menu.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // An anchor can live above a mixed viewer's per-post provider scope.
    final container = ProviderScope.containerOf(context, listen: false);
    final byAction = {
      for (final button in widget.buttons.whereType<ViewerToolbarButtonData>())
        button.action: button,
    };
    final fixed = widget.buttons
        .where((button) => button is! ViewerToolbarButtonData)
        .toList();

    return Padding(
      padding: widget.padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final projected = widget.layout.project(
            byAction.keys.toSet(),
            capacity: viewerToolbarCapacity(constraints.maxWidth),
          );
          final more = <ButtonData>[
            for (final id in projected.more) byAction[id]!,
            ...fixed,
          ];
          return Row(
            // Physical slots: More stays right; labels retain locale direction.
            textDirection: TextDirection.ltr,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (projected.toolbar.isEmpty)
                const Spacer()
              else
                Expanded(
                  child: Row(
                    textDirection: TextDirection.ltr,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (index, id) in projected.toolbar.indexed) ...[
                        if (index > 0) const SizedBox(width: 8),
                        Expanded(
                          child: ConstrainedBox(
                            key: ValueKey('viewer-toolbar-${id.name}'),
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Center(
                              heightFactor: 1,
                              child: byAction[id]!.widget,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              SizedBox(width: math.min(8, constraints.maxWidth)),
              SizedBox(
                width: math.min(48, math.max(0, constraints.maxWidth - 8)),
                child: KurumiAnchor(
                  controller: _menu,
                  spacing: 8,
                  constrainToViewport: true,
                  overlayBuilder: (context) => UncontrolledProviderScope(
                    container: container,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.min(
                          320,
                          MediaQuery.sizeOf(context).width,
                        ),
                        maxHeight: math.max(
                          0,
                          MediaQuery.sizeOf(context).height -
                              MediaQuery.viewInsetsOf(context).bottom -
                              MediaQuery.paddingOf(context).vertical -
                              24,
                        ),
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final button in more) _entry(context, button),
                          ],
                        ),
                      ),
                    ),
                  ),
                  child: IconButton(
                    key: const Key('viewer-toolbar-more'),
                    tooltip: context.t.generic.action.more,
                    constraints: const BoxConstraints(
                      minHeight: 48,
                      minWidth: 48,
                    ),
                    onPressed: more.isEmpty ? null : _menu.toggle,
                    icon: const Icon(Icons.more_horiz),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _entry(BuildContext context, ButtonData button) {
    if (button.overflowEntries.isNotEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in button.overflowEntries)
            MergeSemantics(child: _menuRow(entry, closeOnTap: true)),
        ],
      );
    }
    if (button is ViewerToolbarButtonData && button.menuBuilder != null) {
      return KeyedSubtree(
        key: ValueKey('viewer-toolbar-menu-${button.action.name}'),
        child: button.menuBuilder!(context, _menu.hide),
      );
    }
    return _menuRow(button);
  }

  Widget _menuRow(KurumiButtonData button, {bool closeOnTap = false}) {
    final onTap = button.enabled ? button.onTap : null;
    return KurumiPopupMenuItem(
      key: button is ViewerToolbarButtonData
          ? ValueKey('viewer-toolbar-menu-${button.action.name}')
          : null,
      title: Text(button.title),
      icon: button.icon,
      hideOnTap: !closeOnTap,
      onTap: onTap != null && closeOnTap
          ? () {
              if (!_menu.isShowing) return;
              _menu.hide();
              onTap();
            }
          : onTap,
    );
  }
}
