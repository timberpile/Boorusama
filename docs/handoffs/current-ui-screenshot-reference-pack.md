# Current app UI reference package

Owner request recorded 2026-12-09. Documentation branch: `maintenance/topics-bookmarks-engine-research`. Runtime last checked: `develop@69e38996e651dc4baf4899695c81862a8ad3ab0c`; refresh before capture. The owner found the previous HTML search prototype visually unlike the app. It is an interaction exploration, not an accepted visual reference.

## Goal and scope

Produce one self-contained ZIP of actual current-app screenshots and concise source/layout evidence, sufficient to rebuild the search/filter/timeline mockup faithfully. Capture what exists, including inconsistencies and missing controls; do not implement the proposed unification or make the screenshots look like the HTML prototype.

Read current `AGENTS.md`, applicable repository skills, `docs/development_workflow.md`, `docs/android_emulator.md` and the relevant UI documentation. Use the existing local development environment. This is a local reference-capture task, not authorization for runtime changes, cache restoration, remote favorite mutations, issue/PR creation, pushes, merges or branch deletion. Commit task-owned scripts/reports locally if needed; keep the image package in durable ignored artifact storage and give it to the owner for upload to the design conversation. Do not publish screenshots to a public service.

Inspect existing sessions/worktrees before starting. Use an existing legitimate capture worktree or an isolated `maintenance/current-ui-reference-capture` branch based on current develop. The documentation branch is only a source of instructions, not the runtime base. Never reset, switch or overwrite another worker's checkout. If the owner designates a newer local app build, identify it explicitly and keep its evidence separate from develop; do not merge feature branches just to collect examples.

## Fixed owner constraints

- Optimize the design and this acceptance baseline for **100% text and display scale**. No enlarged-font/zoom matrix, special large-text layout or 150% counter fallback is required. Ordinary phone/tablet/desktop width differences at 100% still matter. This capture task does not change application text-scaling behavior or delete existing tests.
- Preserve the actual Timeline Toolbar height. Where two counts are shown in the proposed design, use equal font size/weight and a subdued secondary color. Capture today's implementation honestly even if it differs.
- Preserve Default, All and current MiteMite placement. Direct Home bookmarks remain deferred.
- Bookmark cache separation concerns media bytes, not a return to the old reduced Bookmark metadata format. Preserve the current engine-native record/snapshot representation and typed identities. This capture task must not implement cache changes.

## Capture setup and provenance

Use one available authorized Android test emulator as the main reference, at its normal device density and 100% font/display settings. Record screen pixels, logical viewport, density/device-pixel ratio, OS/API, font scale, display-scale setting, orientation, locale, theme and relevant app layout preferences. Default device density is not necessarily 160 dpi; do not invent a universal density. Verify the running app's package/flavor/version and APK/build provenance against the recorded source commit. Do not silently use an unrelated installed build.

Follow the exact-serial lease/renew/release rules and Maestro MCP workflow. Device discovery is not permission to use a physical device. Preserve existing accounts/data, do not uninstall or reset, and do not install an incompatible APK. Use existing test profiles; read only necessary ignored credentials and never copy them into the package. When no suitable emulator/account is available, capture independent surfaces and report the precise gap; do not fabricate screenshots. Restore temporary device/app settings and release the lease on exit.

Keep the same main viewport, locale and theme across engine comparisons. Capture a small representative light-theme set and one wider/tablet layout at 100% when available. Capture actual desktop search using an already-supported runnable target if available; a resized Android view is not desktop evidence. Do not build a new platform workflow for this task. Record unavailable targets without blocking the main package.

Use non-sensitive, non-explicit sample content. Prefer ordinary navigation and safe existing test data. Synthetic local groups/media may be added only to a disposable test dataset through existing supported flows; record them as seeded data and preserve unrelated data. Do not toggle remote favorites, follow accounts, publish MiteMite content, or modify live subscriptions to manufacture a state. Opening received content can affect local read state: use a disposable fixture or record and safely restore any task-owned changes.

## Coverage: current surfaces, not invented features

Start with a short source inventory linking route/screen -> concrete search/editor widget -> toolbar -> result grid. Inspect other registered engines for distinct presentations. Reuse an example only when source inspection confirms the same rendering and relevant configuration; explicitly map omitted duplicates to their representative. Account/client API reuse alone does not establish UI equivalence.

| Area | Required current-app examples |
| --- | --- |
| Browse and Search | Danbooru empty Browse and committed Search, including its tag suggestions and existing extra result/action rows. Corresponding populated searches on Rule34, Gelbooru, Pixiv Works, nhentai Galleries and Rule34Video. Include other engines where the inventory finds a materially different layout. |
| Favorites | Danbooru, Pixiv, nhentai and Rule34Video: ordinary list, single selection and multiple selection. Record existing sort/privacy/filter controls and missing actions without fixing them. |
| Artist and native member lists | Danbooru Artist and comparable artist/tag/account pages on supported other engines; distinguish artist from character/account identity. Representative Series/Pool/Related member timeline, Pixiv Work timeline and nhentai Gallery timeline where present. |
| Bookmark navigation | Home with local and subscribed sections visible; All Bookmarks; a group with direct entries and children; Structure versus All/subtree mode. Show current Default/All placement and mixed Post/Work/Gallery/group cards. |
| Bookmark filtering | Existing local query editor, suggestions, source filter, active conditions, sort and view options. Do not add a nonexistent Advanced or type selector just for capture. |
| MiteMite | A received group and available subtree view: ordinary timeline, existing read-filter menu if present, and states in which the reported filter is absent. Read-only and source presentation must remain visible. Missing fixture/state is a documented gap, not permission to alter a real subscription. |
| Local Media | Ordinary library, committed tag query, suggestions, available advanced/media conditions, import action, and selection. No actual import is needed merely to show its entry point. |
| Following | Topics/folder overview and cached Topic Feed, including its existing local filter/search and toolbar. Distinguish cached filtering from remote search and history continuation. |
| Pickers and simple searches | Post and native-Group Bookmark picker, navigated group, bulk Add/Remove and one-shot destination picker; profile/source picker and Settings search. Include other simple filter-field families discovered by the inventory. |
| Detail context | Current Boorusama Pixiv Work Details with title, creator, tags, description and actions, plus a representative Danbooru details comparison. These are Boorusama screenshots, not a substitute for an external Pixiv-app design reference. |
| Cache settings | Current storage/cache usage, limits and clear-action presentation. Open only non-destructive menus; do not clear caches. |

For each distinct search family capture the useful states, not every possible Cartesian combination: unfocused/resting; focused with keyboard and suggestions; committed query with multiple selected conditions; chip edit/remove; Advanced/filter panel open where it exists; sort/source/profile/overflow menus; single and multiple selection where relevant. Include real zero/loading/error states when safely available. Do not induce network failures or label a frozen loading screen as a stable layout.

For representative timelines capture top, scrolled down, slight upward scroll and return-to-top, so toolbar/search/header visibility and spacing can be understood. Include the Favorites exception and a Bookmark group with subgroup cards. Record the steps and which regions moved; a few ordered screenshots are sufficient. An optional short sanitized recording can supplement them, not replace full-resolution stills.

## Image quality and layout evidence

Keep native-resolution full-screen PNGs without rescaling, decoration or drawn controls. Do not crop away system bars, navigation, keyboard, selected-filter rows or surrounding content in the main images. Additional 1:1 crops of the top region/menus are useful, but must point back to the full screenshot. Contact sheets are previews, not the originals. Never redraw, generate or retouch UI to fill a missing state.

Avoid private usernames, queries, notes, account identifiers and notifications before capture. If unavoidable, redact only sensitive pixels in the outgoing copy and label it; exclude the unredacted counterpart from the ZIP. Inspect every outgoing image, index, hierarchy dump and report. Never include credentials, cookies, tokens, private URLs, full device inventories or font files.

Add a concise `layout-notes.md`: actual row order, search-field and toolbar heights, gaps/padding, typography/weight, icon dimensions, surfaces, corner radii, alignment, popup anchoring, fixed versus horizontally scrolling areas, and representative scroll/focus/Back behavior. Distinguish measured screen pixels, logical dp and values read from source. Label estimates; do not infer a color/size solely from the old HTML. Link the relevant widgets/theme tokens and line ranges at the captured commit. Include enough geometry to align a future HTML reconstruction with the original screenshot.

## Package and validation

Create `boorusama-current-ui-reference-<date>-<shortsha>.zip` under durable ignored workspace artifacts. It should contain:

- `README.md`: actual build/source provenance, setup, how to open the package, fixture limitations and missing/blocked captures.
- `index.html`: offline clickable gallery grouped by engine/surface/state, linking relative paths to full-resolution images; no external dependencies.
- `manifest.json`: for each image, stable capture ID, relative filename, area/engine, route/state, sanitized reproduction steps, environment profile, actual build commit, seeded/live-data flag, redaction flag, dimensions, SHA-256, and relevant source paths. Repeated environment details can use a shared profile ID.
- `screens/`, optional `crops/`, labeled `contact-sheets/`, `layout-notes.md` and a concise `coverage.md` matching this inventory. Coverage is evidence for this capture run, not a new task tracker.

Verify the archive opens, every index/manifest link resolves, images are nonblank and match their captions, dimensions/checksums are correct, secrets are excluded, and all omissions have reasons. Check full-size samples, not contact sheets alone. Deliver the ZIP as an attachment when supported; otherwise provide its exact existing local path and ZIP SHA-256 for the owner to upload. A path or gallery alone is not delivery of the image bytes. Do not claim app regression or feature acceptance from screenshots. There is no reason to run the full app suite solely for image collection.

Report the actual runtime commit, capture count, covered families, remaining gaps, local report commit if any, and whether state/settings were restored. Stop after the package; the design revision happens after these references are reviewed.

## Separate cache follow-up constraint

The owner reports that a dedicated Bookmark media cache existed and was removed. Before a future authorized cache implementation, inspect Git history to locate its addition/removal commits and identify reusable cache management, routing, usage/limit/clear UI and tests. The historical claim and reuse extent were not independently verified in this handoff. Reuse compatible parts selectively; do not revert/cherry-pick the old implementation wholesale. In particular, never reintroduce its stripped-down Bookmark metadata DTO, discard current engine-native fields, change content identities or regress native Work/Gallery records. Keep auth/access/rendition isolation and current persistence/backup guarantees. History research is not a prerequisite for delivering the screenshots.
