import 'dart:async';

import 'package:dio/dio.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';

import '../../../boorus/rule34video/rule34video_repository.dart';
import '../../boorus/booru/types.dart';
import '../../configs/config/providers.dart';
import '../../configs/config/types.dart';
import '../../configs/manage/providers.dart';
import '../../http/client/coordination.dart';
import '../../tags/autocompletes/providers.dart';
import '../../tags/autocompletes/types.dart';
import '../../tags/configs/providers.dart';
import '../../tags/local/providers.dart';
import '../queries/types.dart';

class SuggestionsNotifier
    extends FamilyNotifier<SuggestionsState, BooruConfigAuth> {
  SuggestionsNotifier({bool bindSearchProfile = false})
    : _bindSearchProfile = bindSearchProfile;

  final bool _bindSearchProfile;
  BooruConfigSearch? _searchProfile;
  Timer? _timer;
  CancelToken? _request;
  var _generation = 0;
  var _disposed = false;
  String? _pendingQuery;

  @override
  SuggestionsState build(BooruConfigAuth arg) {
    _disposed = false;
    _searchProfile = _bindSearchProfile
        ? ref.watch(currentReadOnlyBooruConfigSearchProvider)
        : null;
    ref.onDispose(() {
      _disposed = true;
      _cancelPending();
    });
    return SuggestionsState.initial();
  }

  void _cancelPending() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _pendingQuery = null;
    _request?.cancel();
    _request = null;
  }

  void cancelPending() => _cancelPending();

  void clear() {
    _cancelPending();
    state = state.clear();
  }

  void setCategory(String? category) {
    if (state.category == category) return;
    _cancelPending();
    state = state.copyWith(
      category: () => category,
      suggestions: <String, IList<AutocompleteData>>{}.lock,
      failure: () => null,
    );
  }

  void getSuggestions(String query) {
    final sanitized = _suggestionKey(arg, query);
    final isRule34Video = arg.booruType == BooruType.rule34video;
    final profile = _searchProfile;
    if (isRule34Video && !rule34VideoCanSuggest(arg, profile)) return;
    if (_pendingQuery == sanitized) return;
    _cancelPending();
    final isNhentai = arg.booruType == BooruType.nhentai;
    if (sanitized.isEmpty || (!isNhentai && state.hasSuggestions(sanitized))) {
      return;
    }

    final generation = _generation;
    final category = state.category;
    final autocompleteRepo = ref.read(autocompleteRepoProvider(arg));
    final tagInfo = ref.read(tagInfoProvider);
    final loginDetails = ref.read(booruLoginDetailsProvider(arg));
    _pendingQuery = sanitized;
    final cancelToken = _request = CancelToken();

    bool current() => !_disposed && generation == _generation;
    _timer = Timer(const Duration(milliseconds: 200), () async {
      try {
        final data = await autocompleteRepo.getAutocomplete(
          AutocompleteQuery(
            text: sanitized,
            category: category,
            cancelToken: cancelToken,
            searchProfile: profile,
          ),
        );
        if (!current()) return;
        var filtered = filterNsfw(
          data,
          tagInfo.r18Tags,
          shouldFilter: loginDetails.hasSoftSFW,
        );

        state = state.addSuggestions(sanitized, filtered);
        // Publish the server response before waiting for optional cache I/O.
        // A cache enrichment failure must not discard usable API suggestions.
        if (filtered.isNotEmpty && !isNhentai && !isRule34Video) {
          try {
            final cache = await ref.read(tagCacheRepositoryProvider.future);
            if (!current()) return;
            final resolved = await cache.resolveTags(
              arg.url,
              filtered.map((tag) => tag.value).toList(),
            );
            if (!current()) return;
            final found = {for (final tag in resolved.found) tag.tagName: tag};
            filtered = filtered
                .map((tag) {
                  final cached = found[tag.value];
                  return cached != null ? tag.resolveCached(cached) : tag;
                })
                .toList()
                .lock;
          } catch (_) {
            if (!current()) return;
          }
        }
        if (current()) state = state.addSuggestions(sanitized, filtered);
      } catch (error) {
        // No global/stale fallback. Failed requests remain retryable rather
        // than becoming a cached successful empty response.
        if (isRule34Video && current() && !cancelToken.isCancelled) {
          final failure = switch (error) {
            DioException(:final response) when response?.statusCode == 403 =>
              LiveSuggestionFailure.accessDenied,
            DioException(:final response) when response?.statusCode == 429 =>
              LiveSuggestionFailure.rateLimited,
            DioException(error: ApiCooldownException()) ||
            ApiCooldownException() => LiveSuggestionFailure.rateLimited,
            _ => LiveSuggestionFailure.unavailable,
          };
          state = state.copyWith(failure: () => (sanitized, failure));
        }
      } finally {
        if (current()) _pendingQuery = null;
      }
    });
  }
}

enum LiveSuggestionFailure { accessDenied, rateLimited, unavailable }

class SuggestionsState extends Equatable {
  const SuggestionsState({
    required this.suggestions,
    this.category,
    this.failure,
  });

  SuggestionsState.initial()
    : suggestions = <String, IList<AutocompleteData>>{}.lock,
      category = null,
      failure = null;

  final IMap<String, IList<AutocompleteData>> suggestions;
  final String? category;
  final (String, LiveSuggestionFailure)? failure;

  SuggestionsState copyWith({
    IMap<String, IList<AutocompleteData>>? suggestions,
    String? Function()? category,
    (String, LiveSuggestionFailure)? Function()? failure,
  }) => SuggestionsState(
    suggestions: suggestions ?? this.suggestions,
    category: category != null ? category() : this.category,
    failure: failure == null ? this.failure : failure(),
  );

  SuggestionsState clear() => SuggestionsState.initial();
  bool hasSuggestions(String query) => suggestions.containsKey(query);
  IList<AutocompleteData>? getSuggestionsFor(String query) =>
      suggestions[query];
  SuggestionsState addSuggestions(String query, IList<AutocompleteData> data) =>
      copyWith(suggestions: suggestions.add(query, data), failure: () => null);

  @override
  List<Object?> get props => [suggestions, category, failure];
}

final suggestionsNotifierProvider =
    NotifierProvider.family<
      SuggestionsNotifier,
      SuggestionsState,
      BooruConfigAuth
    >(SuggestionsNotifier.new);

final _rule34VideoSuggestionsNotifierProvider =
    NotifierProvider.family<
      SuggestionsNotifier,
      SuggestionsState,
      BooruConfigAuth
    >(
      () => SuggestionsNotifier(bindSearchProfile: true),
      dependencies: [currentReadOnlyBooruConfigSearchProvider],
    );

/// Gives an account search its own draft, catalog selection, and request lifetime.
Override isolateRule34VideoSuggestions() =>
    _rule34VideoSuggestionsNotifierProvider.overrideWith(
      () => SuggestionsNotifier(bindSearchProfile: true),
    );

NotifierFamilyProvider<SuggestionsNotifier, SuggestionsState, BooruConfigAuth>
suggestionsForAuthProvider(BooruConfigAuth config) =>
    config.booruType == BooruType.rule34video
    ? _rule34VideoSuggestionsNotifierProvider(config)
    : suggestionsNotifierProvider(config);

// Kept for source compatibility with existing consumers. Search suggestions no
// longer read or populate this cross-profile fallback.
final fallbackSuggestionsProvider =
    StateProvider.autoDispose<IList<AutocompleteData>>(
      (ref) => <AutocompleteData>[].lock,
    );

final suggestionProvider = Provider.autoDispose
    .family<IList<AutocompleteData>, (BooruConfigAuth, String)>(
      (ref, params) {
        final (config, tag) = params;
        final state = ref.watch(suggestionsForAuthProvider(config));
        return state.getSuggestionsFor(_suggestionKey(config, tag)) ??
            <AutocompleteData>[].lock;
      },
      dependencies: [
        suggestionsNotifierProvider,
        _rule34VideoSuggestionsNotifierProvider,
      ],
    );

String _suggestionKey(BooruConfigAuth config, String query) =>
    config.booruType == BooruType.nhentai ||
        config.booruType == BooruType.rule34video
    ? query.trimLeft()
    : sanitizeQuery(query);

final liveSuggestionFailureProvider = Provider.autoDispose
    .family<LiveSuggestionFailure?, (BooruConfigAuth, String)>(
      (ref, input) {
        final (auth, draft) = input;
        final failure = ref.watch(
          suggestionsForAuthProvider(auth).select((value) => value.failure),
        );
        return failure?.$1 == _suggestionKey(auth, draft) ? failure?.$2 : null;
      },
      dependencies: [
        suggestionsNotifierProvider,
        _rule34VideoSuggestionsNotifierProvider,
      ],
    );
