# Rule34Video branch review and handoff

## Creator profile layout · 2026-12-02

The profile starts with the avatar, name, and subscriber count. **Follow** and
**Subscribe** sit below that identity. The biography stays readable and
**About** expands the profile facts. The Videos tab shows the available total.
Grid actions sit next to the tabs. On phones the tabs stay visible during
scrolling and the app bar displays the name once the profile name scrolls out.
On wide screens the profile sits beside the active collection.

The Flutter route test uses synthetic profile, listing, and account data. It
exercises the profile disclosure, pinned tabs, scrolled title, tab switching
with a pending subscription, and the change between phone and wide layouts.
The `artist-profile-ui/` folder under `.worktrees/_artifacts/167-rule34video/`
contains renders at 390 × 844, 320 × 568 at double text scale, and 932 × 430.
The video grid uses the app's listing settings. Android device verification
remains open for this layout change.

## Subscriptions follow-up · 2026-12-02

The subscription search bar uses the Browse suggestion picker for Tags,
Characters, Categories, and Artists. The same groups have separate rows in
Search Options. Tags and Characters share the site's `tag_ids` match setting.
A duration filter hides the result count in both the timeline and Search
Options. The sort menu uses a distinct icon for each option.

The first page automatically retries an eligible temporary error once. It
honors an origin cooldown of up to five seconds and cancels that wait if the
reader changes. When the first page redirects to the homepage or lacks an
account header, the client can verify the account at the fixed endpoint and
replay the protected read once. Confirmed expiry uses the existing renewal flow.

The route test verified automatic recovery from an initial HTTP 429 with a
three-second cooldown and exercised all four suggestion groups in the search
bar. The production session flow renewed deliberately stale cookies and loaded
Subscriptions with the authorized test account. The initial error reported on
the user's phone did not reproduce on that account. The
`subscriptions-search-` logs and rendered search options, suggestions, duration
filter, and sort menu are in `.worktrees/_artifacts/167-rule34video/`.

## Subscriptions startup and search options · 2026-12-02

The Subscriptions grid waits for foreground destination activity before starting
its first read. Automatic continuation waits for that read to finish. A sidebar
revisit refreshes the current query with the existing items visible. Closing an
overlay or returning from a covered route preserves the timeline. Session
renewal stays in the account read flow. An initial 502, 503, or 504 gets one
additional paced attempt. A failed refresh displays a retry action alongside
any retained results.

The shared timeline toolbar shows one total. The Browse-style Search Options
panel opens focused Type, Tags and Characters, Categories, and Artists pickers.
The panel keeps changes in a draft and only commits on Apply. Its preview can
supply the first page when it matches the applied query.

The direct Flutter capture uses the production shell and UI with synthetic
posts and account responses. The capture set uses dark theme at 390 × 844
logical pixels and 1× text. The narrow picker capture uses 320 × 568 at 2× text
with simulated keyboard insets. Run the route test with
`--dart-define=SUBSCRIPTIONS_SCREENSHOTS=<output-directory>` to regenerate the
screens. Use the `subscriptions-polish-` logs and capture folder in
`.worktrees/_artifacts/167-rule34video/`. The sidebar fixture exercised initial
HTTP 503 recovery, a refresh with retained items, a covered-route return,
account renewal, filter previews, and a terminal error. The final scoped
regression run passed 1,571 tests and Flutter analysis reported no findings.
Live account verification ran separately through the production HTTP and
session providers.

## Account pages and session status · 2026-12-02

Subscriptions and My Playlists can redirect an expired session to the homepage.
The account client checks the session at a fixed endpoint and retries the
original read once after successful renewal. My Playlists opens the numeric
owned playlist URL and reads its private video rows, including empty playlists.
The Authentication tab verifies a saved session when opened and offers
**Sign in again** through the existing saved-credential flow.

A live test through the production account client and session providers loaded
My Playlists and an owned playlist's videos, detected deliberately stale test
cookies, renewed the session automatically and loaded Subscriptions, and
verified manual renewal. Owned playlist continuation was exercised with a
fixture. The live test playlist fit on one page.

The final candidate passed 103 application tests and 428 Booru client tests.
Flutter analysis reported no findings.

The debug APK matched the installed APK on `emulator-5554`. Maestro opened the
Rule34Video profile, where Authentication displayed **Not signed in** and
**Sign in**. This emulator profile had no saved sign-in. The authenticated
Android walkthrough remains pending.

Verification logs and the Android build checksum use the `account-pages-fix-`
prefix in `.worktrees/_artifacts/167-rule34video/`.

## Subscriptions, playlists, and member pages · 2026-12-01

The Rule34Video sidebar has a searchable Subscriptions timeline and read-only My Playlists. Title and entity filters apply across the feed. Sort and duration follow the site's per-page behavior. Member pages expose Videos, Favorites, and Playlists, with separate Following Topics and website subscription controls. The uploader avatar and name in About open the member page.

Live HTTP checks confirmed search totals and continuation on Subscriptions and distinct second pages for a member's Videos and Favorites. An authenticated subscription change returned HTTP 200 and changed the server state. The reverse action restored the initial state, and the temporary test session was signed out.

The focused checks passed 105 application tests and 48 client tests. Flutter analysis reported zero findings. A headless test used the production sidebar and member routes with fixture responses. It exercised title search, local sort, reuse of the filter preview, member tabs, the optimistic Subscribe control, and public and private playlist grids. The probe and logs use the `collections-` prefix in `.worktrees/_artifacts/167-rule34video/`.

The complete regression gate passed 8,823 application tests and 1,953 package tests, with two skips in each group. The pull-request policy checks, Android release-script checks, and 149 Python tooling tests passed. See `collections-regression.log` and `collections-analysis.log`.

The dev APK matched the installed APK on `emulator-5554` and rendered Browse. Maestro timed out on both screen inspections. The on-device feature walkthrough, playlist playback, and visual comparison with Danbooru remain pending. The previous foreground app was restored and the emulator lease was released.

## Repair follow-up · 2026-12-01

The repair addresses findings 1–13 from `faa879c2c9`.

- **Playback and access (1–4).** The selected video keeps its stream through a parent rebuild. Related and creator routes preserve the source binding for each child. Denial clears posters and Comments, cancels in-flight reads, and rejects late responses.
- **Account actions (5, 13).** A failed preflight releases the busy state and rolls back the projected action. A submitted write with an uncertain result gets a read-back. Both toolbars and their overflow actions disable voting after a completed read reports it unavailable.
- **Following (6–9, 11).** Initial fills follow advancing short pages. Feed edits and bulk Follow preserve literal query identity. An unchanged source refresh updates overlaps without evicting newer rows from another source. History honors the raw listing's continuation and retains site order for undated results, including during retry and local filtering.
- **Creator lists and Info (10, 12).** A profile rename keeps the captured authorization valid. Info prefers the resolved title and renders available metadata independently.

Host regressions exercise the loopback range stream, bound child authorization, phone and wide Comments layouts, account reads and writes with fixture responses, and feed refresh and history. Android playback and signed-in UI behavior, along with live account mutations, remain pending on the repaired candidate.

The full regression gate passed 8,818 application tests with two skips, 1,947 package tests with two skips, and 149 Python tests. The pull-request policy and Android release-script checks passed. Full Flutter analysis reported zero findings. Local logs are `repair-167-final-regression.log` and `repair-167-final-analysis.log`.

## Review recorded in `faa879c2c9` · 2026-12-01

**Hold integration.** I found 13 open defects at `ea1adb8dc14b73995d558a676d9bb0db72512419`. A routine rebuild can interrupt the selected video. Opening Related or creator results can lose a bound viewer’s blacklist checks. A stricter policy can leave the poster or Comments visible, and Comments can still request data. Address these four P1 findings first. Fourteen offline checks reproduce the current behavior. Each numbered finding below includes the repair and a regression check.

**Reviewed range.** `feature/167-rule34video` against its merge base with local `develop`, `66ed43cab3ae3328dc02e59e7c2ed1b5e9df11e4`. The diff spans 175 files, including the website client, Android credential storage, engine registration, search, viewer, account actions, downloads, bookmark transfer and Following. Six implementation commits landed after the November 30 review. The handoff records owner approval for scheduled listing and preview reads, opt-in saved sign-in, Favorites and voting. The original issue describes the public read-only engine. [Issue #167](https://github.com/timberpile/Boorusama/issues/167) · [Recorded scope decision](#scope-confirmed-for-the-follow-up)

### P1 · Playback and content restrictions

1. **A rebuild can revoke playback for the video that is still selected.** The media widget keeps its controller and owner but creates a new Dart record in the post-frame callback. The loader captured by the existing player compares the record by identity. In the widget check, one successful detail fetch selected a playable variant. Rebuilding the same post then made its original loader throw `Video access revoked`. The guarded stream consults the same predicate on subsequent reads.

    **Fix and verify.** Retain the session token across same-owner updates, or compare the controller and owner directly. Verify a parent rebuild, a range read or seek, and a real swipe or policy change that must still cancel the old stream. [Session replacement](../../lib/boorus/rule34video/viewer/widgets.dart#L172) · [Loader guard](../../lib/boorus/rule34video/viewer/widgets.dart#L281) · [Stream reads](../../lib/core/videos/cache/guarded_video_stream_io.dart#L172)

2. **Opening another video from a bound viewer drops the source binding.** Tapping a Related card in a source-bound viewer produced a route with the profile and posts but no bound entries. Artist and Uploader cards and the full grids use the same opener. Listing cards have no detail tags. The child viewer skips its enriched visibility check without the captured binding, so a detail-only blacklist can be missed.

    **Fix and verify.** Carry the originating source through the strips and list routes and construct bound entries for each child post. Test a denied child, an allowed sibling and source revocation while the child resolves. [Card navigation](../../lib/boorus/rule34video/viewer/related.dart#L194) · [Route helper](../../lib/core/posts/details/src/routes/route_utils.dart#L22) · [Destination scope](../../lib/core/posts/details/src/widgets/post_page_presentation_scope.dart#L86) · [Detail authorization](../../lib/boorus/rule34video/viewer/providers.dart#L486)

3. **An open Browse viewer keeps its explicit poster after Hide explicit.** With an unbound video open, changing the profile to Hide explicit canceled the detail read and cleared the variant, but the supplied poster widget remained mounted. The profile listener publishes ordinary idle state, which selects the poster fallback.

    **Fix and verify.** Publish a blocked state whenever the profile denies this engine’s explicit rating, including on initial mount. Gate all poster fallbacks on that state. Test an already-visible poster and a pending detail read, a return to an allowed rating, and ordinary Browse reveal behavior. [Policy change](../../lib/boorus/rule34video/viewer/providers.dart#L264) · [Poster fallback](../../lib/boorus/rule34video/viewer/widgets.dart#L226) · [Shared media entry](../../lib/core/posts/details/src/widgets/post_media.dart#L121)

4. **Open Comments outlives the source policy that admitted the video.** Two route checks reproduced this. Embedded comment text remained visible after Hide explicit. In a separate check, adding a matching blacklist tag invalidated the bound access key, but the text remained and the Comments repository issued a fresh detail request. The new route carries the embedded batch and profile. Its repository checks route activity and profile membership without checking the post’s enriched visibility.

    **Fix and verify.** Pass the access binding and the relevant post facts into the route. On denial, clear the rendered rows, cancel pending reads, and reject seeds, refreshes, continuations and late results. Exercise both the phone route and wide side sheet. [Capture](../../lib/core/routers/utils.dart#L78) · [Comments route scope](../../lib/core/comments/src/route_utils.dart#L17) · [Page and request guards](../../lib/boorus/rule34video/viewer/comments.dart#L73)

### P2 · Account, Following and creator lists

5. **Favorite can stay busy and show the wrong state after two expiries.** The first preflight expired, same-account recovery succeeded, and the retried preflight expired too. The fixture counted zero mutation submissions. The action stayed busy and projected Favorite over a confirmed non-favorite. Refresh left it busy and the next write was ignored. The terminal expiry path returns before settling the action.

    **Fix and verify.** Settle the relevant action on every current-route exit. Roll back a known pre-submission failure. If a submission could have reached the server, reconcile by reading its state. Test Favorite and Vote independently, including expiry before and after submission. [Retry and terminal return](../../lib/boorus/rule34video/account/actions.dart#L395) · [State settlement](../../lib/boorus/rule34video/account/actions.dart#L346)

6. **Valid short pages can prevent a new feed from initializing.** A 48-post cap with six advancing pages of eight posts failed after page five. The scanner derives its request budget from an assumed 24 usable posts per page, then returns a pagination error while the validated continuation is still present. A retry restarts at page one.

    **Fix and verify.** Follow advancing pages until the cap or end. If quota requires splitting the work, retain a resumable partial fill. Keep the bounded ordinary unread scan and duplicate-page protection. Test six short pages, repeated IDs, cancellation and retry. [Page budget](../../lib/core/search/following_topics/src/refresh/chronological_search_scanner.dart#L59) · [Incomplete-fill error](../../lib/core/search/following_topics/src/refresh/chronological_search_scanner.dart#L92)

7. **Feed editing and bulk Follow collapse distinct literal searches.** The engine distinguishes `two  words` from `two words`. Saving a feed with both produced one source storing the single-space form. Parsing the same pair for bulk Follow discarded the second line.

    **Fix and verify.** Use the existing Rule34Video query comparison when deduplicating, looking up and removing source queries. Preserve the entered literal in storage and use the existing normalization for engines that treat whitespace as interchangeable. Test bulk addition, feed save/reopen, and removal of just one of the two sources. [Engine comparison](../../lib/boorus/rule34video/search/query.dart#L26) · [Bulk parsing](../../lib/core/search/following_topics/src/providers/following_topics_notifier.dart#L2088) · [Feed source lookup](../../lib/core/search/following_topics/src/data/hive/following_topic_repository_hive.dart#L613)

8. **Refreshing an unchanged source evicts a different source’s newer post.** With retention two, source A supplied `[3, 2]` and source B then supplied `[1]`. The cache correctly held `[1, 3]`. Checking unchanged A moved its entire result window to the front, leaving `[3, 2]`.

    **Fix and verify.** Use the source checkpoint to distinguish new results from overlap. Refresh metadata and memberships in place for known results, and promote only newly discovered posts. Test unchanged A, a genuinely new A prefix, shared posts, and both refresh orders across reopen. [Ordered merge and trim](../../lib/core/search/following_topics/src/types/topic_feed.dart#L234) · [Snapshot commit](../../lib/core/search/following_topics/src/data/hive/following_topic_repository_hive.dart#L1779)

9. **Continue in a feed rejects valid Rule34Video history.** A cached post displayed on page one. The next request returned the cached post and one older video. The history session discarded both and marked the source unavailable because listing posts have no upload timestamp. Its end policy also lacks this engine’s validated continuation contract.

    **Fix and verify.** Use site order and identity overlap for this source, including recovery and cross-source ordering. Confirm exhaustion from a successful raw listing’s terminal continuation. Test cached overlap, a terminal page, a failed request followed by retry, and coexistence with dated sources. [History fetch](../../lib/core/search/following_topics/src/pages/topic_feeds_page.dart#L1252) · [Date requirement](../../lib/core/search/following_topics/src/services/feed_history_session.dart#L149) · [End policy](../../lib/core/search/following_topics/src/services/feed_history_end_policy.dart#L12)

10. **Renaming a profile can leave a newly opened creator list blank.** After a name-only edit, the access provider correctly retained the same authorization key and the previous config snapshot. Opening Uploader Uploads with the renamed profile displayed its title, issued zero listing requests, and offered no Load More. Both list and preview compare the complete profile object.

    **Fix and verify.** Check the captured access key, live profile identity, auth and current rating eligibility. Verify a name-only edit still loads the list and an actual policy change cancels it. [List admission](../../lib/boorus/rule34video/viewer/related.dart#L307) · [List rendering](../../lib/boorus/rule34video/viewer/related.dart#L354) · [Creator preview](../../lib/boorus/rule34video/viewer/related.dart#L504) · [Access-context reuse](../../lib/core/content/content_access_provider.dart#L151)

### P3 · Feed display, metadata and toolbar feedback

11. **Filtering a cached feed changes its Newest order.** Two undated videos displayed as `[7, 12]`. Selecting their common source host retained both but reversed them to `[12, 7]`. The active filter sorts missing dates by numeric ID.

    **Fix and verify.** Preserve the stored relative order when filtering by host or tag under Newest. Use the stored position to order undated rows consistently for Oldest and score ties. Test setting and clearing the filter and retain the existing date ordering for dated sources. [Filter projection](../../lib/core/search/following_topics/src/types/cached_topic_feed_filter.dart#L49) · [ID tie-break](../../lib/core/search/following_topics/src/types/cached_topic_feed_filter.dart#L89)

12. **An empty listing title suppresses a valid detail title and its metadata.** Missing listing titles are accepted by the parser. In the widget check, the resolved detail had a title and upload date, yet neither appeared. The Info section reads only the listing title and returns early.

    **Fix and verify.** Prefer the nonempty detail title with the listing title as fallback, and render available artist/date metadata independently. Test an empty listing title, a renamed title, and an unavailable detail. [Listing fallback](../../packages/booru_clients/lib/src/rule34video/parsers.dart#L133) · [Info section](../../lib/boorus/rule34video/viewer/details.dart#L120)

13. **Both toolbars keep Like enabled after the website marks voting unavailable.** A completed account read returned disabled vote controls for the selected video. Both Like buttons still accepted taps. Tapping one triggered a second detail read and ended with unavailable feedback. The parser maps disabled or indeterminate controls to null, which the UI presents as a neutral, actionable vote.

    **Fix and verify.** Distinguish the initial state, a failed read, a completed response with unavailable controls, and a valid neutral vote. Show controls immediately for an eligible account, then disable or hide the unavailable action after a conclusive response. Verify both toolbars and their overflow menus with voting explicitly disabled, an existing vote, and a transient read failure. [Website state](../../packages/booru_clients/lib/src/rule34video/account_markup.dart#L155) · [Vote default](../../lib/boorus/rule34video/account/toolbar.dart#L89) · [Button eligibility](../../lib/boorus/rule34video/account/toolbar.dart#L642)

### Disposition of the November 30 findings

The numbers in the left column refer to the November 30 review at `363eaf3111`. Its release questions were settled in the recorded scope decision. The current open work is numbered above.

| Original | What changed at the reviewed tip |
| --- | --- |
| 1 · Wrong account after relogin | The browser replacement flow was removed. Account features require matching saved credentials and session identity. |
| 2 · Abandoned sign-out | The profile controller invalidates recovery and clears local state before remote logout. |
| 3 · Blacklisted detail playback | Direct bound playback checks enriched facts and observes revocation. Current findings 2 and 4 cover child routes. |
| 4 · Stale Following posters | Topic and folder previews check the live rating policy, and refresh revalidates the profile. Current finding 3 concerns an open Browse viewer. |
| 5 · Blacklist chip mismatch | Grouped chips provide a matchable normalized label, and the Rule34Video matcher normalizes post tags and supported stored forms. |
| 6 · Favorites recovery unreachable | Saved credential identity makes Favorites eligible and the unavailable screen offers a user-initiated retry. |
| 7 · Feed order | A single-source merge preserves site order. Findings 8 and 11 cover multi-source eviction and local filtering. |
| 8 · First-page-only feed fill | Initialization continues across overlap. Finding 6 covers the short-page limit. |
| 9 · Import rollback loses checkpoint | The private recovery codec round-trips the optional ordered window. Existing tests reopen the Hive journal and decode legacy snapshots. |
| 10 · Tracking query differs from Search | Tracking preserves literal spans and foreground refresh resolves named filters to stable IDs. Finding 7 covers bulk and feed entry. |
| 11 · Invalid guided filters | The guided duration and date editors use the engine’s validation. |
| 12 · Stale Comments on refresh | Each route repository consumes its embedded first batch once. Finding 4 covers authorization after opening the route. |
| 13 · Unreachable empty-page continuation | Comments and Related retain valid forward continuations and stop repeated cursors. |
| 14 · Allowed filter edit strands player | Mounted media reacquires its owner after an allowed edit. Finding 1 concerns a rebuild with the same owner. |
| 15 · Misleading suggestion empty state | The panel and repository share the eligibility predicate. |
| 16 · Malformed Favorites duration | Favorites uses the shared member-card parser with bounded, nullable duration handling. |

### Verification and handoff

- **Full regression and analysis.** On the reviewed runtime tip, `./scripts/run_regression_tests.sh` exited 0. The application passed 8,801 tests with two skipped. The 13 package suites passed 1,947 tests with two skipped. All 149 Python tests and the pull-request policy and Android release-script checks passed. `fvm flutter analyze --no-pub` reported zero findings. The local logs are `review-ea1adb8dc1-full.log` and `review-ea1adb8dc1-analysis.log`.
- **Offline reproductions.** Fourteen checks across three local fixture files passed by asserting the defects above. They cover widget navigation, provider transitions, mock transport, and feed storage/ordering. The Related test captured the actual route arguments. The consequences for the other card openers follow from their shared implementation. The poster check inspected the mounted widget. The playback check invoked the original loader. Neither measures pixels or decoded frames.
- **Reproduction artifacts.** From the feature worktree, the local evidence directory is `../_artifacts/167-rule34video/`. Copy `review_ea1_viewer_test.dart`, `review_ea1_account_test.dart` and `review_ea1_feed_test.dart` from it to `.dart_tool/` and run the command below. The corresponding log is `review-ea1adb8dc1-probes-complete.log`. For implementation regressions, assert the corrected outcomes described in findings 1–13.
- **Device and live-service coverage.** This review used host fixtures. Earlier Android evidence includes signed-out playback, swipe geometry, uploader pagination and three adjacent-metadata samples after at least five seconds of dwell. Earlier live host checks cover sign-in, Favorites reads and a Favorite/Unfavorite round trip with temporary stores. The latest recorded signed-in Android replay lost foreground. Current-tip Android playback after a rebuild, signed-in swiping, immediate-swipe latency and live voting remain unverified. After repairs, exercise the selected video through rebuild and seek, navigation from a bound post, and policy changes with the viewer and Comments open. Rerun the full gate on the resulting integration candidate.

```sh
fvm flutter test --no-pub --concurrency=1 \
  .dart_tool/review_ea1_viewer_test.dart \
  .dart_tool/review_ea1_account_test.dart \
  .dart_tool/review_ea1_feed_test.dart
```

## November 30 review and implementation history

The following sections preserve the original findings, the subsequent fixes, and the evidence collected at each revision.

**Original review recommendation: hold integration.** The most consequential findings were a saved login that can restore the wrong account, a sign-out that can be abandoned by navigation, and content restrictions that stop being enforced when details or cached previews are displayed. The branch also enables scheduled website reads that need a decision against the site's published terms.

Reviewed on 2026-11-30. The original runtime candidate was `feature/167-rule34video` at `363eaf31115d8532e9a0d921bf69b682746d6135`, five commits above local `develop` at `66ed43cab3ae3328dc02e59e7c2ed1b5e9df11e4`. This review covers the engine, client, Android account integration, and affected shared search, viewer, download and Following paths. The review adds documentation only.

### Release scope at the original review

- **Website access.** Item 9 prohibits automated retrieval or indexing and names a public-search-engine exception. The transport explicitly permits non-bulk automatic listing reads. Opening a Following Topic can also start a preload to establish a baseline. Record the site's permission and the operations it covers before shipping those paths. Pending that decision, disable scheduled listing reads and automatic preview baselines for this engine at the capability and transport layers. Decide which user-initiated HTML operations are covered as well. Verify scheduling a refresh and painting a card generate zero unauthorized requests. [Site terms](https://rule34video.com/terms/) · [Transport](../../lib/boorus/rule34video/client_provider.dart#L193) · [Baseline preload](../../lib/core/search/following_topics/src/providers/untracked_topic_preview_provider.dart#L86) · [Current transport test](../../test/boorus/rule34video/public_transport_test.dart#L71)
- **Account writes.** The issue specifies a read-only engine. The implementation and earlier acceptance work include optional saved credentials, Favorite/Unfavorite and Like/Dislike. Record the agreed account scope and its acceptance criteria, or split the write controls into separately approved work. This decision determines which account checks below are release gates. [Issue #167](https://github.com/timberpile/Boorusama/issues/167) · [Viewer account actions](../../lib/boorus/rule34video/account/actions.dart)

#### Scope confirmed for the follow-up

On 2026-11-30 the owner confirmed that the site operator's authorization covers
both unattended scheduled Following Topics checks and the reads that populate
Topic previews as their cards appear. These paths use the existing per-origin
quota and public listing transport. The approved account features are opt-in
automatic sign-in on demand, Favorites reads, Favorite and Unfavorite, and
Like and Dislike. The UI shows a read-only indicator after a recorded vote.

#### Follow-up implementation

The viewer prepares adjacent details as the next page enters the viewport and
shares the media fit used by the common Details transition. It keeps a stable
toolbar while it checks account actions and omits actions the account cannot
use. Favorite and vote requests maintain independent optimistic state.
File Details uses the shared uploader row, and Uploader Posts is a separately
configurable section.

Public and account responses are checked against the active profile and its
content policy. Sign-out removes local credentials and session before website
logout. Recovery coalesces concurrent attempts and retries an account write
only when expiry was detected before submission. An uncertain write is
reconciled by reading current state.

Following preserves the site's result order for undated videos, fills new feeds
to their configured cap or the end of the listing, and evaluates cached
previews against the current rating policy. Foreground refresh can resolve
named search filters into stable IDs. The private interrupted-import snapshot
now stores the optional ordered checkpoint. The published
v4.6.1-timberpile.4 writer omitted that field and its snapshots still decode.
[Published release](https://github.com/timberpile/Boorusama/releases/tag/v4.6.1-timberpile.4)

#### Follow-up verification

- The final regression gate passed 8,793 application tests and 1,947 package
  tests, with two skipped in each group. All 149 Python tests, pull request
  policy checks, and Android release-script checks passed.
- The focused shared viewer, Danbooru Follow, and rollback rechecks passed 208
  tests. The rollback test reopens a real Hive store with a retained journal,
  runs startup recovery, reopens the store again, and checks the restored
  ordered window. A legacy snapshot, an empty window, and invalid IDs are
  covered separately. Final Flutter analysis reported no findings.
- Android layout and navigation smoke used the locally built APK at SHA-256
  `7a045cad5a4ce16e550fb01edd4263be9007b0f821c0569e0f93c386a6d1033e`.
  The installed copy on emulator-5554 matched. File Details showed the shared
  Uploader row and the independent Uploader Uploads section appeared in
  Customize UI. The section opened a populated uploads list. Returning
  retained the open File Details section and offset. A horizontal swipe showed
  the next post and its metadata. Related titles appeared below the thumbnails.
- After the last player geometry fix, the rebuilt and installed APK both
  matched SHA-256
  `a431afddb863175061c400926c109d7f7f4a62ee2fdc419be33884b2a6414478`.
  A signed-out live post showed the title, artist and upload age together and
  omitted Favorite and vote controls. Live playback advanced to 0:02. Matching
  that paused frame before and after swiping into Details measured scale 1.00
  and 550 pixels of upward movement on the 720-by-1600 emulator.
- A live probe using the app's account transport verified sign-in, two
  Favorites pages, and per-post account state. It favorited and unfavorited
  a test post and confirmed the initial state was restored. Tests with
  controlled responses exercised expiry recovery, optimistic writes, vote
  state, and explicit rejection. The Android smoke covered signed-out
  controls. Live voting and adjacent-load timing on Android remain
  unmeasured.
- The focused Rule34Video client suite passed 42 tests. The final player and
  viewer recheck passed 46 tests. The native-geometry regression reproduced
  a 2:1 provisional fit when the decoded frame was 1:2 and then passed with
  the native fit applied on the first frame.

### Viewer and creator follow-up

The viewer now starts one speculative metadata read when a post settles. It
follows the most recent swipe direction, promotes an incoming read on
selection, and retains metadata without starting a second player. The
canonical detail transport shares the existing origin quota. Artist, Uploader,
and Related Videos share the two-card strip. Artist and uploader pages retain
their previews across coverage and load more results near the end of the list.

Account recovery now belongs to the viewer and profile. Previously, a
toolbar could cancel the first caller and make a caller that shared its
recovery lose the result. A canceled recovery could also clear the prior
session. The regression fixtures cover both failures and verify that the
selected post gets its account state after a swipe and dialog. Authentication
offers retry when configured sign-in fails.

The focused suite passed 70 tests. The final regression run passed 8,798 app
tests, 1,947 package tests, and 149 Python tests, with four Flutter tests
skipped. Whole-app Flutter analysis reported no findings. A live probe used
the app's sign-in and account transport with
test-only session and credential stores. Saved automatic sign-in restored the
same verified account, Favorites and its continuation loaded, and the post
returned both Favorite and vote state. The Favorite round trip restored the
original state. Vote mutations were exercised with fixtures. The signed-in
toolbar was covered with widget fixtures. The Android profile was signed out.

The first profiled APK matched the installed emulator copy at SHA-256
`0801cd5ae09d50684a6ed6223428359d816c23d1d756acc0c1f0bb1ebd4eb8f1`.
Three successful Details swipes had adjacent metadata ready before the
gesture and visible when checked after settling. Device samples followed a
dwell of at least five seconds. They sampled application state rather than
individual render frames. Android showed separate Artist and Uploader
headings with the shared Danbooru layout and a signed-out toolbar. Both
preview strips started 24 pixels in from the left on the 720-pixel viewport
and ended 24 pixels in from the right, with a 16-pixel gap between their cards.

That build also exposed repeated paging while the uploader list was idle.
The correction limits the initial fill and lets subsequent automatic loads
follow new scroll progress. The focused regression checks that Retry uses the
same cursor, that an idle scrollable list makes no extra request, and that
a scroll toward the end fetches the next page automatically.

The corrected APK matched the installed emulator copy at SHA-256
`18a518d12279dffcb5ea1f0ff712def3b8fd25bc6db4c8f5e8f3fbc75d55b502`.
The live uploader list showed 16 results when opened and after five seconds
idle. One swipe loaded 32 results without a button press. The list stayed at 32
while idle at the new scroll position.

### Credential sign-in and responsive viewer actions

Rule34Video account access requires a saved, verified credential pair.
Matching stored sessions reopen with the existing encrypted storage. A
browser-only session remains signed out in the app until credential sign-in.
Favorites and the toolbar use the saved account identity for eligibility.

Both viewer toolbars render account controls from that local eligibility.
Requests remain attached to their original video across swipes. Favorite
accepts new taps during an outstanding request and submits the latest desired
state after the pending response. Vote remains independent and uses the
website's one-vote limit. Compact spacing applies to the Artist, Uploader,
and Related Videos preview strips. The sign-in form spaces its inputs by 12 dp.

All 73 focused tests passed. Gated widget tests exercised the two toolbar
surfaces before account recovery, a write after switching posts, rapid
Unfavorite and Favorite, rejection rollback and sign-out cancellation.
Other widgets checked the form and preview geometry, including scaled text.
The full regression passed 8,801 application tests, 1,947 package tests, and
149 Python tooling tests, with four Flutter tests skipped. Whole-app Flutter
analysis reported no findings.

The host live test used the app's account transport and temporary in-memory
stores. Credential sign-in, same-account recovery, Favorites and the
Favorite/Unfavorite round trip succeeded. Remote read-back confirmed the
original Favorite state, and the temporary test session was signed out.

The Android development APK built and installed with matching SHA-256
`311b3b0eb9923aa82b33d4566443abae9e4cc4c2d7fadd43be897bea2ed8da5b`.
The emulator returned focus to another app during the replay, so the
signed-in swipe and preview comparison remain unverified on Android.

### Account and content restrictions

1. **P1 · Browser relogin can restore another account.** With automatic sign-in saved for account A, use Relogin for B on the same profile. The browser flow replaces the session but leaves A's credentials. A failed recovery against B clears B, then recovery from the signed-out state can sign in as A. An offline session-store fixture reproduced A → B → A.

    Reconcile both stores under the profile's serialized writes, discard mismatched saved credentials before publishing B, and invalidate pending recovery. Verify B expiry and restart, same-account relogin, and two independent profiles. [Browser relogin](../../lib/boorus/rule34video/account/sign_in.dart#L72) · [Session save and recovery](../../lib/boorus/rule34video/account/session.dart#L155) · [Signed-out recovery](../../lib/boorus/rule34video/account/favorites.dart#L93)

2. **P1 · Leaving Authentication can abandon local sign-out.** Sign out and leave the screen while the remote request is pending. Disposal cancels the request, then the mounted/cancellation guard returns before local cookies and saved login are removed. A recovery that replaces the captured session can also make the conditional clear a no-op.

    Move sign-out into the profile session controller. Invalidate recovery immediately, durably forget the signing-out identity independently of widget lifetime, and use the captured identity for best-effort server logout. Test route disposal, offline logout, recovery racing logout and a genuinely later explicit login. An offline widget check tapped the actual sign-out button, disposed Authentication while its request was pending and read both stores. The same session and saved account remained. [Logout and disposal](../../lib/boorus/rule34video/account/sign_in.dart#L142) · [Conditional clear](../../lib/boorus/rule34video/account/session.dart#L299)

3. **P1 · Bound video playback can bypass a detail-only blacklisted tag.** A listing-derived bookmark initially has no tags and passes the bound viewer's visibility check. When the detail arrives, the viewer publishes its presentation and stream from the same request without checking the enriched post. An offline provider check confirmed that the bound policy rejected the enriched post while the viewer selected a playable variant.

    Recheck the detail-derived post against the current bound policy before caching presentation or exposing playback and actions. Observe revocation during playback. Use the download path's enriched check as a reference and preserve Browse's explicit reveal behavior. Verify a cold bookmark with a denied tag, a permitted control, and a policy change during resolution. [Initial media check](../../lib/core/posts/details/src/widgets/post_media.dart#L96) · [Detail publication](../../lib/boorus/rule34video/viewer/providers.dart#L325) · [Download check](../../lib/boorus/rule34video/downloads/downloads.dart#L116)

4. **P1 · Following can show stored explicit posters after a rating change.** Warm a topic and its folder while explicit content is allowed, then switch the profile to Hide explicit. An offline widget check found the stored poster URL in both cards after the change, with network image loading disabled in the harness. Every Rule34Video listing post is classified explicit. The in-flight local-profile refresh guard also compares only the profile ID and auth, so an earlier fetch can still commit after the policy changes.

    Apply the live rating policy before constructing either card's images and check it again before publishing or committing a refresh. Test both cached surfaces and a delayed allowed response arriving after the switch. [Post rating](../../lib/boorus/rule34video/posts.dart#L95) · [Topic](../../lib/core/search/following_topics/src/widgets/following_topic_preview.dart#L54) · [Folder](../../lib/core/search/following_topics/src/widgets/following_topic_folder_card.dart#L325) · [Refresh guard](../../lib/core/search/following_topics/src/providers/following_topics_notifier.dart#L1544)

5. **P1 · “Add to global blacklist” saves a search expression the matcher cannot recognize.** The grouped viewer chip passes its query token to the shared context menu. For the fixture’s Fixture Character, that token was `character:#4="Fixture Character"`. The parsed post contained only the name `Fixture Character`. The effective blacklist admitted the enriched post even with the exact chip token stored. It also admitted the ordinary `fixture_character` spelling.

    Give the context menu a matchable blacklist value independent of the search expression and normalize multiword tags consistently at the post/policy boundary. Keep stable IDs for search and the human-readable label for display. Verify the actual menu action against another post with the same tag and an unrelated tag. [Grouped chip](../../lib/boorus/rule34video/viewer/details.dart#L60) · [Context menu](../../lib/core/posts/details_parts/src/tags/tags_tile.dart#L139) · [Blacklist write](../../lib/core/tags/tag/src/widgets/general_tag_context_menu.dart#L62) · [Parsed facts](../../packages/booru_clients/lib/src/rule34video/parsers.dart#L194) · [Matcher](../../lib/core/posts/filter/src/filter.dart#L21)

6. **P2 · Saved sign-in can become unreachable from Favorites.** After a failed expired-session recovery, credentials may still exist while the session is null. On a cold open the navigation catalog makes only signed-in profiles eligible. The signed-out recovery code lives inside the Favorites page, which normal navigation now omits for this profile.

    Allow a profile with configured recovery to open a user-initiated account/retry state, keep private reads gated on validated identity, and avoid any network login from building the menu. Test restart with saved login and no session, failed recovery, retry and explicit opt-out. [Catalog input](../../lib/core/navigation/navigation_catalog_provider.dart#L35) · [Eligibility](../../lib/boorus/navigation_capabilities.dart#L170) · [Catalog projection](../../lib/core/navigation/navigation_catalog.dart#L26) · [Recovery](../../lib/boorus/rule34video/account/favorites.dart#L93)

### Following, feeds and recovery

7. **P2 · A feed can discard its newest video.** Rule34Video listing snapshots have no upload time. The shared feed sorts missing dates by descending numeric ID before applying its cap. In a two-post fixture, a feed containing `[12, 11]` received the site's ordered `[7, 12]` and still retained `[12, 11]`.

    Preserve source order for undated Rule34Video results across deduplication and trimming. Define a stable merge for overlapping sources, preserve dated engines' ordering, and test the example through refresh and feed reopen. [Snapshot creation](../../lib/core/search/following_topics/src/services/search_refresh_service.dart#L245) · [Merge and cap](../../lib/core/search/following_topics/src/types/topic_feed.dart#L232)

8. **P2 · Feed initialization can stop after the first 24 posts.** A new feed requests a full snapshot up to its configured cap. The ordered scanner ignores that limit and stops on its first overlap or initial baseline. The merge still marks the source initialized. A 48-post feed attached to a tracked topic can therefore stay half-filled even when page two exists.

    For permitted reads, distinguish initial feed fill from unread detection, follow the site's continuation up to the requested cap, and mark initialization complete only when the fill reaches the cap or terminal page. Test first-page overlap, an empty initial checkpoint, a failed second page and retry. [Requested snapshot](../../lib/core/search/following_topics/src/providers/following_topics_notifier.dart#L1575) · [Scan dispatch](../../lib/core/search/following_topics/src/services/search_refresh_service.dart#L148) · [Early exit](../../lib/core/search/following_topics/src/refresh/chronological_search_scanner.dart#L77) · [Initialization flag](../../lib/core/search/following_topics/src/types/topic_feed.dart#L247)

9. **P2 · Interrupted-import rollback loses the tracking checkpoint.** Hive persists `orderedPostWindow`, but the private import recovery codec omits it. A fixture round-tripped `[42, 10]` to null. After recovery the next scan silently establishes a baseline, so activity since the saved checkpoint can go uncounted.

    Encode and validate the optional list in the private recovery snapshot, distinguishing absent, empty and populated windows. Exercise real Hive recovery after interruption and read an older recovery snapshot. Public transfer files can keep their existing contract. [Hive field](../../lib/core/hive/following_topic_hive_adapter.dart) · [Snapshot codec](../../lib/core/backups/export_import/import/search_runtime_snapshot.dart#L86) · [Recovery consumer](../../lib/core/backups/export_import/import/import_flow_notifier.dart#L1956)

10. **P2 · Following can search for different text or fail on a valid named filter.** The tracking planner splits and rejoins the literal when replacing the sort. An offline compile of `two  words sort:longest` preserved both spaces in Search and sent one from Following. Follow matching also collapses whitespace when comparing topics. Separately, a typed name such as `artist:"Fixture Artist"` can compile in Search but needs a suggestion request each time. Passive refresh rejects that request.

    Preserve the literal spans when replacing the sort and use source-aware topic identity where whitespace is meaningful. Resolve named entities to stable IDs on an authorized foreground action, or surface that the topic requires manual refresh. Verify wire text, distinct literals, named versus ID-based filters, and an ambiguous name without issuing background lookups. [Tracking rewrite](../../lib/boorus/rule34video/search/query.dart#L6) · [Follow matching](../../lib/core/search/following_topics/src/providers/following_topic_selectors.dart#L85) · [Lookup](../../lib/boorus/rule34video/rule34video_repository.dart#L123) · [Passive transport](../../lib/boorus/rule34video/client_provider.dart#L198)

### Search and viewer behavior

11. **P2 · Search Options can emit a filter the engine rejects.** The guided duration editor accepted `0s`, `1000000s` and `60s..60s` in the review fixture. All three failed in the query compiler. The generic date validator likewise accepts calendar years beyond the engine's 1970–2100 limits.

    Use the same engine constraints when enabling Apply and when compiling the wire parameters. Cover duration units, equal and open bounds, both year boundaries and a valid preset. [Guided fields](../../lib/boorus/rule34video/search/options.dart#L15) · [Wire validation](../../lib/boorus/rule34video/search/query.dart#L297)

12. **P2 · Pull-to-refresh repeats the first Comments response.** The first open reuses the viewer's embedded batch. Every later initial-page request, including pull-to-refresh, returns the same batch and cursor. An offline fixture reproduced the repeated response without making a second request.

    Consume the seed once per open comments route. On refresh, retrieve a fresh first page and replace its continuation. Test both an initially empty batch and a changed comment after first open. [Comment repository](../../lib/boorus/rule34video/viewer/comments.dart#L170) · [Refresh action](../../lib/core/comments/src/pages/comment_page_scaffold.dart#L92)

13. **P2 · An empty page can hide a valid Comments or Related continuation.** The parser independently returns usable items and the validated next link. A self-only Related batch produces no preview, and the shared section then hides View All. A comment batch with no usable bodies likewise stops shared pagination even when the server supplied a later page.

    Keep a user-visible continuation while the source and current policy permit it, honor validated forward cursors, and terminate on no cursor or repetition. Test an empty first batch followed by a usable second batch, plus a genuinely terminal empty batch. [Block parsing](../../packages/booru_clients/lib/src/rule34video/detail_markup.dart#L157) · [Related action](../../lib/boorus/rule34video/viewer/related.dart#L34) · [Empty section](../../lib/core/posts/details_parts/src/related_posts_section.dart#L38) · [Comment pagination](../../lib/core/comments/src/pages/comment_page_scaffold.dart#L58)

14. **P2 · A still-allowed filter edit can strand the active player on its poster.** The viewer controller discards its owner on every search-filter change. A mounted media widget keeps that owner and skips reactivation while its request identity is unchanged. An offline widget check changed the rating policy from unrestricted to a custom policy allowing the video. After rebuilding the active widget, its old request was canceled, no replacement started and only the poster remained.

    Reacquire ownership when eligibility is freshly confirmed and the old owner is invalid. Test an allowed-to-allowed edit and a denying edit with the route still active. [Policy listener](../../lib/boorus/rule34video/viewer/providers.dart#L221) · [Media session lifecycle](../../lib/boorus/rule34video/viewer/widgets.dart#L130)

15. **P3 · Suggestions can say “No tag matches” without a lookup.** Short prefixes, prefixes over 60 characters and already-resolved IDs return an empty list locally. The notifier stores it as a successful result and the panel can render the no-match message.

    Share the eligibility predicate and distinguish idle/ineligible input from a completed empty lookup. Cover a two-character prefix, an ID and a genuine server response with zero matches. [Eligibility](../../lib/boorus/rule34video/rule34video_repository.dart#L50) · [Result state](../../lib/core/search/suggestions/suggestions_notifier.dart#L111) · [Panel](../../lib/core/search/options/search_suggestion_panel.dart#L291)

16. **P3 · A malformed duration can discard an entire Favorites page.** A fixture with two valid video links and one out-of-range decimal minute field threw a `FormatException` on the whole page. The authenticated parser calls `int.parse` on unbounded site text.

    Share a bounded, nullable duration parser with the public card parser and retain the valid video links when optional metadata is malformed. Test a valid adjacent card, an absent duration and an oversized duration. [Favorites parser](../../packages/booru_clients/lib/src/rule34video/account_markup.dart#L117) · [Public duration parser](../../packages/booru_clients/lib/src/rule34video/parsers.dart#L294)

### Verification of the original review candidate

- **Fresh regression and analysis.** `./scripts/run_regression_tests.sh` exited 0 on the reviewed runtime tree. The application passed 8,782 tests with two skipped. The 13 package suites passed 1,945 tests with two skipped, including 416 client tests. Pull-request policy checks, Android release-script checks and all 149 Python tooling tests passed. `fvm flutter analyze --no-pub` reported no findings. Neither earlier aggregate failure recurred.
- **Offline defect checks.** Twelve synthetic checks reproduced the account switch, abandoned logout, enriched playback authorization, stale viewer ownership, both cached preview surfaces, the grouped-tag blacklist mismatch, feed order, rollback loss, tracking whitespace, duration validation, Comments refresh, and the malformed Favorites duration. These checks assert the faulty outcomes. The cold navigation, feed initialization, passive lookup, date limit, pagination and suggestion-message findings were traced through production code. Local review artifacts are under `.worktrees/_artifacts/167-rule34video/` in the main checkout. The fixture sources and logs use the prefix `branch-review-363eaf311-`. To repeat the checks, copy the two review `.dart` files into the reviewed worktree’s `.dart_tool/` with names ending in `_test.dart` and pass both paths to `fvm flutter test --no-pub --concurrency=1`.
- **Previous aggregate failures at this runtime tip.** One run failed in the suggestion-kind test at the result-list `.single` assertion. Another timed out in two Pool Bookmark cases (membership removal/Undo and unavailable Related family), then the pending-picker cancellation case did not complete. For a recurrence, capture the provider publication or owned dialog/Hive operation that never settles. Await that observable boundary in the test when appropriate. The root cause of those historical failures is unverified. [Suggestion test](../../test/boorus/rule34video/suggestion_profile_scope_test.dart#L130) · [Pool Bookmark flows](../../test/application/pool_bookmark_flow_test.dart)

The earlier implementation notes below record broader Android and live-service work at successive revisions. The exact-candidate device record identifies tree `1bc673d7e762b1d52f4f53a8b868d992074c7f7d` and a locally built APK matched to the installed copy on `emulator-5554`. It records Browse captions and durations, a decoded viewer advancing to 0:06, uploader and About, live Tag/Category suggestions, literal Search and profile switching. The record also reports app-transport sign-in, identity confirmation and Favorites reads. The Favorite/Unfavorite round trip succeeded on an earlier build. A live round trip on this runtime tip and live votes remain unverified. This review used synthetic data for the defect checks and made no live account changes.

Address the account and visibility findings first. Recheck the affected host paths and the account/visibility transitions on Android after fixes. Run the complete regression gate and Flutter analysis on the resulting candidate before integration. The fresh pass supersedes the pending aggregate status in the latest issue comment. The product findings above were open at the reviewed revision. [Issue status at handoff](https://github.com/timberpile/Boorusama/issues/167#issuecomment-7246609569)

### Historical implementation and device evidence

Issue [#167](https://github.com/timberpile/Boorusama/issues/167) now has live
suggestions for Tags, Characters, Categories, and Artists. The app uses the
site's filter IDs and preserves literal text and typed expressions in shared
searches and Following Topics. Both Page Mode and Infinite Scroll use the
site's published continuations. Short infinite pages show Load More.

The viewer uses the bound profile's quality setting and the player's native
dimensions. The active detail response supplies grouped tags, About, uploader,
upload date, views, like ratio, read-only comments, and Related Videos.

Android account settings are under the Rule34Video profile's Authentication
tab. Sessions use Android Keystore and stay out of exports, sync, and OS
backup. Favorites and video vote controls read the current account state.
After an uncertain write, the app reads back the state before enabling another
attempt.

#### Verification at that stage

- Live site. All four suggestion kinds returned usable IDs. The test account
  returned two Favorites pages. A website favorite/unfavorite round trip
  restored the original state, and the previous session returned HTTP 401
  after website logout.
- Android. Live suggestions, literal search, Type selection and clearing,
  Page Mode and Infinite Scroll, decoded landscape and portrait frames,
  switching from 720p to 1080p, read-only Comments, and Related Videos open
  and back were checked from Search and a cold-reopened local bookmark.
  The portrait bookmark's stream interrupted during the check and decoded
  again after returning from a related video. The embedded browser connected
  the test account.
  After a restart, the app opened Favorites and loaded its terminal page.
  A Favorite and Unfavorite round trip through the viewer restored the
  original state. Logout cleared the private session file on the final APK.
- Danbooru comparison. Checked both Search Options panels at the same size,
  theme, and text scale. Applied and cleared Rule34Video Type and Danbooru
  Rating through their normal controls.
- Automated. The full regression gate passed, including 8,761 application
  tests, 412 client tests, and the package and tooling suites. Final Flutter
  analysis reported no issues.
- Live video votes remain unverified. The site exposes no transition back to
  neutral, so neither vote was cast on the test account. Both request paths
  and ambiguous-response handling have fixture coverage.

#### Viewer and Search Options follow-up

The viewer uses a separate Stats section for video facts and the multiline
About text. Both layouts for Related Videos display titles and durations.
Public details stay in place while a covering route releases playback.

Search Options show labels and controls without the descriptive copy. Selected
guided filters use localized labels and metatag colors, including names for
multi-select Type. The stored query stays in the site's search syntax.

A confirmed Favorite write updates the viewer immediately. An ambiguous write
gets one read-back, and error feedback lasts three seconds. Like and Dislike use
the shared viewer vote buttons and appear in the signed-in toolbar editor.

Protected video downloads keep the final media extension on their hidden
staging files. A Pictures-like filesystem fixture reproduces the reported
permission error with the former staging name and passes with the new name.

Verification for the follow-up passed 393 affected Flutter tests, 194 mixed
viewer tests, and all 415 client tests. Full Flutter analysis was clean.

The installed build on `emulator-5554` matched the local APK. Live Rule34Video
showed the stats below the toolbar, About with line breaks, and titles and
durations in both Related Videos layouts. The stats stayed visible after
returning from Comments. The selected quality appeared as `Quality: Full HD
1080p+`, and the viewer downloaded a valid MP4 to Android's Download folder.
The Android media-folder restriction has fixture coverage. The test site
sign-in did not confirm during the follow-up, so the live Favorite round trip
remains pending for this build. Vote verification used fixtures.

For local playback debugging, set the Logcat severity to Warn for
`PipelineWatcher` and `AidlBufferPool` and Error for `OplusMediaMonitor`.
