import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';

import '../cache/providers.dart';
import '../configs/manage/providers.dart';
import '../local_media/local_media_providers.dart';
import 'destination_id.dart';
import 'destination_router.dart';
import 'favorites_entry.dart';
import 'navigation_preferences.dart';
import 'navigation_chrome_controller.dart';

final navigationControllerProvider =
    NotifierProvider<NavigationController, NavigationPreferences>(
      NavigationController.new,
    );

/// Explicit root ingress also resets a destination's in-page navigation, such
/// as the Bookmark browser's Group state. Ordinary branch switches retain it.
final destinationRootRequestsProvider =
    NotifierProvider<
      DestinationRootRequests,
      Map<DestinationId, DestinationRootRequest>
    >(DestinationRootRequests.new);

typedef DestinationRootRequest = ({int revision, String? bookmarkGroupId});

class DestinationRootRequests
    extends Notifier<Map<DestinationId, DestinationRootRequest>> {
  @override
  Map<DestinationId, DestinationRootRequest> build() => const {};

  void request(DestinationId id, {String? bookmarkGroupId}) => state = {
    ...state,
    id: (
      revision: (state[id]?.revision ?? 0) + 1,
      bookmarkGroupId: bookmarkGroupId,
    ),
  };
}

class NavigationController extends Notifier<NavigationPreferences> {
  DestinationRouterBinding? _binding;
  final bindingChanges = ValueNotifier(0);
  DestinationRouterBinding? get binding => _binding;
  set binding(DestinationRouterBinding? value) {
    if (identical(_binding, value)) return;
    _binding = value;
    bindingChanges.value++;
  }

  var _selecting = false;
  bool get selecting => _selecting;
  final readinessChanges = ValueNotifier(0);
  final userNavigation = ValueNotifier(0);

  void supersedeNotificationNavigation() => userNavigation.value++;

  void notifyNavigationReadinessChanged() => readinessChanges.value++;

  void _finishSelection() {
    _selecting = false;
    notifyNavigationReadinessChanged();
  }

  @override
  NavigationPreferences build() {
    ref.onDispose(bindingChanges.dispose);
    ref.onDispose(readinessChanges.dispose);
    ref.onDispose(userNavigation.dispose);
    final store = ref.read(miscDataStoreProvider);
    var collapsed = <String>{};
    try {
      final data = jsonDecode(
        store.get('navigation.collapsedProfiles') ?? '[]',
      );
      if (data is List) collapsed = data.whereType<String>().toSet();
    } on FormatException {
      /* Ignore malformed preferences, not domain data. */
    }
    return NavigationPreferences(
      lastBrowseProfileId: ref.read(currentBooruConfigProvider).id,
      lastFavoritesProfileId: store.get('navigation.favoritesProfile'),
      collapsedProfileIds: collapsed,
    );
  }

  Future<bool> selectDestination(
    DestinationId id, {
    Uri? location,
    Object? extra,
  }) async {
    supersedeNotificationNavigation();
    final registry = binding;
    if (registry == null ||
        _selecting ||
        ref.read(navigationChromeProvider).selectionActive) {
      return false;
    }
    if (registry.currentDestination == id && location == null) {
      _rememberLocalBrowse(id);
      return true;
    }
    _selecting = true;
    try {
      if (!await registry.dismissTransientRoutes()) return false;
      final accepted = registry.select(id, location: location, extra: extra);
      if (accepted) {
        _rememberLocalBrowse(id);
        ref.read(navigationChromeProvider.notifier).show();
      }
      return accepted;
    } finally {
      _finishSelection();
    }
  }

  Future<bool> openBookmarksHome() => openAppRoot(AppDestination.bookmarks);

  /// Open the Group in the real Bookmark browser, with its usual Up and Back.
  Future<void> openBookmarkGroup(String groupId) async {
    const id = DestinationId.app(AppDestination.bookmarks);
    if (await selectDestination(id, location: Uri.parse(id.location))) {
      ref
          .read(destinationRootRequestsProvider.notifier)
          .request(
            id,
            bookmarkGroupId: groupId,
          );
    }
  }

  Future<bool> openAppRoot(AppDestination destination) async {
    supersedeNotificationNavigation();
    final generation = userNavigation.value;
    final result = await openNotificationRoot(
      destination,
      current: () => userNavigation.value == generation,
      ready: () => true,
    );
    return result.status == RootOpenStatus.applied;
  }

  Future<RootOpenResult> openNotificationRoot(
    AppDestination destination, {
    required bool Function() current,
    required bool Function() ready,
  }) async {
    final registry = binding;
    if (registry == null || selecting) {
      return (status: RootOpenStatus.waiting, blocker: null);
    }
    final id = DestinationId.app(destination);
    bool ownsRequest() => identical(binding, registry) && current();
    final result = await registry.openNotificationRoot(
      id,
      current: ownsRequest,
      ready: () => !selecting && ready(),
    );
    if (result.status == RootOpenStatus.applied && ownsRequest()) {
      ref.read(destinationRootRequestsProvider.notifier).request(id);
      ref.read(navigationChromeProvider.notifier).show();
    }
    return result;
  }

  Future<bool> finishBrowseSearch({
    required DestinationId origin,
    required Route<dynamic> route,
    required String profileId,
  }) async {
    supersedeNotificationNavigation();
    final registry = binding;
    final target = DestinationId.browse(profileId);
    if (registry == null ||
        _selecting ||
        origin.kind != DestinationKind.browse ||
        registry.branchFor(target) == null ||
        ref.read(navigationChromeProvider).selectionActive) {
      return false;
    }
    _selecting = true;
    try {
      if (!await registry.dismissBrowseSearch(origin, route)) return false;
      if (!identical(binding, registry) ||
          registry.currentDestination != origin) {
        return false;
      }
      final config = ref
          .read(booruConfigProvider)
          .where((p) => p.id == profileId)
          .firstOrNull;
      if (config == null ||
          !registry.select(target, location: Uri.parse(target.location))) {
        return false;
      }
      state = state.selectBrowse(profileId);
      ref.read(navigationChromeProvider.notifier).show();
      await ref.read(currentBooruConfigProvider.notifier).update(config);
      return true;
    } finally {
      _finishSelection();
    }
  }

  Future<bool> selectBrowseProfile(
    String id, {
    Uri? location,
    Object? extra,
  }) async {
    final config = ref
        .read(booruConfigProvider)
        .where((e) => e.id == id)
        .firstOrNull;
    if (config == null ||
        !(await selectDestination(
          DestinationId.browse(id),
          location: location,
          extra: extra,
        ))) {
      return false;
    }
    state = state.selectBrowse(id);
    await ref.read(currentBooruConfigProvider.notifier).update(config);
    return true;
  }

  Future<bool> selectFavoritesProfile(String id, List<String> eligible) async {
    if (!eligible.contains(id) ||
        !(await selectDestination(DestinationId.favorites(id)))) {
      return false;
    }
    state = state.selectFavorites(id);
    await ref
        .read(miscDataStoreProvider)
        .put('navigation.favoritesProfile', id);
    return true;
  }

  void _rememberLocalBrowse(DestinationId id) {
    if (id.appDestination == AppDestination.localMedia &&
        !state.localMediaSelected) {
      state = state.selectLocalMedia();
    }
  }

  DestinationId get browseDestination =>
      state.localMediaSelected && ref.read(localMediaAvailableProvider)
      ? const DestinationId.app(AppDestination.localMedia)
      : remoteBrowseDestination;

  DestinationId get remoteBrowseDestination =>
      switch (state.lastBrowseProfileId) {
        final id?
            when ref
                .read(booruConfigProvider)
                .any((config) => config.id == id) =>
          DestinationId.browse(id),
        _ => const DestinationId.app(AppDestination.browseRecovery),
      };

  Future<bool> openFavorites(
    List<String> eligible, {
    String? explicitProfileId,
  }) => Future.sync(() {
    final entry = resolveFavoritesEntry(
      explicitProfileId: explicitProfileId,
      rememberedProfileId: state.lastFavoritesProfileId,
      eligibleIds: eligible,
    );
    return entry.kind == FavoritesEntryKind.selected
        ? selectFavoritesProfile(entry.profileId!, eligible)
        : selectDestination(
            const DestinationId.app(AppDestination.favoritesRecovery),
          );
  });

  Future<void> toggleProfile(String id) async {
    state = state.toggleProfile(id);
    await ref
        .read(miscDataStoreProvider)
        .put(
          'navigation.collapsedProfiles',
          jsonEncode(state.collapsedProfileIds.toList()),
        );
  }
}
