import 'dart:async';
import 'dart:collection';

import '../../../post/types.dart';
import 'post_media_filter.dart';

typedef GifTimingReader = Future<double?> Function(Post post);

/// Refines loaded results without waiting for disk inspection. Each grid has its
/// own worker, and only the originals in its current projection are retained.
class GifTimingProjection {
  GifTimingProjection(this._read, this._onResolved);

  final GifTimingReader _read;
  final void Function() _onResolved;
  final _timings = HashMap<Post, double?>.identity();
  final _pending = Queue<Post>();
  var _current = HashSet<Post>.identity();
  var _running = false;
  var _revision = 0;

  double? secondsFor(Post post) => _timings[post];

  void update(PostMediaFilter filter, Iterable<Post> posts) {
    if (!filter.filtersDuration) {
      clear();
      return;
    }
    _current = HashSet<Post>.identity()
      ..addAll(
        posts.where(
          (post) => filter.needsGifTiming(post) && filter.matches(post),
        ),
      );
    _timings.removeWhere((post, _) => !_current.contains(post));
    _pending
      ..clear()
      ..addAll(_current.where((post) => !_timings.containsKey(post)));
    if (!_running && _pending.isNotEmpty) unawaited(_drain());
  }

  void clear() {
    _revision++;
    _current.clear();
    _pending.clear();
    _timings.clear();
  }

  Future<void> _drain() async {
    _running = true;
    var resolved = 0;
    try {
      while (_pending.isNotEmpty) {
        final post = _pending.removeFirst();
        if (_timings.containsKey(post)) continue;
        final revision = _revision;
        final seconds = await _read(post);
        if (revision != _revision || !_current.contains(post)) continue;
        _timings[post] = seconds;
        if (seconds != null && ++resolved == 8) {
          resolved = 0;
          _onResolved();
        }
      }
    } finally {
      _running = false;
      if (resolved > 0) _onResolved();
    }
  }
}
