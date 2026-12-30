// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

// Project imports:
import '../../../../../foundation/info/app_info.dart';
import '../../../../../foundation/info/package_info.dart';
import '../../../../../foundation/loggers.dart';
import '../../../../../foundation/platform.dart';
import '../../../../../foundation/vendors/google/providers.dart';
import '../../../../boorus/booru/providers.dart';
import '../../../../boorus/booru/types.dart';
import '../../../../boorus/engine/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../configs/network/providers.dart';
import '../../../../ddos/handler/providers.dart';
import '../../../../developer_options/providers.dart';
import '../coordination/api_request_coordinator.dart';
import '../coordination/api_auth_refresh_registry.dart';
import '../data/source_media_http_adapter.dart';
import '../types/dio_options.dart';
import '../types/http_utils.dart';
import '../types/network_protocol_info.dart';
import 'dio.dart';

final apiAuthRefreshRegistryProvider = Provider<ApiAuthRefreshRegistry>(
  (ref) => ApiAuthRefreshRegistry(),
);

final apiRequestCoordinatorProvider = Provider<ApiRequestCoordinator>((ref) {
  final coordinator = ApiRequestCoordinator();
  // Attach before the first dispatch, even if Android has not mounted the UI.
  if (ref.watch(rule34VideoHudAvailableProvider)) {
    ref.listen(rule34VideoRequestCountProvider.select((n) => n != null), (
      _,
      enabled,
    ) {
      coordinator.onVideoDataDispatch = enabled
          ? ref.read(rule34VideoRequestCountProvider.notifier).recordDispatch
          : null;
    }, fireImmediately: true);
  }
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

final defaultDioProvider = Provider.family<Dio, BooruConfigAuth>((ref, config) {
  if (config.anonymousReadScope case final scope?) return scope.dio;
  if (config.booruType == BooruType.nhentai ||
      config.booruType == BooruType.rule34video) {
    return ref.watch(dioForWidgetProvider(config));
  }
  final ddosProtectionHandler = ref.watch(httpDdosProtectionBypassProvider);
  final loggerService = ref.watch(loggerProvider);

  return newDio(
    apiCoordinator: ref.watch(apiRequestCoordinatorProvider),
    options: DioOptions(
      ddosProtectionHandler: ddosProtectionHandler,
      userAgent: ref.watch(defaultUserAgentProvider),
      loggerService: loggerService,
      networkProtocolInfo: ref.watch(
        defaultNetworkProtocolInfoProvider(config),
      ),
      baseUrl: config.url,
      proxySettings: config.proxySettings,
      skipCertificateVerification:
          ref
              .watch(networkSettingsProvider(config))
              .httpSettings
              ?.skipCertificateVerification ??
          false,
    ),
  );
});

final genericDioProvider = Provider<Dio>(
  (ref) {
    final loggerService = ref.watch(loggerProvider);
    final cronetAvailable = ref.watch(isCronetAvailableProvider);

    return newGenericDio(
      baseUrl: null,
      userAgent: ref.watch(defaultUserAgentProvider),
      logger: loggerService,
      protocolInfo: NetworkProtocolInfo.generic(
        appPlatform: ref.watch(appPlatformProvider),
        cronetAvailable: cronetAvailable,
      ),
    );
  },
);

// Replacement media hosts must not inherit source-site authentication
// interceptors, cookies or default credentials.
final mediaOverrideDioProvider = Provider.autoDispose
    .family<Dio, BooruConfigAuth>((ref, config) {
      if (config.anonymousReadScope case final scope?) return scope.dio;
      if (config.booruType == BooruType.nhentai ||
          config.booruType == BooruType.rule34video) {
        return ref.watch(dioForWidgetProvider(config));
      }
      final dio = newDio(
        options: DioOptions(
          ddosProtectionHandler: ref.watch(publicReadProtectionHandlerProvider),
          baseUrl: '',
          userAgent: ref.watch(defaultUserAgentProvider),
          loggerService: ref.watch(loggerProvider),
          networkProtocolInfo: ref.watch(
            defaultNetworkProtocolInfoProvider(config),
          ),
          proxySettings: config.proxySettings,
          skipCertificateVerification:
              ref
                  .watch(networkSettingsProvider(config))
                  .httpSettings
                  ?.skipCertificateVerification ??
              false,
        ),
      );
      // Domain cookies can match both the profile and a sibling media host.
      // Use the host-only public clearance jar, then check every hop below
      // protection and its retries, including same-host installation changes.
      final transport = dio.httpClientAdapter;
      dio.httpClientAdapter = SourceMediaHttpClientAdapter(
        delegate: transport,
        source: Uri.tryParse(config.url) ?? Uri(),
        current: () => true,
        replacement: true,
      );
      ref.onDispose(() {
        dio.close();
        transport.close();
      });
      return dio;
    });

// Don't use this provider inside any of other providers that used inside any of the booru repositories.
// It is only used for widget only to prevent circular dependencies.
final dioForWidgetProvider = Provider.family<Dio, BooruConfigAuth>(
  (ref, config) {
    if (config.anonymousReadScope case final scope?) return scope.dio;
    final repository = ref
        .watch(booruEngineRegistryProvider)
        .getRepository(config.booruType);

    if (repository == null) {
      return ref.watch(genericDioProvider);
    }

    return repository.dio(config);
  },
  name: 'dioProvider',
);

final userAgentProvider = Provider.family<String, BooruConfigAuth>(
  (ref, config) {
    final dio = ref.watch(dioForWidgetProvider(config));

    final userAgent = dio.options.headers[AppHttpHeaders.userAgentHeader];

    return switch (userAgent) {
      final String ua => ua,
      final List<String> uaList => uaList.firstOrNull ?? '',
      _ => '',
    };
  },
);

final httpHeadersProvider =
    Provider.family<Map<String, String>, BooruConfigAuth>(
      (ref, config) {
        if (config.booruType == BooruType.rule34video) {
          return {
            AppHttpHeaders.userAgentHeader: ref.watch(defaultUserAgentProvider),
            'Referer': 'https://rule34video.com/',
          };
        }
        if (config.anonymousReadScope != null ||
            config.booruType == BooruType.nhentai) {
          return {
            AppHttpHeaders.userAgentHeader: ref.watch(defaultUserAgentProvider),
            'Referer':
                config.anonymousReadScope?.source.site.toString() ??
                'https://nhentai.net/',
          };
        }
        return {
          AppHttpHeaders.userAgentHeader: ref.watch(userAgentProvider(config)),
          ...ref.watch(extraHttpHeaderProvider(config)),
          ...ref.watch(cachedBypassDdosHeadersProvider(config.url)),
        };
      },
    );

final extraHttpHeaderProvider =
    Provider.family<Map<String, String>, BooruConfigAuth>(
      (ref, config) {
        final headers = ref
            .watch(booruEngineRegistryProvider)
            .getRepository(config.booruType)
            ?.extraHttpHeaders(config);

        if (headers == null) {
          return {};
        }

        return headers;
      },
    );

final faviconDioProvider = Provider<Dio>((ref) {
  return Dio();
});

final defaultUserAgentProvider = Provider.autoDispose<String>((ref) {
  final appInfo = ref.watch(appInfoProvider);
  final packageInfo = ref.watch(packageInfoProvider);

  return '${appInfo.appName.sentenceCase}/${packageInfo.version}';
});

final defaultNetworkProtocolInfoProvider =
    Provider.family<NetworkProtocolInfo, BooruConfigAuth>((ref, config) {
      final booruDb = ref.watch(booruDbProvider);
      final cronetAvailable = ref.watch(isCronetAvailableProvider);

      final booru =
          booruDb.getBooruFromUrl(config.url) ??
          booruDb.getBooruFromId(config.booruIdHint);
      final detectedProtocol = booru?.getSiteProtocol(config.url);

      final customProtocol = ref
          .watch(networkSettingsProvider(config))
          .httpSettings
          ?.protocolOption
          .toNetworkProtocol();

      return NetworkProtocolInfo(
        customProtocol: customProtocol,
        detectedProtocol: detectedProtocol,
        platform: PlatformInfo.fromAppPlatform(
          ref.watch(appPlatformProvider),
          cronetAvailable: cronetAvailable,
        ),
      );
    });
