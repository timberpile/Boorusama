# Topics, Bookmarks and Favorites: local orchestrator handoff

Date: 2026-12-08. Repository: `timberpile/Boorusama`.
Documentation branch: `maintenance/topics-bookmarks-engine-research`.
Inspected runtime baseline: `develop@69e38996e651dc4baf4899695c81862a8ad3ab0c`.

## Scope and authority

The owner approved creating #206–#218 and local implementation of sufficiently defined tasks, including suitable existing open issues after assessment. Delegate scoped work, preserve existing worktrees/owners, test and commit locally, then return reviewed results to the owner. Do not stop the whole batch for a decision affecting only one issue.

This request does not independently authorize implementation pushes, PR creation, merging, issue closure, releases or branch deletion. Honor any separately recorded task-specific publication approval; otherwise report publication pending. A previously approved pilot procedure is not blanket publication authority for this batch. Never modify `develop`/`master` as a shortcut. Keep each issue's identity and progress in GitHub, not in this dated assessment.

Read current `AGENTS.md`, applicable repository skills, `docs/issue_workflow.md`, `docs/development_workflow.md`, engineering guidelines, and relevant subsystem documentation. Current issue-writing guidance is in `research-ticket` and the issue workflow; do not assume the former `write-issue` skill still exists. Each delegate follows its normal local setup. Before allocating work, reread the issue, comments, linked requirements, remote/local branch tips and actual worktree ownership. A stale claim is not permission to take over.

This handoff supersedes the research-only authority, unresolved product alternatives and #204 status in `topics-bookmarks-confirmed-ui-fixes.md`. Its source diagnostics remain useful. No application implementation, Flutter analysis, authenticated site reproduction or Android acceptance was performed during this remote preparation.

## Baseline corrections that matter

- #204 is completed. `69e38996e651dc4baf4899695c81862a8ad3ab0c` is the only commit after the previously inspected `6ce0032d35bba275b70d4789eec412cabe050dfd`. It changes nhentai Gallery capability/search, Bookmark mutations and selection, `selected_content_groups_bookmark_button.dart`, `native_content_grid.dart`, and adds `test/boorus/nhentai/favorites_bookmark_selection_test.dart`. Preserve these changes; the missing current-group action is separate.
- The current public release is **v4.6.3-timberpile.1**, published **2026-12-05**, at **4eecac8e65e70f71e173f95f6377b62ff9c2bac1**. Annotated tag object: `0690238e71f477801af8b98df67d8d645e771a19`. Release: https://github.com/timberpile/Boorusama/releases/tag/v4.6.3-timberpile.1 . This replaces the old November baseline for new compatibility decisions. Do not assume unified Bookmarks, MiteMite or Local Media are still unreleased.
- For every changed storage/export/sync contract, inspect the actual writer at that release commit. Preserve supported older readers as well. Use released-writer fixtures, import/upgrade/reopen and recovery checks; audit schema versions against the actual published baseline. Do not invent intermediate migration ladders or reuse a published incompatible shape.
- The one-time Favorites Sync reset authorized below is narrowly scoped to legacy sync configuration, not a general permission to delete user data.

## Approved decisions

Counts should resemble Danbooru Browse, remain compact, and no longer depend on Show Bookmark Count. **The final runtime layout is not approved yet**: present the supplied alternatives and wait for selection. Preserve unrelated toolbar visibility preferences.

Favorites Sync becomes an explicit, one-way, user-triggered mirror of one account into a uniquely assigned group's **direct memberships**. Remove the global default destination and inheritance. Reset old assignments once, preserving all groups, saved items, notes, files, credentials and unrelated settings. No provenance/contribution ownership framework is required. Explain that manual direct additions can disappear on a later successful exact sync; assignment alone must never clear a group. Descendants and their assignments are independent.

Notes are optional plain text per canonical saved Bookmark, not per group. Shared/received notes automatically expand when that item is opened; ordinary rebuilds must not reopen a manually collapsed section. Full backups preserve notes, manual share exports use an initially disabled Include Notes toggle, and MiteMite includes notes by default. Group descriptions use **Edit**, travel with the group and do not use the note opt-in.

Rule34Video creation uses **draft authentication committed only on successful Save**. Do not replace that decision with Save and Sign In. Picker keep-open and remember-last-group are separate, initially disabled settings and affect membership workflows, not one-shot destination selection.

## Delegation and dependency boundaries

Use issue-specific branches/worktrees; this documentation branch is not a combined implementation branch. Continue legitimate existing task work instead of recreating it. Set claims/status only when actually starting work. A suggested sequence is not an instruction to merge dependencies without approval: dependent local work can use an explicitly recorded local base, while integration remains gated.

| Work area | Sequence and collision boundary |
| --- | --- |
| Topic correctness | #218 feedback lifecycle and #206 source diagnosis can share one owner, with separate issue-scoped commits/branches. Coordinate changes to `topic_follow_control.dart`; do not duplicate refresh requests. |
| Bookmark picker | #208 before #211 and #212. One owner or serial changes to shared picker/creation/navigation code; retain #204. |
| Favorites | Establish #217's small shared contract first; #209 owns target validation and reconciliation. #215 and #216 can develop adapters independently once that contract is stable, then verify against #209. Avoid concurrent rewrites of `source.dart`, controller and settings. |
| Rule34Video authentication | #214 can proceed independently using draft lifecycle tests. Coordinate session/provider edits with #216; saved-profile sync must not depend on creating a new profile. |
| Local metadata | #210 and #213 share Bookmark codecs, backup/import and MiteMite boundaries. Use one storage owner or serialize schema changes; coordinate with #209 so sync cannot delete personal metadata. |
| Counts and shared controls | #207 is owner-selection gated. Coordinate overlapping #115 count/action work with the same toolbar owner. Data-query analysis can proceed, but no final layout is selected by this handoff. |
| Existing independent work | Assess #61, #83, #194, #195 and approved #177 first for separate local implementation. #102 can follow a shared filter/count contract. Keep explicit design/deferral gates below. |

If #43 alias work proceeds, settle canonical-identity and conflict rules before finalizing intersecting note/sync writers. Do not invent alias migration inside this batch or unnecessarily block unrelated UI fixes. Each worker returns exact base/head, changed paths, tests actually run, unresolved risks and any dependency commits. Review the final combined candidate, not just independent heads.

## Issue implementation guidance

<a id="issue-206"></a>
### #206 — Fix Rule34 Topic Tracking

Issue: https://github.com/timberpile/Boorusama/issues/206

The exact failing query, installed build/platform and authenticated response remain unknown. Source identifies plausible rejection paths, not a reproduced Rule34 root cause:

- `lib/boorus/gelbooru_v2/gelbooru_v2_repository.dart` selects the default refresh adapter except for thumbnail-only sites.
- `lib/core/search/following_topics/src/refresh/search_refresh_query_adapter.dart` rejects ordering directives in the default adapter.
- `.../services/search_refresh_service.dart` rejects missing creation dates without an alternative ordered-window strategy.
- `packages/booru_clients/lib/src/gelbooru_v2/post_v2_dto.dart` reads string `created_at`; `change` is distinct. `lib/boorus/gelbooru_v2/posts/parser.dart` converts the date.
- `.../providers/untracked_topic_preview_provider.dart` already supplies bounded, profile-bound previews independently of tracking.

First reproduce with a plain query versus explicit ordering, inspect the selected endpoint/parser and sanitized date/ID shape. Do not commit credentials, private queries or payload logs. If trustworthy dates are supplied, fix mapping/capability selection. Otherwise verify actual site ordering, pagination and overlap before adapting the existing ID/window mechanism. Never substitute change/current time as upload time or enable arbitrary score/random searches as chronological tracking. Do not undo a successful Follow when its initial refresh fails.

Tests: eligible and rejected queries, null/invalid timestamps, empty baseline, overlapping pages, bounded gaps, repeated refresh, no false NEW on edits, profile/permission change, preview success with unsupported tracking, genuine auth/network failures. Preserve imported-topic read access and checkpoints. If evidence remains insufficient, return a focused diagnostic, not a speculative enabling patch.

<a id="issue-207"></a>
### #207 — Unify Timeline Count Display

Issue: https://github.com/timberpile/Boorusama/issues/207
Mockup: [standalone interactive variants](../designs/mockups/207-timeline-count-variants.html).

A is a leading Browse-style count; B adds a muted total for filtered local scope; C fixes the count next to overflow. These are mutually alternative layouts, not settings. The owner has not chosen one. The prototype supports source, zero/loading/unknown/large/filtered states, 320/390/560 widths, 100/150% text and light/dark. Its source is self-contained, with no external assets. Chromium rendering was checked across 72 viewport/preview-width/text-size/state combinations for document overflow and overflow-button containment, plus dialog, Escape, source/filter interactions; no script errors were observed. This is HTML evidence, not Flutter acceptance or pixel equivalence. Surrounding controls are illustrative.

Source reference: `lib/core/posts/listing/src/widgets/post_list_configuration_header.dart` puts a title-sized count first in `TimelineToolbar`. Do not confuse it with the separate Search `ResultCounter`/result header. Reuse shared toolbar composition, fixed overflow, existing horizontal scrolling and Kurumi tokens after selection.

`bookmark_list_controls.dart` currently gates a small counter on `showBookmarkCount`; `bookmark_scroll_view.dart` passes filtered mixed `_entries.length`. Remove only this count preference from effective behavior/UI and safely tolerate legacy settings/imports. Keep source/seen/media filters, unavailable indicators, direct versus deduplicated subtree scope, and Gallery/Work-as-one counting.

`lib/core/local_media/local_media_page.dart` paginates 60 items and returns `total:null`; its local media filter can count loaded items only. Add a complete local count through `local_media_library.dart`, sharing list predicates rather than loading all files. Align SQL query and media-filter semantics, including unknown technical metadata, and invalidate on library/query changes. Do not accidentally count only the first page or count unfiltered SQL rows after applying an extra in-memory filter.

Tests: >60 local items, all filters and intersections, zero/unknown/loading, mutation/import/delete, stale query completion, mixed entries/subtree dedupe, large numbers, text scale, semantics and controls. A remote loaded subset is not a filtered total. No full remote scans or new per-post requests. #115 retains loaded-primary/known-total-secondary search semantics; resolve overlapping count presentation with #207 rather than silently changing the meaning.

<a id="issue-208"></a>
### #208 — Restore Current Group Picker Actions

Issue: https://github.com/timberpile/Boorusama/issues/208

Confirmed source defect: `lib/core/bookmarks/src/widgets/bookmark_group_picker.dart` supplies `currentGroupBuilder` with Save Here / Remove Here, but `bookmark_folder_picker_contents.dart` never renders it. Render the callback for the current selectable group under navigation and before children. Do not add a second mutation path: retain `BookmarkPickerActions`, serialized writes and Undo.

Tests: leaf/nested groups, present/absent direct membership, root has no synthesized action, navigation-only ancestors, received read-only groups, Post/Group/Gallery records, anchored/dialog presentation, other memberships unchanged, Undo, rapid taps and compact/large-text layouts. Re-run #204 selection tests.

<a id="issue-211"></a>
### #211 — Keep Bookmark Picker Open Optionally

Issue: https://github.com/timberpile/Boorusama/issues/211

`BookmarkGroupPicker._toggle` unconditionally dismisses after a successful result. Condition normal successful dismissal on the preference, preserving active-request ownership, pending guards and immediate membership updates. Group creation currently hands ownership to a new route and dismisses the original picker: explicitly restore or retain a valid picker after that flow when enabled, without allowing the disposed owner to write.

Cover add/remove/Undo, failure, repeated taps, create/cancel/create-and-add, anchor dismissal, changed item/profile and all supported membership presenters. One-shot sync destination selection still closes normally. Defaults and old settings keep existing behavior.

<a id="issue-212"></a>
### #212 — Remember Bookmark Picker Navigation

Issue: https://github.com/timberpile/Boorusama/issues/212

Reuse `BookmarkPickerNavigation` and stable group IDs. Persist explicit navigation independently of Recent successful mutations and of the toggle above. Resolve the saved ID against the current eligible tree; rename/move follows identity, deletion falls back to a known surviving ancestor or Home. Do not choose a recent group as an implicit write target. Exclude read-only/unavailable destinations.

Cover different Posts and typed Group requests, anchor/dialog entry points, restart, renamed/moved/deleted groups, root, option disabled, Back/Escape and creation. No write merely from opening or restoring navigation.

<a id="issue-209"></a>
### #209 — Make Favorites Sync Exact

Issue: https://github.com/timberpile/Boorusama/issues/209

Primary files are `lib/core/bookmarks/src/server_favorites/{target_settings,settings_provider,target_picker,dialog,source,fetch_runner,controller}.dart`, the Bookmark mutation service/store and settings import/restore paths.

Use a small explicit assignment per sync/account. The picker should show other assigned groups as unavailable, with the reason, while keeping the current assignment selectable. Revalidate uniqueness in the serialized configuration write, import/restore and run startup; UI disabling alone does not prevent concurrent duplicate assignments. Read-only MiteMite groups are not targets. Parent and child groups can be independent only because reconciliation is direct-membership-only.

Make the legacy-assignment reset one-time and recoverable. Cancel/invalidate old running jobs and reject late writes before clearing old assignments/default inheritance. Preserve stored groups/content/credentials and unrelated preference choices. Restoring legacy settings must not silently reactivate the old destructive interpretation; newly configured assignments must survive future restarts. Explain reconfiguration once. Saving a new assignment never starts a fetch or clears contents.

The existing generic runner downloads all pages, deduplicates and then performs additive reverse-order writes. Exact sync needs explicit authenticated completion evidence and a reconciliation phase, not `local minus currently loaded`. Capture profile/account/session generation, target and configuration revision; verify them again inside the accepted mutation. Treat changed identity, cancellation, limits, repeated/nonadvancing pages, malformed responses, missing identities, auth challenges and hidden/incomplete membership as nonauthoritative. A trusted empty complete account is different from a filtered empty view. Existing end-of-list heuristics must be checked per adapter before they can authorize removal.

Prefer staging the snapshot and atomically/recoverably applying the direct membership delta through the existing transaction architecture. Preserve retained IDs and membership dates; avoid remove/re-add churn. Respect concurrent manual mutations and direct remote favorite actions by detecting a changed generation and retrying/reconciling rather than committing a stale snapshot. A failure during saving must not leave unreported destructive partial reconciliation. Never unfavorite remotely or delete media files. Do not garbage-collect the sole copy of a personal note when removing its final synced membership: use a data-preserving local retention path and disclose any needed product choice before destructive behavior.

Tests: duplicate target through two dialogs and restore; populated assignment does nothing; one-time reset and retry; empty/full/partial/cancelled/stalled listings; changed account/target during fetch; concurrent mutations; crash recovery; other groups/descendants untouched; metadata and ordering retained. Revalidate existing engines, including Pixiv public/private coverage. A source exposing only an incomplete subset must not silently advertise exact full-account sync.

<a id="issue-217"></a>
### #217 — Require Favorites Capability Coverage

Issue: https://github.com/timberpile/Boorusama/issues/217

`server_favorites/source.dart` currently has separate engine support switches; new nhentai and Rule34Video account implementations are not connected there. Extend existing engine/site capabilities modestly, so navigation, availability, direct actions and sync share the applicable declarations. Account reads, mutations and safe full-snapshot sync are different capabilities. Include real content identity (Post versus Gallery/Work), auth/platform requirements and completeness semantics.

A registration-level test must enumerate actual engines and catalog sites, require an explicit supported/unsupported/unverified decision, and verify declared support has an adapter. Testing a second hard-coded list would reproduce the omission. Per-host capability overrides remain necessary; sharing an engine does not prove a site supports its endpoints. Document the onboarding requirement near existing engine guidance, not in a second task registry.

Audit every existing declaration; implement verified missing support or report the concrete unsupported/unverified obstacle in the same issue. Do not guess remote endpoints or weaken session/host restrictions merely to make coverage green. Preserve existing source-specific behavior.

<a id="issue-215"></a>
### #215 — Support nhentai Favorites Sync

Issue: https://github.com/timberpile/Boorusama/issues/215

Reuse `lib/boorus/nhentai/favorites/account.dart`, Gallery mappers/capabilities and authenticated account pagination. The current generic Post-only source is insufficient: use the common native content identity path (the existing Pixiv Work sync is a comparison), not synthetic cover Posts or per-page expansion. Wire confirmed favorite/unfavorite mutations to the assigned group as well as manual fetch.

Capture the exact access/account generation, deduplicate Gallery identities, validate exhaustion, and preserve #204's selection/status fixes. Cover multiple pages, duplicates, empty/expired/error/cancelled runs, whole-Gallery versus Page identity, direct action failures, safe exact reconciliation and no cross-profile writes. Adapter work can precede #209, but do not claim exact-sync acceptance before the shared reconciliation is verified.

<a id="issue-216"></a>
### #216 — Support Rule34Video Favorites Sync

Issue: https://github.com/timberpile/Boorusama/issues/216

Reuse `lib/boorus/rule34video/account/{client_provider,favorites,actions,session}.dart` and the existing account client. The Favorites page's UI fetcher returns empty when explicit content is disallowed: it is not an authoritative sync source. Separate allowed account-membership enumeration from display filtering, without broadening access or revealing forbidden media. If complete enumeration cannot be established, retain local content and report why exact reconciliation is unavailable.

Keep secure session generation, transport cancellation, identity verification and host policy. Test multiple pages, session rotation/recovery/logout, policy-filtered empty UI, true empty account, direct action projection, unsupported platforms and stale target/account completions. Coordinate session edits with #214, but a saved-profile sync should not require the creation-auth refactor.

<a id="issue-210"></a>
### #210 — Add Bookmark Notes

Issue: https://github.com/timberpile/Boorusama/issues/210

Place local annotation data alongside the canonical saved record, not inside refreshable Post or remote Gallery description metadata. Inspect `lib/core/bookmarks/src/types/{bookmark,post_bookmark,content_group_bookmark,legacy_group_bookmark}.dart`, stored codecs, mutation/Undo, `lib/core/backups/sources/` and `lib/core/backups/mitemite/`. Cover every supported saved kind and ID remapping; do not duplicate the note on each group membership.

Use existing Kurumi editing surfaces and short Add Note / Edit Note labels. Expose a subtle presence indicator and a collapsible viewer section bound to the exact saved item/occurrence. For shared/received content, initially expand the included note, but preserve manual collapse through ordinary rebuilds. Do not force a new modal, change remote metadata or steal media gestures. Respect live source changes and unavailable bookmarks.

Manual sharing exports have Include Notes off initially; full backups include them; MiteMite includes them by default. Display incoming shared text in its source-owned context, never overwrite the receiver's personal canonical note because a publisher shares the same remote Post. Reuse mirror ownership/source namespaces. Independent local copy may carry the note under established copy semantics. For conflicting manual imports, preserve local text by default and use explicit existing replacement/review semantics; do not silently concatenate incompatible notes or lose one.

Inspect whether the selected single-item share format can carry a note. Include it only in a compatible/versioned Boorusama payload with the applicable opt-in; raw image files and ordinary URLs cannot be described as retaining it. Receiving/previewing is not automatic import. Avoid coupling delivery to the unapproved #182 media-package design when existing Bookmark sharing suffices.

Tests: edit/clear/cancel, cross-membership visibility, all saved kinds, refreshed snapshots, removal/Undo, last-membership preservation, Unicode/multiline and size validation, backup reopen, Merge/Copy/Replace ID remap, omitted-note field versus explicit clear, MiteMite updates/withdrawal/local-copy conflicts, received viewer auto-expansion and collapse retention. Coordinate released-format changes with #213 and #43; no remote account mutations.

<a id="issue-213"></a>
### #213 — Add Bookmark Group Descriptions

Issue: https://github.com/timberpile/Boorusama/issues/213

Extend `BookmarkGroup` and its actual storage/backup/mirror codecs with optional plain text; absence in old records means no description. Extend `bookmark_group_name_dialog.dart`/group actions to **Edit** name and description. Keep a compact expandable section beneath the group heading, no blank slot for empty text, and no enlarged picker rows. Do not confuse local group description with a native remote Gallery/Pool description.

Retain the field through creation, rename/edit, duplication, move, import/copy/replace, backup and MiteMite publication. Received groups retain publisher authority; local copies can be edited. Description sharing is default, unlike manual personal-note opt-in. Test failed/cancelled edits, old fixtures, empty clearing, hierarchy operations and read-only received groups, narrow screens and text scaling. Serialize common codec changes with #210.

<a id="issue-214"></a>
### #214 — Authenticate Rule34Video During Profile Creation

Issue: https://github.com/timberpile/Boorusama/issues/214

`lib/boorus/rule34video/rule34video_builder.dart` uses `CreateAnonConfigPage` on creation and `Rule34VideoAuthView` on editing. `account/sign_in.dart` uses the edit profile ID; `account/session.dart` requires an eligible saved profile and removes state when eligibility disappears. Simply inserting the edit widget cannot implement the accepted lifecycle.

Create transient draft-owned authentication state, reusing verified login/transport logic without weakening the saved-session eligibility checks. Bind/persist only through successful normal profile Save. Handle the multi-store save boundary so failed profile or secure-store writes are recoverable and do not leave orphan credentials or falsely show a saved authenticated profile. Cancel/disposal/draft changes invalidate pending callbacks; never expose credentials in ordinary draft serialization, logs or exports. Preserve anonymous creation and platform storage guards.

Tests: success Save and cold reopen, anonymous Save, cancel before/after login, login completion after cancellation, double Save, draft identity/URL changes, profile-save and credential-store failures, retry, unrelated existing profiles, unsupported platform explanation, normal subsequent edit/logout. Use fake stores for lifecycle failures and the coordinated disposable Android device only for necessary native acceptance.

<a id="issue-218"></a>
### #218 — Clear Obsolete Topic Follow Feedback

Issue: https://github.com/timberpile/Boorusama/issues/218

`SearchPageScaffold` holds `_topicFeedback` as a persistent string rendered in the result header. `showTopicFollowFlow` converts later refresh failure into a generic snapshot warning. Add operation identity/generation and an explicit feedback lifecycle. Keep save/validation errors near their editor, one-shot post-save warnings transient (or dismissible if inline), and ongoing retry state on the affected Topic. A successful Follow is not rolled back because preview or tracking failed.

Clear on successful relevant retry, committed query/profile/origin change, new operation and disposal; reject late failures even for the same query. Coordinate #206's unsupported-versus-preview distinction. Tests should exercise reverse-order completion, returning from Viewer, multiple created Topics, genuine errors, unsupported tracking with working previews, dismissal and appropriate warning duration. Keep #60 origins and #171 duration policy.

## Existing open issues: dated admission assessment

These 20 issues were open before #206–#218 were created. This is an initial scope/branch assessment, not a claim that every implementation path has been reviewed. The orchestrator must refresh each issue and inspect code before admission. Do not automatically rewrite existing descriptions or discard claims.

| Issue | Assessment and next action |
| --- | --- |
| [#43](https://github.com/timberpile/Boorusama/issues/43) host aliases | High priority, accepted outcome, but `docs/designs/booru-post-database-aliases.md` explicitly requires verification of hosts and review of migration/conflict/remapping rules before user-data changes. Prepare that review first; coordinate notes/sync identities. The old pre-release priority comment does not mean it shipped. |
| [#55](https://github.com/timberpile/Boorusama/issues/55) Undo | Existing `in-progress` claim names `feature/55-undo-reversible-actions`, not present among current remote branches. Inspect local work/ownership before taking over. Broad audit must become scoped reversible cases; never remove destructive confirmations indiscriminately. |
| [#61](https://github.com/timberpile/Boorusama/issues/61) download notifications | Clear candidate: one notification per bulk session, correct cancellation/retry/restart/cache handling. Inspect current service implementation; native Android notification acceptance is required. |
| [#69](https://github.com/timberpile/Boorusama/issues/69) social artist images | Low-priority, adapter feasibility remains partly unverified. Evaluate public end-to-end adapters and fallback separately; do not claim all platforms supported or silently replace its artist-record identity rule with #194's approved narrower heuristic. |
| [#70](https://github.com/timberpile/Boorusama/issues/70) background Topics | Explicit platform scheduling, permission and controls design gate. Research/design first; preserve existing foreground refresh. |
| [#83](https://github.com/timberpile/Boorusama/issues/83) Pixiv search | Detailed fixed query/endpoint/entitlement decisions make this a candidate after current code and live capability verification. Preserve unsupported-combination rejection and Following eligibility; no silent popular-preview fallback. |
| [#100](https://github.com/timberpile/Boorusama/issues/100) artist matching | Inspect existing lookup reuse; establish evidence/confidence and bounded fallback acceptance before broad implementation. Do not guess an identity from one matching image. |
| [#102](https://github.com/timberpile/Boorusama/issues/102) local state filters | Candidate after defining where authoritative state is available. Unknown favorite state is not false. Coordinate count semantics; no unbounded pagination or extra downloaded/seen/hidden scope. |
| [#103](https://github.com/timberpile/Boorusama/issues/103) tag availability | Explicit dependency on the broader Favorite Tags design remains. Do not start a parallel availability model independently. |
| [#105](https://github.com/timberpile/Boorusama/issues/105) corner radii | Owner must approve representative styling examples first. Do not use #207 as permission for an app-wide shape change. |
| [#115](https://github.com/timberpile/Boorusama/issues/115) Search toolbar | Its recorded #114 dependency is stale: #114 is closed and shared toolbar code exists. Verify actual integration, then reconcile that blocker. Coordinate count layout with #207 before overlapping runtime changes; preserve loaded-primary/known-total-secondary, Follow and Share behavior. |
| [#120](https://github.com/timberpile/Boorusama/issues/120) bulk artist matching | #100 remains open, so the dependency is not satisfied. Recheck #118 and #100 integration before admission; do not bypass the artist-verification stage. |
| [#136](https://github.com/timberpile/Boorusama/issues/136) design system | Existing active work and screenshot/owner review remain to reconcile. The proposed baseline is not blanket approval of all runtime visual changes or a new Penpot setup. |
| [#148](https://github.com/timberpile/Boorusama/issues/148) Header scrolling | Explicitly deferred by owner in the issue. This generic backlog request does not lift that specific deferral. Its Bookmark toolbar reuse observation is useful to #207, not authorization for the whole Header rollout. |
| [#177](https://github.com/timberpile/Boorusama/issues/177) bottom navigation | Agreed detailed spec and existing branch: candidate. Reconcile with current navigation/viewer code, then implement the contract rather than old page-specific patches. Require focused layout and relevant device tests. |
| [#182](https://github.com/timberpile/Boorusama/issues/182) single media package | Existing branch contains a draft, not an implementation. Resolve owner-review/format and native association decisions before treating it as ready. .bslink stays a remote reference; received preview is not automatic import. |
| [#183](https://github.com/timberpile/Boorusama/issues/183) text editor | Existing branch contains a draft. Inspect current editor/local-media code for already delivered overlap, reconcile remaining UI decisions, and obtain any still-required draft approval. Do not build a duplicate editor. |
| [#185](https://github.com/timberpile/Boorusama/issues/185) multi-media package | Explicitly deferred until single-file package support is established; #182 is open. Retain the dependency and draft gate. |
| [#194](https://github.com/timberpile/Boorusama/issues/194) Pixiv-source avatars | Clear owner-approved limited first-artist heuristic; candidate. Verify public-first lookup and Referer-based image decoding in the app, safe cache/host limits and authenticated fallback. Do not expand to the broader #69 identity model. |
| [#195](https://github.com/timberpile/Boorusama/issues/195) combined voting | Clear six-state/gesture contract and toolbar-layout migration: candidate. Cover actual supported engines, failures, accessible secondary action, legacy saved layouts and backup round trips. |

## Remote branch assessment

The complete initial branch listing contained 14 branches, including protected `develop` and `master`; no open PRs were returned. Refresh all pages and inspect local-only work before delegation. Prefixes below identify observed commits; resolve and record full current SHAs locally. Ahead/behind values are Git ancestry relative to the runtime baseline, **not proof of missing implementation** after squash merges. No deletion or broad branch replay is authorized.

| Branch | Observed tip; ancestry | Disposition |
| --- | --- | --- |
| `feature/177-bottom-navigation-visibility-layout` | `513e8c3d18f5`; +2/-78 | Only approved design and handoff files. Continue this task branch safely after reconciling its old base. |
| `feature/182-single-local-media-package` | `f430fed0ec38`; +1/-73 | Single draft document; owner/design gate above. |
| `feature/183-image-text-overlay-editor` | `a388b793703a`; +1/-73 | Single draft document; reconcile current functionality and approval. |
| `feature/185-multi-local-media-package` | `346fb7b1d4bd`; +1/-73 | Single deferred draft; wait for #182. |
| `feature/157-native-nhentai-galleries` | `4be7a8613d72`; +83/-127 | Historical large implementation lineage; #157 is closed. Do not restart or merge wholesale. Compare residual patches against current code before proposing cleanup. New #215 starts from current code, not automatically here. |
| `maintenance/content-architecture-design` | `fdb68f657284`; +76/-127 | Historical designs/plans/mockups, not an active queue. Reuse relevant rationale without replaying old instructions. |
| `maintenance/2026-11-11-ticket-triage` | `f9d708614cc3`; +21/-114 | Historical research documents. Reconcile individual ideas with live issues; never resurrect closed/cancelled tasks from the document list. |
| `maintenance/issue-branch-publication` | `fdb89b5c03e4`; +3/-164 | Old workflow documentation changes. Current develop policy takes precedence; no policy migration bundled into feature work. |
| `maintenance/orchestrator-local-validation` | `5b9be5a6c691`; +6/-11 | Validation and pilot documentation only. Respect actual local setup/evidence and outstanding device/cancellation limits; do not rerun or expand environment work merely for this handoff. |
| `maintenance/windows-native-development` | `d2f4fb81525a`; +1/-11 | Separate environment handoff, not a prerequisite or toolchain-change authorization for this batch. |
| `feat/android-maestro-mvp` | `4ae377b842aa`; +1/-169 | Old tooling/scripts and instruction edits; do not integrate over current Android coordination. Evaluate only specific still-relevant needs. |
| `maintenance/topics-bookmarks-engine-research` | initially `d063fac2e9dd` | This documentation/mockup handoff only. It has an older runtime tree; do not use it as the base for all implementation. |
| `develop` / `master` | `69e38996e651` / `4eecac8e65e7` | Protected integration/release lines. No direct writes, cleanup or promotion authorized here. |

## Verification and return to owner

Use focused pure/widget/repository tests for business logic, settings and recovery. Run final Flutter analysis on each Dart candidate. Before any authorized integration, require the complete local regression on the actual final combined candidate with current develop; independent branch passes are not a combined pass. Reuse unchanged-candidate evidence according to repository policy instead of rerunning every suite for document-only edits.

Use coordinated Android/Maestro acceptance only where native authentication, notifications, storage or visual/input behavior actually requires it. Record unrun checks as pending. Do not expose credentials in fixtures, screenshots, issue comments or logs. Review source, preservation and access boundaries before asking for owner acceptance; do not represent self-review as an independent review.

Return concise per-issue results with real issue/branch links, base/head, behavior changed, exact executed checks, remaining gates and required owner decisions. Keep disputed findings and design questions local to their issue. No issue is completed merely because a local branch is committed. Stop before unauthorized publication or integration, and preserve the owner's final review/merge decision.
