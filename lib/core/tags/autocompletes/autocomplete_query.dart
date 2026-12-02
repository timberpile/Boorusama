// Package imports:
import 'package:dio/dio.dart';
import 'package:equatable/equatable.dart';

import '../../configs/config/types.dart';

class AutocompleteQuery extends Equatable {
  const AutocompleteQuery({
    required this.text,
    this.category,
    this.cancelToken,
    this.searchProfile,
  });

  const AutocompleteQuery.text(this.text)
    : category = null,
      cancelToken = null,
      searchProfile = null;

  final String text;
  final String? category;
  final CancelToken? cancelToken;
  final BooruConfigSearch? searchProfile;

  @override
  List<Object?> get props => [text, category, searchProfile];
}
