// Dart imports:
import 'dart:io';

// Package imports:
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_http2_adapter/dio_http2_adapter.dart';

// Project imports:
import '../../../../../foundation/loggers.dart';
import '../../../../proxy/client.dart';
import '../../../../proxy/types.dart';
import '../data/client.dart';
import '../coordination/api_request_coordinator.dart';
import '../coordination/coordinated_dio.dart';
import '../interceptors/auto_refresh_auth_interceptor.dart';
import '../interceptors/dio_image_deduplicate_interceptor.dart';
import '../interceptors/dio_logger_interceptor.dart';
import '../interceptors/dio_protection_interceptor.dart';
import '../types/dio_options.dart';
import '../types/http_adapter_config.dart';
import '../types/http_utils.dart';
import '../types/network_protocol_info.dart';

Dio newGenericDio({
  required String? baseUrl,
  String? userAgent,
  Logger? logger,
  NetworkProtocolInfo? protocolInfo,
  Map<String, dynamic>? headers,
  ProxySettings? proxySettings,
  List<Interceptor>? additionalInterceptors,
  bool skipCertificateVerification = false,
  ApiRequestCoordinator? apiCoordinator,
}) {
  final dio =
      Dio(
          BaseOptions(
            baseUrl: baseUrl ?? '',
            headers: {
              AppHttpHeaders.userAgentHeader: ?userAgent,
              ...?headers,
            },
          ),
        )
        ..httpClientAdapter = _createHttpClientAdapter(
          logger: logger,
          userAgent: userAgent,
          protocolInfo: protocolInfo,
          proxy: proxySettings,
          skipCertificateVerification: skipCertificateVerification,
        );

  dio.interceptors.add(ImageRequestDeduplicateInterceptor());

  if (logger != null) {
    dio.interceptors.add(
      LoggingInterceptor(
        logger: logger,
      ),
    );
  }

  additionalInterceptors?.forEach(dio.interceptors.add);
  if (apiCoordinator != null) coordinateApiDio(dio, apiCoordinator);

  return dio;
}

Dio newDio({
  required DioOptions options,
  List<Interceptor>? additionalInterceptors,
  ApiRequestCoordinator? apiCoordinator,
}) {
  final dio = newGenericDio(
    baseUrl: _cleanUrl(options.baseUrl),
    userAgent: options.userAgent,
    logger: options.loggerService,
    protocolInfo: options.networkProtocolInfo,
    proxySettings: options.proxySettings,
    additionalInterceptors: additionalInterceptors,
    skipCertificateVerification: options.skipCertificateVerification,
  );

  if (apiCoordinator != null) {
    // The configured installation can be narrower than the cleaned API URL.
    coordinateApiDio(
      dio,
      apiCoordinator,
      imageSource: Uri.tryParse(options.baseUrl),
    );
  }

  dio.interceptors.add(
    DioProtectionInterceptor(
      protectionHandler: options.ddosProtectionHandler,
      dio: dio,
      protocolOverridden: options.networkProtocolInfo.customProtocol != null,
    ),
  );

  for (final auth in dio.interceptors.whereType<AutoRefreshAuthInterceptor>()) {
    auth.attach(dio);
  }
  return dio;
}

HttpClientAdapter _createHttpClientAdapter({
  Logger? logger,
  String? userAgent,
  NetworkProtocolInfo? protocolInfo,
  ProxySettings? proxy,
  bool skipCertificateVerification = false,
}) {
  final config = HttpAdapterConfig.fromContext(
    protocolInfo: protocolInfo,
    proxySettings: proxy,
    logger: logger,
    userAgent: userAgent,
    skipCertificateVerification: skipCertificateVerification,
  );

  logger?.info(
    'Network',
    'Adapter inputs protocol=${protocolInfo?.customProtocol?.name ?? 'auto'} '
        'detected=${protocolInfo?.detectedProtocol?.name ?? 'unknown'} '
        'cronetAvailable=${protocolInfo?.platform.cronetAvailable ?? false}',
  );

  return switch (config) {
    DefaultAdapterConfig(
      :final logger,
      :final skipCertificateVerification,
    ) =>
      _createDefaultAdapter(logger, skipCertificateVerification),
    ProxyAdapterConfig(:final proxySettings, :final logger) =>
      _createProxyAdapter(proxySettings, logger),
    NativeAdapterConfig(:final userAgent, :final logger) =>
      _createNativeAdapter(userAgent, logger),
    WinHttpAdapterConfig(:final userAgent, :final logger) =>
      _createWinHttpAdapter(userAgent, logger),
    Http2AdapterConfig(:final logger) => _createHttp2Adapter(logger),
  };
}

HttpClientAdapter _createDefaultAdapter(
  Logger? logger,
  bool skipCertificateVerification,
) {
  if (skipCertificateVerification) {
    logger?.info('Network', 'Using default adapter (skip cert verification)');
    return IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.badCertificateCallback = (cert, host, port) => true;
        return client;
      },
    );
  }

  logger?.info('Network', 'Using default adapter');
  return HttpClientAdapter();
}

HttpClientAdapter _createProxyAdapter(
  ProxySettings proxySettings,
  Logger? logger,
) {
  logger?.info('Network', 'Using proxy adapter');
  return IOHttpClientAdapter(
    createHttpClient: () =>
        createProxyHttpClient(proxySettings, logger: logger),
  );
}

HttpClientAdapter _createNativeAdapter(String? userAgent, Logger? logger) {
  try {
    logger?.info('Network', 'Using native adapter');
    return newNativeAdapter(userAgent: userAgent);
  } catch (error, stackTrace) {
    final fallback = _createDefaultAdapter(logger, false);
    logger?.handledError(
      'Network',
      'create_native_adapter',
      error: error,
      stackTrace: stackTrace,
      outcome: 'default_adapter_selected',
      level: LogLevel.warning,
    );
    return fallback;
  }
}

HttpClientAdapter _createWinHttpAdapter(String? userAgent, Logger? logger) {
  try {
    logger?.info('Network', 'Using Windows WinHTTP adapter');
    return newWinHttpAdapter(userAgent: userAgent);
  } catch (error, stackTrace) {
    final fallback = _createDefaultAdapter(logger, false);
    logger?.handledError(
      'Network',
      'create_winhttp_adapter',
      error: error,
      stackTrace: stackTrace,
      outcome: 'default_adapter_selected',
      level: LogLevel.warning,
    );
    return fallback;
  }
}

HttpClientAdapter _createHttp2Adapter(Logger? logger) {
  logger?.info('Network', 'Using HTTP2 adapter');
  return Http2Adapter(
    ConnectionManager(
      idleTimeout: const Duration(seconds: 30),
      clientSettings: const ClientSettings(
        streamWindowSize: 6 << 20,
        connectionWindowSize: 15 << 20,
      ),
    ),
    autoUncompress: true,
  );
}

// Some user might input the url with /index.php/ or /index.php so we need to clean it
String _cleanUrl(String url) {
  // if /index.php/ or /index.php is present, remove it
  if (url.endsWith('/index.php/')) {
    return url.replaceAll('/index.php/', '/');
  } else if (url.endsWith('/index.php')) {
    return url.replaceAll('/index.php', '/');
  } else {
    return url;
  }
}
