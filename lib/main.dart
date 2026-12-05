// Project imports:
import 'core/bootstrap/app_startup.dart';
import 'core/bootstrap/production_boorusama_bootstrap.dart';
import 'core/debug/data.dart';
import 'foundation/app_rating/src/rate_my_app_service.dart';
import 'foundation/app_update/providers.dart';
import 'foundation/filesystem.dart';
import 'foundation/iap/iap.dart';
import 'foundation/platform.dart';
import 'foundation/vendors/google/google_play_services_impl.dart';
import 'foundation/vendors/revenuecat/revenuecat.dart';

void main(List<String> arguments) {
  startBoorusama(
    const ProductionBoorusamaBootstrap(
      fileSystem: IoFileSystem(),
      appRatingService: RateMyAppService(),
      iapFactory: _initIap,
      appUpdateChecker: createDefaultAppUpdateChecker,
      cronetAvailabilityLoader: _loadCronetAvailability,
    ),
    androidRuntime: arguments.contains('android-app-runtime'),
  );
}

Future<bool> _loadCronetAvailability() {
  return CronetImpl(
    gServices: GooglePlayServicesImpl(),
  ).isAvailable();
}

Future<IAP> _initIap() async {
  final logger = createAppLogger();

  if (isMobilePlatform()) {
    return (await initRevenuecatIap(logger)) ?? await initDummyIap();
  }

  return initDummyIap();
}
