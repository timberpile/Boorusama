# Search, media cache and portable sharing review

Design review: 2026-12-09. Runtime inspected: `develop@69e38996e651dc4baf4899695c81862a8ad3ab0c`. This documentation branch is not the runtime implementation base. No application changes, Flutter analysis, authenticated API testing or device acceptance were performed.

## Authority and current owner decisions

The owner requested a detailed interactive HTML prototype for the search/toolbar work, clarified that cache separation concerns downloaded media rather than Bookmark payload performance, deferred direct Home bookmarks, and requested a coherent sharing system for Bookmark Groups and Local Media. The other follow-up proposals were accepted in principle. New issue publication, application implementation, merging and data resets are not authorized by this design review.

The prototype was delivered as the conversation attachment `boorusama-search-timeline-lab.html`, SHA-256 `90aec0cb95ad6f4c7977f571d0523929b51198139075288d6793fd9c7f638107`. Its HTML bytes are not mirrored in this repository; a local implementer needing the interactive reference must receive that attachment. Do not confuse it with the older count-only mockups. The implementation contract and limits are preserved below.

## Shared search and toolbar contract

The standalone prototype contains embedded CSS/JavaScript, neutral media placeholders and synthetic data; no external media, font or network dependency. It covers seventeen specimens: Danbooru Browse/Search, Rule34, Gelbooru, Pixiv Works, nhentai Galleries, Rule34Video, account Favorites with four selectable engines, Artist and member timelines, All Bookmarks, a Bookmark Group, received MiteMite, Local Media, cached Topic Feeds, Settings search and group-picker search. Desktop is a responsive mode of the same interaction.

Use Search field -> active conditions -> optional source-provided suggestions -> one Timeline Toolbar -> results. The route Header and genuine source metadata remain separate. Existing group hierarchy and navigation remain unchanged.

Already settled: Follow stays in the toolbar when meaningful; Share Search is in overflow; supported sorting/filtering has consistent slots; there is no duplicate result-count/Share/Follow row. Reconcile #115's obsolete single-line-count wording with #207. Do not expand this into the deferred navigation-Header work in #148.

Counts are always available when reliable. Two distinct values use equal font size/weight and subdued secondary color without increasing the existing toolbar height. The prototype uses 52 CSS px from the shared layout's 48 minimum plus 2px vertical padding; production must compare each actual baseline instead of blindly hardcoding it.

**Unapproved accessibility detail:** At 150%+ text the prototype proposes an exceptional one-line count because large glyphs no longer fit twice in the existing height without clipping or defeating text scaling. This is not owner approval to change #207. Default and 125% specimens remain stacked. Keep this isolated visual question from blocking independent work.

Shared responsibilities are editing lifecycle, typed suggestions, include/exclude, active chips, clear/back, Advanced Apply/Cancel, focus/IME, accessibility and optional context/action slots. Sources retain parsing/composition, supported conditions, authorization, suggestions, result types, counts, pagination and request policy. Extend KurumiSearchBar, SearchPageController and existing capability definitions; do not introduce a second query language or an over-generalized widget.

Keep three execution scopes distinct: remote query, complete local index, loaded/cached window. Bookmark Sources filters a collection; a profile picker changes an account. Neither silently retargets the other. Unfinished typing changes suggestions, not committed results. Choosing a condition, submitting, removing a chip or applying Advanced commits; Cancel preserves the previous query. Committed query/scope changes invalidate selection and obsolete completions. Preserve account, route and scroll ownership.

Bookmarks receives local tags and Advanced predicates including content type. OR between selected types/formats, AND with other conditions; native Work/Gallery/Pool references count once. Preserve Unknown rather than guessing unsupported metadata. Received read filters remain reachable when every member has the same state. Filtering does not mark read or fetch Topic history.

Simple Settings/picker fields reuse input, clear/focus and selection primitives without acquiring tag, profile, Advanced or remote-query semantics. Complete the call-site inventory during implementation; this is coverage of relevant interaction families, not proof every repository field was exhaustively audited.

### Implementation entry points

- `lib/core/search/search/src/widgets/booru_search_bar.dart`, `search_page_scaffold.dart`, `raw_search_page_scaffold.dart`, `search_controller.dart`.
- `lib/core/home/src/widgets/home_search_bar.dart` and the desktop search presentation.
- `lib/core/bookmarks/src/widgets/bookmark_search_bar.dart`, `bookmark_list_controls.dart`, `bookmark_scroll_view.dart`.
- `lib/core/search/following_topics/src/widgets/cached_feed_filter_bar.dart` and `lib/core/local_media/local_media_page.dart`.
- `lib/core/posts/listing/src/widgets/timeline_toolbar.dart`, `post_list_configuration_header.dart`.
- `lib/core/content/widgets/native_content_grid.dart` and engine result adapters.

## Corrected cache requirement

Replace the draft **Review Bookmark Payload Storage** with **Separate Bookmark Media Cache**. The intended benefit is independent media-byte retention and maintenance, not startup speed. Durable Bookmark identities/snapshots/notes are not the disposable data being separated.

Source inspection: `lib/core/images/providers.dart` creates one default managed image cache under temporary storage with one `imageCacheMaxSize`. `lib/core/cache/cache_notifier.dart` reports and clears that shared manager. Audit every cleanup entry point and media consumer before splitting ownership; a second setting with the same underlying clear operation is insufficient.

Recommended contract:

1. Expose separate ordinary-media and Bookmark-media usage, limits and Clear actions. Ordinary clearing/eviction preserves the Bookmark class; Bookmark clearing deletes media bytes only. An explicit Clear All names the affected classes and still preserves records/originals.
2. Select the cache class from a retained canonical Bookmark identity, regardless of whether it is opened through Browse, Viewer or Bookmarks. Preserve account/source/access and rendition key boundaries. Never share private bytes from an equal URL or content hash alone.
3. Promote an already cached, verified matching rendition locally instead of redownloading it. Keep it protected while an eligible membership remains. Removing one of several memberships does not release retention; after the last qualifying membership, normal-cache demotion/eviction is permitted, not deletion of a Local Media original.
4. Received MiteMite records need a consistent eligibility rule. Recommended baseline: retained local or subscribed memberships qualify for downloaded-byte ownership, but merely subscribing/importing never downloads all media or expands whole Works/Galleries. Confirm this rule before implementing a divergent policy.
5. Prefer two isolated managed cache classes/directories using existing cache infrastructure, with local promotion/demotion and conservative reuse. Avoid needless duplicate bytes but do not build a global content-addressed store or weaken authorization for deduplication.
6. Bookmark cache limits still apply. Independent retention is not a permanent-offline guarantee. Cache reconstruction/migration must not wipe existing usable bytes merely to initialize a new index.

Test clear/limit independence, membership changes and race-safe promotion, multiple renditions, account changes, eviction, same-ID different sites, app restarts, retained GIF bytes, old cache entries and broad cleanup paths. Startup latency remains a separate measured task.

## Home redesign deferred

Do not create a Home-bookmark implementation task from this discussion. Preserve Default, All, current hierarchy and MiteMite placement. A potentially long direct-item Home timeline could push received groups out of reach. No hidden root migration or replacement UI is needed now.

## One portable-content system

Reconcile temporary Bookmark Group timelines with #182 (one Local Media item) and #185 (multiple items). Do not build independent reference-collection and media-package importers with duplicated staging/viewer logic.

Recommended V1: one explicitly versioned **content package**, with a bounded manifest and optional media blobs. The manifest contains an ordered list of typed entries and shared title/description. An entry can carry a remote reference, embedded local media, or a reference with an optional verified rendition. Blob deduplication by SHA-256 deduplicates bytes only, never logical Posts from different sources.

Remote items are references by default; local items include actual bytes because local paths cannot work on the recipient's device. Do not silently omit unavailable local files. Native Works/Galleries/Pools remain one reference without automatic member expansion. Store already-compressed media with ZIP STORE. Reuse production models/validators instead of creating parallel serialization copies.

One validation/staging/session loader feeds existing Timeline and Viewer presentations. A group share opens a temporary Timeline even with one member; a single-media share opens its Viewer. Initial presentation follows declared share intent, not just item count. Search in the temporary Timeline operates on available package metadata without fetching every remote member.

Opening is not import. No Bookmark membership, Local Media import, profile, trust or subscription is created. The user may later save selected references or import bytes; stage/verify first and commit through existing mutation/recovery paths. Keep unavailable entries visible; use existing compatible profile/public-access policy for lazy resolution. Never forward package credentials or automatically trust arbitrary hosts.

Group descriptions travel with the group. Manual sharing uses the approved Include Notes opt-in; included received notes expand on opening. Full backups keep notes; MiteMite includes them by default under its own signed source authority. A plain content file must not create that authority or a sync subscription.

Keep `.bslink` as its existing lightweight remote-reference format and `.bsexport` as backup/import. One content-sharing system does not mean treating a shared attachment as a full backup or applying REPLACE defaults when opening it. Share internal validators/models without collapsing purposes and security boundaries.

Before implementation, resolve public package name/extension and native MIME/open associations, resource bounds, whether explicit optional remote-media embedding belongs in V1, and partial-save recovery across references and files. Recommended V1 defers remote offline-album downloads. This is a proposed direction, not final wire-format approval.

## Verification actually performed

The HTML was loaded as document content into headless Chromium. 459 combinations cover 17 surfaces x 3 widths x 3 text sizes x known/zero/unknown states. Final checks found no toolbar-height, overflow-position, counter-clipping or outer-page-width failures. Additional interactions cover draft/commit, chip-edit cancellation, Advanced Apply/Cancel and invalid duration, received filters, source/account distinction, four Favorites profiles, simple searches, Follow/overflow/selection, both themes, extreme text fallback and a narrow 375px browser.

No JavaScript errors or HTTP(S) requests were observed. This is not exhaustive accessibility certification, native keyboard behavior, complete backend simulation or Flutter/device verification. Some navigation/import/share buttons deliberately explain their integration boundary instead of executing a real operation. The HTML and revised draft documents are delivered as conversation artifacts; no new GitHub issues were created by this review.
