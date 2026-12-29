// Package imports:
import 'package:hive_ce/hive.dart';

// Project imports:
import '../types.dart';

const _automaticMediaLoadingEnabledKey = 'automatic_media_loading_enabled';
const _counterKey = 'rule34video_request_counter';
const _zoomStudyEnabledKey = 'zoom_study_enabled';

abstract interface class DeveloperOptionsRepository {
  bool get rule34VideoCounterEnabled;
  Future<void> saveRule34VideoCounter(bool enabled);

  Future<DeveloperOptions> load();

  Future<void> save(DeveloperOptions options);
}

class HiveDeveloperOptionsRepository implements DeveloperOptionsRepository {
  HiveDeveloperOptionsRepository(this._box);

  final Future<Box<bool>> _box;

  // Ready synchronously when the first request coordinator is created.
  var _counterEnabled = false;

  @override
  bool get rule34VideoCounterEnabled => _counterEnabled;

  @override
  Future<void> saveRule34VideoCounter(bool enabled) async {
    await (await _box).put(_counterKey, enabled);
    _counterEnabled = enabled;
  }

  @override
  Future<DeveloperOptions> load() async {
    final box = await _box;

    return DeveloperOptions(
      automaticMediaLoadingEnabled:
          box.get(
            _automaticMediaLoadingEnabledKey,
            defaultValue: true,
          ) ??
          true,
      zoomStudyEnabled: box.get(_zoomStudyEnabledKey) ?? false,
    );
  }

  @override
  Future<void> save(DeveloperOptions options) async {
    final box = await _box;
    await box.put(
      _automaticMediaLoadingEnabledKey,
      options.automaticMediaLoadingEnabled,
    );
    await box.put(_zoomStudyEnabledKey, options.zoomStudyEnabled);
  }
}

Future<DeveloperOptionsRepository> createDeveloperOptionsRepository({
  required bool loadRequestCounter,
}) async {
  final box = Hive.openBox<bool>('developer_options');
  final repository = HiveDeveloperOptionsRepository(box);
  if (loadRequestCounter) {
    repository._counterEnabled = (await box).get(_counterKey) ?? false;
  }
  return repository;
}
