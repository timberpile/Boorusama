// Package imports:
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show join;

// Project imports:
import '../../../../configs/config/types.dart';
import '../../../../posts/post/types.dart';
import '../../../../settings/types.dart';
import '../../../sidecar/types.dart';
import '../../../urls/types.dart';
import 'download_network_policy.dart';
import 'metadata.dart';

/// Sources with a restricted transport provide the byte transfer themselves.
typedef ProtectedDownloadTransfer = ({
  Future<void> Function(String destination) write,
  bool Function() isCurrent,
});

/// A source whose short-lived media address is private to its byte transfer.
/// The source returned here is a durable identity for naming and diagnostics.
/// Preparation reads policy through the downloader's operation scope.
abstract interface class ProtectedDownloadFileUrlExtractor
    implements DownloadFileUrlExtractor {
  Future<({DownloadUrlData source, ProtectedDownloadTransfer transfer})?>
  prepareProtectedDownload({
    required Ref ref,
    required Post post,
    required String quality,
    required DownloadNetworkConstraint constraint,
    required bool Function() isCurrent,
  });
}

class DownloadOptions extends Equatable {
  const DownloadOptions({
    required this.url,
    required this.filename,
    this.metadata,
    this.skipIfExists,
    this.headers,
    this.path,
    this.folderName,
    this.sidecar,
    this.protectedTransfer,
    this.networkConstraint = DownloadNetworkConstraint.unrestricted,
  });

  factory DownloadOptions.fromSettings(
    Settings settings, {
    required BooruConfigDownload config,
    required String url,
    required String filename,
    Map<String, String>? headers,
    DownloaderMetadata? metadata,
    String? folderName,
    String? customPath,
    SidecarSnapshot? sidecar,
    ProtectedDownloadTransfer? protectedTransfer,
    DownloadNetworkConstraint networkConstraint =
        DownloadNetworkConstraint.unrestricted,
  }) {
    final path = switch (customPath) {
      // User provided a custom path
      final String path => path,
      // No custom path, use config or settings
      null => switch (config.location) {
        // Config specified location
        final String location when location.isNotEmpty => location,
        // Fallback to settings
        _ => settings.downloadPath,
      },
    };

    return DownloadOptions(
      url: url,
      filename: filename,
      headers: headers,
      metadata: metadata,
      sidecar: sidecar,
      protectedTransfer: protectedTransfer,
      skipIfExists: settings.downloadFileExistedBehavior.skipDownloadIfExists,
      path: switch (path) {
        final String p when p.isNotEmpty => join(p, folderName),
        _ => null,
      },
      folderName: folderName,
      networkConstraint: networkConstraint,
    );
  }

  final String url;
  final String filename;
  final DownloaderMetadata? metadata;
  final bool? skipIfExists;
  final Map<String, String>? headers;
  final String? path;
  final String? folderName;
  final SidecarSnapshot? sidecar;
  final ProtectedDownloadTransfer? protectedTransfer;
  final DownloadNetworkConstraint networkConstraint;

  @override
  List<Object?> get props => [
    url,
    filename,
    metadata,
    skipIfExists,
    headers,
    path,
    folderName,
    sidecar,
    protectedTransfer,
    networkConstraint,
  ];
}
