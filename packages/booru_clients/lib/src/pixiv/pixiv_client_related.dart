part of 'pixiv_client.dart';

const _relatedPath = '/v2/illust/related';
final _relatedArrayKey = RegExp(
  r'^(seed_illust_ids|viewed)\[(?:0|[1-9][0-9]*)?\]$',
);
final _relatedPositiveId = RegExp(r'^[1-9][0-9]*$');
final _relatedOffset = RegExp(r'^(?:0|[1-9][0-9]*)$');

/// A continuation belongs to one artwork and carries only Pixiv query data.
final class PixivRelatedCursor {
  PixivRelatedCursor._(this._illustId, this._parameters);

  final int _illustId;
  // Uri.queryParametersAll is immutable. Keep its order and repeated values
  // for dispatch. Sorting indexed fields puts [10] before [2] on the wire.
  final Map<String, List<String>> _parameters;

  // Only cycle detection should ignore the order of distinct keys.
  late final _identity = Uri(
    queryParameters: {
      for (final key in _parameters.keys.toList()..sort())
        key: _parameters[key]!,
    },
  );

  static PixivRelatedCursor? _parse(Object? value, int illustId) {
    if (value == null || value == '') return null;
    final url = value is String ? Uri.tryParse(value) : null;
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.origin != kPixivApiBaseUrl ||
        url.userInfo.isNotEmpty ||
        url.path != _relatedPath ||
        url.hasFragment) {
      throw const FormatException('Invalid Pixiv related continuation URL');
    }
    final parameters = url.queryParametersAll;
    var advances = false;
    for (final entry in parameters.entries) {
      final key = entry.key;
      final values = entry.value;
      if (_relatedArrayKey.hasMatch(key)) {
        // Accept indexed arrays or repeated [] fields, never both for
        // the same family. Repeated explicit indices are ambiguous.
        final family = key.substring(0, key.indexOf('['));
        if ((!key.endsWith('[]') &&
                (values.length != 1 || parameters.containsKey('$family[]'))) ||
            !values.every(_relatedPositiveId.hasMatch)) {
          throw const FormatException('Invalid Pixiv related array');
        }
        advances = true;
        continue;
      }
      if (values.length != 1) {
        throw const FormatException('Repeated Pixiv related query parameter');
      }
      final value = values.single;
      final valid = switch (key) {
        'illust_id' => value == '$illustId',
        'filter' => value == _kFilter,
        'offset' => _relatedOffset.hasMatch(value),
        _ => false,
      };
      if (!valid) {
        throw const FormatException('Invalid Pixiv related query parameter');
      }
      if (key == 'offset' && value != '0') advances = true;
    }
    if (!parameters.containsKey('illust_id') ||
        !parameters.containsKey('filter') ||
        !advances) {
      throw const FormatException(
        'Missing Pixiv related scope or continuation',
      );
    }
    return PixivRelatedCursor._(illustId, parameters);
  }

  @override
  bool operator ==(Object other) =>
      other is PixivRelatedCursor && _identity == other._identity;

  @override
  int get hashCode => _identity.hashCode;
}

final class PixivRelatedPage {
  const PixivRelatedPage(this.illusts, {this.nextCursor});

  final List<PixivIllustDto> illusts;
  final PixivRelatedCursor? nextCursor;
}

extension PixivRelatedApi on PixivClient {
  /// Pixiv continuation lists can contain indexed seed and viewed IDs.
  /// Rebuild the request against the fixed endpoint under the current account.
  Future<PixivRelatedPage> getRelatedIllusts({
    required int illustId,
    PixivRelatedCursor? cursor,
    CancelToken? cancelToken,
  }) async {
    if (illustId <= 0 || (cursor != null && cursor._illustId != illustId)) {
      throw ArgumentError.value(illustId, 'illustId');
    }
    final body = await _get(
      _relatedPath,
      queryParameters:
          cursor?._parameters ?? {'illust_id': illustId, 'filter': _kFilter},
      cancelToken: cancelToken,
      followRedirects: false,
    );
    final items = body['illusts'];
    if (items is! List || items.any((item) => item is! Map<String, dynamic>)) {
      throw const FormatException('Invalid Pixiv related artwork response');
    }
    return PixivRelatedPage(
      PixivIllustListResult.fromJson(body).illusts,
      nextCursor: PixivRelatedCursor._parse(body['next_url'], illustId),
    );
  }
}
