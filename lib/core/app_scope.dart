// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../boorus/nhentai/availability.dart';
import '../boorus/registry.dart';
import '../foundation/app_rating/providers.dart';
import '../foundation/app_update/providers.dart';
import '../foundation/applock/applock.dart';
import '../foundation/boot/providers.dart';
import '../foundation/browser/providers.dart';
import '../foundation/data_mutation_coordinator.dart';
import '../foundation/filesystem.dart';
import '../foundation/iap/iap.dart';
import '../foundation/info/app_info.dart';
import '../foundation/info/device_info.dart';
import '../foundation/info/package_info.dart';
import '../foundation/loggers/providers.dart';
import '../foundation/networking/connectivity_service.dart';
import '../foundation/picker.dart';
import '../foundation/pincode/pincode.dart';
import '../foundation/platform.dart';
import '../foundation/url_launcher.dart';
import '../foundation/vendors/google/providers.dart';
import '../foundation/webview_user_agent.dart';
import '../foundation/window.dart';
import 'blacklists/providers.dart';
import 'bookmarks/providers.dart';
import 'boorus/booru/providers.dart';
import 'boorus/engine/providers.dart';
import 'backups/auto/alert.dart';
import 'bootstrap/boorusama_runtime.dart';
import 'cache/providers.dart';
import 'configs/manage/providers.dart';
import 'configs/config/src/data/coordinated_booru_config_repository.dart';
import 'debug/providers.dart';
import 'developer_options/providers.dart';
import 'downloads/downloader/providers.dart';
import 'http/cookies/providers.dart';
import 'search/histories/src/data/providers.dart';
import 'search/following_topics/src/data/providers.dart';
import 'settings/providers.dart';
import 'tags/configs/providers.dart';
import 'tags/favorites/src/providers/providers.dart';
import 'widgets/widgets.dart';

class BoorusamaAppScope extends StatelessWidget {
  const BoorusamaAppScope({
    required this.runtime,
    required this.child,
    this.additionalOverrides = const [],
    this.runtimeScope,
    super.key,
  });

  final BoorusamaRuntime runtime;
  final Widget child;
  final List<Override> additionalOverrides;
  final BoorusamaRuntimeScope? runtimeScope;

  @override
  Widget build(BuildContext context) {
    final initialState = runtime.initialState;

    return Reboot(
      initialData: RebootData(
        config: initialState.initialConfig,
        configs: initialState.configs,
        settings: initialState.settings,
      ),
      builder: (context, data, key) => BooruLocalization(
        child: switch (runtimeScope) {
          final scope? => FutureBuilder<ProviderContainer>(
            key: key,
            future: scope.forUi(data, key),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                Error.throwWithStackTrace(
                  snapshot.error!,
                  snapshot.stackTrace!,
                );
              }
              final container = snapshot.data;
              return container == null
                  ? const SizedBox.shrink()
                  : UncontrolledProviderScope(
                      container: container,
                      child: child,
                    );
            },
          ),
          null => ProviderScope(
            key: key,
            overrides: [
              ...buildBoorusamaOverrides(runtime, data),
              ...additionalOverrides,
            ],
            child: child,
          ),
        },
      ),
    );
  }
}

/// Owns the same provider generation before and after the Android Activity
/// attaches. Reboot replaces that generation only after its consumers leave.
final class BoorusamaRuntimeScope {
  BoorusamaRuntimeScope(this.runtime, {required this.beforeRetire}) {
    final state = runtime.initialState;
    final container = _create(
      RebootData(
        config: state.initialConfig,
        configs: state.configs,
        settings: state.settings,
      ),
    );
    _active = container;
    _current = Future.value(container);
  }

  final BoorusamaRuntime runtime;
  final Future<void> Function(ProviderContainer) beforeRetire;
  late Future<ProviderContainer> _current;
  ProviderContainer? _active;
  Key? _uiKey;

  Future<ProviderContainer> get current => _current;
  ProviderContainer? get active => _active;
  bool owns(ProviderContainer container) => identical(_active, container);

  Future<ProviderContainer> forUi(RebootData data, Key key) {
    final previousKey = _uiKey;
    _uiKey = key;
    if (previousKey == null || previousKey == key) return _current;
    final previous = _current;
    _active = null;
    return _current = _replace(previous, data, key);
  }

  ProviderContainer _create(RebootData data) => ProviderContainer(
    overrides: buildBoorusamaOverrides(runtime, data),
  );

  Future<ProviderContainer> _replace(
    Future<ProviderContainer> previous,
    RebootData data,
    Key key,
  ) async {
    await WidgetsBinding.instance.endOfFrame;
    final retired = await previous;
    await beforeRetire(retired);
    final following = retired.exists(followingTopicRepositoryProvider)
        ? retired.read(followingTopicRepositoryProvider.notifier)
        : null;
    retired.dispose();
    await following?.closeFuture;
    final next = _create(data);
    if (key == _uiKey) _active = next;
    return next;
  }
}

List<Override> buildBoorusamaOverrides(
  BoorusamaRuntime runtime,
  RebootData rebootData,
) {
  final initialState = runtime.initialState;
  final dependencies = runtime.dependencies;

  return [
    appFileSystemProvider.overrideWithValue(dependencies.fileSystem),
    appPlatformProvider.overrideWithValue(dependencies.platform),
    if (dependencies.platform.isAndroid)
      autoBackupAlertStoreProvider.overrideWithValue(
        const AndroidAutoBackupAlertStore(),
      ),
    nhentaiAvailableProvider.overrideWithValue(dependencies.platform.isAndroid),
    webViewUserAgentServiceProvider.overrideWithValue(
      dependencies.webViewUserAgentService,
    ),
    embeddedBrowserFactoryProvider.overrideWithValue(
      dependencies.embeddedBrowserFactory,
    ),
    cookieJarFactoryProvider.overrideWithValue(dependencies.cookieJarFactory),
    appFilePickerProvider.overrideWithValue(dependencies.appFilePicker),
    externalUrlLauncherProvider.overrideWithValue(
      dependencies.externalUrlLauncher,
    ),
    connectivityServiceProvider.overrideWithValue(
      dependencies.connectivityService,
    ),
    deviceAuthenticatorProvider.overrideWithValue(
      dependencies.deviceAuthenticator,
    ),
    pinCredentialRepositoryFactoryProvider.overrideWithValue(
      dependencies.pinCredentialRepositoryFactory,
    ),
    windowServiceProvider.overrideWithValue(dependencies.windowService),
    booruEngineRegistryProvider.overrideWith(
      (ref) => ref.watch(
        booruInitEngineProvider(
          (
            db: dependencies.booruDb,
            registry: dependencies.booruRegistry,
          ),
        ),
      ),
    ),
    appRatingProvider.overrideWithValue(dependencies.appRatingService),
    iapFactoryProvider.overrideWithValue(dependencies.iapFactory),
    isFossBuildProvider.overrideWithValue(dependencies.isFossBuild),
    if (dependencies.appUpdateChecker case final builder?)
      appUpdateCheckerProvider.overrideWith(
        (_) => builder(dependencies.packageInfo),
      ),
    booruDbProvider.overrideWithValue(dependencies.booruDb),
    bookmarkRepositoryFactoryProvider.overrideWithValue(
      dependencies.bookmarkRepositoryFactory,
    ),
    bookmarkGroupRepositoryFactoryProvider.overrideWithValue(
      dependencies.bookmarkGroupRepositoryFactory,
    ),
    globalBlacklistedTagRepositoryFactoryProvider.overrideWithValue(
      dependencies.globalBlacklistedTagRepositoryFactory,
    ),
    favoriteTagRepositoryFactoryProvider.overrideWithValue(
      dependencies.favoriteTagRepositoryFactory,
    ),
    searchHistoryRepositoryFactoryProvider.overrideWithValue(
      dependencies.searchHistoryRepositoryFactory,
    ),
    downloadServiceFactoryProvider.overrideWithValue(
      dependencies.downloadServiceFactory,
    ),
    tagInfoProvider.overrideWithValue(dependencies.tagInfo),
    settingsRepoProvider.overrideWithValue(dependencies.settingsRepository),
    developerOptionsRepositoryProvider.overrideWithValue(
      dependencies.developerOptionsRepository,
    ),
    developerOptionsNotifierProvider.overrideWith(
      () => DeveloperOptionsNotifier(initialState.developerOptions),
    ),
    settingsNotifierProvider.overrideWith(
      () => SettingsNotifier(rebootData.settings),
    ),
    initialSettingsProvider.overrideWithValue(rebootData.settings),
    booruConfigRepoProvider.overrideWith(
      (ref) => CoordinatedBooruConfigRepository(
        dependencies.booruConfigRepository,
        ref.watch(dataMutationCoordinatorProvider),
      ),
    ),
    booruConfigProvider.overrideWith(
      () => BooruConfigNotifier(initialConfigs: rebootData.configs),
    ),
    initialSettingsBooruConfigProvider.overrideWithValue(rebootData.config),
    loggerProvider.overrideWithValue(dependencies.logger),
    deviceInfoProvider.overrideWithValue(dependencies.deviceInfo),
    packageInfoProvider.overrideWithValue(dependencies.packageInfo),
    appInfoProvider.overrideWithValue(dependencies.appInfo),
    appLoggerProvider.overrideWithValue(dependencies.appLogger),
    logOptionsRepositoryProvider.overrideWithValue(
      dependencies.logOptionsRepository,
    ),
    logOptionsProvider.overrideWith(
      () => LogOptionsNotifier(initialState.logOptions),
    ),
    miscDataStoreProvider.overrideWithValue(dependencies.miscDataStore),
    persistentCacheStoreProvider.overrideWithValue(
      dependencies.persistentCacheStore,
    ),
    isCronetAvailableProvider.overrideWithValue(
      dependencies.isCronetAvailable,
    ),
  ];
}
