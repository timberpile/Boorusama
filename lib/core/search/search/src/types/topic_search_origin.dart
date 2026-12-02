import '../../../../../boorus/rule34video/search/query.dart';
import '../../../../boorus/booru/types.dart';

import 'package:flutter/widgets.dart';

import '../../../../configs/config/types.dart';
import '../../../following_topics/types.dart';

/// Captured on navigation, then changed only by successful explicit Topic actions.
class TopicSearchOrigin {
  const TopicSearchOrigin({required this.topic, required this.profile});

  final FollowingTopic topic;
  final BooruConfig profile;

  bool isModified(
    String profileId,
    String query,
    SearchQueryStructure? structure,
  ) =>
      profile.id != profileId ||
      (profile.auth.booruType == BooruType.rule34video
          ? !sameRule34VideoFollowQuery(topic.query, query)
          : normalizeSearchIdentity(topic.query) !=
                normalizeSearchIdentity(query)) ||
      topic.queryStructure != structure;
}

class TopicSearchOriginScope
    extends InheritedNotifier<ValueNotifier<TopicSearchOrigin?>> {
  const TopicSearchOriginScope({
    required ValueNotifier<TopicSearchOrigin?> origin,
    required super.child,
    super.key,
  }) : super(notifier: origin);

  static ValueNotifier<TopicSearchOrigin?>? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<TopicSearchOriginScope>()
      ?.notifier;
}
