import 'filters.dart';

final class Rule34VideoDetailTag {
  const Rule34VideoDetailTag({
    required this.kind,
    required this.name,
    this.id,
    this.image,
  });

  final Rule34VideoTermKind kind;
  final String name;
  final int? id;
  final Uri? image;
}

final class Rule34VideoMetadata {
  const Rule34VideoMetadata({
    this.description,
    this.uploader,
    this.uploaderId,
    this.uploaderAvatar,
    this.uploadedAt,
    this.views,
    this.likeRatio,
    this.aspectRatio,
  });

  final String? description;
  final String? uploader;
  final int? uploaderId;
  final Uri? uploaderAvatar;
  final DateTime? uploadedAt;
  final int? views;
  final int? likeRatio;
  final double? aspectRatio;
}

final class Rule34VideoComment {
  const Rule34VideoComment({
    required this.id,
    required this.body,
    this.author,
    this.authorId,
    this.createdAt,
    this.relativeDate,
  });

  final int id;
  final String body;
  final String? author;
  final int? authorId;
  final DateTime? createdAt;
  final String? relativeDate;
}

final class Rule34VideoComments {
  const Rule34VideoComments({required this.items, this.next});

  final List<Rule34VideoComment> items;
  final Uri? next;
}
