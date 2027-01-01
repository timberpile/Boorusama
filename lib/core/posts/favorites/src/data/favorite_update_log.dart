import 'dart:async';

import '../../../../../foundation/loggers/logger.dart';
import '../types/favorite_interruption.dart';
import '../types/types.dart';

final _reportKey = Object();

void _warn(Logger logger) => logger.warn(
  'Favorites',
  'Favorite update not confirmed. Retry the action.',
);

/// Direct engine callers and the menu can observe the same rejection.
void reportUnconfirmedFavorite(Logger logger) {
  final report = Zone.current[_reportKey] as void Function()?;
  if (report != null) return report();
  _warn(logger);
}

/// Scope deduplication to one write, never to a user, post or time interval.
Future<void> confirmFavoriteUpdate(
  Logger logger,
  Future<bool> Function() update,
) async {
  var reported = false;
  void report() {
    if (reported) return;
    reported = true;
    _warn(logger);
  }

  try {
    final success = await runZoned(update, zoneValues: {_reportKey: report});
    if (!success) throw FavoriteActionFailure.unconfirmed;
  } catch (error) {
    if (!isFavoriteRequestInterruption(error)) report();
    rethrow;
  }
}
