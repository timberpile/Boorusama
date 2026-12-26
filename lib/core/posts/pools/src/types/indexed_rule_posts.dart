import '../../../../blacklists/session.dart';
import '../../../../content/types.dart';
import '../../../cross_profile_lookup/src/data/post_lookup_visibility.dart';
import '../../../post/types.dart';

/// Already resolved facts for rule counts only. Indexed pages and the Single
/// prefix have different cursors, but refer to the same collection and reader.
/// Never use these entries to select, authorize, or load a tile.
final class IndexedRulePosts {
  final _posts = <ContentIdentity, Post>{};
  Iterable<Post> get posts => _posts.values;

  void observe(
    ContentGroupSource source,
    Iterable<GroupMember> members,
    Map<ContentIdentity, ContentEntry> resolved,
  ) {
    final config = source.access.config;
    for (final member in members) {
      final id = member.reference.identity;
      final entry = resolved[id];
      if (config != null &&
          member.availability == MemberAvailability.available &&
          entry is PostContentEntry &&
          DisplayExceptions.belongsTo(source.access.key, entry.post) &&
          isExactLookupPostVisible(entry.post, config, const {})) {
        _posts[id] = entry.post;
      } else {
        _posts.remove(id);
      }
    }
  }
}
