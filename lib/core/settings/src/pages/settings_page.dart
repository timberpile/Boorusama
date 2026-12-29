// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/cupertino.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/app_update/src/providers.dart';
import '../../../../foundation/info/app_info.dart';
import '../../../../foundation/info/package_info.dart';
import '../../../../foundation/url_launcher.dart';
import '../../../analytics/providers.dart';
import '../../../build_info/providers.dart';
import '../../../backups/mitemite/mitemite_icon.dart';
import '../../../backups/mitemite/page.dart';
import '../../../changelogs/routes.dart';
import '../../../debug/routes.dart';
import '../../../developer_options/l10n.dart';
import '../../../developer_options/rule34video_request_hud.dart';
import '../../../developer_options/widgets.dart';
import '../../../premiums/providers.dart';
import '../../../navigation/profile_management_page.dart';
import '../../../premiums/routes.dart';
import '../../../premiums/types.dart';
import '../../../search/following_topics/src/compatibility/topic_storage_contract.dart';
import '../providers/settings_navigation_provider.dart';
import '../providers/settings_provider.dart';
import '../routes/settings_adaptive_page.dart';
import '../types/settings_navigation_state.dart';
import '../widgets/settings_page_scaffold.dart';
import '../widgets/settings_navigation_pane.dart';
import 'about_page.dart';
import 'accessibility_page.dart';
import 'app_lock_settings_page.dart';
import 'appearance/appearance_page.dart';
import 'backup_and_restore_page.dart';
import 'data_and_storage_page.dart';
import 'download_page.dart';
import 'help_us_translate_page.dart';
import 'image_viewer_page.dart';
import 'language_page.dart';
import 'privacy_page.dart';
import 'search_settings_page.dart';
import 'topic_updates_page.dart';
import 'updates_settings_page.dart';

List<SettingEntry> _entries(
  BuildContext context, {
  required bool showDeveloperOptions,
  required bool showUpdates,
}) => [
  SettingEntry(
    id: 'profiles',
    name: '/settings/profiles',
    title: context.t.navigation.profiles,
    icon: FontAwesomeIcons.users,
    content: const ProfileManagementPage(showAppBar: false),
  ),
  SettingEntry(
    id: 'appearance',
    name: '/settings/appearance',
    title: context.t.settings.appearance.appearance,
    icon: FontAwesomeIcons.paintRoller,
    content: const AppearancePage(),
  ),
  SettingEntry(
    id: 'language',
    name: '/settings/language',
    title: context.t.settings.language.language,
    icon: FontAwesomeIcons.language,
    content: const LanguagePage(),
  ),
  if (showUpdates)
    SettingEntry(
      id: 'updates',
      name: '/settings/updates',
      title: context.t.app_update.updates,
      icon: FontAwesomeIcons.arrowsRotate,
      content: const UpdatesSettingsPage(),
    ),
  SettingEntry(
    id: 'download',
    name: '/settings/download',
    title: context.t.settings.download.title,
    icon: FontAwesomeIcons.download,
    content: const DownloadPage(),
  ),
  SettingEntry(
    id: 'data_and_storage',
    name: '/settings/data_and_storage',
    title: context.t.settings.data_and_storage.data_and_storage,
    icon: FontAwesomeIcons.database,
    content: const DataAndStoragePage(),
  ),
  SettingEntry(
    id: 'backup_and_restore',
    name: '/settings/backup_and_restore',
    title: context.t.settings.backup_and_restore.export_import.title,
    icon: FontAwesomeIcons.cloudArrowDown,
    content: const BackupAndRestorePage(showAppBar: false),
  ),
  SettingEntry(
    id: 'mitemite',
    name: '/settings/mitemite',
    title: context.t.mitemite.title,
    icon: const MiteMiteIcon(),
    content: const MiteMitePage(embedded: true),
    headerActions: const [MiteMiteHeaderActions()],
  ),
  SettingEntry(
    id: 'search',
    name: '/settings/search',
    title: context.t.settings.search.search,
    icon: FontAwesomeIcons.magnifyingGlass,
    content: const SearchSettingsPage(),
  ),
  SettingEntry(
    id: 'topic_updates',
    name: '/settings/topic_updates',
    title: context.t.settings.topic_updates.title,
    icon: FontAwesomeIcons.rss,
    content: const TopicUpdatesSettingsPage(),
  ),
  SettingEntry(
    id: 'accessibility',
    name: '/settings/accessibility',
    title: context.t.settings.accessibility.accessibility,
    icon: FontAwesomeIcons.universalAccess,
    content: const AccessibilityPage(),
  ),
  SettingEntry(
    id: 'viewer',
    name: '/settings/image_viewer',
    title: context.t.settings.image_viewer.image_viewer,
    icon: FontAwesomeIcons.image,
    content: const ImageViewerPage(),
  ),
  SettingEntry(
    id: 'privacy',
    name: '/settings/privacy',
    title: context.t.settings.privacy.privacy,
    icon: FontAwesomeIcons.shieldHalved,
    content: const PrivacyPage(),
  ),
  if (showDeveloperOptions)
    SettingEntry(
      id: 'developer_options',
      name: '/settings/developer_options',
      title: context.t.developerOptions.title,
      icon: FontAwesomeIcons.code,
      content: const DeveloperOptionsPage(),
    ),
];

Map<String, SettingEntry> _destinations(
  BuildContext context,
  List<SettingEntry> entries,
) {
  final appLock = context.t.settings.privacy.app_lock;
  return {
    for (final entry in entries) entry.id: entry,
    'app_lock': SettingEntry(
      id: 'app_lock',
      parentId: 'privacy',
      name: '/settings/privacy/app_lock',
      title: appLock.title,
      icon: Icons.lock,
      content: const AppLockSettingsPage(),
    ),
  };
}

SettingsDestinationCatalog _destinationCatalog(
  List<SettingEntry> entries,
  Map<String, SettingEntry> destinations,
) => SettingsDestinationCatalog(
  categoryIds: entries.map((entry) => entry.id),
  parentById: {
    for (final entry in destinations.values) entry.id: ?entry.parentId,
  },
);

double _sidebarWidthFor(double width) => (width * 0.32).clamp(240, 320);

class SettingsPage extends ConsumerWidget {
  const SettingsPage({
    super.key,
    this.scrollTo,
    this.initial,
    this.initialRequest,
    this.onCloseHost,
  });

  final String? scrollTo;
  final String? initial;
  final Object? initialRequest;
  final Future<bool> Function()? onCloseHost;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = _entries(
      context,
      showDeveloperOptions:
          ref.watch(isDevEnvironmentProvider) ||
          ref.watch(rule34VideoHudAvailableProvider),
      showUpdates: ref.watch(updateChecksSupportedProvider),
    );
    final destinations = _destinations(context, entries);
    final catalog = _destinationCatalog(entries, destinations);

    return Theme(
      data: Kurumi.themeOf(context).copyWith(
        iconTheme: Kurumi.themeOf(context).iconTheme.copyWith(
          size: 18,
        ),
      ),
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) => ProviderScope(
            overrides: [
              settingsDestinationCatalogProvider.overrideWithValue(catalog),
            ],
            child: _SettingsAdaptiveShell(
              presentation: SettingsPresentation.fromWidth(
                constraints.maxWidth,
              ),
              sidebarWidth: _sidebarWidthFor(constraints.maxWidth),
              initial: initial,
              initialRequest: initialRequest,
              entries: entries,
              destinations: destinations,
              scrollTo: scrollTo,
              onCloseHost: onCloseHost,
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsAdaptiveShell extends ConsumerStatefulWidget {
  const _SettingsAdaptiveShell({
    required this.presentation,
    required this.sidebarWidth,
    required this.initial,
    required this.initialRequest,
    required this.entries,
    required this.destinations,
    required this.scrollTo,
    required this.onCloseHost,
  });

  final SettingsPresentation presentation;
  final double sidebarWidth;
  final String? initial;
  final Object? initialRequest;
  final List<SettingEntry> entries;
  final Map<String, SettingEntry> destinations;
  final String? scrollTo;
  final Future<bool> Function()? onCloseHost;

  @override
  ConsumerState<_SettingsAdaptiveShell> createState() =>
      _SettingsAdaptiveShellState();
}

class _SettingsAdaptiveShellState
    extends ConsumerState<_SettingsAdaptiveShell> {
  final _hostIdentity = Object();
  final _contentNavigatorKey = GlobalKey<NavigatorState>();
  final _compactIndexScrollController = ScrollController();
  final _sidebarScrollController = ScrollController();
  late final SettingsNavigationSeed _seed;
  var _compactScrollHandled = false;
  var _sidebarScrollHandled = false;
  var _closing = false;
  var _handlingBack = false;
  var _contentCanPop = false;
  var _showSearch = false;

  @override
  void initState() {
    super.initState();
    _seed = SettingsNavigationSeed(
      hostIdentity: _hostIdentity,
      initialPath: ref
          .read(settingsDestinationCatalogProvider)
          .resolveInitialPath(
            widget.initial == legacyTopicUpdatesSettingsId
                ? 'topic_updates'
                : widget.initial,
          ),
    );
  }

  @override
  void didUpdateWidget(_SettingsAdaptiveShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initial != null &&
        (widget.initial != oldWidget.initial ||
            widget.initialRequest != oldWidget.initialRequest)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notifier.open(widget.initial!);
      });
    }
  }

  SettingsNavigationNotifier get _notifier =>
      ref.read(settingsNavigationProvider(_seed).notifier);

  void _closeHost() {
    if (_closing) return;
    final applicationNavigator = Navigator.of(context);
    setState(() => _closing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final closed =
          await (widget.onCloseHost?.call() ?? applicationNavigator.maybePop());
      if (mounted && (!closed || widget.onCloseHost != null)) {
        setState(() => _closing = false);
      }
    });
  }

  Future<void> _back() async {
    if (_handlingBack || _closing) return;
    _handlingBack = true;
    try {
      // Export/Import and its nested flows use this Navigator. Pop the actual
      // top route first; removing a declarative page updates the category via
      // onDidRemovePage below. Do not discard the whole category on system Back.
      if (await _contentNavigatorKey.currentState?.maybePop() ?? false) return;
      if (!mounted) return;
      final navigation = ref.read(settingsNavigationProvider(_seed));
      if (navigation.canGoBack(widget.presentation)) {
        _notifier.back();
      } else {
        _closeHost();
      }
    } finally {
      _handlingBack = false;
    }
  }

  bool _contentNavigationChanged(NavigationNotification notification) {
    final canPop = notification.canHandlePop;
    if (_contentCanPop != canPop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _contentCanPop != canPop) {
          setState(() => _contentCanPop = canPop);
        }
      });
    }
    // A containing router must not treat this nested Navigator as its own.
    return true;
  }

  void _selectCategory(SettingEntry entry) {
    if (!_notifier.open(entry.id)) return;
    ref.read(analyticsProvider).whenData((a) => a?.logScreenView(entry.name));
  }

  void _toggleSearch() => setState(() => _showSearch = !_showSearch);

  @override
  Widget build(BuildContext context) {
    final presentation = widget.presentation;
    final wide = presentation == SettingsPresentation.wide;
    final entries = widget.entries;
    final navigation = ref.watch(settingsNavigationProvider(_seed));
    final visiblePath = navigation.visiblePath(
      presentation: presentation,
      catalog: ref.watch(settingsDestinationCatalogProvider),
    );

    _handleRequestedScroll(presentation);

    return SettingsPageDynamicScope(
      options: SettingsPageDynamicOptions(
        scrollTo: widget.scrollTo,
        showSearch: _showSearch,
      ),
      child: SettingsPageNavigationScope(
        openDestination: _notifier.open,
        applicationNavigator: Navigator.of(context),
        child: SettingsPageScope(
          options: SettingsPageOptions(showIcon: true, dense: wide),
          child: KurumiDismissible(
            onDismiss: _back,
            child: PopScope<void>(
              canPop:
                  _closing ||
                  (!_contentCanPop && !navigation.canGoBack(presentation)),
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) _back();
              },
              child: Row(
                children: [
                  if (wide) ...[
                    SizedBox(
                      width: widget.sidebarWidth,
                      child: MediaQuery.removePadding(
                        context: context,
                        removeRight: true,
                        child: KurumiFocusPane(
                          child: _SettingsSidebar(
                            entries: entries,
                            selectedId: visiblePath.firstOrNull,
                            scrollController: _sidebarScrollController,
                            onSelected: _selectCategory,
                            onClose: _closeHost,
                            showSearch: _showSearch,
                            onToggleSearch: _toggleSearch,
                          ),
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                  ],
                  Expanded(
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: wide,
                      // Routes block the semantics of earlier siblings, so the
                      // boundary keeps the sidebar reachable by screen readers.
                      child: Semantics(
                        container: true,
                        child: KurumiFocusPane(
                          child: NotificationListener<NavigationNotification>(
                            onNotification: _contentNavigationChanged,
                            child: Navigator(
                              key: _contentNavigatorKey,
                              pages: _destinationPages(
                                presentation: presentation,
                                visiblePath: visiblePath,
                              ),
                              onDidRemovePage: (page) {
                                final currentId = ref
                                    .read(settingsNavigationProvider(_seed))
                                    .currentDestinationId;
                                if (page.key ==
                                    ValueKey('settings-$currentId')) {
                                  _notifier.back();
                                }
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Page<void>> _destinationPages({
    required SettingsPresentation presentation,
    required List<String> visiblePath,
  }) {
    final wide = presentation == SettingsPresentation.wide;
    final animate =
        !wide &&
        !MediaQuery.disableAnimationsOf(context) &&
        !ref.watch(
          settingsProvider.select((settings) => settings.reduceAnimations),
        );

    return [
      if (!wide)
        _settingsPage(
          id: 'index',
          animate: animate,
          child: _SettingsDestinationFrame(
            title: context.t.settings.settings,
            leading: BackButton(onPressed: _closeHost),
            actions: [
              _SettingsSearchButton(
                showSearch: _showSearch,
                onPressed: _toggleSearch,
              ),
            ],
            showDivider: false,
            child: _SettingsNavigationList(
              key: const ValueKey('settings-compact-index-list'),
              storageKey: const PageStorageKey('settings-compact-index-scroll'),
              entries: widget.entries,
              scrollController: _compactIndexScrollController,
              onSelected: _selectCategory,
            ),
          ),
        ),
      for (final (index, id) in visiblePath.indexed)
        if (widget.destinations[id] case final entry?)
          _settingsPage(
            id: id,
            animate: animate,
            child: _SettingsDestinationFrame(
              title: entry.title,
              leading: !wide || index > 0
                  ? BackButton(onPressed: _notifier.back)
                  : null,
              showDivider: wide,
              actions: entry.headerActions,
              child: entry.content,
            ),
          ),
    ];
  }

  Page<void> _settingsPage({
    required String id,
    required bool animate,
    required Widget child,
  }) => SettingsAdaptivePage<void>(
    key: ValueKey('settings-$id'),
    name: id == 'index' ? '/settings/index' : '/settings/$id',
    animate: animate,
    child: child,
  );

  void _handleRequestedScroll(SettingsPresentation presentation) {
    if (widget.scrollTo != 'support') return;
    final wide = presentation == SettingsPresentation.wide;
    final controller = wide
        ? _sidebarScrollController
        : _compactIndexScrollController;
    if (wide ? _sidebarScrollHandled : _compactScrollHandled) return;
    if (wide) {
      _sidebarScrollHandled = true;
    } else {
      _compactScrollHandled = true;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients) return;
      controller.animateToWithAccessibility(
        controller.position.maxScrollExtent,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
        reduceAnimations: ref.read(settingsProvider).reduceAnimations,
      );
    });
  }

  @override
  void dispose() {
    _compactIndexScrollController.dispose();
    _sidebarScrollController.dispose();
    super.dispose();
  }
}

class _SettingsSidebar extends StatelessWidget {
  const _SettingsSidebar({
    required this.entries,
    required this.selectedId,
    required this.scrollController,
    required this.onSelected,
    required this.onClose,
    required this.showSearch,
    required this.onToggleSearch,
  });

  final List<SettingEntry> entries;
  final String? selectedId;
  final ScrollController scrollController;
  final ValueChanged<SettingEntry> onSelected;
  final VoidCallback onClose;
  final bool showSearch;
  final VoidCallback onToggleSearch;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _SettingsPaneHeader(
        title: context.t.settings.settings,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: onClose,
          icon: const Icon(Icons.close),
        ),
        actions: [
          _SettingsSearchButton(
            showSearch: showSearch,
            onPressed: onToggleSearch,
          ),
        ],
      ),
      const Divider(height: 1),
      Expanded(
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: _SettingsNavigationList(
            key: const ValueKey('settings-sidebar-list'),
            storageKey: const PageStorageKey('settings-sidebar-scroll'),
            entries: entries,
            selectedId: selectedId,
            scrollController: scrollController,
            onSelected: onSelected,
          ),
        ),
      ),
    ],
  );
}

class _SettingsNavigationList extends StatelessWidget {
  const _SettingsNavigationList({
    required this.entries,
    required this.scrollController,
    required this.onSelected,
    required this.storageKey,
    this.selectedId,
    super.key,
  });

  final List<SettingEntry> entries;
  final String? selectedId;
  final ScrollController scrollController;
  final ValueChanged<SettingEntry> onSelected;
  final PageStorageKey<String> storageKey;

  // Built all at once, so Tab can reach every tile of this short list, and
  // in list order, since tiles tall enough to overlap their neighbours throw
  // off reading order.
  @override
  Widget build(BuildContext context) => SizedBox.expand(
    child: FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: SettingsNavigationPane(
        entries: entries,
        selectedId: selectedId,
        scrollController: scrollController,
        storageKey: storageKey,
        onSelected: onSelected,
        header: _SettingsSection(label: context.t.settings.app_settings),
        footer: const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsPageOtherSection(),
            _Divider(),
            _Footer(),
          ],
        ),
      ),
    ),
  );
}

class _SettingsDestinationFrame extends StatelessWidget {
  const _SettingsDestinationFrame({
    required this.title,
    required this.leading,
    required this.showDivider,
    required this.child,
    this.actions = const [],
  });

  final String title;
  final Widget? leading;
  final bool showDivider;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Material(
    color: Kurumi.themeOf(context).scaffoldBackgroundColor,
    child: Column(
      children: [
        _SettingsPaneHeader(title: title, leading: leading, actions: actions),
        if (showDivider) const Divider(height: 1),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: Align(
              alignment: Alignment.topCenter,
              child: child,
            ),
          ),
        ),
      ],
    ),
  );
}

class _SettingsPaneHeader extends StatelessWidget {
  const _SettingsPaneHeader({
    required this.title,
    this.leading,
    this.actions = const [],
  });

  final String title;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          SizedBox(width: 56, child: leading),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Kurumi.themeOf(context).textTheme.titleLarge,
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 56),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: actions,
            ),
          ),
        ],
      ),
    ),
  );
}

class _SettingsSearchButton extends StatelessWidget {
  const _SettingsSearchButton({
    required this.showSearch,
    required this.onPressed,
  });

  final bool showSearch;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('settings-search-toggle'),
    tooltip: showSearch
        ? context.t.generic.action.cancel
        : context.t.generic.action.search,
    icon: Icon(showSearch ? Icons.close : Icons.search),
    onPressed: onPressed,
  );
}

class SettingsPageOtherSection extends ConsumerWidget {
  const SettingsPageOtherSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appInfo = ref.watch(appInfoProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        _SettingsSection(
          label: context.t.settings.other_settings,
        ),
        if (ref.watch(showPremiumFeatsProvider) && !kForcePremium)
          SettingTile(
            title: kPremiumBrandNameFull,
            leading: const FaIcon(
              FontAwesomeIcons.solidStar,
            ),
            onTap: () => goToPremiumPage(ref),
          ),
        SettingTile(
          title: context.t.settings.changelog,
          leading: const FaIcon(
            FontAwesomeIcons.solidNoteSticky,
          ),
          onTap: () => goToChangelogPage(ref),
        ),
        SettingTile(
          title: context.t.settings.debug_logs.debug_logs,
          leading: const FaIcon(
            FontAwesomeIcons.bug,
          ),
          onTap: () => goToDebuglogPage(ref),
        ),
        Builder(
          builder: (context) {
            final buildInfo = ref.watch(buildInfoProvider);
            final packageInfo = ref.watch(packageInfoProvider);
            final versionString = context.t.generic.version(
              version: packageInfo.version,
            );

            return SettingTile(
              title: context.t.settings.information,
              subtitle: switch (buildInfo) {
                final info? => info.toInfoString(
                  versionString,
                  formatTimestamp: (timestamp) =>
                      '${context.t.comment.list.last_updated}: ${timestamp.fuzzify(
                        locale: Localizations.localeOf(context),
                      )}',
                ),
                null => versionString,
              },
              leading: const FaIcon(
                FontAwesomeIcons.circleInfo,
              ),
              onTap: () => showDialog(
                context: SettingsPageNavigationScope.applicationNavigatorOf(
                  context,
                ).context,
                useRootNavigator: false,
                builder: (context) => const AboutPage(),
              ),
            );
          },
        ),
        const Divider(),
        _SettingsSection(
          label: context.t.settings.contribute,
        ),
        SettingTile(
          title: context.t.settings.help_us_translate,
          leading: const FaIcon(
            FontAwesomeIcons.language,
          ),
          onTap: () =>
              SettingsPageNavigationScope.applicationNavigatorOf(
                context,
              ).push(
                CupertinoPageRoute(
                  builder: (_) => const HelpUseTranslatePage(),
                ),
              ),
        ),
        SettingTile(
          title: context.t.settings.source_code,
          leading: const FaIcon(
            FontAwesomeIcons.code,
          ),
          onTap: () => launchExternalUrl(
            Uri.parse(appInfo.githubUrl),
            launcher: ref.read(externalUrlLauncherProvider),
          ),
        ),
        const Divider(),
        _SettingsSection(
          label: context.t.settings.support,
        ),
        SettingTile(
          title: context.t.settings.contact_developer,
          subtitle: context.t.settings.contact_developer_description,
          leading: const FaIcon(
            FontAwesomeIcons.envelope,
          ),
          onTap: () => launchExternalUrl(
            Uri.parse('mailto:${appInfo.supportEmail}'),
            launcher: ref.read(externalUrlLauncherProvider),
          ),
        ),
        SettingTile(
          title: context.t.settings.feature_request_and_bug_report,
          subtitle:
              context.t.settings.feature_request_and_bug_report_description,
          leading: const FaIcon(
            FontAwesomeIcons.bug,
          ),
          onTap: () => launchExternalUrl(
            Uri.parse('${appInfo.githubUrl}/issues'),
            launcher: ref.read(externalUrlLauncherProvider),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class SettingTile extends StatelessWidget {
  const SettingTile({
    required this.title,
    required this.leading,
    super.key,
    this.onTap,
    this.showLeading,
    this.subtitle,
    this.selected,
  });

  final bool? showLeading;
  final String title;
  final void Function()? onTap;
  final Widget leading;
  final String? subtitle;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final options = SettingsPageScope.of(context).options;
    final showIcon = showLeading ?? options.showIcon;
    final dense = options.dense;

    return KurumiSettingsEntryTile(
      title: title,
      leading: leading,
      onTap: onTap,
      showLeading: showIcon,
      subtitle: subtitle,
      selected: selected ?? false,
      dense: dense,
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: 4,
      indent: 8,
      endIndent: 8,
      thickness: 1,
    );
  }
}

class _Footer extends ConsumerWidget {
  const _Footer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            onPressed: () => launchExternalUrl(
              Uri.parse(ref.read(appInfoProvider).githubUrl),
              launcher: ref.read(externalUrlLauncherProvider),
            ),
            icon: const FaIcon(FontAwesomeIcons.squareGithub),
          ),
          IconButton(
            onPressed: () => launchExternalUrl(
              Uri.parse(ref.read(appInfoProvider).discordUrl),
              launcher: ref.read(externalUrlLauncherProvider),
            ),
            icon: const FaIcon(FontAwesomeIcons.discord),
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.label,
  });

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 8,
      ),
      child: Text(
        label.toUpperCase(),
        style: Kurumi.themeOf(context).textTheme.titleSmall?.copyWith(
          color: Kurumi.themeOf(context).colorScheme.hintColor,
        ),
      ),
    );
  }
}
