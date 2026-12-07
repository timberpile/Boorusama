# Topic and Bookmark UI fixes: implementation handoff

## Baseline and authority

Research date: 2026-12-07. Source-inspected `develop` at `6ce0032d35bba275b70d4789eec412cabe050dfd`; rechecked unchanged before this branch was created. Handoff branch: `maintenance/topics-bookmarks-engine-research`.

This is documentation only. The originating request authorized research and issue drafts, not implementation, issue/PR publication or integration. Apply the implementation steps only after owner approval. Follow current `AGENTS.md` and `docs/development_workflow.md`. Preserve unrelated work. No Flutter analysis, automated tests, authenticated site reproduction or Android acceptance was performed in this research.

Issue drafts remain with the conversation; this document is not a task tracker. Recheck current code and issues before starting. In particular, #204 is actively being worked on in `bug/204-nhentai-favorites-bookmark-status` (observed HEAD `5600b6b9dd9ff698b4de4010842a489d3957c2aa`). Coordinate overlapping picker changes; do not overwrite or automatically merge that branch.

## A. Render the current Bookmark Group's existing action

### Verified diagnosis

`lib/core/bookmarks/src/widgets/bookmark_group_picker.dart` passes `currentGroupBuilder: (context, group) => row(group, here: true)`. The row already selects the localized `remove_here` or `save_here` label from the current direct membership and calls the existing `_toggle(group.id)` path.

`lib/core/bookmarks/src/widgets/bookmark_folder_picker_contents.dart` declares `currentGroupBuilder` but never renders it. Its entries contain root-only children, child groups and an optional footer, not the current group. Entering a group therefore hides the direct action for that group, including an empty leaf group.

### Concrete change

Render the supplied current-group action when `current != null`, immediately below navigation and before child rows. Keep this in shared picker content so anchored and modal presenters agree. Do not invent a second removal implementation: reuse the existing callback, `BookmarkPickerActions`, serialized mutations and removal Undo.

Check every caller of `currentGroupBuilder` and `selectableGroupIds`. A navigation-only ancestor must not become a selectable target. No action should be synthesized for presenters which supply no callback. Preserve read-only mirror exclusion, Home semantics, Recent groups, independent trailing navigation, Back/Escape and source/record ownership.

### Required checks

Cover existing membership -> Remove Here; absent membership -> Save Here; empty and nested groups; Posts and native Group/Gallery records; unrelated memberships unchanged; Undo; nonselectable ancestors; no current action at Home; anchored and modal presentation; rapid repeated actions; compact width and large text. Confirm the direct action does not remove a whole subtree or delete a remote favorite.

## B. Stop retaining obsolete Follow feedback in Search

### Verified diagnosis

`lib/core/search/search/src/widgets/search_page_scaffold.dart` owns `_topicFeedback`, a `ValueNotifier<String?>`. `topicFeedback()` displays it as a persistent red `Text` in the result header. `_openFollow` clears it when a new flow starts, but no explicit dismissal or successful preview-refresh transition clears the visible message. Its completion guard checks profile/query but not the generation of a newer operation for the same query.

`lib/core/search/following_topics/src/widgets/topic_follow_control.dart` saves the Topic independently and reports a later `SearchRefreshFailed` as the generic preview failure. Tracking failure is not proof that the independent preview request failed.

### Concrete change

Represent successful Follow plus a later refresh failure as an operation-scoped result, not a timeless Search error. Use the existing Kurumi transient feedback for the one-shot notification; retain actual retryable diagnostics on the affected Topic. Keep validation errors with the relevant editor. Do not apply the short success-toast duration to warnings requiring reading time.

Separate saved/failed-to-save, tracking-unsupported, preview-pending and preview-failed outcomes. A known unsupported tracking result must not produce a false preview-download error. Reuse the existing untracked preview provider instead of starting duplicate requests.

Invalidate operation feedback on a new committed query, profile/origin change, successful retry and disposal. Add an operation generation/token so an older completion cannot replace newer feedback even for the same profile and query. If inline feedback remains necessary, it must be dismissible and clear on recovery. Never undo a successfully saved Topic merely because its initial preview failed.

### Required checks

Follow saves successfully but initial refresh fails; query/profile changes before completion; two same-query operations complete in reverse order; successful retry; dismissal; returning from Viewer; independent Topic error state; unsupported tracking with successful previews; actual network/auth failure. Preserve #60 Topic update/origin behavior and #171 toast distinctions.

## C. Rule34: focused diagnostic before changing tracking

The exact user query, build/platform and authenticated response were not supplied. Do not claim a live root cause.

Relevant source:

- `lib/boorus/gelbooru_v2/gelbooru_v2_repository.dart`: uses the default refresh adapter except for thumbnail-only sites.
- `lib/core/search/following_topics/src/refresh/search_refresh_query_adapter.dart`: default query support rejects ordering directives and does not select an ID/ordered-window strategy.
- `lib/core/search/following_topics/src/services/search_refresh_service.dart`: chronological scans reject missing creation timestamps without an ordered-window strategy.
- `packages/booru_clients/lib/src/gelbooru_v2/post_v2_dto.dart`: reads `created_at` only when supplied as a string; `change` is separate.
- `lib/boorus/gelbooru_v2/posts/parser.dart`: parses `createdAt` rather than using `change` as an upload date.
- `lib/core/search/following_topics/src/providers/untracked_topic_preview_provider.dart`: already supports bounded, profile-bound previews independent of tracking, including after an unsupported result.

First distinguish a plain-tag query from explicit sort directives. Inspect sanitized query structure, site capabilities, endpoint/parser selection and presence/format of source creation dates. Use only a minimal synthetic fixture representing the failure; never commit credentials, private URLs or response logs.

If reliable creation dates exist, correct the parser/capability mismatch. If they do not, assess a Rule34-specific verified descending-ID or ordered-window refresh strategy using the existing refresh abstractions. Verify actual ordering, pagination, overlap, initial baseline, bounded scans and gap handling before enabling tracking. Do not treat metadata edits as new posts. Never substitute `change`, the current time or an epoch sentinel for an upload timestamp.

The official API documents `cid` as a change identifier, not upload time: https://rule34.xxx/index.php?page=help&topic=dapi . Public documentation is not authenticated runtime verification.

Unsupported random/score/ambiguous queries must remain safely unsupported with accurate feedback. Preview availability must remain independent. Old checkpoints, read state, duplicate prevention and imported-profile access must be preserved.

## D. Rule34Video creation Authentication tab: confirmed gap, lifecycle choice pending

`lib/boorus/rule34video/rule34video_builder.dart` uses `CreateAnonConfigPage` for creation but supplies `Rule34VideoAuthView` on editing when session storage is available.

Adding the edit view alone is not a complete fix. `account/sign_in.dart` uses the edit profile ID; `account/session.dart` checks that the profile is already saved and eligible, and removes account state when that eligibility disappears.

Preferred design for approval: transient draft authentication, with credentials/session bound and persisted only after normal successful profile Save. Cancel and failed Save must leave no orphan credentials or profile. Preserve session generation, cancellation, host policy and other profiles.

Lower-churn alternative: show an Authentication tab with an explicit Save and Sign In action, then use the existing saved-profile flow. Make the save boundary explicit; do not silently create profiles merely by opening the tab. Do not implement either choice until approved. Include unsupported-platform feedback, cancellation, duplicate completion, failed save and subsequent editing in acceptance.

## Implementation and verification boundaries

After approval, implement A and B in scoped commits, and complete C as a diagnostic unless evidence establishes a safe fix. D requires the selected lifecycle design. Do not bundle the proposed count, notes, descriptions, picker preferences or destructive favorites-sync redesign into these fixes.

Run targeted pure/widget tests for the changed logic, then final Flutter analysis. Before integration, run the complete local regression on the final combined candidate. Use Android/Maestro only for relevant visual/input/native-auth acceptance and follow device coordination. Report exact commands, commits, actual outcomes and remaining limitations; source inspection is not a passing test.

Commit approved work locally on the task branch. No implementation push, PR, merge or issue closure without separate owner authorization. No automatic changes to `develop` or `master`.
