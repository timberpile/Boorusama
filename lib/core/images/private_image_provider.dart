import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

/// Hide file paths and avatar URLs from widget and decoded frame diagnostics.
/// Keep Flutter's original keys so precaching and eviction still interoperate.
@immutable
final class PrivateImageProvider<T extends Object> extends ImageProvider<T> {
  const PrivateImageProvider(this._source);

  final ImageProvider<T> _source;

  @override
  Future<T> obtainKey(ImageConfiguration configuration) =>
      _source.obtainKey(configuration);

  @override
  ImageStreamCompleter loadImage(T key, ImageDecoderCallback decode) =>
      _source.loadImage(key, decode)..debugLabel = null;

  @override
  bool operator ==(Object other) =>
      other is PrivateImageProvider<T> && other._source == _source;

  @override
  int get hashCode => _source.hashCode;
}
