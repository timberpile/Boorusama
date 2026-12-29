// Package imports:
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:sliver_masonry_grid/sliver_masonry_grid.dart';

// Project imports:
import '../../../../../boorus/rule34video/search/query.dart';
import '../../../../../foundation/error_monitor.dart';
import '../../../../errors/types.dart';
import '../../../../widgets/widgets.dart';
import '../../../post/types.dart';
import '../../../post/src/widgets/image_grid_item.dart';
import '../../widgets.dart';
import '../types/image_list_type.dart';
import '../widgets/post_grid_controller.dart';
import 'raw_post_grid.dart';

class SliverPostGrid<T extends Post> extends StatelessWidget {
  const SliverPostGrid({
    required this.postController,
    required this.itemBuilder,
    required this.errorTranslator,
    super.key,
    this.padding,
    this.listType,
    this.spacing,
    this.aspectRatio,
    this.placeholderAspectRatio,
    this.borderRadius,
    this.postsPerPage,
    this.httpErrorActionBuilder,
    this.httpHandshakeErrorActionBuilder,
    this.showRule34ChallengeRecovery = false,
    this.displayItemCount,
    this.emptyBuilder,
    this.hasCaptions = false,
    this.compactErrors = false,
  });

  final PostGridController<T> postController;

  /// Typed display projection; the controller retains only actual Posts.
  final int? displayItemCount;
  final WidgetBuilder? emptyBuilder;
  final bool hasCaptions;
  final bool compactErrors;
  final EdgeInsetsGeometry? padding;
  final ImageListType? listType;
  final double? spacing;
  final double? aspectRatio;
  final double? placeholderAspectRatio;
  final BorderRadius? borderRadius;
  final int? postsPerPage;

  final IndexedWidgetBuilder itemBuilder;

  final Widget Function(BuildContext context, int httpStatusCode)?
  httpErrorActionBuilder;

  final Widget Function(BuildContext context, AppError error)?
  httpHandshakeErrorActionBuilder;

  final AppErrorTranslator errorTranslator;
  final bool showRule34ChallengeRecovery;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: padding ?? EdgeInsets.zero,
      sliver: ValueListenableBuilder(
        valueListenable: postController.errors,
        builder: (_, error, _) {
          if (error != null) {
            final theme = Kurumi.themeOf(context);

            return SliverToBoxAdapter(
              child: switch (error) {
                BlacklistVerificationError() => _CompactListingError(
                  message: context.t.blacklisted_tags.verification_failed,
                  retry: () {
                    // A second tap can arrive before the checking frame.
                    if (identical(postController.errors.value, error)) {
                      _onErrorRetry();
                    }
                  },
                ),
                final AppError e
                    when compactErrors &&
                        (e.type == AppErrorType.loadDataFromServerFailed ||
                            e.type == AppErrorType.cannotReachServer) =>
                  _CompactListingError(
                    message: errorTranslator.translateAppError(context, e),
                    retry: _onErrorRetry,
                  ),
                final AppError e => ErrorBox(
                  errorMessage: errorTranslator.translateAppError(context, e),
                  onRetry: switch (e.type) {
                    AppErrorType.cannotReachServer ||
                    AppErrorType.loadDataFromServerFailed => _onErrorRetry,
                    AppErrorType.handshakeFailed ||
                    AppErrorType.certificateError => null,
                  },
                  altAction: switch (e.type) {
                    AppErrorType.handshakeFailed ||
                    AppErrorType.certificateError
                        when httpHandshakeErrorActionBuilder != null =>
                      httpHandshakeErrorActionBuilder!(context, e),
                    _ => null,
                  },
                ),
                final RateLimitedError e when compactErrors =>
                  _CompactListingError(
                    message: errorTranslator.translateServerError(context, e),
                    retry: _onErrorRetry,
                  ),
                final ServerError e => Column(
                  children: [
                    const SizedBox(height: 24),
                    Text(
                      e.httpStatusCode.toString(),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                      ),
                      child: Text(
                        errorTranslator.translateServerError(context, e),
                      ),
                    ),
                    if (httpErrorActionBuilder != null &&
                        e.httpStatusCode != null)
                      httpErrorActionBuilder!(context, e.httpStatusCode!),
                    if (!showRule34ChallengeRecovery || e.httpStatusCode != 403)
                      Container(
                        padding: EdgeInsets.symmetric(
                          vertical: e.isServerError ? 4 : 24,
                        ),
                        child: Builder(
                          builder: (context) {
                            try {
                              final data = wrapIntoJsonToCodeBlock(
                                prettyPrintJson(e.message),
                              );

                              return MarkdownBody(
                                styleSheet: MarkdownStyleSheet(
                                  codeblockPadding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                    horizontal: 8,
                                  ),
                                  codeblockDecoration: BoxDecoration(
                                    color:
                                        theme.colorScheme.surfaceContainerLow,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                data: data,
                              );
                            } catch (err) {
                              return Text(
                                e.message,
                                textAlign: TextAlign.center,
                              );
                            }
                          },
                        ),
                      ),
                    if (e.isServerError ||
                        (showRule34ChallengeRecovery &&
                            e.httpStatusCode == 403))
                      FilledButton(
                        onPressed: _onErrorRetry,
                        child: Text(context.t.generic.action.retry),
                      ),
                  ],
                ),
                RequestCancelledError() => const SizedBox.shrink(),
                UnknownError(
                  error: Rule34VideoQueryException(:final problem),
                ) =>
                  ErrorBox(
                    errorMessage: switch (problem) {
                      Rule34VideoQueryProblem.unresolved =>
                        context.t.search_options.rule34video_unresolved_tag,
                      Rule34VideoQueryProblem.ambiguous =>
                        context.t.search_options.rule34video_ambiguous_tag,
                      Rule34VideoQueryProblem.invalidFilter =>
                        context.t.search_options.rule34video_invalid_filters,
                      Rule34VideoQueryProblem.tooMany =>
                        context.t.search_options.rule34video_too_many_filters,
                    },
                  ),
                final UnknownError e => ErrorBox(
                  errorMessage: e.error.toString(),
                ),
              },
            );
          }

          final grid = ValueListenableBuilder(
            valueListenable: postController.refreshingNotifier,
            builder: (_, refreshing, _) {
              return refreshing
                  ? SliverPostGridPlaceHolder(
                      padding: padding,
                      listType: listType,
                      spacing: spacing,
                      aspectRatio: aspectRatio,
                      placeholderAspectRatio: placeholderAspectRatio,
                      borderRadius: borderRadius,
                      postsPerPage: postsPerPage,
                    )
                  : _buildGrid(context);
            },
          );
          if (!compactErrors) return grid;
          return ValueListenableBuilder(
            valueListenable: postController.refreshError,
            builder: (context, error, child) {
              final message = switch (error) {
                null || RequestCancelledError() => null,
                final ServerError e => errorTranslator.translateServerError(
                  context,
                  e,
                ),
                _ =>
                  postController.replacingQuery
                      ? context.t.search.errors.failed_to_load_data
                      : context.t.rule34video.subscriptions_load_failed,
              };
              if (message == null) return child!;
              return SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: _CompactListingError(
                      message: message,
                      retry: _onErrorRetry,
                    ),
                  ),
                  child!,
                ],
              );
            },
            child: grid,
          );
        },
      ),
    );
  }

  void _onErrorRetry() => postController.refresh(maintainPage: compactErrors);

  Widget _buildGrid(BuildContext context) {
    final constraints = PostGridConstraints.of(context);

    return SliverPadding(
      padding: const EdgeInsets.only(
        top: 8,
      ),
      sliver: ValueListenableBuilder(
        valueListenable: postController.itemsNotifier,
        builder: (_, data, _) {
          final crossAxisCount = constraints?.crossAxisCount ?? 3;
          final imageListType = listType ?? ImageListType.standard;

          final itemCount = displayItemCount ?? data.length;
          return itemCount > 0
              ? switch (imageListType) {
                  ImageListType.masonry => SliverMasonryGrid.count(
                    crossAxisCount: crossAxisCount,
                    mainAxisSpacing: spacing ?? 4,
                    crossAxisSpacing: spacing ?? 4,
                    childCount: itemCount,
                    itemBuilder: itemBuilder,
                  ),
                  _ => SliverLayoutBuilder(
                    builder: (context, constraints) {
                      final gap = spacing ?? 4;
                      final width =
                          (constraints.crossAxisExtent -
                              gap * (crossAxisCount - 1)) /
                          crossAxisCount;
                      return SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          childAspectRatio: aspectRatio ?? 1,
                          crossAxisCount: crossAxisCount,
                          mainAxisSpacing: gap,
                          crossAxisSpacing: gap,
                          mainAxisExtent: hasCaptions
                              ? width / (aspectRatio ?? 1) +
                                    ImageGridItem.captionExtent(context)
                              : null,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          itemBuilder,
                          childCount: itemCount,
                        ),
                      );
                    },
                  ),
                }
              : SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 48),
                    child: emptyBuilder?.call(context) ?? const NoDataBox(),
                  ),
                );
        },
      ),
    );
  }
}

String? translateServerError(BuildContext context, ServerError error) =>
    switch (error) {
      RateLimitedError(:final retryAt) => rateLimitWaitText(context, retryAt),
      final ServerError e => switch (e.httpStatusCode) {
        null => null,
        401 => context.t.search.errors.forbidden,
        403 => context.t.search.errors.access_denied,
        429 => context.t.search.errors.rate_limited,
        >= 500 => context.t.search.errors.down,
        _ => null,
      },
    };

class _CompactListingError extends StatelessWidget {
  const _CompactListingError({required this.message, required this.retry});

  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.cloud_off_outlined,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(message, textAlign: TextAlign.center),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: retry,
          child: Text(context.t.generic.action.retry),
        ),
      ],
    ),
  );
}
