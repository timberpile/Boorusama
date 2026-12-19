import '../../../posts/related/related_posts_order.dart';

// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:equatable/equatable.dart';
import 'package:foundation/foundation.dart';
import 'package:kurumi/kurumi.dart';

// Project imports:
import 'search_refresh_settings.dart';
import 'post_quality.dart';
import 'viewer_toolbar_layout.dart';
import '../../../../foundation/applock/types.dart';
import '../../../../foundation/caching/types.dart';
import '../../../analytics/types.dart';
import '../../../backups/auto/types.dart';
import '../../../configs/gesture/types.dart';
import '../../../configs/config/types.dart';
import '../../../downloads/downloader/types.dart';
import '../../../downloads/sidecar/types.dart';
import '../../../haptics/types.dart';
import '../../../home/types.dart';
import '../../../images/types.dart';
import '../../../posts/details/types.dart';
import '../../../posts/listing/types.dart';
import '../../../posts/post/types.dart';
import '../../../posts/slideshow/types.dart';
import '../../../search/search/types.dart';
import '../../../themes/configs/types.dart';
import '../../../videos/engines/types.dart';
import '../../../videos/player/types.dart';
import '../../../search/following_topics/src/compatibility/topic_storage_contract.dart';

export 'search_refresh_settings.dart';
export 'post_quality.dart';

class Settings extends Equatable {
  const Settings({
    required this.listing,
    required this.viewer,
    required this.safeMode,
    required this.blacklistedTags,
    required this.themeMode,
    required this.language,
    required this.dataCollectingStatus,
    required this.downloadPath,
    required this.imageQualityInFullView,
    required this.autoFocusSearchBar,
    required this.currentBooruConfigId,
    required this.booruConfigIdOrders,
    required this.downloadQuality,
    required this.enableIncognitoModeForKeyboard,
    required this.enableDynamicColoring,
    required this.clearImageCacheOnStartup,
    required this.appLockType,
    required this.appLockTimeoutSeconds,
    required this.hideAppPreviewWhenBackgrounded,
    required this.bookmarkFilterType,
    required this.booruConfigSelectorPosition,
    required this.booruConfigSelectorScrollDirection,
    required this.swipeAreaToOpenSidebarPercentage,
    required this.booruConfigLabelVisibility,
    required this.reduceAnimations,
    required this.downloadFileExistedBehavior,
    required this.downloadNotificationsEnabled,
    required this.downloadNetworkPolicy,
    this.downloadSidecarFormat = SidecarFormat.off,
    required this.colors,
    required this.volumeKeyViewerNavigation,
    required this.searchBarScrollBehavior,
    this.autoHideMainNavigation = true,
    this.postLongPressContextMenu = false,
    this.showBookmarkCount = false,
    this.keepBookmarkPickerOpen = false,
    this.rememberLastBookmarkGroup = false,
    required this.searchBarPosition,
    required this.hapticFeedbackLevel,
    required this.autoBackup,
    required this.videoCacheMaxSize,
    this.imageCacheMaxSize = CacheSize.oneGigabyte,
    this.searchRefresh = const SearchRefreshSettings(),
    this.followingTopicSort = 'manual',
    this.topicFeedMemberSort = 'addedDate',
    this.relatedPostsOrder = RelatedPostsOrder.oldest,
    this.groupRelatedPosts = false,
    this.automaticUpdateChecks = true,
  });

  Settings.fromJson(Map<String, dynamic> json)
    : relatedPostsOrder = RelatedPostsOrder.parse(json['relatedPostsOrder']),
      groupRelatedPosts = json['groupRelatedPosts'] == true,
      safeMode = json['safeMode'] ?? true,
      listing = ImageListingSettings.fromJson(json),
      viewer = ImageViewerSettings.fromJson(json),
      blacklistedTags = json['hideBlacklist'] ?? '',
      themeMode = KurumiThemeMode.parse(
        json['themeMode'],
      ),
      dataCollectingStatus = DataCollectingStatus.parse(
        json['dataCollectingStatus'],
      ),
      language = json['language'] ?? 'en-US',
      downloadPath = json['downloadPath'],
      imageQualityInFullView = ImageQuality.parse(
        json['imageQualityInFullView'],
      ),
      downloadQuality = DownloadQuality.parse(json['downloadQuality']),
      autoFocusSearchBar = json['autoFocusSearchBar'] ?? true,
      currentBooruConfigId = switch (json['currentBooruConfigId']) {
        final String id when isCanonicalProfileId(id) => id,
        _ => '',
      },
      booruConfigIdOrders = json['booruConfigIdOrders'] != null
          ? castOrFallback<String>(json['booruConfigIdOrders'], '')
          : '',
      enableIncognitoModeForKeyboard =
          json['enableIncognitoModeForKeyboard'] ?? false,
      enableDynamicColoring = json['enableDynamicColoring'] ?? false,
      clearImageCacheOnStartup = json['clearImageCacheOnStartup'] ?? false,
      appLockType = AppLockType.parse(json['appLockType']),
      appLockTimeoutSeconds = json['appLockTimeoutSeconds'] ?? 30,
      hideAppPreviewWhenBackgrounded =
          json['hideAppPreviewWhenBackgrounded'] ?? false,
      bookmarkFilterType = BookmarkFilterType.parse(json['bookmarkFilterType']),
      booruConfigSelectorPosition = BooruConfigSelectorPosition.parse(
        json['booruConfigSelectorPosition'],
      ),
      booruConfigSelectorScrollDirection = BooruConfigScrollDirection.parse(
        json['booruConfigSelectorScrollDirection'],
      ),
      booruConfigLabelVisibility = BooruConfigLabelVisibility.parse(
        json['booruConfigLabelVisibility'],
      ),
      downloadFileExistedBehavior = DownloadFileExistedBehavior.parse(
        json['downloadFileExistedBehavior'],
      ),
      downloadNotificationsEnabled =
          json['downloadNotificationsEnabled'] as bool? ?? true,
      downloadSidecarFormat = SidecarFormat.parse(
        json['downloadSidecarFormat'],
      ),
      automaticUpdateChecks = json['automaticUpdateChecks'] as bool? ?? true,
      downloadNetworkPolicy = DownloadNetworkPolicy.parse(
        json['downloadNetworkPolicy'],
      ),
      colors = json['colors'] != null
          ? ColorSettings.fromJson(json['colors'])
          : null,
      autoHideMainNavigation = json['autoHideMainNavigation'] as bool? ?? true,
      postLongPressContextMenu = json['postLongPressContextMenu'] == true,
      showBookmarkCount = json['showBookmarkCount'] == true,
      keepBookmarkPickerOpen = json['keepBookmarkPickerOpen'] == true,
      rememberLastBookmarkGroup = json['rememberLastBookmarkGroup'] == true,
      searchBarScrollBehavior = SearchBarScrollBehavior.parse(
        json['searchBarScrollBehavior'],
      ),
      searchBarPosition = SearchBarPosition.parse(
        json['searchBarPosition'],
      ),
      hapticFeedbackLevel = HapticFeedbackLevel.parse(
        json['hapticFeedbackLevel'],
      ),
      volumeKeyViewerNavigation = json['volumeKeyViewerNavigation'] ?? false,
      reduceAnimations = json['reduceAnimations'] ?? false,
      swipeAreaToOpenSidebarPercentage =
          json['swipeAreaToOpenSidebarPercentage'] ?? 5,
      autoBackup = AutoBackupSettings.parse(json['autoBackup']),
      searchRefresh = SearchRefreshSettings.parse(json['searchRefresh']),
      topicFeedMemberSort = switch (json['topicFeedMemberSort'] ??
          json[legacyTopicFeedMemberSortKey]) {
        'newestFirst' => 'newestFirst',
        'oldestFirst' => 'oldestFirst',
        'lastRefresh' => 'lastRefresh',
        _ => 'addedDate',
      },
      followingTopicSort = switch (json['followingTopicSort'] ??
          json[legacyFollowingTopicSortKey]) {
        'nameAsc' => 'nameAsc',
        'updatesFirst' => 'updatesFirst',
        'addedNewest' => 'addedNewest',
        _ => 'manual',
      },
      imageCacheMaxSize = switch (json['imageCacheMaxSize']) {
        0 => CacheSize.zero,
        final v? => switch (CacheSize.tryParse(v)) {
          final CacheSize size when !size.isUnlimited => size,
          _ => CacheSize.oneGigabyte,
        },
        _ => CacheSize.oneGigabyte,
      },
      videoCacheMaxSize = switch (json['videoCacheMaxSize']) {
        final v? => CacheSize.tryParse(v) ?? CacheSize.oneGigabyte,
        _ => CacheSize.oneGigabyte,
      };

  static const defaultSettings = Settings(
    listing: ImageListingSettings(
      gridSize: GridSize.defaultValue,
      imageListType: ImageListType.defaultValue,
      imageQuality: ImageQuality.defaultValue,
      pageMode: PageMode.defaultValue,
      pageIndicatorPosition: PageIndicatorPosition.defaultValue,
      showScoresInGrid: false,
      showPostListConfigHeader: true,
      mediaBlurCondition: MediaBlurCondition.defaultValue,
      imageGridSpacing: 4,
      imageBorderRadius: 4,
      imageGridPadding: 4,
      imageGridAspectRatio: 0.7,
      postsPerPage: 60,
      animatedPostsDefaultState: AnimatedPostsDefaultState.defaultValue,
    ),
    viewer: ImageViewerSettings(
      loadOriginalOnZoom: true,
      snapZoomToFit: true,
      autoAdjustComicStrips: true,
      postDetailsOverlayInitialState:
          PostDetailsOverlayInitialState.defaultValue,
      slideshowDirection: SlideshowDirection.defaultValue,
      slideshowInterval: 6,
      slideshowTransitionType: SlideshowTransitionType.defaultValue,
      slideshowVideoBehavior: SlideshowVideoBehavior.defaultValue,
      videoAudioDefaultState: VideoAudioDefaultState.defaultValue,
      videoPlayerEngine: VideoPlayerEngine.defaultValue,
      enableVideoCache: true,
      doubleTapSeekDuration: 5,
    ),
    colors: null,
    safeMode: true,
    blacklistedTags: '',
    themeMode: KurumiThemeMode.defaultValue,
    language: 'en-US',
    dataCollectingStatus: DataCollectingStatus.defaultValue,
    downloadPath: null,
    imageQualityInFullView: ImageQuality.defaultValue,
    autoFocusSearchBar: true,
    currentBooruConfigId: '',
    booruConfigIdOrders: '',
    downloadQuality: DownloadQuality.defaultValue,
    enableIncognitoModeForKeyboard: false,
    enableDynamicColoring: false,
    clearImageCacheOnStartup: false,
    appLockType: AppLockType.defaultValue,
    appLockTimeoutSeconds: 30,
    hideAppPreviewWhenBackgrounded: false,
    bookmarkFilterType: BookmarkFilterType.defaultValue,
    booruConfigSelectorPosition: BooruConfigSelectorPosition.defaultValue,
    booruConfigSelectorScrollDirection: BooruConfigScrollDirection.defaultValue,
    swipeAreaToOpenSidebarPercentage: 5,
    booruConfigLabelVisibility: BooruConfigLabelVisibility.defaultValue,
    reduceAnimations: false,
    downloadFileExistedBehavior: DownloadFileExistedBehavior.defaultValue,
    downloadNotificationsEnabled: true,
    downloadNetworkPolicy: DownloadNetworkPolicy.defaultValue,
    volumeKeyViewerNavigation: false,
    searchBarScrollBehavior: SearchBarScrollBehavior.defaultValue,
    searchBarPosition: SearchBarPosition.defaultValue,
    hapticFeedbackLevel: HapticFeedbackLevel.defaultValue,
    autoBackup: AutoBackupSettings.defaultValue,
    videoCacheMaxSize: CacheSize.defaultValue,
  );

  final ImageListingSettings listing;

  final ImageViewerSettings viewer;

  final String blacklistedTags;
  final String language;
  final bool safeMode;
  final KurumiThemeMode themeMode;
  final DataCollectingStatus dataCollectingStatus;

  final String? downloadPath;

  final ImageQuality imageQualityInFullView;

  final bool autoFocusSearchBar;

  final String currentBooruConfigId;

  final String booruConfigIdOrders;

  final DownloadQuality downloadQuality;

  final bool enableIncognitoModeForKeyboard;

  final bool enableDynamicColoring;

  final bool clearImageCacheOnStartup;

  final AppLockType appLockType;

  final int appLockTimeoutSeconds;

  final bool hideAppPreviewWhenBackgrounded;

  final BookmarkFilterType bookmarkFilterType;

  final BooruConfigSelectorPosition booruConfigSelectorPosition;

  final BooruConfigScrollDirection booruConfigSelectorScrollDirection;

  final int swipeAreaToOpenSidebarPercentage;

  final BooruConfigLabelVisibility booruConfigLabelVisibility;

  final bool reduceAnimations;

  final DownloadFileExistedBehavior downloadFileExistedBehavior;

  final bool downloadNotificationsEnabled;
  final SidecarFormat downloadSidecarFormat;
  final bool automaticUpdateChecks;

  final DownloadNetworkPolicy downloadNetworkPolicy;

  final ColorSettings? colors;

  final bool volumeKeyViewerNavigation;

  final SearchBarScrollBehavior searchBarScrollBehavior;
  final bool autoHideMainNavigation;
  final bool postLongPressContextMenu;

  /// Retained for settings and backup round trips with older releases.
  final bool showBookmarkCount;
  final bool keepBookmarkPickerOpen;
  final bool rememberLastBookmarkGroup;

  final SearchBarPosition searchBarPosition;

  final HapticFeedbackLevel hapticFeedbackLevel;

  final AutoBackupSettings autoBackup;
  final SearchRefreshSettings searchRefresh;
  final String followingTopicSort;
  final String topicFeedMemberSort;
  final RelatedPostsOrder relatedPostsOrder;
  final bool groupRelatedPosts;

  final CacheSize videoCacheMaxSize;
  final CacheSize imageCacheMaxSize;

  Settings copyWith({
    String? blacklistedTags,
    String? language,
    bool? safeMode,
    KurumiThemeMode? themeMode,
    DataCollectingStatus? dataCollectingStatus,
    String? downloadPath,
    ImageQuality? imageQualityInFullView,
    bool? autoFocusSearchBar,
    String? currentBooruConfigId,
    String? booruConfigIdOrders,
    DownloadQuality? downloadQuality,
    bool? enableIncognitoModeForKeyboard,
    bool? enableDynamicColoring,
    bool? clearImageCacheOnStartup,
    AppLockType? appLockType,
    int? appLockTimeoutSeconds,
    bool? hideAppPreviewWhenBackgrounded,
    BookmarkFilterType? bookmarkFilterType,
    PostGestureConfig? postGestures,
    BooruConfigSelectorPosition? booruConfigSelectorPosition,
    BooruConfigScrollDirection? booruConfigSelectorScrollDirection,
    int? swipeAreaToOpenSidebarPercentage,
    BooruConfigLabelVisibility? booruConfigLabelVisibility,
    bool? reduceAnimations,
    DownloadFileExistedBehavior? downloadFileExistedBehavior,
    bool? downloadNotificationsEnabled,
    bool? automaticUpdateChecks,
    DownloadNetworkPolicy? downloadNetworkPolicy,
    SidecarFormat? downloadSidecarFormat,
    ImageListingSettings? listing,
    ImageViewerSettings? viewer,
    ColorSettings? colors,
    bool? volumeKeyViewerNavigation,
    SearchBarScrollBehavior? searchBarScrollBehavior,
    bool? autoHideMainNavigation,
    bool? postLongPressContextMenu,
    bool? showBookmarkCount,
    bool? keepBookmarkPickerOpen,
    bool? rememberLastBookmarkGroup,
    SearchBarPosition? searchBarPosition,
    HapticFeedbackLevel? hapticFeedbackLevel,
    AutoBackupSettings? autoBackup,
    SearchRefreshSettings? searchRefresh,
    String? followingTopicSort,
    String? topicFeedMemberSort,
    RelatedPostsOrder? relatedPostsOrder,
    bool? groupRelatedPosts,
    CacheSize? videoCacheMaxSize,
    CacheSize? imageCacheMaxSize,
  }) => Settings(
    listing: listing ?? this.listing,
    viewer: viewer ?? this.viewer,
    safeMode: safeMode ?? this.safeMode,
    blacklistedTags: blacklistedTags ?? this.blacklistedTags,
    themeMode: themeMode ?? this.themeMode,
    language: language ?? this.language,
    dataCollectingStatus: dataCollectingStatus ?? this.dataCollectingStatus,
    downloadPath: downloadPath ?? this.downloadPath,
    imageQualityInFullView:
        imageQualityInFullView ?? this.imageQualityInFullView,
    autoFocusSearchBar: autoFocusSearchBar ?? this.autoFocusSearchBar,
    currentBooruConfigId: currentBooruConfigId ?? this.currentBooruConfigId,
    booruConfigIdOrders: booruConfigIdOrders ?? this.booruConfigIdOrders,
    downloadQuality: downloadQuality ?? this.downloadQuality,
    enableIncognitoModeForKeyboard:
        enableIncognitoModeForKeyboard ?? this.enableIncognitoModeForKeyboard,
    enableDynamicColoring: enableDynamicColoring ?? this.enableDynamicColoring,
    clearImageCacheOnStartup:
        clearImageCacheOnStartup ?? this.clearImageCacheOnStartup,
    appLockType: appLockType ?? this.appLockType,
    appLockTimeoutSeconds: appLockTimeoutSeconds ?? this.appLockTimeoutSeconds,
    hideAppPreviewWhenBackgrounded:
        hideAppPreviewWhenBackgrounded ?? this.hideAppPreviewWhenBackgrounded,
    bookmarkFilterType: bookmarkFilterType ?? this.bookmarkFilterType,
    booruConfigSelectorPosition:
        booruConfigSelectorPosition ?? this.booruConfigSelectorPosition,
    booruConfigSelectorScrollDirection:
        booruConfigSelectorScrollDirection ??
        this.booruConfigSelectorScrollDirection,
    swipeAreaToOpenSidebarPercentage:
        swipeAreaToOpenSidebarPercentage ??
        this.swipeAreaToOpenSidebarPercentage,
    booruConfigLabelVisibility:
        booruConfigLabelVisibility ?? this.booruConfigLabelVisibility,
    reduceAnimations: reduceAnimations ?? this.reduceAnimations,
    downloadFileExistedBehavior:
        downloadFileExistedBehavior ?? this.downloadFileExistedBehavior,
    downloadNotificationsEnabled:
        downloadNotificationsEnabled ?? this.downloadNotificationsEnabled,
    automaticUpdateChecks: automaticUpdateChecks ?? this.automaticUpdateChecks,
    downloadNetworkPolicy: downloadNetworkPolicy ?? this.downloadNetworkPolicy,
    downloadSidecarFormat: downloadSidecarFormat ?? this.downloadSidecarFormat,
    colors: colors ?? this.colors,
    volumeKeyViewerNavigation:
        volumeKeyViewerNavigation ?? this.volumeKeyViewerNavigation,
    autoHideMainNavigation:
        autoHideMainNavigation ?? this.autoHideMainNavigation,
    postLongPressContextMenu:
        postLongPressContextMenu ?? this.postLongPressContextMenu,
    showBookmarkCount: showBookmarkCount ?? this.showBookmarkCount,
    keepBookmarkPickerOpen:
        keepBookmarkPickerOpen ?? this.keepBookmarkPickerOpen,
    rememberLastBookmarkGroup:
        rememberLastBookmarkGroup ?? this.rememberLastBookmarkGroup,
    searchBarScrollBehavior:
        searchBarScrollBehavior ?? this.searchBarScrollBehavior,
    searchBarPosition: searchBarPosition ?? this.searchBarPosition,
    hapticFeedbackLevel: hapticFeedbackLevel ?? this.hapticFeedbackLevel,
    autoBackup: autoBackup ?? this.autoBackup,
    searchRefresh: searchRefresh ?? this.searchRefresh,
    followingTopicSort: followingTopicSort ?? this.followingTopicSort,
    topicFeedMemberSort: topicFeedMemberSort ?? this.topicFeedMemberSort,
    relatedPostsOrder: relatedPostsOrder ?? this.relatedPostsOrder,
    groupRelatedPosts: groupRelatedPosts ?? this.groupRelatedPosts,
    videoCacheMaxSize: videoCacheMaxSize ?? this.videoCacheMaxSize,
    imageCacheMaxSize: imageCacheMaxSize ?? this.imageCacheMaxSize,
  );

  Map<String, dynamic> toJson() {
    final listing = this.listing.toJson();
    final viewer = this.viewer.toJson();

    return {
      ...listing,
      ...viewer,
      'safeMode': safeMode,
      'hideBlacklist': blacklistedTags,
      'themeMode': themeMode.index,
      'dataCollectingStatus': dataCollectingStatus.toData(),
      'language': language,
      'downloadPath': downloadPath,
      'imageQualityInFullView': imageQualityInFullView.toData(),
      'autoFocusSearchBar': autoFocusSearchBar,
      'currentBooruConfigId': currentBooruConfigId,
      'booruConfigIdOrders': booruConfigIdOrders,
      'downloadQuality': downloadQuality.toData(),
      'enableIncognitoModeForKeyboard': enableIncognitoModeForKeyboard,
      'enableDynamicColoring': enableDynamicColoring,
      'clearImageCacheOnStartup': clearImageCacheOnStartup,
      'appLockType': appLockType.toData(),
      'appLockTimeoutSeconds': appLockTimeoutSeconds,
      'hideAppPreviewWhenBackgrounded': hideAppPreviewWhenBackgrounded,
      'bookmarkFilterType': bookmarkFilterType.toData(),
      'booruConfigSelectorPosition': booruConfigSelectorPosition.toData(),
      'booruConfigSelectorScrollDirection': booruConfigSelectorScrollDirection
          .toData(),
      'swipeAreaToOpenSidebarPercentage': swipeAreaToOpenSidebarPercentage,
      'booruConfigLabelVisibility': booruConfigLabelVisibility.toData(),
      'reduceAnimations': reduceAnimations,
      'downloadFileExistedBehavior': downloadFileExistedBehavior.toData(),
      'downloadNotificationsEnabled': downloadNotificationsEnabled,
      'automaticUpdateChecks': automaticUpdateChecks,
      'downloadNetworkPolicy': downloadNetworkPolicy.toData(),
      'downloadSidecarFormat': downloadSidecarFormat.name,
      'colors': colors?.toJson(),
      'volumeKeyViewerNavigation': volumeKeyViewerNavigation,
      'autoHideMainNavigation': autoHideMainNavigation,
      'postLongPressContextMenu': postLongPressContextMenu,
      'showBookmarkCount': showBookmarkCount,
      'keepBookmarkPickerOpen': keepBookmarkPickerOpen,
      'rememberLastBookmarkGroup': rememberLastBookmarkGroup,
      'searchBarScrollBehavior': searchBarScrollBehavior.toData(),
      'searchBarPosition': searchBarPosition.toData(),
      'hapticFeedbackLevel': hapticFeedbackLevel.toData(),
      'autoBackup': autoBackup.toJson(),
      'searchRefresh': searchRefresh.toJson(),
      'followingTopicSort': followingTopicSort,
      'topicFeedMemberSort': topicFeedMemberSort,
      'relatedPostsOrder': relatedPostsOrder.name,
      'groupRelatedPosts': groupRelatedPosts,
      'videoCacheMaxSize': videoCacheMaxSize.displayString(),
      'imageCacheMaxSize': imageCacheMaxSize.displayString(),
    };
  }

  @override
  List<Object?> get props => [
    listing,
    viewer,
    safeMode,
    blacklistedTags,
    themeMode,
    language,
    dataCollectingStatus,
    downloadPath,
    imageQualityInFullView,
    autoFocusSearchBar,
    currentBooruConfigId,
    booruConfigIdOrders,
    downloadQuality,
    enableIncognitoModeForKeyboard,
    enableDynamicColoring,
    clearImageCacheOnStartup,
    appLockType,
    appLockTimeoutSeconds,
    hideAppPreviewWhenBackgrounded,
    bookmarkFilterType,
    booruConfigSelectorPosition,
    booruConfigSelectorScrollDirection,
    swipeAreaToOpenSidebarPercentage,
    booruConfigLabelVisibility,
    reduceAnimations,
    downloadFileExistedBehavior,
    downloadNotificationsEnabled,
    automaticUpdateChecks,
    downloadNetworkPolicy,
    downloadSidecarFormat,
    colors,
    volumeKeyViewerNavigation,
    searchBarScrollBehavior,
    autoHideMainNavigation,
    postLongPressContextMenu,
    showBookmarkCount,
    keepBookmarkPickerOpen,
    rememberLastBookmarkGroup,
    searchBarPosition,
    hapticFeedbackLevel,
    autoBackup,
    searchRefresh,
    followingTopicSort,
    topicFeedMemberSort,
    relatedPostsOrder,
    groupRelatedPosts,
    videoCacheMaxSize,
    imageCacheMaxSize,
  ];

  List<String> get booruConfigIdOrderList {
    try {
      if (booruConfigIdOrders.isEmpty) return [];

      return booruConfigIdOrders
          .split(' ')
          .where(isCanonicalProfileId)
          .toList();
    } catch (e) {
      return [];
    }
  }
}

class ListingConfigs extends Equatable {
  const ListingConfigs({
    required this.settings,
    required this.enable,
  });

  ListingConfigs.undefined()
    : settings = Settings.defaultSettings.listing,
      enable = false;

  factory ListingConfigs.fromJsonString(String? jsonString) =>
      switch (jsonString) {
        null => ListingConfigs.undefined(),
        final String s => tryDecodeJson(s).fold(
          (_) => ListingConfigs.undefined(),
          (json) => ListingConfigs.fromJson(json),
        ),
      };

  factory ListingConfigs.fromJson(Map<String, dynamic> json) {
    return ListingConfigs(
      settings: ImageListingSettings.fromJson(json['settings']),
      enable: json['enable'],
    );
  }
  final ImageListingSettings settings;
  final bool enable;

  ListingConfigs copyWith({
    ImageListingSettings? settings,
    bool? enable,
  }) {
    return ListingConfigs(
      settings: settings ?? this.settings,
      enable: enable ?? this.enable,
    );
  }

  @override
  List<Object> get props => [settings, enable];

  Map<String, dynamic> toJson() => {
    'settings': settings.toJson(),
    'enable': enable,
  };

  String toJsonString() => jsonEncode(toJson());
}

class ViewerConfigs extends Equatable {
  const ViewerConfigs({
    required this.settings,
    required this.enable,
    this.toolbarLayout,
  });

  ViewerConfigs.undefined()
    : settings = Settings.defaultSettings.viewer,
      enable = false,
      toolbarLayout = null;

  factory ViewerConfigs.fromJsonString(String? jsonString) =>
      switch (jsonString) {
        null => ViewerConfigs.undefined(),
        final String s => tryDecodeJson(s).fold(
          (_) => ViewerConfigs.undefined(),
          (json) => ViewerConfigs.fromJson(json),
        ),
      };

  factory ViewerConfigs.fromJson(Map<String, dynamic> json) {
    return ViewerConfigs(
      settings: ImageViewerSettings.fromJson(json['settings']),
      enable: json['enable'],
      toolbarLayout: ViewerToolbarLayout.tryParse(json['toolbarLayout']),
    );
  }
  final ImageViewerSettings settings;
  final bool enable;
  final ViewerToolbarLayout? toolbarLayout;

  ViewerConfigs copyWith({
    ImageViewerSettings? settings,
    bool? enable,
    ViewerToolbarLayout? Function()? toolbarLayout,
  }) {
    return ViewerConfigs(
      settings: settings ?? this.settings,
      enable: enable ?? this.enable,
      toolbarLayout: toolbarLayout == null
          ? this.toolbarLayout
          : toolbarLayout(),
    );
  }

  @override
  List<Object?> get props => [settings, enable, toolbarLayout];

  Map<String, dynamic> toJson() => {
    'settings': settings.toJson(),
    'enable': enable,
    if (toolbarLayout case final layout?) 'toolbarLayout': layout.toJson(),
  };

  String toJsonString() => jsonEncode(toJson());
}

class ImageViewerSettings extends Equatable {
  const ImageViewerSettings({
    this.postQuality = PostQuality.high,
    required this.loadOriginalOnZoom,
    required this.snapZoomToFit,
    required this.autoAdjustComicStrips,
    required this.postDetailsOverlayInitialState,
    required this.slideshowDirection,
    required this.slideshowInterval,
    required this.slideshowTransitionType,
    required this.slideshowVideoBehavior,
    required this.videoAudioDefaultState,
    required this.videoPlayerEngine,
    required this.enableVideoCache,
    required this.doubleTapSeekDuration,
  });

  // Legacy swipeMode and doubleTapZoomMode values are intentionally ignored,
  // including restored global and per-profile settings. Post navigation is
  // always horizontal and image double-tap always uses aspect-aware Classic.
  ImageViewerSettings.fromJson(Map<String, dynamic> json)
    : postQuality = PostQuality.parse(json['postQuality']),
      loadOriginalOnZoom = json['loadOriginalOnZoom'] ?? true,
      snapZoomToFit = json['snapZoomToFit'] ?? true,
      autoAdjustComicStrips = json['autoAdjustComicStrips'] ?? true,
      postDetailsOverlayInitialState = PostDetailsOverlayInitialState.parse(
        json['postDetailsOverlayInitialState'],
      ),
      slideshowDirection = SlideshowDirection.parse(json['slideshowDirection']),
      slideshowInterval = json['slideshowInterval'] ?? 6,
      slideshowTransitionType = SlideshowTransitionType.parse(
        json['slideshowTransitionType'],
      ),
      slideshowVideoBehavior = SlideshowVideoBehavior.parse(
        json['slideshowVideoBehavior'],
      ),
      videoAudioDefaultState = VideoAudioDefaultState.parse(
        json['videoAudioDefaultState'],
      ),
      videoPlayerEngine = VideoPlayerEngine.parse(
        json['videoPlayerEngine'],
      ),
      enableVideoCache = json['enableVideoCache'] ?? true,
      doubleTapSeekDuration = json['doubleTapSeekDuration'] ?? 10;

  final PostQuality postQuality;
  final bool loadOriginalOnZoom;
  final bool snapZoomToFit;
  final bool autoAdjustComicStrips;
  final PostDetailsOverlayInitialState postDetailsOverlayInitialState;
  final SlideshowDirection slideshowDirection;
  final double slideshowInterval;
  final SlideshowTransitionType slideshowTransitionType;
  final SlideshowVideoBehavior slideshowVideoBehavior;
  final VideoAudioDefaultState videoAudioDefaultState;
  final VideoPlayerEngine videoPlayerEngine;
  final bool enableVideoCache;
  final int doubleTapSeekDuration;

  ImageViewerSettings copyWith({
    PostQuality? postQuality,
    bool? loadOriginalOnZoom,
    bool? snapZoomToFit,
    bool? autoAdjustComicStrips,
    PostDetailsOverlayInitialState? postDetailsOverlayInitialState,
    SlideshowDirection? slideshowDirection,
    double? slideshowInterval,
    SlideshowTransitionType? slideshowTransitionType,
    SlideshowVideoBehavior? slideshowVideoBehavior,
    VideoAudioDefaultState? videoAudioDefaultState,
    VideoPlayerEngine? videoPlayerEngine,
    bool? enableVideoCache,
    int? doubleTapSeekDuration,
  }) {
    return ImageViewerSettings(
      postQuality: postQuality ?? this.postQuality,
      loadOriginalOnZoom: loadOriginalOnZoom ?? this.loadOriginalOnZoom,
      snapZoomToFit: snapZoomToFit ?? this.snapZoomToFit,
      autoAdjustComicStrips:
          autoAdjustComicStrips ?? this.autoAdjustComicStrips,
      postDetailsOverlayInitialState:
          postDetailsOverlayInitialState ?? this.postDetailsOverlayInitialState,
      slideshowDirection: slideshowDirection ?? this.slideshowDirection,
      slideshowInterval: slideshowInterval ?? this.slideshowInterval,
      slideshowTransitionType:
          slideshowTransitionType ?? this.slideshowTransitionType,
      slideshowVideoBehavior:
          slideshowVideoBehavior ?? this.slideshowVideoBehavior,
      videoAudioDefaultState:
          videoAudioDefaultState ?? this.videoAudioDefaultState,
      videoPlayerEngine: videoPlayerEngine ?? this.videoPlayerEngine,
      enableVideoCache: enableVideoCache ?? this.enableVideoCache,
      doubleTapSeekDuration:
          doubleTapSeekDuration ?? this.doubleTapSeekDuration,
    );
  }

  Map<String, dynamic> toJson() => {
    'postQuality': postQuality.toData(),
    'loadOriginalOnZoom': loadOriginalOnZoom,
    'snapZoomToFit': snapZoomToFit,
    'autoAdjustComicStrips': autoAdjustComicStrips,
    'postDetailsOverlayInitialState': postDetailsOverlayInitialState.toData(),
    'slideshowDirection': slideshowDirection.toData(),
    'slideshowInterval': slideshowInterval,
    'slideshowTransitionType': slideshowTransitionType.toData(),
    'slideshowVideoBehavior': slideshowVideoBehavior.toData(),
    'videoAudioDefaultState': videoAudioDefaultState.toData(),
    'videoPlayerEngine': videoPlayerEngine.toData(),
    'enableVideoCache': enableVideoCache,
    'doubleTapSeekDuration': doubleTapSeekDuration,
  };

  @override
  List<Object> get props => [
    postQuality,
    loadOriginalOnZoom,
    snapZoomToFit,
    autoAdjustComicStrips,
    postDetailsOverlayInitialState,
    slideshowDirection,
    slideshowInterval,
    slideshowTransitionType,
    slideshowVideoBehavior,
    videoAudioDefaultState,
    videoPlayerEngine,
    enableVideoCache,
    doubleTapSeekDuration,
  ];
}

class ImageListingSettings extends Equatable {
  const ImageListingSettings({
    required this.gridSize,
    required this.imageListType,
    required this.imageQuality,
    required this.pageMode,
    required this.pageIndicatorPosition,
    required this.showScoresInGrid,
    required this.showPostListConfigHeader,
    this.keepTimelineToolbarVisible = false,
    required this.mediaBlurCondition,
    required this.imageGridSpacing,
    required this.imageBorderRadius,
    required this.imageGridPadding,
    required this.imageGridAspectRatio,
    required this.postsPerPage,
    required this.animatedPostsDefaultState,
  });

  ImageListingSettings.fromJson(Map<String, dynamic> json)
    : gridSize = GridSize.parse(json['gridSize']),
      imageQuality = ImageQuality.parse(json['imageQuality']),
      imageListType = ImageListType.parse(json['imageListType']),
      pageMode = PageMode.parse(
        json['contentOrganizationCategory'],
      ),
      showScoresInGrid = json['showScoresInGrid'] ?? false,
      showPostListConfigHeader = json['showPostListConfigHeader'] ?? true,
      keepTimelineToolbarVisible = json['keepTimelineToolbarVisible'] == true,
      imageBorderRadius = json['imageBorderRadius'],
      pageIndicatorPosition = PageIndicatorPosition.parse(
        json['pageIndicatorPosition'],
      ),
      mediaBlurCondition = MediaBlurCondition.parse(
        json['mediaBlurCondition'],
      ),
      postsPerPage = json['postsPerPage'] ?? 60,
      imageGridAspectRatio = json['imageGridAspectRatio'] ?? 0.7,
      imageGridPadding = json['imageGridPadding'] ?? 4,
      imageGridSpacing = json['imageGridSpacing'] ?? 4,
      animatedPostsDefaultState = AnimatedPostsDefaultState.parse(
        json['animatedPostsDefaultState'],
      );

  final GridSize gridSize;
  final ImageListType imageListType;
  final ImageQuality imageQuality;
  final PageMode pageMode;
  final PageIndicatorPosition pageIndicatorPosition;
  final bool showScoresInGrid;
  // Retained only for older callers/backups; never interpreted as pinning.
  final bool showPostListConfigHeader;
  final bool keepTimelineToolbarVisible;
  final MediaBlurCondition mediaBlurCondition;
  final double imageGridSpacing;
  final double imageBorderRadius;
  final double imageGridPadding;
  final double imageGridAspectRatio;
  final int postsPerPage;
  final AnimatedPostsDefaultState animatedPostsDefaultState;

  ImageListingSettings copyWith({
    GridSize? gridSize,
    ImageListType? imageListType,
    ImageQuality? imageQuality,
    PageMode? pageMode,
    PageIndicatorPosition? pageIndicatorPosition,
    bool? showScoresInGrid,
    bool? showPostListConfigHeader,
    bool? keepTimelineToolbarVisible,
    MediaBlurCondition? mediaBlurCondition,
    bool? enableDynamicColoring,
    KurumiThemeMode? themeMode,
    double? imageGridSpacing,
    double? imageBorderRadius,
    double? imageGridPadding,
    double? imageGridAspectRatio,
    int? postsPerPage,
    AnimatedPostsDefaultState? animatedPostsDefaultState,
  }) {
    return ImageListingSettings(
      gridSize: gridSize ?? this.gridSize,
      imageListType: imageListType ?? this.imageListType,
      imageQuality: imageQuality ?? this.imageQuality,
      pageMode: pageMode ?? this.pageMode,
      pageIndicatorPosition:
          pageIndicatorPosition ?? this.pageIndicatorPosition,
      showScoresInGrid: showScoresInGrid ?? this.showScoresInGrid,
      showPostListConfigHeader:
          showPostListConfigHeader ?? this.showPostListConfigHeader,
      keepTimelineToolbarVisible:
          keepTimelineToolbarVisible ?? this.keepTimelineToolbarVisible,
      mediaBlurCondition: mediaBlurCondition ?? this.mediaBlurCondition,
      imageGridSpacing: imageGridSpacing ?? this.imageGridSpacing,
      imageBorderRadius: imageBorderRadius ?? this.imageBorderRadius,
      imageGridPadding: imageGridPadding ?? this.imageGridPadding,
      imageGridAspectRatio: imageGridAspectRatio ?? this.imageGridAspectRatio,
      postsPerPage: postsPerPage ?? this.postsPerPage,
      animatedPostsDefaultState:
          animatedPostsDefaultState ?? this.animatedPostsDefaultState,
    );
  }

  Map<String, dynamic> toJson() => {
    'gridSize': gridSize.toData(),
    'imageListType': imageListType.toData(),
    'imageQuality': imageQuality.toData(),
    'contentOrganizationCategory': pageMode.toData(),
    'pageIndicatorPosition': pageIndicatorPosition.toData(),
    'showScoresInGrid': showScoresInGrid,
    'showPostListConfigHeader': showPostListConfigHeader,
    'keepTimelineToolbarVisible': keepTimelineToolbarVisible,
    'mediaBlurCondition': mediaBlurCondition.toData(),
    'imageGridSpacing': imageGridSpacing,
    'imageBorderRadius': imageBorderRadius,
    'imageGridPadding': imageGridPadding,
    'imageGridAspectRatio': imageGridAspectRatio,
    'postsPerPage': postsPerPage,
    'animatedPostsDefaultState': animatedPostsDefaultState.toData(),
  };

  @override
  List<Object> get props => [
    gridSize,
    imageListType,
    imageQuality,
    pageMode,
    pageIndicatorPosition,
    showScoresInGrid,
    showPostListConfigHeader,
    keepTimelineToolbarVisible,
    mediaBlurCondition,
    imageGridSpacing,
    imageBorderRadius,
    imageGridPadding,
    imageGridAspectRatio,
    postsPerPage,
    animatedPostsDefaultState,
  ];
}
