import 'package:flutter/services.dart' show appFlavor;

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import 'src/developer_options_repository.dart';
import 'types.dart';

final developerOptionsRepositoryProvider = Provider<DeveloperOptionsRepository>(
  (ref) => throw UnimplementedError(),
  name: 'developerOptionsRepositoryProvider',
);

final developerOptionsNotifierProvider =
    NotifierProvider<DeveloperOptionsNotifier, DeveloperOptions>(
      () => throw UnimplementedError(),
      name: 'developerOptionsNotifierProvider',
    );

final automaticMediaLoadingEnabledProvider = Provider<bool>(
  (ref) => ref.watch(
    developerOptionsNotifierProvider.select(
      (options) => options.automaticMediaLoadingEnabled,
    ),
  ),
  name: 'automaticMediaLoadingEnabledProvider',
);

final zoomStudyEnabledProvider = Provider<bool>(
  (ref) => ref.watch(
    developerOptionsNotifierProvider.select(
      (options) => options.zoomStudyEnabled,
    ),
  ),
  name: 'zoomStudyEnabledProvider',
);

class DeveloperOptionsNotifier extends Notifier<DeveloperOptions> {
  DeveloperOptionsNotifier(this.initialOptions);

  final DeveloperOptions initialOptions;

  @override
  DeveloperOptions build() => initialOptions;

  Future<void> setZoomStudyEnabled(bool enabled) async {
    final options = state.copyWith(zoomStudyEnabled: enabled);
    await ref.read(developerOptionsRepositoryProvider).save(options);
    state = options;
  }

  Future<void> setAutomaticMediaLoadingEnabled(bool enabled) async {
    final options = state.copyWith(
      automaticMediaLoadingEnabled: enabled,
    );

    await ref.read(developerOptionsRepositoryProvider).save(options);
    state = options;
  }
}

bool rule34VideoHudAvailable(String? flavor) =>
    flavor == 'dev' || flavor == 'preview';

final rule34VideoHudAvailableProvider = Provider<bool>(
  (ref) => rule34VideoHudAvailable(appFlavor),
);

// A null count means disabled. Only the enabled flag survives a restart.
final rule34VideoRequestCountProvider =
    NotifierProvider<Rule34VideoRequestCount, int?>(
      Rule34VideoRequestCount.new,
    );

class Rule34VideoRequestCount extends Notifier<int?> {
  var _disposed = false;

  @override
  int? build() {
    if (!ref.watch(rule34VideoHudAvailableProvider)) return null;
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final repository = ref.watch(developerOptionsRepositoryProvider);
    return repository.rule34VideoCounterEnabled ? 0 : null;
  }

  Future<void> setEnabled(bool enabled) async {
    if (!ref.read(rule34VideoHudAvailableProvider) ||
        (state != null) == enabled) {
      return;
    }
    final repository = ref.read(developerOptionsRepositoryProvider);
    await repository.saveRule34VideoCounter(enabled);
    if (!_disposed) state = enabled ? 0 : null;
  }

  void recordDispatch() {
    if (state != null) state = state! + 1;
  }

  void reset() {
    if (state != null) state = 0;
  }
}
