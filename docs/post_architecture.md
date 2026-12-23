# Post architecture

Searches, server favorites, bookmarks, and Following Feeds all expose the same
final `Post` runtime type. Shared Post media and action components consume `Post`
directly; feature-specific wrappers may hold a post, but must not define another
post model. Mixed navigation uses the separate viewer-entry contract below.

## Runtime model

`Post` has three parts:

- `PostCoreData` contains engine-neutral media, tags, rating, relationship,
  source, uploader, status, and pagination data used by shared UI.
- `PostOrigin` identifies the producing engine and site without credentials. A
  profile ID is only a hint and is accepted only when its engine and normalized
  host still match.
- `BooruPostData` is a typed engine-owned payload for information and behavior
  that cannot be represented by `PostCoreData`.

API parsers return exact runtime type `Post`. Parser-only `*PostRecord` classes
may be used while normalizing nullable API values, but they must not cross a
repository boundary or be consumed by UI.

## Persistence

`StoredPostSnapshot` is the JSON-safe persistence format. `StoredPostCodec`
owns the versioned common and origin portions, while each engine registers a
`BooruPostDataCodec` for its custom payload. Bookmarks and Following Feeds both
store this snapshot; neither owns a reduced post representation.

Unsupported or malformed custom data preserves the common post data and
decodes to `UnknownPostData`. Legacy bookmark data decodes to `LegacyPostData`
without inventing engine fields. Credentials, repositories, provider state,
callbacks, and controllers are never persisted.

Persistence decoders must accept string-keyed `Map<Object?, Object?>` values
and normalize them before typed access. Hive may rehydrate nested maps with
dynamic key types even when the original snapshot used `Map<String, Object?>`;
non-string keys remain malformed input.

## Presentation and profile resolution

Each engine registers a `BooruPostCapability` containing its codec and
`BooruPostPresentation`. Native presentation is selected only when both the
post origin and typed payload are compatible. The presentation owns
engine-specific grid additions, detail sections, viewer wrappers, and actions;
shared cards and viewers keep engine-neutral behavior.

[PostOriginResolver](../lib/core/posts/post/src/data/post_origin_resolver.dart)
immediately selects a profile if its ID uniquely matches the hint and its
engine and normalized source match the Post. Otherwise, exactly one allowed
candidate must match the engine and normalized source. With a hint present,
other profiles are eligible only if the caller allows fallback. This rule
does not apply to [saved Bookmark reads](bookmark_groups.md#bookmark-reader-selection)
or to an already bound viewer.

Profile-specific listing code must bind the full `BooruConfig` at the
repository boundary, before a post reaches `PostScope`. Parser defaults know
the engine but not the selected host or profile ID; leaving those defaults on
a live post makes multiple profiles for the same engine ambiguous. Use
`originAwarePostRepoProvider` (or explicitly bind custom repository results)
for home, search, favorites, and engine-owned listing pages.

`MixedPostDetailsPage` keeps one controller while `PostPagePresentationScope`
changes the read-only profile and presentation for each active post. It does
not change the globally selected profile. Media resolution is also scoped per
page so adjacent posts from different engines cannot inherit stale settings.

### Mixed viewer entries

`ViewerEntry` separates semantic `ContentIdentity`, validated source address,
transient source authorization, and occurrence identity in a displayed sequence.
`PostViewerEntry` carries a real Post; `GroupViewerEntry` carries a
`ContentGroupSummary`. Danbooru Pools and direct Related families, and Szurubooru
Pools, register one `BooruGroupCapability` in the existing engine registry.
`ContentGroupPage` is the shared source/metadata/presentation dispatch for mixed
entries and stable native routes. Legacy Pool/Related entry classes and the
repository-specific viewer dispatch have no runtime callers.

Each authorized `ContentGroupSource` reuses existing HTTP clients and Post
repositories. Summary, Details and member manifests share an access-scoped
single-flight envelope where the API already combines them. Native Pool category
is metadata, never identity; unknown manifests remain unknown. The manifest
assigns original zero-based positions before display sorting or filtering,
retains repeated memberships, and restores batched responses to source order.
Missing Posts preserve their positions. Real, already loaded Posts are reused
in `GroupMemberBatch.resolved`; no synthetic cover Post enters the viewer.
Related retains the canonical direct-family query and existing oldest/newest
sort without claiming authored chronology. Raw source cursors progress through
filtered empty batches; stalled or missing continuation fails explicitly.
The native Related repository captures `PostResult.rawPostCount` before
banned/Flash visibility filtering and preserves it through origin binding. The
Group adapter uses that raw progress alongside exact counts; ordinary Search
keeps its existing nullable `hasMore` completeness contract. Existing numeric page selectors use the optional
`IndexedGroupMemberSource` capability for one bounded native page request;
cursor-only sources retain their sequential contract. Explicit refresh invalidates
the source envelope and resolved Posts on every page, while page navigation
preserves the current source snapshot.

Refresh revisions belong to the exact access context and Group reference.
Other occurrences of that Group discard their old pager before admitting fresh
metadata and members; late results cannot enter the new projection. Numeric
pagination retains its selected page, while infinite pagination restarts from
the first page and viewport. Inactive occurrences defer requests until active.
Refreshing one Pool does not revoke unrelated Pool reads.

The Group grid deduplicates source member keys instead of Post identities, so
repeated Pool memberships survive ingestion. Selection reconciles those same
membership keys through filtered projections and appends; changing filter rules
retains the established selection-reset policy. Content actions collapse selected
repetitions to one target per engine/site/Post identity; the persisted bookmark
identity and each displayed occurrence remain unchanged. Native Pool grids disable
Post-identity Heroes and pass the exact clicked index to the normal member route.

`ViewerEntrySequence` owns the route snapshot and explicitly maps displayed page
indices to its compact list of real Posts. Repeated content may occupy distinct
occurrences. Live updates append new occurrences without replacing established
pages when the source changes. Bookmark navigation uses the current mixed grid
projection directly. Grouped Search shares the grid's existing projection owner
and freezes established entries when opening its viewer; it never independently
regroups the viewer's raw Posts. Explicit Pool searches remain ordinary Post
sequences.

One `PostDetailsPageView` and scaffold own horizontal navigation. Post controllers
are optional for Group-only sequences; their `postAtPage` lookup returns null for
groups. The retained `currentPost` notifier is for real Post consumers only.
Group pages have no inherited current Post, details sheet, zoom transformation,
playback controls or vertical dismiss gesture. Preloading resolves only real
Posts in the existing bounded displayed-index window. Slideshow advancement
pauses before entering a group.

Danbooru's standalone Pool route and embedded pages use `PoolDetailContent`.
Pool entries declare content-owned navigation through
`usesContentNavigationHeader`; the outer Post overlay is omitted for those
entries. The shared 56dp floating action bar retains Back, Bookmark and Search,
adds portable Group-link sharing, and offers Download only for saved-account
access. It owns the status-bar inset. Loading and error states retain
that navigation; a missing source offers Back without source-dependent actions.
The title and description scroll with the grid. A `TimelineOptionSelector`
supplies local Pool order through the timeline's optional `additionalControls`,
leaving blacklist controls and the fixed overflow action intact.
When pinned, the timeline reserves the still-uncovered top system inset as it
reaches the viewport edge. A visible action bar or an ancestor SafeArea already
covers that inset, so it is not added twice.

Floating timeline headers measure their natural extent with Flutter's
persistent-header renderer. Cached extents and deferred snapping avoid reading
child size from a scroll listener during ancestor layout, including gallery
checkpoint restoration. Empty-to-content changes retain natural measurement.

Each occurrence owns its sort and scroll state; only lightweight checkpoints
survive page eviction in route-local `PageStorage`. Restoring a viewport beyond
the first member batch reloads sequentially within the previously visited page
extent; user scrolling cancels restoration. Metadata and members load on demand,
with cancellable metadata requests and existing Post repository filtering and
pagination. Source bindings require the original profile ID, credentials,
host, and configured visibility policy; removing or changing the account never
borrows another account on the same host. Unavailable groups keep the surrounding
pager navigable and offer localized retry for request failures.

Gallery selection suspends outer paging shortcuts and swipes. Opening a member
uses a normal Post viewer above the gallery, with its member sequence and without
the originating-grid exit scroll adjustment or competing Hero transitions. Back
therefore preserves the gallery offset and outer page. Inactive grids do not
respond to refresh shortcuts or automatic scroll pagination. Entries, source
bindings, live callbacks and controllers are transient; persisted Post/Pool
snapshots retain their established codecs and backup compatibility. Member routes
retain their gallery's actor, including explicitly allowed public access; adding
another profile cannot upgrade that route. A public read scope is never encoded
as a synthetic account UUID in navigation.

An imperative source shell with a root caller lets Back return to that caller,
even when its reader differs from the remembered Browse profile. A child veto
for selection or an expanded details sheet is consumed locally. Root-level
Browse fallback applies only when no root caller exists; opening a Group or its
members does not change the globally selected profile or navigation preferences.

Portable `boorusama://group/open` links and v1 `.bslink` documents contain only a
validated engine, full installation URL and canonical Group key. They reuse the
existing strict outer link grammar and Group reference codec, never local IDs,
account hints, credentials or cached metadata. Opening chooses a compatible
profile explicitly when ambiguous, or uses the existing anonymous source allow
list for an exact approved public installation. Unknown/custom HTTP addresses
require a configured profile. Stable native Pool links continue to use the same
registered dispatch; member sharing retains ordinary Post links.

For sites whose listings expose only thumbnails, keep that thumbnail as the
provisional media URL instead of deriving an original path that the listing
cannot prove. The engine presentation may resolve only the post the user opens
and replace it in the existing details controller. Listing metadata marks the
snapshot as unresolved; a successful single-post fetch has no listing metadata
and must not be fetched again. If resolution fails, the provisional thumbnail
remains available.

The ordinary `/details` route keeps one mixed viewer and one details/page
controller for the selected post sequence. When opened from a grid controller,
it also receives an append-only live source: newly loaded `Post` objects extend
the same list held by those controllers, preserving the current page and
source-specific presentation. The grid controller's debounced `fetchMore()`
future resolves after the actual request and filtering complete, and its
loading/error/final state drives the zoomed navigation action. Fixed-list
entry points retain snapshot behavior. The separate `LazyPostDetailsPager`
route is not used for normal grid navigation.

The shared details controller must receive the same swipe mode as the page
viewer. The image transform, not the post swipe mode, determines whether zoom
navigation is needed: Auto Comic and manual zoom both disable page swipes.
The image retains pan and pinch ownership. A single horizontal-dominant drag
can navigate only after reaching the displayed image's left or right clamp
edge and moving a further 96 logical pixels outward; it commits one page on
pointer release. A 30dp hollow progress ring appears at the relevant viewport
edge during a valid pull, reaches full opacity at half progress, and remains
armed at full progress until release. Unavailable actions have no ring; Retry
and Load more use distinct icons and localized semantic labels. The ring does
not intercept touch or depend on toolbar visibility. Vertical scroll,
multi-touch, reversal, and cancellation hide the ring without navigating.
Localized screen-reader custom actions expose the same bounded Previous, Next,
Retry, and Load-more callbacks. A crossing move counts only the distance
left after the image's actual pan reaches its clamp; an initial gesture move
that does not pan the image cannot bank progress. Flutter may deliver several
pointer moves before running microtasks, so a pending move is finalized when the
next move arrives, after the image has applied the earlier pan. The 96-pixel threshold
measures net outward displacement, so small inward corrections cannot add
progress. A cumulative retreat of more than 2 pixels
from the pointer's farthest outward position cancels that drag permanently,
even when the retreat arrives in many small move events. An active drag is
also cancelled when its bounded navigation action or current media state
changes, including a fetch completing while the finger is held. The handoff is
available only after the primary still
image actually decodes; blocked, empty, loading, and failed media placeholders
remain non-navigable even if their viewer transform is zoomed.
Existing desktop navigation controls remain. The usual first/last-page bounds
and pending-load behavior still apply.
Auto Comic fits a qualifying post once per settled page visit, not once per
viewer lifetime: leaving clears the visit guard, so returning re-applies
fit-to-width and top positioning without retriggering on same-page rebuilds.

Thumbnail quality and Post quality are independent. Thumbnail controls show
Auto, Low, Medium and High while preserving listing quality scalars 0/1/2/4.
Auto chooses High for Large, Medium for Medium/Small, and Low for Tiny/Micro
through shared thumbnail settings. Existing Auto GIF animation policy and
Danbooru's GIF variant ladder remain exceptions. Generic thumbnail High uses
Sample with its corresponding aspect ratio; Danbooru keeps its specialized
Highest representation ladder. Engines without intermediate resources may reuse
Original through an existing Sample alias. Historical thumbnail Original (3)
remains a stored compatibility value, without a new selectable option.
Ordinary bookmark grids use the same thumbnail resolver; fixed group covers
retain their existing cover policy.

Details use the separate `PostQuality` presets Medium and High, default High.
Medium retains former High behavior and High retains former Highest behavior;
they may choose the same Sample on engines without another viewer tier.
The `postQuality` JSON key writes explicit scalars 2/4, never enum indexes.
Legacy Auto/Low/High values migrate to Medium; Highest/Original migrate to High.
Missing or invalid values use High, and the dormant legacy full-view key remains
unchanged. Migrated Original is not an automatic Original request. Existing
explicit engine detail overrides, manual Load Original, original-on-zoom,
Share Original, video resolution and download policy remain independent.
Resolver selection matches explicit auth to one enabled stored profile viewer
override, otherwise global viewer settings; it never follows an unrelated
selected profile. Conservative preload rules retain their own policies.
Repositories expose media resolver providers as policy lookups. The consuming
media provider owns their reactive watch; the engine initializer's retained
Ref must not subscribe to viewer/profile state. Otherwise media use adds a
profile dependency to the registry and subsequent login lookup during profile
deletion creates a Riverpod cycle. This applies to default and engine resolvers;
using a read snapshot or disabling debug assertions does not repair ownership.

Still-image upgrades stage the configured network provider until its first
frame decodes, then display that exact provider through the existing controller.
The stage listener stays attached until the display frame attaches, so decoded
images exceeding the RAM cache budget reuse their live stream without another
fetch or decode. Ignored candidates release their handles immediately; terminal
failed candidates evict only their own decoded-cache key, including pending
listeners, while the retained representation and disk payload remain intact.
A decoded lower or previous representation stays visible during transport or
decoder failure. Distinct grid fallback and placeholder URLs are eligible even
when the grid primary equals the target or is empty; candidates are unique and
never duplicate the active target request. Media identity/auth changes clear that retained state. Known
post dimensions determine stable layout; representation ratios are only a
fallback when dimensions are unknown. Actual decoded geometry controls contain
and edge readiness. Cropped previews are never stretched or treated as proof of
full-image edges; tall previews start at the content top so Auto Comic keeps them
visible. A representation replacement cancels a held edge drag even when both
load states are completed; subsequent animation frames do not. Metadata-only
recovery re-evaluates decoded compatibility and cancels held drags only when
that effective compatibility changes, without refetching the image. Arrival of a
compatible full image does not restart Auto Comic or replace the route, page,
controller or transformation matrix.
The production image deduplication interceptor shares success or failure as
completion data, then rejects each failed duplicate through its own Dio request
handler. This preserves normal errors across Dio interceptor error zones and
avoids an unobserved error future when a media request has no duplicates.

A nonempty server page may contribute no visible posts after duplicate or
blacklist filtering. Near the end of the mixed viewer, the route checks the
visible append result after each completed fetch and continues through at most
three such pages per trigger, with a short cooldown. If more pages remain after
that budget, a further outward edge drag or screen-reader `Load more` action
can continue manually. A visible append, fetch error, final page, or route exit
stops the automatic chain; retry and manual continuation use the same grid
fetch path.
If the grid already has a debounced `fetchMore()` pending when the route opens,
the route joins that same Future before deciding whether another page is needed.

Providers that use `ref.watchConfig*` below this per-page scope must declare
the matching `currentReadOnlyBooruConfig*Provider` as a Riverpod dependency.
Providers that watch one of those scoped providers must declare that provider
as a dependency too. Without the complete dependency chain, Riverpod attempts
to read the provider from the root container and asserts at runtime.

When origin or payload resolution fails, the viewer continues with cached
media, common tags and file details, navigation, zoom, download, and sharing.
Engine-only mutations are disabled and a localized reason-specific warning is
shown. A retry action is displayed only when the caller can provide a valid
recovery callback.

For incomplete bookmark snapshots, opening a post runs the caller's existing
recovery callback once per viewer index. The cached presentation remains visible
and its warning is suppressed until that attempt fails; there is no recovery
loading indicator. The callback waits for the bookmark library when it is still
loading on the first frame. Successful recovery updates that page and its stored
snapshot; complete snapshots and unopened group members do not request recovery.
Failed attempts retain manual Retry without an automatic loop on rebuild or
returning to the page.

Container-owned state stays outside the post presentation. Examples are a
feed's `NEW` marker and bookmark-group actions.

## Selection and bounded mixed-origin preloading

Post grids and other existing multi-select collections use stable,
origin-aware identities rather than raw upstream numeric IDs or visual list
indices. Mobile Long Press enters selection by default when no custom gesture
is configured; explicit overrides remain respected. In active selection mode,
taps toggle entries and hold-and-drag can select loaded ranges. Desktop
Ctrl/Cmd+Click and Shift-modified range operations share the same selection
model. Page navigation, headers, filters and sorting remain available, with
selection controls and supported post actions in the bottom action area.
Filtering or changing the query reconciles/clears selection so hidden items
cannot receive unintended actions. Do not create new selection modes in
single-choice controls.

Single-post and multi-post actions use shared dispatch and origin-specific
capability checks. Common actions may span compatible mixed-engine bookmarks,
while unavailable engine-specific actions do not silently affect a supported
subset. Each post uses its originating profile's credentials and media rules;
no bulk action switches the global browsing profile. Bookmark membership and
Undo continue using the shared bookmark library semantics.

Mixed-profile preloading resolves only the strategy's nearby index window,
then groups media requests by the owning profile. It does not build a
full-collection URL index at each page boundary. Cancellation inspects active
requests against the desired nearby URLs, and a late cancelled request cannot
clear a newer request for the same URL. The preload completion history is
consulted without copying the full set on every swipe; detached page listeners
must not accumulate after controller replacement. This keeps planning work
bounded for large mixed-origin collections, independently of any claimed
physical-device frame-time improvement.

## Media identity, access and ownership

Resolve these questions separately:

- **Identity:** Which source item and, where applicable, which Work page
  does this representation describe?
- **Access:** Which current profile or permitted public reader may resolve
  and display it?
- **Ownership:** Is this a saved reference, a receiver-owned presentation
  choice, a publisher-owned record or an original in the Local Media Library?
- **Lifetime:** Who owns the bytes or file handle while a consumer uses
  them, and when may that resource be released?

The same content can occur more than once in a viewer or in several saved
contexts. Keep occurrence state separate from content identity. A matching
URL, cache key or local file does not establish account access, permission
to mutate a record or ownership of an original.

Local Media presentation resolves a library reference to metadata and an
available file. Still images can use `FileImage` and videos can use a
`LocalFileVideoSource`; neither path requires a network image-cache entry.
A retained reference can remain meaningful when its file is unavailable.

Trace grid previews, viewer media, playback and export separately when
changing a source. Their required variants, credentials and resource
lifetimes can differ. A cache lookup is not content verification, and
obtaining a path does not pin the file. Use the concrete manager's read,
write and lease contracts. In particular, the native video manager does
not populate its cache through the generic `saveFile` method.

Keep temporary files alive through their actual consumer's use, including
asynchronous handoff or player disposal where applicable. A cache miss or
failed admission must not be interpreted as deletion of a saved record.

## Shared image cache

Ordinary network Post images in grids, Bookmark previews, viewers and
preloading share the temporary image cache. The normal key is derived
from the media URL, so Thumbnail, Sample and Original use separate entries
when their effective URLs differ. Explicit custom keys follow the concrete
cache manager's key contract.

The old durable
`bookmarks/images` directory is neither adopted, migrated nor removed. Removing
bookmarks changes records and memberships without deleting shared media.

The independent image storage limit defaults to 1 GB and shares the existing
video preset/custom controls. Disabled means zero retained image files; image
display and transfer still work. Ordinary post images have no age expiry.
Explicit `cacheMaxAge` remains available for mutable resources: favicons and the
translation status badge opt into one-hour freshness.

The manager journals actual use, including raw and decoded RAM hits and
progressive stage/display resolution, and checkpoints it for restart-safe LRU.
Normal/AVIF/preload misses reserve write ownership before transport; all-cache
and per-key clear invalidate those owners without interrupting decoded pixels.
Cold metadata failure rebuilds readable payloads in memory and retries durable
bookkeeping when storage recovers. Write-only scratch is created lazily, and
optional cache lookup/admission failure leaves network display available.
Final completed-file publication is prepared before destructive retirement,
so a failed generation rename preserves previous bytes and capacity victims.
Status/path/key probes do not count as use. Admission uses completed file sizes,
a shared serialized budget decision and immutable generations. Reader leases
last through the owned bytes copy or platform handoff, rather than widget
lifetime. Clearing and limit reduction retire pinned files until release; their
physical bytes continue to count toward retained occupancy. A writer begun
before clear cannot repopulate the cleared cache. Disabled, oversized and
pin-blocked admissions use separately owned transient files without evicting
otherwise fitting files.

Clearing Images or All caches does not change bookmark records, snapshots or
group memberships. Generic temp clearing excludes manager metadata, active
transfers and platform handoff directories, including when listing fails. The
operating system may still remove temporary files; this is not an offline
availability guarantee.

## Shared post sharing

The Share sheet builds Image from the active viewer URL. Original and Video
use the engine's original-download extractor, which may resolve a different
URL and cookie from the preview stored on the post. Image and Original remain
separate even when their resolved URLs coincide. Media preparation uses the
profile's existing HTTP client and headers. Image and Original use the normal
viewer cache generation for their URL, holding a file lease through handoff and
downloading through a managed write session on a miss. Android Copy and Share
atomically copy completed retained or transient sources into unique owned files
under `boorusama-clipboard` off the UI thread. Only the completed owned URI is
published, with explicit MIME and Share read permission. Sources can then be
cleared without breaking the receiver. Completed owned handoffs expire after
24 hours from completion; repeated copies retain other recent handoffs. Stale
owned staging partials also expire, while process-wide active copy ownership
protects current partials through atomic publication and cleanup.
Video uses separate temporary staging. None of these actions writes to the
durable Save destination or exposes credentials through the shared URI.

For Share Original, a missing stored original URL cannot be satisfied by the
generic `UrlInsidePostExtractor`: its download fallback may select Sample or
Thumbnail. The Original action stays unavailable in that case. An engine
extractor can opt into lazy Original availability through
`ExactOriginalUrlExtractor` only when it resolves an exact upstream original.

For Share Video, a preview-only post is likewise unavailable: the generic
extractor can fall back to a thumbnail for `quality: original`. Share
qualifies a direct video URL by its media extension (or a video-format post
with an extensionless `videoUrl`) and bypasses that fallback. Engines may
implement `ExactVideoUrlExtractor` to keep a genuinely lazy original video
available. A URL appearing in a preview field is rejected only when it has no
independent original/video provenance: E621 and Gelbooru V2 can store the
same full MP4 in both Original and Sample. Non-video extensions remain
rejected.

The Share sheet omits a separate File name row. Original shows dimensions and
file size from the existing post when those values are positive. It shows a
file type only when the stored original URL has a recognized extension that
agrees with the post format. Image shows those same details only when its
viewer-selected URL equals the stored original URL and does not appear in any
sample, thumbnail, or video-thumbnail field. Anime Pictures can store a preview
URL as both Sample and Original while resolving the true original separately;
that Image variant must not inherit original dimensions or size. Missing values
stay hidden. Opening the sheet does not request additional metadata.

Future item 07 coordination must classify Share preparation as media transfer,
not API metadata traffic; this flow defines no new request rate policy.

### Portable Boorusama post links

`BoorusamaPostLink` is a versioned public address, not a serialized profile or
bookmark. Version 1 uses
`boorusama://post/open?v=1&engine=<yaml-name>&site=<encoded-base-url>&key=<encoded-key>`.
Numeric engines use `id:<id>`; Sankaku keeps its real string server ID, and
Pixiv uses `work-page:<work-id>:<zero-based-page>`. Reject duplicate/unknown
parameters, unsupported versions/engines, unsafe site URLs and noncanonical or
out-of-range identifiers. Never include credentials, profile IDs or snapshots.
The source comes from the post, not an unrelated active profile in a mixed feed.

The `/open` route uses Flutter/GoRouter's existing Android and iOS custom-scheme
registration. It chooses exactly one matching local engine/site profile,
requires a choice for multiple matches, or offers the normal profile editor
without changing the current browsing profile. The pending address survives
that editor and resolves only after it closes. Fetch through the selected
profile's origin-aware repository and verify the returned stable identity before
displaying it. Profile shortcuts and export/import receivers remain separate.
Desktop OS protocol registration and hosted HTTPS links are not part of V1.

The current [link-file MVP](bslink-mvp.md) shares one bounded `.bslink` document
containing this validated URI, plus a readable caption. It does not acquire an
image or video, expose raw-URI Copy/Share controls, or mix media with the
document. This avoids relying on messengers to recognize custom URI schemes or
retain mixed attachments. Recipient profile resolution and post identity checks
remain the same after decoding the document. Ordinary media sharing continues
to use its existing image preparation and native URI ownership lifecycle.

### Portable Boorusama search links

Version 1 uses
`boorusama://search/open?v=1&engine=<yaml-name>&site=<encoded-base-url>&mode=raw|tags&q=<encoded-query>`.
The engine is intentional: an arbitrary/self-hosted site cannot reliably be
identified by its hostname alone. The receiver must also be able to create
the correct engine profile when no match exists. Existing post links retain
their established v1 format.

`raw` represents one booru query as entered; `tags` represents a JSON array
of typed search tags in their original order. Neither refers to a locally
saved Following Topic, a local profile ID, unread state, search cache, nor a
sender-specific authentication credential. Reject malformed/oversized queries,
unsupported versions, unknown or repeated URI parameters, unsafe source URLs,
empty tag lists and unknown engines.

Both post and search addresses use the existing `/open` route, dispatched
by the `boorusama://` URI authority (`post` or `search`). The search page
uses the same engine/site recipient matching as post links; a single matching
profile opens the search, multiple matches require selection, and zero matches
offer the standard profile editor before resuming the exact pending query.
Rendering uses `SearchParams` and `CurrentBooruConfigScope` without changing
the active browsing profile or creating a saved/followed search.

The current search result header shares one `.bslink` document with a readable
caption, without a thumbnail or raw-URI controls. Following Topic cards and
feed-member menus do not expose this action: a `.bslink` represents a post or
search reference, not local following or feed state. Position, page, locally
chosen sorting, cache and read/follow state are not portable.
