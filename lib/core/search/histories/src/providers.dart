// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../foundation/data_mutation_coordinator.dart';
import '../../../configs/config/types.dart';
import '../../selected_tags/selected_tag_controller.dart';
import '../../selected_tags/types.dart';
import 'data/providers.dart';
import 'types/search_history.dart';
import 'types/search_history_repository.dart';

final searchHistoryProvider =
    AsyncNotifierProvider<SearchHistoryNotifier, SearchHistoryState>(
      SearchHistoryNotifier.new,
    );

class SearchHistoryNotifier extends AsyncNotifier<SearchHistoryState> {
  var _query = '';
  Future<SearchHistoryRepository>? _repository;

  @override
  Future<SearchHistoryState> build() async {
    final opening = ref.watch(searchHistoryRepoProvider);
    _repository = opening;
    ref.onDispose(() => _repository = null);
    final repo = await opening;
    if (!_isCurrent(opening)) return SearchHistoryState.initial();
    return _filtered(await repo.getHistories());
  }

  bool _isCurrent(Future<SearchHistoryRepository> opening) =>
      _repository == opening && ref.read(searchHistoryRepoProvider) == opening;

  SearchHistoryState _filtered(List<SearchHistory> histories) =>
      SearchHistoryState(
        histories: histories,
        filteredHistories: _query.isEmpty
            ? histories
            : histories.where((entry) => entry.query.contains(_query)).toList(),
        currentQuery: _query,
      );

  Future<void> _mutate(
    Future<List<SearchHistory>?> Function(SearchHistoryRepository) change, {
    bool requiresReadableHistory = true,
  }) async {
    // Finish the initial read before writing so it cannot overwrite a result.
    final loaded = future;
    final opening = _repository;
    if (opening == null) return;
    final coordinator = ref.read(dataMutationCoordinatorProvider);
    // An unreadable row doesn't prevent an explicit Clear All. Only a failed
    // open makes the repository itself unavailable.
    await AsyncValue.guard(() => loaded);
    if (_repository != opening) return;
    final SearchHistoryRepository repo;
    try {
      repo = await opening;
    } catch (_) {
      // The provider exposes the load error. Don't also throw it from a
      // fire-and-forget search submission.
      return;
    }

    // A restore may replace the repository while we wait for the coordinator.
    await coordinator.runExclusive(() async {
      if (!_isCurrent(opening)) return;
      // An earlier queued clear may already have recovered the history.
      if (requiresReadableHistory && state.hasError) return;
      final histories = await change(repo);
      if (histories != null && _isCurrent(opening)) {
        state = AsyncData(_filtered(histories));
      }
    });
  }

  Future<void> clearHistories() => _mutate(
    (repo) async => await repo.clearAll() ? [] : null,
    requiresReadableHistory: false,
  );

  Future<void> addHistoryFromController(
    SelectedTagController controller,
    BooruConfigAuth config,
  ) async {
    final anyRaw = controller.tags.any((e) => e.isRaw);

    if (anyRaw) {
      await addHistory(
        controller.rawTagsString,
        config,
      );
      return;
    }

    final queries = controller.tags.map((e) => e.originalTag).toList();

    if (queries.isEmpty) return;

    final json = jsonEncode(queries);

    await addHistory(json, config, queryType: QueryType.list);
  }

  Future<void> addHistory(
    String history,
    BooruConfigAuth config, {
    QueryType queryType = QueryType.simple,
  }) async {
    // ignore empty history
    if (history.trim().isEmpty) return;

    await _mutate(
      (repo) => repo.addHistory(
        history,
        queryType: queryType,
        siteUrl: Uri.tryParse(config.url)?.host ?? '',
        booruTypeName: config.booruType.name,
      ),
    );
  }

  Future<void> removeHistory(SearchHistory history) async {
    final currentState = state.value;

    if (currentState == null) return;

    final repo = await ref.read(searchHistoryRepoProvider);

    final histories = await repo.removeHistory(history);

    state = AsyncData(
      currentState.copyWith(
        histories: histories,
      ),
    );

    filterHistories(currentState.currentQuery);
  }

  void filterHistories(String pattern) {
    _query = pattern;
    final current = state;
    if (!current.isLoading && current.hasValue) {
      state = AsyncData(_filtered(current.requireValue.histories));
    }
  }

  void resetFilter() {
    if (_query.isNotEmpty) filterHistories('');
  }
}

class SearchHistoryState {
  SearchHistoryState({
    required this.histories,
    required this.filteredHistories,
    required this.currentQuery,
  });

  SearchHistoryState.initial()
    : histories = [],
      filteredHistories = [],
      currentQuery = '';

  final List<SearchHistory> histories;
  final List<SearchHistory> filteredHistories;
  final String currentQuery;

  SearchHistoryState copyWith({
    List<SearchHistory>? histories,
    List<SearchHistory>? filteredHistories,
    String? currentQuery,
  }) {
    return SearchHistoryState(
      histories: histories ?? this.histories,
      filteredHistories: filteredHistories ?? this.filteredHistories,
      currentQuery: currentQuery ?? this.currentQuery,
    );
  }
}
