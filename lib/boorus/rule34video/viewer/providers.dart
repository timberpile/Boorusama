import 'dart:async';

import 'package:booru_clients/rule34video.dart';
import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/boorus/booru/types.dart';
import '../../../core/configs/config/types.dart';
import '../../../core/configs/manage/providers.dart';
import '../../../core/http/client/providers.dart';
import '../../../core/content/content_access_provider.dart';
import '../../../core/content/content_media_access.dart';
import '../../../core/content/types.dart';
import '../../../core/http/client/coordination.dart';
import '../../../core/posts/post/types.dart';
import '../../../core/settings/providers.dart';
import '../../../core/settings/types.dart';
import '../account/session.dart';
import '../account/client_provider.dart';
import '../client_provider.dart';
import '../posts.dart';
import '../rule34video_repository.dart';

typedef Rule34VideoQuality = ({int? height, String label});

class Rule34VideoViewerCache {
  final _denied = <Rule34VideoViewerRequest>{};

  void _deny(Rule34VideoViewerRequest request) {
    if (_closed) return;
    _denied.add(request);
    if (_denied.length > 12) _denied.remove(_denied.first);
  }

  final _entries =
      <
        Rule34VideoViewerRequest,
        ({
          BooruConfigSearchFilter filter,
          Rule34VideoViewerPresentation presentation,
          Rule34VideoQuality? quality,
        })
      >{};
  var _closed = false;

  ({Rule34VideoViewerPresentation presentation, Rule34VideoQuality? quality})?
  read(Rule34VideoViewerRequest request, BooruConfigSearchFilter filter) {
    final entry = _entries.remove(request);
    if (entry == null || entry.filter != filter) return null;
    _entries[request] = entry;
    return (presentation: entry.presentation, quality: entry.quality);
  }

  void store(
    Rule34VideoViewerRequest request,
    BooruConfigSearchFilter filter,
    Rule34VideoViewerPresentation presentation,
    Rule34VideoQuality? quality,
  ) {
    if (_closed) return;
    _entries.remove(request);
    _entries[request] = (
      filter: filter,
      presentation: presentation,
      quality: quality,
    );
    if (_entries.length > 12) _entries.remove(_entries.keys.first);
  }

  void forgetProfile(String id) {
    _denied.removeWhere((key) => key.profileId == id);
    _entries.removeWhere((key, _) => key.profileId == id);
  }

  void close() {
    _closed = true;
    _denied.clear();
    _entries.clear();
  }
}

typedef Rule34VideoViewerRequest = ({
  Object? viewer,
  String profileId,
  BooruConfigAuth auth,
  int id,
  String path,
  ContentAccessKey? access,
});

// A mixed viewer and its selection popups share one route identity. A new
// viewer of the same video gets independent presentation and playback state.
final rule34VideoViewerScopeProvider = Provider<Object?>(
  (ref) => null,
  dependencies: const [],
);

Rule34VideoViewerRequest? watchRule34VideoViewerRequest(
  WidgetRef ref,
  Post post,
  BooruConfig config,
) => rule34VideoViewerRequest(
  post,
  config,
  viewer: ref.watch(rule34VideoViewerScopeProvider),
  access: ref.watch(currentContentAccessKeyProvider),
);

Rule34VideoViewerRequest? rule34VideoViewerRequest(
  Post post,
  BooruConfig config, {
  Object? viewer,
  ContentAccessKey? access,
}) {
  if (post.booruData case Rule34VideoPostData(:final detailPath)
      when isRule34VideoProfile(config.auth) &&
          post.origin.booruType == BooruType.rule34video &&
          post.origin.sourceHost == rule34VideoSite.host &&
          rule34VideoIdFromPath(detailPath) == post.id) {
    return (
      viewer: viewer,
      profileId: config.id,
      auth: config.auth,
      id: post.id,
      path: detailPath,
      access: access,
    );
  }
  return null;
}

enum Rule34VideoViewerFailure {
  accessDenied,
  contentBlocked,
  rateLimited,
  unavailable,
}

/// Safe to display when this viewer temporarily releases its media session.
class Rule34VideoViewerPresentation {
  Rule34VideoViewerPresentation(Rule34VideoDetail detail)
    : item = detail.item,
      tags = detail.tags,
      groupedTags = detail.groupedTags,
      metadata = detail.metadata,
      comments = detail.comments,
      related = detail.related,
      downloadQualities = List.unmodifiable([
        for (final variant in detail.downloads)
          (label: variant.label, height: variant.height),
      ]);

  final Rule34VideoItem item;
  final Set<String> tags;
  final List<Rule34VideoDetailTag> groupedTags;
  final Rule34VideoMetadata metadata;
  final Rule34VideoComments? comments;
  final Rule34VideoRelated? related;
  final List<({String label, int? height})> downloadQualities;
}

class Rule34VideoViewerState {
  const Rule34VideoViewerState({
    this.presentation,
    this.detail,
    this.qualityIndex,
    this.failure,
    this.blacklisted = false,
    this.hiddenPost,
    this.loading = false,
    this.revision = 0,
  });

  final Rule34VideoViewerPresentation? presentation;
  final Rule34VideoDetail? detail;
  final int? qualityIndex;
  final Rule34VideoViewerFailure? failure;
  final bool blacklisted;
  final Post? hiddenPost;
  final bool loading;
  final int revision;

  Rule34VideoVariant? get variant =>
      qualityIndex == null ? null : detail?.playback[qualityIndex!];
}

final rule34VideoViewerProvider =
    AutoDisposeNotifierProviderFamily<
      Rule34VideoViewerController,
      Rule34VideoViewerState,
      Rule34VideoViewerRequest
    >(Rule34VideoViewerController.new);

class Rule34VideoViewerController
    extends
        AutoDisposeFamilyNotifier<
          Rule34VideoViewerState,
          Rule34VideoViewerRequest
        > {
  late Rule34VideoViewerRequest _request;
  Object? _owner;
  final _preparationOwners = <Object>{};
  CancelToken? _pending;
  ProviderSubscription<AsyncValue<bool>>? _visibility;
  var _playback = false;
  var _liveProfile = false;
  var _disposed = false;
  var _revision = 0;
  Rule34VideoViewerPresentation? _presentation;
  Rule34VideoQuality? _manualQuality;
  BooruConfigSearchFilter? _filter;
  Rule34VideoViewerCache? _cache;

  // Signed URLs stay with the live preparation, never in the route cache.
  Rule34VideoDetail? _prepared;
  Timer? _expiry;
  DateTime? _resolvedAt;

  Object? _signedGeneration;
  Rule34VideoAccountVideoState? _status;
  var _failedPlayback = false;

  Rule34VideoAccountVideoState? statusFor(Object generation) =>
      identical(generation, _signedGeneration) ? _status : null;

  Duration get _remaining {
    final resolved = _resolvedAt;
    if (resolved == null) return Duration.zero;
    final age = clock.now().difference(resolved);
    if (age.isNegative) return Duration.zero;
    return const Duration(minutes: 15) - age;
  }

  void _prepareUntilExpiry(Rule34VideoDetail detail) {
    final remaining = _remaining;
    if (remaining <= Duration.zero) return;
    _prepared = detail;
    _expiry = Timer(remaining, _clearPrepared);
  }

  void _clearPrepared() {
    _expiry?.cancel();
    _expiry = null;
    _prepared = null;
    _resolvedAt = null;
  }

  void _cachePresentation() {
    // A private page and its controls belong to this live reader alone.
    if (_signedGeneration != null) return;
    final filter = _filter;
    final data = _presentation;
    if (filter != null && data != null) {
      _cache?.store(_request, filter, data, _manualQuality);
    }
  }

  void detach() {
    if (_cache == null) discard();
  }

  @override
  Rule34VideoViewerState build(Rule34VideoViewerRequest arg) {
    _request = arg;
    final profile = booruConfigProvider.select(
      (profiles) => profiles
          .firstWhereOrNull(
            (profile) =>
                profile.id == arg.profileId && profile.auth == arg.auth,
          )
          ?.search
          .filter,
    );
    final access = arg.access;
    final bound = access == null ? null : contentAccessContextProvider(access);
    bool allowsProfile() {
      final filter = _filter;
      return filter != null &&
          rule34VideoAllowsExplicit(filter) &&
          (bound == null || ref.read(bound)?.config?.auth == arg.auth);
    }

    _filter = ref.read(profile);
    _liveProfile = allowsProfile();
    _cache = switch (arg.viewer) {
      final Rule34VideoViewerCache cache => cache,
      _ => null,
    };
    if (_filter case final filter? when _liveProfile) {
      final cached = _cache?.read(arg, filter);
      final presentation = cached?.presentation;
      if (presentation != null && _visible(presentation)) {
        _presentation = presentation;
        _manualQuality = cached?.quality;
        _observeVisibility(presentation);
      }
    }
    void policyChanged() {
      _cache?.forgetProfile(arg.profileId);
      _filter = ref.read(profile);
      _liveProfile = allowsProfile();
      discard();
    }

    ref.listen(profile, (_, _) => policyChanged());
    void revokeReader() {
      if (_signedGeneration != null) {
        discard();
      } else {
        _clearPrepared();
      }
    }

    ref.listen(
      rule34VideoReaderRevisionProvider(arg.profileId),
      (_, _) => revokeReader(),
    );
    if (_cache != null) {
      ref.listen(rule34VideoSessionProvider(arg.profileId), (_, next) {
        if (_signedGeneration != null &&
            !identical(next.asData?.value?.generation, _signedGeneration)) {
          revokeReader();
        }
      });
    }
    if (bound != null) ref.listen(bound, (_, _) => policyChanged());
    ref.onDispose(() {
      _disposed = true;
      _clearPrepared();
      _owner = null;
      _preparationOwners.clear();
      _pending?.cancel();
      _visibility?.close();
    });
    return Rule34VideoViewerState(
      presentation: _presentation,
      failure:
          _profileFailure ??
          ((_cache?._denied.contains(arg) ?? false)
              ? Rule34VideoViewerFailure.accessDenied
              : null),
    );
  }

  Rule34VideoViewerFailure? get _profileFailure =>
      !_liveProfile && (_filter != null || _request.access != null)
      ? Rule34VideoViewerFailure.contentBlocked
      : null;

  bool owns(Object owner) =>
      !_disposed && _liveProfile && identical(owner, _owner);

  bool ownsPlayback(Object owner) =>
      owns(owner) &&
      _playback &&
      state.failure != Rule34VideoViewerFailure.contentBlocked;

  bool get hasPreparedPlayback =>
      _prepared != null && _remaining > Duration.zero;

  bool get _requiresRetry =>
      _failedPlayback ||
      state.failure == Rule34VideoViewerFailure.accessDenied ||
      state.failure == Rule34VideoViewerFailure.rateLimited;

  void prepare(Object owner) {
    if (_disposed || !_liveProfile || !_preparationOwners.add(owner)) {
      return;
    }
    if (_owner == null &&
        _pending == null &&
        _presentation == null &&
        !_requiresRetry) {
      unawaited(_load());
    }
  }

  void stopPreparing(Object owner) {
    if (!_preparationOwners.remove(owner)) return;
    if (_preparationOwners.isEmpty && _owner == null) _stop();
  }

  void activate(Object owner, {bool playback = true}) {
    if (_disposed || !_liveProfile) return;
    final unchanged = identical(owner, _owner) && _playback == playback;
    if (unchanged) return;
    final released = _owner == null;
    _owner = owner;
    final promoted = playback && !_playback;
    _playback = playback;
    if (_pending != null) {
      // A queued preload may only have a passive-window timer left.
      if (promoted) ref.read(apiRequestCoordinatorProvider).refreshAdmissions();
      return;
    }
    if (_requiresRetry) return;
    if (_prepared != null && _remaining <= Duration.zero) _clearPrepared();
    final prepared = _prepared;
    if (playback && prepared != null && _presentation != null) {
      if (!_visible(_presentation!)) {
        _blockContent(_presentation!);
        return;
      }
      _expiry?.cancel();
      _expiry = null;
      _prepared = null;
      state = Rule34VideoViewerState(
        presentation: _presentation,
        detail: prepared,
        qualityIndex: _qualityIndex(prepared),
        revision: ++_revision,
      );
      return;
    }
    // A reparented widget may reclaim the controller before _stop publishes.
    if (playback &&
        (released || state.detail == null) &&
        state.failure != Rule34VideoViewerFailure.contentBlocked) {
      unawaited(_load());
    } else if (!playback && state.detail != null) {
      state = Rule34VideoViewerState(
        presentation: _presentation,
        revision: ++_revision,
      );
    } else if (!playback && _presentation == null) {
      unawaited(_load());
    }
  }

  void release(Object owner, {bool covered = false}) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _playback = false;
    if (_preparationOwners.isEmpty || state.detail != null) {
      final resume = covered && _cache != null && state.variant != null;
      if (resume) _prepareUntilExpiry(state.detail!);
      _stop(keepPrepared: resume);
    }
  }

  void forgetPreparation() => _clearPrepared();

  void playbackFailed(Object owner, int revision) {
    if (!ownsPlayback(owner) || state.revision != revision) return;
    _failedPlayback = true;
    _clearPrepared();
  }

  void discard() {
    if (_disposed) return;
    _signedGeneration = null;
    _status = null;
    _failedPlayback = false;
    _presentation = null;
    _manualQuality = null;
    _visibility?.close();
    _visibility = null;
    _stop(keepContentFailure: false);
  }

  void _stop({bool keepContentFailure = true, bool keepPrepared = false}) {
    if (!keepPrepared) _clearPrepared();
    final failure = _failedPlayback
        ? Rule34VideoViewerFailure.unavailable
        : keepContentFailure &&
              (state.failure == Rule34VideoViewerFailure.rateLimited ||
                  state.failure == Rule34VideoViewerFailure.contentBlocked ||
                  state.failure == Rule34VideoViewerFailure.accessDenied)
        ? state.failure
        : _profileFailure;
    _owner = null;
    _preparationOwners.clear();
    _playback = false;
    _pending?.cancel();
    _pending = null;
    final revision = ++_revision;
    // Widget deactivation can happen during build. Invalidate the request
    // immediately and publish the idle state outside the widget lifecycle.
    scheduleMicrotask(() {
      if (!_disposed && revision == _revision) {
        state = Rule34VideoViewerState(
          presentation: _presentation,
          failure: failure,
          blacklisted: keepContentFailure && state.blacklisted,
          hiddenPost: keepContentFailure ? state.hiddenPost : null,
          revision: revision,
        );
      }
    });
  }

  void retry(Object owner) {
    if (!owns(owner) || _pending != null) return;
    _cache?._denied.remove(_request);
    unawaited(_load(retry: true));
  }

  void selectQuality(int index, {required int revision}) {
    if (_disposed || !_liveProfile || _owner == null) return;
    final detail = state.detail;
    if (revision != state.revision ||
        detail == null ||
        index < 0 ||
        index >= detail.playback.length ||
        index == state.qualityIndex) {
      return;
    }
    final variant = detail.playback[index];
    _manualQuality = (height: variant.height, label: variant.label);
    _cachePresentation();
    state = Rule34VideoViewerState(
      presentation: _presentation,
      detail: detail,
      qualityIndex: index,
      revision: revision,
    );
  }

  PostQuality _profileQuality() {
    final profile = ref
        .read(booruConfigProvider)
        .firstWhereOrNull(
          (profile) =>
              profile.id == _request.profileId && profile.auth == _request.auth,
        );
    final viewer = profile?.viewerConfigs;
    return viewer != null && viewer.enable
        ? viewer.settings.postQuality
        : ref.read(settingsProvider).viewer.postQuality;
  }

  int? _qualityIndex(Rule34VideoDetail detail) {
    final selected = _manualQuality == null
        ? -1
        : detail.playback.indexWhere(
            (variant) =>
                (height: variant.height, label: variant.label) ==
                _manualQuality,
          );
    return selected >= 0
        ? selected
        : rule34VideoInitialQuality(detail, _profileQuality());
  }

  Future<void> _load({bool retry = false}) async {
    _failedPlayback = false;
    _status = null;
    _clearPrepared();
    _pending?.cancel();
    final cancellation = _pending = CancelToken();
    final revision = ++_revision;
    final reader = rule34VideoReaderRevisionProvider(_request.profileId);
    final readerAtStart = ref.read(reader);
    bool current() =>
        !_disposed &&
        _liveProfile &&
        (_owner != null || _preparationOwners.isNotEmpty) &&
        identical(_pending, cancellation) &&
        !cancellation.isCancelled;
    state = Rule34VideoViewerState(
      presentation: _presentation,
      loading: true,
      revision: revision,
    );
    try {
      // Only a scoped viewer may use saved cookies. Restoring a local session
      // does not log in, probe identity or turn guest reads into private ones.
      final readerSession = rule34VideoSessionProvider(_request.profileId);
      final stored = _cache == null ? null : ref.read(readerSession);
      final session = stored != null && stored.isLoading
          ? await ref.read(readerSession.future)
          : stored?.asData?.value;
      if (!current()) return;
      final context = ApiRequestContext(
        requestClassResolver: () =>
            _playback ? ApiRequestClass.interactive : ApiRequestClass.preload,
        replaySafety: ApiReplaySafety.safeRead,
        cancelToken: cancellation,
        canStart: current,
        allowCooldownRetry: false,
      );
      final Rule34VideoDetail detail;
      Rule34VideoAccountVideoState? status;
      if (session != null) {
        if (readerAtStart != ref.read(reader) ||
            !identical(
              ref
                  .read(rule34VideoSessionProvider(_request.profileId))
                  .asData
                  ?.value,
              session,
            )) {
          throw const Rule34VideoAccountIdentityUnavailable();
        }
        _signedGeneration = session.generation;
        final client = ref.read(
          rule34VideoAccountClientProvider(_request.profileId),
        );
        if (client == null) throw const Rule34VideoAccountIdentityUnavailable();
        final result = await readRule34VideoViewerDetail(
          client,
          session,
          id: _request.id,
          path: _request.path,
          context: context,
          retry: retry,
        );
        detail = result.detail;
        status = result.status;
      } else {
        final client = ref.read(
          !_playback
              ? rule34VideoViewerPreloadClientProvider(_request.auth)
              : rule34VideoClientProvider(_request.auth),
        );
        detail = await runWithApiRequestContext(
          context,
          () => client.detail(
            _request.id,
            path: _request.path,
            cancelToken: cancellation,
          ),
        );
      }
      if (!current()) return;
      final presentation = Rule34VideoViewerPresentation(detail);
      if (!await _authorize(presentation, cancellation) || !current()) {
        if (current()) _blockContent(presentation);
        return;
      }
      _status = status;
      _presentation = presentation;
      _cachePresentation();
      // Do not extend freshness on promotion or repeated returns.
      if (detail.playback.isNotEmpty && ref.read(reader) == readerAtStart) {
        _resolvedAt = clock.now();
        if (!_playback) _prepareUntilExpiry(detail);
      }
      state = Rule34VideoViewerState(
        presentation: _presentation,
        detail: _playback ? detail : null,
        qualityIndex: _playback ? _qualityIndex(detail) : null,
        revision: revision,
      );
    } catch (error) {
      if (current()) {
        if (error is DioException && error.response?.statusCode == 403) {
          _cache?._deny(_request);
        }
        // Exception text can contain URLs or response bodies. Keep the
        // user-visible result to the coarse failure category.
        state = Rule34VideoViewerState(
          presentation: _presentation,
          failure: switch (error) {
            Rule34VideoViewerDenied() => Rule34VideoViewerFailure.accessDenied,
            DioException(:final response) when response?.statusCode == 403 =>
              Rule34VideoViewerFailure.accessDenied,
            DioException(:final response) when response?.statusCode == 429 =>
              Rule34VideoViewerFailure.rateLimited,
            DioException(error: ApiCooldownException()) ||
            ApiCooldownException() => Rule34VideoViewerFailure.rateLimited,
            _ => Rule34VideoViewerFailure.unavailable,
          },
          revision: revision,
        );
      }
    } finally {
      if (identical(_pending, cancellation)) _pending = null;
    }
  }

  ProviderListenable<AsyncValue<bool>>? _policy(
    Rule34VideoViewerPresentation presentation,
  ) {
    final access = _request.access;
    if (access == null) return null;
    final post = rule34VideoPostFromItem(
      presentation.item,
      tags: presentation.tags,
      profileId: _request.profileId,
    );
    return sessionPostVisibilityProvider((access: access, post: post));
  }

  bool _visible(Rule34VideoViewerPresentation presentation) =>
      switch (_policy(presentation)) {
        final policy? => ref.read(policy).asData?.value ?? false,
        null => true,
      };

  void _observeVisibility(Rule34VideoViewerPresentation presentation) {
    _visibility?.close();
    if (_policy(presentation) case final policy?) {
      _visibility = ref.listen(policy, (_, value) {
        if (value.asData?.value != true &&
            identical(_presentation, presentation)) {
          _blockContent(presentation);
        } else if ((value.asData?.value ?? false) &&
            state.failure == Rule34VideoViewerFailure.contentBlocked &&
            _owner != null &&
            owns(_owner!)) {
          unawaited(_load());
        }
      });
    }
  }

  Future<bool> _authorize(
    Rule34VideoViewerPresentation presentation,
    CancelToken token,
  ) async {
    final policy = _policy(presentation);
    if (policy == null) return true;
    final result = Completer<bool>();
    final listener = ref.listen(policy, (_, value) {
      if (!value.isLoading && !result.isCompleted) {
        result.complete(value.asData?.value ?? false);
      }
    }, fireImmediately: true);
    try {
      final allowed = await Future.any([
        result.future,
        token.whenCancel.then((_) => false),
      ]);
      if (token.isCancelled) return false;
      _observeVisibility(presentation);
      return allowed && _visible(presentation);
    } finally {
      listener.close();
    }
  }

  void _blockContent(Rule34VideoViewerPresentation presentation) {
    _clearPrepared();
    _signedGeneration = null;
    _status = null;
    _failedPlayback = false;
    _presentation = null;
    _manualQuality = null;
    _cache?.forgetProfile(_request.profileId);
    _pending?.cancel();
    final post = rule34VideoPostFromItem(
      presentation.item,
      tags: presentation.tags,
      profileId: _request.profileId,
    );
    final blacklisted =
        _liveProfile &&
        isDisplayBlacklisted(
          ref.read,
          _request.access,
          _request.auth,
          post,
          displayOnly: true,
        );
    state = Rule34VideoViewerState(
      failure: Rule34VideoViewerFailure.contentBlocked,
      blacklisted: blacklisted,
      hiddenPost: blacklisted ? post : null,
      revision: ++_revision,
    );
  }
}

int? rule34VideoInitialQuality(Rule34VideoDetail detail, PostQuality quality) {
  final variants = detail.playback;
  if (variants.isEmpty) return null;
  final cap = switch (quality) {
    PostQuality.medium => 480,
    PostQuality.high => 720,
    PostQuality.original => null,
  };
  (int, int)? lowest;
  (int, int)? highestWithinCap;
  for (final (index, variant) in variants.indexed) {
    final height = variant.height;
    if (height == null || height <= 0) continue;
    if (lowest == null || height < lowest.$2) lowest = (index, height);
    if ((cap == null || height <= cap) &&
        (highestWithinCap == null || height > highestWithinCap.$2)) {
      highestWithinCap = (index, height);
    }
  }
  if (highestWithinCap ?? lowest case (final index, _)) return index;
  final siteDefault = variants.indexWhere(
    (variant) => variant.url == detail.defaultPlayback?.url,
  );
  return siteDefault < 0 ? 0 : siteDefault;
}
