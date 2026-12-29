import 'package:booru_clients/pixiv.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/configs/config/types.dart';
import '../../../core/content/content_access.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/http/client/coordination.dart';
import '../../../foundation/loggers.dart';
import '../client_provider.dart';
import 'work_mapper.dart';

typedef PixivRelatedQuery = ({ContentAccessKey access, int illustId});

final pixivRelatedFirstPageProvider = FutureProvider.autoDispose
    .family<PixivRelatedPage, PixivRelatedQuery>(
      (ref, query) async {
        final access = ref.watch(contentAccessContextProvider(query.access));
        if (access?.config == null || access?.key.profileId == null) {
          throw StateError(
            'Pixiv related artworks require their original profile',
          );
        }
        final blacklist = ref
            .watch(contentEffectiveBlacklistProvider(access!.key.profileId!))
            .requireValue;
        final client = ref.watch(pixivClientProvider(access.config!.auth));
        final token = CancelToken();
        ref.onDispose(token.cancel);
        bool current() =>
            !token.isCancelled &&
            ref.read(contentAccessContextProvider(query.access)) == access;
        try {
          final page = await client.getRelatedIllusts(
            illustId: query.illustId,
            cancelToken: token,
          );
          if (!current()) {
            throw StateError('Pixiv related artwork access changed');
          }
          return filterPixivRelatedPage(page, query, access, blacklist);
        } catch (error, stack) {
          if (current()) {
            ref
                .read(loggerProvider)
                .handledError(
                  'Pixiv',
                  'load_related_works_preview',
                  error: error,
                  stackTrace: stack,
                  outcome: 'retry_available',
                );
          }
          rethrow;
        }
      },
      dependencies: [
        contentAccessContextProvider,
        contentEffectiveBlacklistProvider,
      ],
    );

PixivRelatedPage filterPixivRelatedPage(
  PixivRelatedPage page,
  PixivRelatedQuery query,
  ContentAccessContext access,
  Set<String> blacklist,
) {
  final seen = {query.illustId};
  return PixivRelatedPage(
    List.unmodifiable([
      for (final dto in page.illusts)
        if (pixivWorkIsVisible(dto) &&
            pixivWorkPassesFilters(dto, access, blacklist) &&
            seen.add(dto.id!))
          dto,
    ]),
    nextCursor: page.nextCursor,
  );
}

/// Adapts ordered Pixiv cursors to the native grid's sequential page requests.
class PixivRelatedSession {
  PixivRelatedSession({required this.load, required PixivRelatedPage firstPage})
    : _firstPage = firstPage;

  final Future<PixivRelatedPage> Function(PixivRelatedCursor?, CancelToken?)
  load;
  PixivRelatedPage? _firstPage;
  PixivRelatedCursor? _cursor;
  final _seenCursors = <PixivRelatedCursor>{};
  final _seenArtworks = <int>{};
  var _page = 1;
  ({PixivRelatedCursor? next, Set<int> ids})? _pending;

  Future<PixivIllustListResult> fetch(int page) async {
    final first = page == 1;
    // The grid can still reject a fetched page while mapping or admitting it.
    // Only a request for the following page confirms the previous result.
    if (!first) {
      final pending = _pending;
      if (page == _page + 1 && pending != null) {
        final next = pending.next;
        if (next == null) return const PixivIllustListResult();
        _seenArtworks.addAll(pending.ids);
        _seenCursors.add(next);
        _cursor = next;
        _page = page;
      } else if (page != _page) {
        throw StateError('Pixiv related artworks require sequential pages');
      }
      _pending = null;
    }
    final request = ApiRequestContext.current();
    final seed = first ? _firstPage : null;
    final result =
        seed ?? await load(first ? null : _cursor, request.cancelToken);
    if ((request.cancelToken?.isCancelled ?? false) ||
        !(request.canAdmit?.call() ?? true)) {
      throw StateError('Pixiv related artwork request cancelled');
    }

    if (first) {
      _firstPage = null;
      _page = 1;
      _cursor = null;
      _seenArtworks.clear();
      _seenCursors.clear();
    }
    final ids = <int>{};
    final illusts = [
      for (final dto in result.illusts)
        if (dto.id case final id?
            when !_seenArtworks.contains(id) && ids.add(id))
          dto,
    ];
    final next = result.nextCursor;
    final hasMore = next != null && !_seenCursors.contains(next);
    _pending = (next: hasMore ? next : null, ids: ids);
    return PixivIllustListResult(illusts: illusts, hasMore: hasMore);
  }
}
