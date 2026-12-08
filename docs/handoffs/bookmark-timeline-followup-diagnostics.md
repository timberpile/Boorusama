# Bookmark and Timeline follow-up diagnostics

Date: 2026-12-08. Inspected runtime: `develop@69e38996e651dc4baf4899695c81862a8ad3ab0c`, rechecked unchanged before publication. Documentation branch: `maintenance/topics-bookmarks-engine-research`.

## Authority and evidence

The new request is research and issue drafts. This handoff preserves concrete fixes and a focused performance diagnostic; it does not authorize implementation, new issue publication, PRs, merges, closures or resets. The new drafts remain with the conversation. Follow current AGENTS.md and repository workflows after the owner approves a scoped task. Use its legitimate task branch, not this older documentation branch as a runtime base.

All findings below are source inspection. No Flutter analysis, automated app tests, authenticated site reproduction, performance capture or Android acceptance was run. Recheck current code and local work before applying proposals. Preserve completed #204. #217 has an active local claim on `maintenance/217-favorites-capability-coverage`, session `boorusama-11`; coordinate that owner rather than creating a competing contract. Remote branch absence is not evidence that local work is absent.

## Received Bookmark Seen/Unseen control

**Confirmed mechanism:** `lib/core/bookmarks/src/services/bookmark_seen_projection.dart`, `BookmarkSeenProjection.showFilter()`, exposes the selector for a non-All selection or when `unseenIds` is nonempty and smaller than `targets`. At the default All selection, all-seen, all-unseen and empty populations hide the control. `widgets/bookmark_seen_filter.dart` already implements All / Unseen / Seen; `widgets/bookmark_scroll_view.dart` consumes the visibility result.

**Minimal fix:** Decide availability from a received view's read-state capability, not its current state distribution. Carry that capability through valid empty projections. Retain the current per-membership target projection for filtering; do not introduce a global seen flag or label unknown metadata as seen. Local views without this capability remain unaffected. Opening/filtering never consumes read state.

**Regression cases:** all unseen, all seen, mixed, zero items, empty after filtering, direct/subtree, local groups, loading or lost subscription, updates while a filter is active. The selector and clear action remain reachable; no mark-read side effect.

## Cached GIF with unknown size

**Confirmed two-gate mechanism:**

- `lib/core/posts/listing/src/types/grid_thumbnail_url_generator_default.dart`: `shouldAutoplayGridGif()` requires `post.fileSize > 0`, even with `allowLargeCachedGif`.
- `lib/core/posts/listing/src/widgets/post_grid_item.dart`: the cache-only candidate/probe is entered only for a size above the autoplay limit, excluding unknown sizes.
- `lib/core/posts/listing/src/providers/cached_grid_gif.dart`: `CachedGridGifRequest.originalSize` is nullable; the existing cache validator already validates complete GIF structure and decoding without a known expected byte length.
- `lib/boorus/danbooru/posts/listing/src/grid_thumbnail_url.dart` uses the common eligibility helper.

**Minimal fix:** Probe authorized cached candidates when size is unknown or over threshold. Permit cache-verified playback independently of known-size eligibility, while retaining the existing known-small network policy. Unknown expected length is null, not zero. Recheck all large-only fallback branches. Audit override callers: selecting a candidate URL for a cache probe is not permission to fetch it from the network.

Keep validated bytes for playback, existing access/currentness guards and quality choice; do not create an eviction-to-network race. Preserve autoplay-off and static group-cover behavior. Do not treat unknown size as a small file, issue HEAD/detail requests or weaken completeness validation.

**Regression cases:** unknown+valid cache, unknown+no cache, incomplete/corrupt cache, known small/large, wrong expected size, selected rendition versus a different cached rendition, eviction, account revocation, autoplay off, low quality, passive gallery, shared and Danbooru generators. Assert no network merely to prove cache eligibility.

## Danbooru own Favorites observations

**Confirmed mechanism:** `lib/boorus/danbooru/posts/favorites/src/favorites_page.dart` fetches through the generic Post repository without observing the returned own-list IDs. Generic `transformPosts()` in `posts/post/src/providers.dart` calls `checkFavorites()`. In `lib/core/posts/favorites/src/providers/favorites_notifier.dart`, that method skips IDs already in the state map, including false. A previously observed negative therefore survives loading the Post in own Favorites.

**Minimal fix:** Reuse the existing `FavoritesNotifier.beginRead()` and `observeOwnFavorites()` path. Capture the read before dispatch, then observe returned IDs only after validating current access, cancellation and the actual account owning the list. Reuse its lifetime/read-sequence/mutation-revision protection; do not mutate the map directly or mint a new read token after the response arrives.

Do not seed the current account from another user's list or arbitrary favorite Search. Partial/empty pages supply no negative evidence for absent IDs. Keep unknown/failure distinct and preserve Danbooru vote coupling for actual mutations. Bookmark, Viewer and selection consumers should observe the same state.

**Regression cases:** cached false to own-list true; other user/profile; same ID on another site/account; read starts then successful local unfavorite then late response; out-of-order reads; cancellation; partial/empty response; failure remains unknown; consumer icon/action updates.

## Danbooru startup: isolate the critical path

**Supported candidate, not measured cause:** `posts/post/src/providers.dart` awaits `danbooruCurrentUserProvider(config.auth).future` in `transformPosts()` before publishing already fetched Posts. `lib/boorus/danbooru/users/user/src/providers/providers.dart` fetches user-self data even with a cached user ID. Optional favorite/vote enrichment is launched unawaited only after that wait. This can delay page publication; it does not prove why the UI is unresponsive or establish elapsed seconds.

**Proposed first correction:** Separate required admission/filtering from optional account enrichment. Publish usable admitted Posts without waiting for unrelated profile enrichment. Schedule the latter through existing bounded request coordination, with captured auth/query/lifetime, cancellation and safe observation generations. Handle failures; do not read disposed providers or update a newer actor. Preserve all policy-critical access, app-lock and blacklist barriers.

Test with a controllable pending account future: the admitted page should finish independently, while subsequent enrichment updates only its still-current owner. Keep configured 100 posts/page; lowering it silently is not the requested fix.

**Measure before broader changes:** production bootstrap stages; first interaction; request dispatch/response; page publication; first visible media; build/raster/CPU spans. Compare cold/warm runs with identical settings, network and representative library sizes in profile/release builds. Inspect eager Bookmark membership/index work, projection and thumbnail decoding only where traces point. `bookmark_button_state_provider.dart` watches the library, whose `bookmark_provider.dart` loads the service snapshot; that is a measurement target, not proof it blocks bootstrap. `ProductionBoorusamaBootstrap` supplies factories and contains other serial awaits.

A separate cache redesign is not prerequisite. Post payloads already occupy a distinct durable `favorites` box. Never move the only saved/offline/unaddressable record into an evictable cache merely to hide startup cost. Any storage change requires published-writer, upgrade/import/reopen and recovery evidence.

## Native Selection Manager Favorites

**Confirmed gaps:**

- `lib/boorus/pixiv/works/work_presentation.dart`: `buildSelectionActions()` returns the local Work Bookmark button only.
- `lib/boorus/nhentai/galleries/capability.dart`: selection actions expose local Bookmark membership only; the Favorites grid's #204-specific override still calls this implementation.
- `lib/boorus/rule34video/rule34video_repository.dart`: generic login details have null login/API key and no generic Favorite repository. `lib/core/posts/listing/src/widgets/post_actions.dart` gates actions on generic login/capability checks, unlike Rule34Video's actual secure session services.

**Direction:** Connect existing engine account commands to typed selection targets through the #217 capability boundary. Use Pixiv Work IDs, nhentai Gallery IDs and Rule34Video video IDs, not synthetic Post conversions. Coalesce multiple pages of one favorite target. Preserve Pixiv privacy and explicit intent for mixed/unknown state. Own Favorites offers verified removal. Use bounded jobs, confirmed-result state updates, cancellation/partial failure and retry only for unfinished intents. Preserve local Bookmark actions from #204.

Client tests or registry declarations alone are insufficient. Add rendered consumer tests that fail when the action is omitted, for single/multiple selection on native and ordinary grids, including relevant Browse/Bookmark entry points. Cover account expiry/revocation, stale responses, privacy, deduplication and list/state refresh. #215/#216 sync adapters do not complete Selection Manager.

## Preserve Bulk Lookup input membership

**Confirmed path:** `lib/core/posts/cross_profile_lookup/bulk_lookup_controller.dart` initially saves sources to `run.unprocessed`. `_save()` distributes results and removes processed input membership through `ProcessedLookupBookmarks`; `temporarySourceIds` participates in cleanup. It does not create a durable Originals group.

**Concrete addition:** Add a localized Originals group to `_LookupRun` and the initial transactional hierarchy write. Assign the same canonical source records to Originals and Unprocessed. Keep Originals membership untouched by classification, retries, cancellation and cleanup. Validate its identity/parent with other owned destinations; do not resurrect a user-deleted destination. Retained Originals membership must protect records from orphan cleanup without disabling cleanup globally.

This freezes the job's input membership, not a deep historical copy of all shared Post metadata. Do not create duplicate canonical records, a new immutable-group type or custom ordering schema. Later deliberate user edits remain possible.

**Regression cases:** all/no/partial matches; failed/unprocessed items; cancel before/after initial commit; existing/new/duplicate inputs; notes and outside memberships; temporary cleanup; initial-write rollback; destination changed/deleted; repeated Save/retry.

## Verification and delegation boundaries

After scoped approval, add focused pure/widget regressions and run final Flutter analysis for Dart changes. Measure performance separately from correctness. Use relevant native/Android acceptance where necessary, and the complete local regression on the final combined candidate before authorized integration. Report exact commands, commits, outcomes and remaining gates; no test result is implied by this handoff.

Keep collision groups coordinated: Danbooru own-list observation and startup enrichment touch the same source boundary; native selection work shares #217 account contracts; Bookmark mutation work must preserve #209/#210/#213 changes. Preserve unrelated work and existing claims.

The follow-up drafts also propose reconciling #115's obsolete one-line count wording with approved #207. Do not reinterpret older handoff layout gates as overriding that newer issue decision. No code push, PR, merge, issue closure or data reset is authorized by publishing this document.
