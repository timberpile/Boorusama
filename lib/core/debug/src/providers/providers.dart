import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logging/app_logger.dart';

final appLoggerProvider = Provider<AppLogger>(
  (ref) => throw UnimplementedError(),
);

final debugLogsProvider = Provider.autoDispose((ref) {
  final logger = ref.watch(appLoggerProvider);
  final onChanged = ref.invalidateSelf;
  logger.addListener(onChanged);
  ref.onDispose(() => logger.removeListener(onChanged));
  return logger.logs;
});
