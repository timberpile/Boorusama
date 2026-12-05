// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../boorus/booru/types.dart';
import '../../../../posts/post/types.dart';

String playbackSpeedKeyForPost(Post post) =>
    post.origin.booruType == BooruType.rule34video
    ? 'rule34video:${post.id}'
    : post.videoUrl;

class PlaybackSpeedNotifier extends AutoDisposeFamilyNotifier<double, String> {
  @override
  double build(String url) => 1;

  void setSpeed(double value) {
    state = value;
  }
}

final playbackSpeedProvider =
    AutoDisposeNotifierProviderFamily<PlaybackSpeedNotifier, double, String>(
      PlaybackSpeedNotifier.new,
    );
