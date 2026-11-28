// Project imports:
import 'core/bootstrap/app_startup.dart';
import 'core/bootstrap/production_boorusama_bootstrap.dart';
import 'foundation/app_update/providers.dart';
import 'foundation/filesystem.dart';
import 'foundation/iap/iap.dart';

void main(List<String> arguments) {
  startBoorusama(
    const ProductionBoorusamaBootstrap(
      fileSystem: IoFileSystem(),
      isFossBuild: true,
      iapFactory: initDummyIap,
      appUpdateChecker: createDefaultAppUpdateChecker,
    ),
    androidRuntime: arguments.contains('android-app-runtime'),
  );
}
