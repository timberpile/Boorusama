# Related families

A Danbooru Related family consists of one source-scoped parent anchor and
its direct children. A child resolves to its positive parent ID; a parent
resolves to its own ID. `RelatedFamilyReference` preserves that anchor.
Saved references do not follow later reparenting or traverse grandchildren.

The shared Group reader addresses the family by engine, validated
installation and `related:<anchorId>` source key. `GroupViewerEntry`
carries the Group summary, a separate occurrence ID and a transient reader
binding. `ContentGroupPage` dispatches through the registered Group
capability. A saved Bookmark ID, a family anchor and a member Post ID serve
different purposes and must not substitute for one another.

Repeated occurrences retain independent navigation and viewport positions.
Members open the ordinary Post viewer; Back retains the outer index and
gallery viewport. Selection suspends outer swipes and keyboard navigation.
A missing parent, singleton or inaccessible family does not invalidate the
saved reference. An empty accessible result offers Retry without making a
deletion claim.

Related galleries support Oldest (`order:id_asc`) and Newest
(`order:id_desc`). A new occurrence uses the saved family's
`preferredOrder` when present, otherwise `Settings.relatedPostsOrder`.
Missing or invalid Settings values default to Oldest. A new Bookmark
captures the visible order when supplied, otherwise the Settings default.

Changing order prepares the replacement before applying it. For a writable
saved family, the reader commits the preference to that Bookmark, not to
global Settings. Unsaved families and families with received membership
can change order locally without rewriting a saved preference. A failed
change leaves the previous order and content visible. Applying a new order
clears gallery selection and resets the viewport.

The gallery bookmark action uses the shared Kurumi anchor and observes membership
by canonical family identity, including removal and Undo. Related card context
menu actions use a Kurumi dialog because their trigger disappears. Related cards
have no title or reserved title space; their type/count semantics remain. Source
icons and type badges share 24 dp footprints, 16 dp type icons, 4 dp overlay
insets and a 4 dp gap.
The tile's existing 2 dp outer padding is separate from these overlay insets.

## Bookmark organization and compatibility

Native Related families use `RelatedBookmark`, a `ContentGroupBookmark`
with a stored Group snapshot and an optional `preferredOrder`. The
snapshot identifies the family by its `related:<anchorId>` source key.
The unified Bookmark store owns the local record; Bookmark Groups refer
to its integer ID. `CollectionBookmark` is a projection for existing UI
and legacy representations, not a separate membership store.
`LegacyRelatedGroupBookmark` retains records without a proven native
locator. Individually saved Posts remain independent of the family.

Record-based Bookmark transfers support Related records. See
[Bookmark transfer compatibility](bookmark_groups.md#transfer-compatibility)
for versions, organization, validation and import behavior.

Profile hints do not determine family identity or authorize access.
Saved families follow [Bookmark reader selection](bookmark_groups.md#bookmark-reader-selection).
An active viewer retains its captured reader. Recheck access before
committing a pending picker action.

## Bounded metadata

A saved summary, a cover and an opened family are different reads.
Displaying a card does not require loading the entire family. A visible
card without a usable cover may trigger bounded cover discovery through
the authorized reader. Each discovery attempt examines the first page
of at most 40 Posts in the selected order, checks direct membership and
selects an eligible static thumbnail. It does not paginate to find a cover.

Opening the picker reuses an existing local record or creates a
summary-only draft without fetching the family. When available, up to
40 cached members from the authorized source can supply an eligible
static cover. A missing cover does not force a metadata refresh.

Explicit metadata refresh requests the first page of at most 40 Posts.
Danbooru may obtain the exact count separately. The reported total is
not the visible member count. Only direct members passing blacklist,
rating and deleted/banned checks contribute visible metadata. Tag
coverage is complete, partial or unknown. Upload extrema require complete
membership, visibility and upload dates.

A missing cover does not establish that the family is empty, entirely
filtered, deleted or inaccessible. The bounded page may contain no usable
static thumbnail, visibility facts may be incomplete, or the reader may
be unavailable. Do not attribute a failure to a particular filter without
evidence from that filter's evaluation.

Recheck the reader, source revision and visibility policy before accepting
a discovery result. For a Bookmark with received membership, remember the
receiver's cover choice as presentation state; do not rewrite the
publisher's record. An unrelated profile is never a fallback for cover
access. A failed metadata refresh preserves the saved summary; new offline
references can retain unknown metadata.

## Timeline grouping

Browse, Search, Artist, and Topic Feed timelines use the shared grouping projection.
When Related grouping is enabled, an eligible Danbooru Post with verified
parent/child evidence represents its direct family, including a singleton.
Later direct-family members join
that card regardless of distance or appended page. The first thumbnail, position,
and viewer occurrence remain stable; every member retains its original raw index.
Series keeps its five-result lookahead and priority for unfrozen results. Late
metadata never steals a built ordinary, Related, or Series card.

Appearance settings and Timeline View Options offer **Group Related Posts**.
Both edit the same persisted global preference, which defaults OFF and survives
query, source/profile, controller, Selection Mode, and viewer/Back changes.
OFF expands only Related families and restores their individual Related thumbnail
icons; Series remains grouped. Changing the preference does not refetch or modify
the raw list. Selection and explicit family/Series searches always show raw Posts.
Preference changes restore a visible raw member's scroll anchor where practical,
including under pinned headers, and preserve frozen Series representatives.

Related badges show an access-valid cached full-family total when known; otherwise
they show only the Related icon. There is no fallback count, placeholder, ratio,
or extra count request. Tapping still opens the full accessible family gallery.
The family registry is reconstructed from raw Posts and frozen entries on each
projection and is never persisted or shared across timelines.

Browse uses the same projection and bounded Series membership admission as
Search. Mobile trend-tag selections and applied desktop queries update the
grouping session; explicit family/Series queries remain raw.

Topic Feeds resolve Series membership from optional feed-local cached metadata.
Opening a cached feed or changing the Related preference makes no Post or Series
requests. Refresh backfills missing Series metadata; failures preserve loaded
Posts. Older history still requires explicit continuation. Series cache entries
remain source/account scoped and are excluded from backups and sharing.

See the [approved #134 handoff](handoffs/134-related-one-card-group-posts-toggle-2026-11-18.md)
and the revised [global preference](handoffs/134-global-related-grouping-2026-11-18-results.md)
and [Topic Feed](handoffs/134-topic-feed-grouping-2026-11-18-results.md) implementation notes.
The [Browse follow-up](handoffs/134-browse-grouping-verification-2026-11-18.md)
records the missing home-route connection in `e6ccbfbee` and its regression coverage.
The optional exact-parent
Search toolbar action is deferred to #115; combined queries are never treated as
a complete unfiltered family.
