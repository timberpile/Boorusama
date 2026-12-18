import 'dart:math';

import 'package:clock/clock.dart';

// Both stores sort by millisecond timestamps. A burst of queued searches can
// otherwise tie and leave an older row ahead of the most recent repeat.
final class SearchHistoryClock {
  var _last = 0;

  int nextMilliseconds() =>
      _last = max(clock.now().millisecondsSinceEpoch, _last + 1);
}
