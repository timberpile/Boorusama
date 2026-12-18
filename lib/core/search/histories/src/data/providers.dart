import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../foundation/data_mutation_coordinator.dart';
import '../types/search_history_repository.dart';
import '../types/search_history_repository_factory.dart';
import 'coordinated_search_history_repository.dart';
import 'repo_empty.dart';

export 'repo_io.dart' if (dart.library.js_interop) 'repo_web.dart';

final searchHistoryRepositoryFactoryProvider =
    Provider<SearchHistoryRepositoryFactory>(
      (_) => throw UnimplementedError(
        'searchHistoryRepositoryFactoryProvider must be overridden',
      ),
      name: 'searchHistoryRepositoryFactoryProvider',
    );

// Each opening needs its own identity, even when a restore invalidates a
// pending open. FutureProvider.future can span multiple pending builds.
final searchHistoryRepoProvider = Provider<Future<SearchHistoryRepository>>(
  (ref) {
    final factory = ref.watch(searchHistoryRepositoryFactoryProvider);
    final coordinator = ref.watch(dataMutationCoordinatorProvider);
    var disposed = false;
    ref.onDispose(() => disposed = true);
    final opening = factory.create().then<SearchHistoryRepository>((
      repository,
    ) async {
      if (disposed) {
        await factory.dispose(repository);
        return EmptySearchHistoryRepository();
      }
      ref.onDispose(() => factory.dispose(repository));
      return CoordinatedSearchHistoryRepository(repository, coordinator);
    });
    // Invalidation can open a repository without a history listener.
    // Consumers awaiting this future still receive initialization errors.
    return opening..ignore();
  },
);
