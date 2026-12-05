// Package imports:
import 'package:equatable/equatable.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../widgets/widgets.dart';

class SettingsPageScaffold extends StatelessWidget {
  const SettingsPageScaffold({
    required this.title,
    required this.children,
    super.key,
    this.padding,
  });

  final List<Widget> children;
  final Widget title;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Kurumi.themeOf(context);
    return ConditionalParentWidget(
      condition: !SettingsPageScope.hostsHeader(context),
      conditionalBuilder: (child) => Scaffold(
        appBar: KurumiAppBar(
          title: title,
        ),
        body: child,
      ),
      child: SafeArea(
        bottom: false,
        child: Container(
          constraints: const BoxConstraints(
            maxWidth: 600,
          ),
          child: Theme(
            data: theme.copyWith(
              listTileTheme: theme.listTileTheme.copyWith(
                contentPadding: EdgeInsets.zero,
              ),
            ),
            child: ListView(
              padding: (padding ?? const EdgeInsets.symmetric(horizontal: 16))
                  .add(
                    EdgeInsets.only(
                      bottom: MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
              shrinkWrap: true,
              primary: false,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class SettingEntry {
  const SettingEntry({
    required this.id,
    required this.title,
    required this.content,
    required this.icon,
    required this.name,
    this.parentId,
    this.headerActions = const [],
  });

  final String id;
  final String title;
  final Widget content;
  final Object icon;
  final String name;
  final String? parentId;
  final List<Widget> headerActions;
}

class SettingsPageNavigationScope extends InheritedWidget {
  const SettingsPageNavigationScope({
    required this.openDestination,
    required super.child,
    this.applicationNavigator,
    super.key,
  });

  final void Function(String destinationId) openDestination;
  final NavigatorState? applicationNavigator;

  static SettingsPageNavigationScope of(BuildContext context) {
    final item = context
        .dependOnInheritedWidgetOfExactType<SettingsPageNavigationScope>();

    if (item == null) {
      throw FlutterError(
        'SettingsPageNavigationScope.of was called with a context that '
        'does not contain a SettingsPageNavigationScope.',
      );
    }

    return item;
  }

  static NavigatorState applicationNavigatorOf(BuildContext context) =>
      of(context).applicationNavigator ??
      Navigator.of(context, rootNavigator: true);

  @override
  bool updateShouldNotify(SettingsPageNavigationScope oldWidget) {
    return openDestination != oldWidget.openDestination ||
        applicationNavigator != oldWidget.applicationNavigator;
  }
}

class SettingEntryIcon extends StatelessWidget {
  const SettingEntryIcon({
    required this.icon,
    super.key,
  });

  final Object icon;

  @override
  Widget build(BuildContext context) {
    return switch (icon) {
      final FaIconData faIcon => FaIcon(faIcon),
      final IconData iconData => Icon(iconData),
      final Widget widget => widget,
      _ => const SizedBox.shrink(),
    };
  }
}

class SettingsPageOptions extends Equatable {
  const SettingsPageOptions({
    required this.showIcon,
    required this.dense,
  });

  final bool showIcon;
  final bool dense;

  @override
  List<Object?> get props => [showIcon, dense];
}

class SettingsPageDynamicOptions extends Equatable {
  const SettingsPageDynamicOptions({
    this.scrollTo,
    this.showSearch = false,
  });

  final String? scrollTo;
  final bool showSearch;

  @override
  List<Object?> get props => [scrollTo, showSearch];
}

class SettingsPageDynamicScope extends InheritedWidget {
  const SettingsPageDynamicScope({
    required this.options,
    required super.child,
    super.key,
  });

  static SettingsPageDynamicScope of(BuildContext context) {
    final item = context
        .dependOnInheritedWidgetOfExactType<SettingsPageDynamicScope>();

    if (item == null) {
      throw FlutterError(
        'SettingsPageDynamicScope.of was called with a context that '
        'does not contain a SettingsPageDynamicScope.',
      );
    }

    return item;
  }

  final SettingsPageDynamicOptions options;

  @override
  bool updateShouldNotify(SettingsPageDynamicScope oldWidget) {
    return options != oldWidget.options;
  }
}

class SettingsPageScope extends InheritedWidget {
  const SettingsPageScope({
    required this.options,
    required super.child,
    super.key,
  });

  static SettingsPageScope of(BuildContext context) {
    final item = context
        .dependOnInheritedWidgetOfExactType<SettingsPageScope>();

    if (item == null) {
      throw FlutterError(
        'SettingsPageScope.of was called with a context that '
        'does not contain a SettingsPageScope.',
      );
    }

    return item;
  }

  static SettingsPageScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<SettingsPageScope>();
  }

  // Pages inside the settings shell use the shell's header instead of their own
  // app bar.
  static bool hostsHeader(BuildContext context) => maybeOf(context) != null;

  final SettingsPageOptions options;

  @override
  bool updateShouldNotify(SettingsPageScope oldWidget) {
    return options != oldWidget.options;
  }
}
