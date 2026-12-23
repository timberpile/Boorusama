# Boorusama domain index

Start with the affected domain, then check its callers and tests. Current source
shows implementation; approved decisions describe intent. Dated audits, plans,
handoffs and captures explain their own revisions, not current release status.

| Question | Start here |
| --- | --- |
| What identifies a Post, authorizes a read or owns the bytes? | [Post architecture](post_architecture.md), [portable links](bslink-mvp.md), [local sorting](local-post-sorting.md) |
| How do saved records, groups and transfers differ? | [Bookmark groups](bookmark_groups.md), [Related families](related_families.md), [MiteMite](../lib/core/backups/mitemite/README.md) |
| Which profile reads a Post or a saved Bookmark? | [Post profile resolution](post_architecture.md#presentation-and-profile-resolution), [PostOriginResolver](../lib/core/posts/post/src/data/post_origin_resolver.dart), [Bookmark reader selection](bookmark_groups.md#bookmark-reader-selection) |
| Which profile or engine handles the request? | [Following Topics](following_topics.md), [Find on Other Profiles](../lib/core/posts/cross_profile_lookup/README.md), [Pixiv](../lib/boorus/pixiv/README.md), [HTTP coordination](http_request_coordination.md) |
| Which UI patterns apply? | [UI guide](ui_style_guide.md), [Kurumi API](../packages/kurumi/lib/kurumi.dart), [component inventory](designs/2026-11-02-kurumi-component-inventory.md), [timeline contract](ui_style_guide.md#accepted-surface-and-scroll-contract), [settings search](settings_search.md) |
| What needs preserving? | [Release compatibility](release_compatibility.md), [released upgrades](testing/released_upgrade_verification.md), [SQLite migrations](../packages/flutter_sqlite3_migration/README.md) |
| How can I investigate? | [Performance diagnostics](performance_diagnostics.md), [viewer swipes](viewer_swipe_diagnostics.md), [GIF trimming](gif_trim_editor.md), [build troubleshooting](build_troubleshooting.md) |

See [agent instructions](../AGENTS.md), [engineering and verification](engineering_guidelines.md),
[development workflow](development_workflow.md) and [issue workflow](issue_workflow.md)
for process rather than product behavior.
