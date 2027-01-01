// Package imports:
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../core/configs/config/types.dart';
import '../client_provider.dart';

final uidProvider = Provider.autoDispose<int>((ref) {
  throw UnimplementedError();
});

final animePicturesCurrentUserIdProvider =
    FutureProvider.family<int?, BooruConfigAuth>((ref, config) async {
      final cookie = config.passHash;
      if (cookie == null || cookie.trim().isEmpty) return null;

      try {
        final user = await ref
            .watch(animePicturesClientProvider(config))
            .getProfile();
        return user.id;
      } on DioException catch (error) {
        if (error.response?.statusCode == 401) return null;
        rethrow;
      }
    });
