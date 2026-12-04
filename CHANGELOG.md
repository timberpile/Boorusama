# 4.6.3-timberpile.1

## Breaking Changes

- 💾 Full Backup Restores Default to Replace. Choose Merge Where Available to Keep Local Items
- 🔄 Update Older Boorusama Timber Installations Before Importing New Bookmark Backups or Receiving New MiteMite Shares

## Features

- 🗂️ Local Media Library with Backup, Restore, and Metadata Lookup
- 🎬 Rule34Video Support
- 📚 Native nhentai Gallery Browsing
- 🎛️ Customizable Post Viewer Toolbar
- 🔎 Post Filters for Media Duration and Original File Format
- 🔄 Optional Daily MiteMite Sync on Android
- ⚡ Faster Large Bookmark Transfers and Incremental MiteMite Bookmark Updates
- 🎞️ Pixiv Ugoira Playback
- 🎨 Related Illustrations on Pixiv
- ⭐ Favorite Pixiv Artwork and Import Favorites into Bookmark Groups
- 🔗 Match Selected Posts and Find Pixiv Sources Across Profiles
- 📋 Import and Export Data as Text with Optional Credentials
- 🔑 Import Website Credentials
- 🔔 Automatic Backup Failure Notifications

## Fixes and Improvements

- 🌐 Fixed e621 Post Loading, Deep Gelbooru Pagination, and Zerochan Browsing
- 🔒 App Lock Recovery and Preservation of Local Lock Settings During Restore
- 📥 Bulk Downloads Keep Posts Collected Before a Page Fails
- 🧾 Verified Original File Sizes in Post Details
- 🖼️ More Reliable Viewer Preloading, Video Autoplay, and Realbooru Image Sizing
- 🔖 Improved Bookmark Folder Covers and Favorites Sync
- 🗃️ MiteMite Share Cleanup and Shared Folder Recovery
- 📄 Up to 1,000 Posts per Page
- 💬 Collapsible Danbooru Commentary
- 📱 Fixed Repeated Android Notification Navigation
- 📦 Update Saved Export Templates
- 🧰 Easier Debug Log Filtering

# 4.6.1-timberpile.4

## Breaking Changes

- ↔️ Horizontal Post Swiping Replaces Vertical Post Swiping
- ↕️ Saved Oldest Post First Selections in Following Topics Switch to Manual

## Features

- 🔄 MiteMite Sharing for Bookmark Groups and Following Collections
- 🖼️ Redesigned Post Viewer with Immersive and Detailed Views
- 🗂️ Single and Timeline Views for Pools, Series, Related Posts, and Pixiv Works
- 🔖 Nested Bookmark Groups with Saved Posts, Pools, Series, and Related Posts
- 🎨 Pixiv Work Galleries and Separate Work and Page Bookmarks
- ⭐ Pixiv Favorites and Followed Artists
- 📦 Import Bookmarks and Following Topics Without Matching Profiles
- 🧩 Optional Related Post Grouping Across Timelines
- 📅 Recently Added Sorting for Following Topics and More Bookmark and Feed Sort Options

## Fixes and Improvements

- 🔍 Better Double-Tap Zoom and Corner Focus
- ⚡ Improved Timeline Preloading and Refresh Reliability
- 🔖 More Reliable Favorites Sync, Bookmark Covers, and Group Counts
- 📲 Smoother Android In-App Downloads and Updates
- 🔗 Shareable Artist Links and Easier Image Sharing
- 💾 More Reliable Backups and Import Recovery
- 🌐 Fixed Rule34 Website Favorites and Realbooru Following Previews

# 4.6.1-timberpile.3

## Features

- 🎨 Redesigned Artist Page
- 🔖 Redesigned Bookmarking Workflow
- 🔗 Find Shared Pixiv Artwork Across Profiles
- 🖼️ Original Viewer Quality with Progressive Loading
- 🔎 Filter Cached Topic Feed Posts by Tags and Source
- ✏️ Edit and Update Followed Topics from Search
- ↕️ Refine Searches from a Selected Post
- 🎞️ Autoplay for Large Cached GIFs
- 📚 Remember Completed Topic Feed History

## Fixes and Improvements

- 💾 Fixed Android Backup Saving
- 📥 Fixed Bookmark Download Quality and Filenames
- 📂 Fixed Bulk Bookmark Group Actions
- 🧾 Fixed Incorrect and Missing Post Details
- 🎞️ Fixed Bookmark Previews Ignoring GIF Autoplay Settings
- 🧭 Fixed Disappearing Bottom Navigation After Leaving Feeds
- 🔢 Optional Bookmark Count Display
- ✨ Consistent Labels, Icons, and Lookup Results

# 4.6.1-timberpile.2

## Features

- 🧭 Redesigned App Navigation
- 🔎 Redesigned Search with Visual Filters
- 📲 In-App Android Updates
- ❤️ Sync Favorites to Bookmark Groups
- 🌐 Cross-Profile Post Matching
- 🔗 Shareable Post and Search Link Files
- ☑️ Unified Selection and Bulk Actions
- 📂 Search Bookmark Groups and Folders
- 🛡️ Safebooru (Danbooru) Profile Preset

## Fixes and Improvements

- ⚡ Faster Bookmark Browsing and Editing
- 🏷️ Consistent Tag Colors and Styling
- 🖼️ Previews for Untracked Topics
- 🎞️ Improved Realbooru Previews and Badges
- 🛠️ Search, Navigation, and Layout Fixes
- 🧪 Pixiv Marked as Experimental

# 4.6.1-timberpile.1

## Breaking changes

- New app-lock setups default to a 30-second timeout with app-preview blur off. Existing saved choices are preserved; enable Hide App Preview if you want blurred previews.
- The `{id}` download filename token now uses the genuine site post ID. Custom Pixiv templates using only `{id}` can collide between pages; keep `{illust_id}_p{page}` for unique filenames.

## Features

- Bring followed searches, artists, and tags together in Following Topics, with folders and combined feeds.
- Save tags and post information alongside downloads.
- Customize thumbnails with two quick actions.
- Bulk-download posts from Anime-Pictures and Zerochan.
- Use alternate media hosts for each profile.
- Find posts more easily with improved search options, suggestions, and history.
- Improve menus, Settings, and keyboard navigation.
- Add Arabic and Indonesian language support.

## Fixes and improvements

- Support independent copies of Topics, folder filtering and sorting, and actions on selected Topics and folder contents.
- Keep manually followed Topics usable when their queries cannot be updated automatically.
- Save optional TXT or JSON download metadata, with per-task options for bulk downloads.
- Add Danbooru and Sankaku search filters, keyboard-operated tag suggestions, and expanded search history.
- Improve keyboard and D-pad focus, tab order, and navigation across menus and screens.
- Add comment upvotes and cursor pagination on supported Gelbooru-based sites, plus newest/oldest comment sorting on Rule34.
- Keep diagnostic logs with copy/export controls and detailed Cloudflare recovery information.
- Show cache locations and expose completed Android cache files through a read-only document provider.
- Improve favorite-tag and label editing on phones and larger screens.
- Open desktop hover previews from the Info badge instead of the entire thumbnail.
- Improve the embedded Windows browser and add NixOS packaging and a development shell.
- Preserve PIN credentials and saved metatags across profile imports and in-app restarts, including intentionally empty metatag lists.
- Make Topic management consistently target the originating profile and exact Topic copy without changing the active browse profile.
- Preserve healthy feed sources and cached posts when another source fails; reject stale pages after Topic or profile changes.
- Improve Topic update status, folder-feed initialization, cache clearing, and backup/import compatibility.
- Refine bookmark-removal Undo feedback and keep bookmark views synchronized after changes.
- Improve Cloudflare challenge detection, redirects, recovery dialogs, and secure cookie transfer.
- Prevent automatic replay of favorites, votes, comments, and other state-changing requests after errors or challenges.
- Improve request pacing, Retry-After handling, cancellable waits, HTTP/2 transfers, and automatic gzip handling.
- Use the current Rule34 JSON listing API with authenticated, paginated, and empty-result handling.
- Fix Sankaku date filters, tag categories, duplicate tags, search-limit messages, and expired-session recovery.
- Fix Shimmie2 media formats and load optional favorite status without blocking browsing.
- Correct Nozomi tag counts and byte-range response handling.
- Resolve fresh Anime-Pictures download links and improve Zerochan/Asiachan API and HTML media resolution.
- Report unavailable Zerochan originals instead of silently downloading a smaller variant.
- Preserve genuine source post IDs in links, metadata, and download filenames; avoid missing-ID and duplicate batch filename collisions.
- Keep download metadata aligned with the actual saved file, selected quality, resolver fallback, and bookmark origin.
- Retry failed metadata separately without downloading media again; prevent conflicting sidecar overwrites and false failure notices after success.
- Improve bulk-download finalization, background completion recovery, statistics, and notifications.
- Keep bookmark downloads and image preloads on the originating profile's media host rules without forwarding unrelated credentials.
- Preserve profiles with unknown thumbnail actions or invalid optional media-host settings and show import warnings.
- Include stored favorite tags in full backups even before their editor has been opened.
- Keep search controls usable above the keyboard and suppress obsolete results and errors during refreshes or profile changes.
- Unify post and tag menus; close one menu or dialog layer per Back/Escape action and prevent tap-through when switching menus.
- Prevent badge and score overflow on very short thumbnails while preserving quick-action and favorite-heart animations.
- Respect thumbnail quality and GIF autoplay settings, keeping oversized or unverified GIF originals static.
- Add working image Retry controls without interfering with post opening or selection.
- Keep video posters visible until the first rendered frame and improve cached WebView playback and cleanup.
- Preserve active video and temporary share files during cache cleanup.
- Improve zoom, image panning, page swipes, and volume-key post navigation.
- Keep video time labels readable and ignore media keys while the viewer is locked, hidden, or editing text.
- Improve AVIF decoding on the web and network image paths.
- Prevent the What's New dialog from reappearing after it has been dismissed.

# 4.5.0-timberpile.5

## Breaking changes

- New bookmark and pinned-search exports require this version or newer to import. Exports from `4.5.0-timberpile.4` remain supported.
- Removing a bookmark from its last group now deletes it instead of leaving it ungrouped. Viewer removals offer Undo.
- Bulk bookmark-detail recovery is now available only in development builds.

## Features

- Organize bookmark groups and pinned searches in nested folders.
- Replaced bookmarks `No group` with a permanent `Default` group.
- Improved bookmarks timeline search.
- Sort bookmarks by upload date or bookmarked date.
- Add settings search.
- Trim GIFs in a dedicated editor with automatic loop refinement.
- Switch profiles from the selected-tag overflow menu while keeping your search.
- Customize export filenames.
- Increase max backups count to 90.
- Improve posts-per-page picker.

## Fixes and improvements

- Reopen the same shared export on Android without restarting the app.
- Fix Danbooru Explore and favorite-group previews.
- Prevent taps from passing through dismissed context menus.
- Fit long page and bookmark group titles.
- Improve performance when swiping through posts.
- Fix massively degraded performance with large cache count.
- Improve image-cache maintenance and favicon retention.
- Clarify some UI text.

# 4.5.0-timberpile.4

## Breaking changes

- Automatic refresh for pinned searches and following feeds is now enabled by default while the app is open. Adaptive checks start at 24 hours, normally require Wi-Fi or Ethernet, and pause in battery saver. Disable them in Pinned Searches & Feeds settings; existing disabled choices are preserved.
- Reselect your Android automatic-backup folder to grant persistent access.
- Bookmark images now use the shared image cache. Previously cached bookmark images are not reused and may need downloading again; cached images can be removed when storage limits are reached.

## Features

- Create, trim, resize, save, and share GIFs from videos on Android.
- Add previews, renaming, and sorting for following-feed sources.
- Add feed refresh controls and detailed refresh status.
- Set thumbnail and post-viewer quality independently.
- Configure a shared image-cache storage limit.
- Recover missing bookmark details in bulk with resumable maintenance and a copyable diagnostic log.
- Review import changes in a compact, expandable hierarchy.

## Fixes and improvements

- Fix Android export saving and persistent automatic-backup folder access.
- Preserve local bookmark-group names when updating imported groups.
- Update bookmark-viewer controls immediately after group removals.
- Make bookmark filters more compact and scrollable.
- Prioritize active browsing over automatic site requests.
- Recognize equivalent website URLs when checking profile capabilities.
- Preserve saved post metadata and standardize thumbnail indicators.
- Display complete release notes, including categorized sections.

# 4.5.0-timberpile.3

## Breaking changes

- **Existing profiles, pinned searches, following feeds, and bookmarks from older versions are not migrated and will no longer appear.**
- Older profile and bookmark exports are no longer supported.
- Bookmark imports now require a matching site profile.
- Scheduled refresh for pinned searches and feeds is disabled; use manual refresh.

## Major changes

- Redesign data export, import, and sharing.
- Make it easier to review imports before applying them.
- Open shared export files in Boorusama and transfer data between devices more easily.
- Add an AnimeBoxes export converter.
- Add quick setup for popular sites.
- Improve pinned-search editing, folders, and sorting.
- Improve presentation and usability of pinned folders and following feeds.
- Improve navigation and gestures in the post viewer.
- Simplify sharing, copying, and saving posts.

## Fixes and improvements

- Avoid duplicate bookmarks across profiles and keep them when image links change.
- Fix full-size images on Realbooru.
- Fix Rule34 loading after completing a security challenge.
- Improve artist and uploader previews.
- Add artist following in Danbooru post details and clarify favorite-group actions.
- Simplify search controls and keep typed searches when pinning.
- Show upload dates and allow blacklist filters to collapse.
- Fix profile editing and merging imported bookmark groups.
- Fix full exports when some app features have not been used yet.
- Recover missing bookmark details automatically when opening posts.
- Preserve AnimeBoxes folder names and simplify import profile selection and messages.

# 4.5.0-timberpile.2
- Unlock Boorusama Plus features for every installation
- Add Pixiv support
- Add bookmark groups for organizing and browsing saved posts
- Add pinned searches with folders, bulk entry, cached previews, refresh status,
  and sorting by the latest matching post
- Add following feeds with quality-aware cached previews, incremental refresh,
  and swipeable posts that retain their source site's details and actions
- Let bookmark collections mix posts from different sites while retaining each
  post's native details, favorites, votes, comments, and related actions
- Improve image viewing with comic-strip scrolling for tall images, automatic
  original loading on zoom, snap-to-fit, and a new double-tap zoom cycle
- Load additional search results earlier and at a consistent scroll distance
- Improve Gelbooru-family video thumbnail quality
- Add new Boorusama Timber app icons

# 4.5.0-timberpile.1
- Establish the Boorusama Timber app identity and Timberpile release/update channel for this fork.

# 4.5.0
- Add support for Nozomi
- [Sankaku] Add favorite support
- [Suzurubooru] Add pool and comments support
- [Danbooru] Support displaying comment emojis and wiki content
- Add last-page jumping for sites that support it
- Improve Dtext rendering
- Improve post details copy action with more media and link options
- Improve Cloudflare/DDOS challenge handling
- Improve data transfer reliability

# 4.4.0
- Custom profile icon
- Instant feedback when favoriting or voting
- [Eshuushuu] Support login, user profile, comments
- [Danbooru] Added confirmation dialog before modifying favorite groups
- Captcha dialog now auto-dismisses after challenge is solved
- Various bug fixes for some sites

# 4.3.0
- [Gelbooru 0.2, Shimmie2] Add login and favorite support
- Add random sort option for bookmark
- Add a button to lock screen when viewing video, also keep screen awake during video playback
- Double tap on the left/right side of the screen to seek backward/forward in video player
- Cache video by default for smoother playback, can be turned off in global/profile settings
- Add WebView and MPV as alternative video player engines
- Add a button to browse uploads from a specific uploader in post details
- Add support for Eshuushuu  
- Support override image viewer settings with profile-specific settings
- Long press on the download button will show more download options

# 4.2.0
- TikTok swiping support in image viewer
- Improved backup system with batch export/import and automatic backup support
- Improved haptic feedback throughout the app
- Grouped tags by category for a few sites that previously didn't support it
- Copy image to clipboard functionality
- New grid size options: "tiny" and "micro" for more compact viewing
- Enhanced multi-select functionality across multiple screens
- Removed all analytics/tracking
- Added Hybooru support
- Bring back support for a certain site that previously had data parsing issues
- Added basic syntax highlighting for raw tag queries
- Various UI/UX improvements, translation update and bug fixes

# 4.1.0
- Add profile-specific blacklist
- Support adding custom blacklist tags for each individual bulk download task and template
- Support adding raw query directly to favorited tags
- Add a new option to put the search bar at the bottom of the screen
- Add support for Idol Sankaku
- Add Android's monochrome icon variant
- Add a new grid's popup menu for easier access to various actions
- Bookmark listing screen is now using the same layout as other screens
- Bookmark's images are now using a separate storage so clear cache won't affect them
- Add Italian translation

# 4.0.0
- Introduce Boorusama Plus that unlocks additional features like theme, home screen, layout customization, and more.
- Major image viewer and video player overhaul.
- Make the app more responsive on larger screen devices.
- Improve bulk download with more features like download list, download history, templates, and more
- Proxy support (HTTP, SOCKS5).
- Add a new image list layout: Classic.
- Add a new backup method to quickly transfer data between devices in the same network.
- Add a new option to automatically fetch notes when viewing a post.
- Add a new option to keep search bar visible when scrolling.
- Support navigating between posts using volume keys.
- Various bug fixes and UI/UX improvements.

# 3.22.6
- Minor scrolling/swiping tweaks.
- Fix data loading issue on certain sites
- Add a new experimental video player engine that has better performance for certain devices and video formats. Can be enabled in settings.
- Attempt to bypass firewall protection for some sites.
- Update translations for Turkish, French, Chinese, Ukrainian.
- Add new languages: Tamil and Korean.

# 3.21.0
- [Danbooru] Add an option to hide banned posts
- Add support for Hydrus Network and anime-pictures
- Add a new booru profile option to include extra tags in every search
- Redesign bulk downloader, remove legacy download method
- Support swiping between images when in landscape mode
- Hide system UI when UI overlay is hidden in image viewer
- Fix an issue where changing orientation will cause the home page to reset
- Fix a few issues when viewing notes
- More UI/UX improvements to desktop version
- Minor bug fixes, UI adjustments and translation updates

# 3.20.0
- [Szurubooru] Support post voting and tag colors
- [Danbooru] Add a saved search context menu
- Adding multiple tags in one search and raw tag query is now supported
- Ignore blacklisted posts when bulk downloading
- Experimental support for custom image listing settings for each profile
- Fix import issue on older Android devices
- Add a rotate button when viewing original size image on desktop version of the app
- Update translations for Chinese, German, Urkrainian, Turkish, and Romanian
- Bug fixes and UI adjustments

# 3.19.1
- Fix download issue on Android 10
- Fix incorrect post count on some sites

# 3.19.0
- [Gelbooru 0.2.5] Add support for favorites, you will need to provide additional information in the profile for it to work
- Experimental download support to specific SD card folders
- New option to change slideshow mode
- Add an option to mute video by default
- Tag blacklisting is now case-insensitive
- Various bug fixes and UI/UX enhancements

# 3.18.1
- Fix an issue where downloaded images won't show up
- Show file path when a download is completed

# 3.18.0
- Add a Download manager where you can view and manage all your downloads for each session
- Enable download configuration for Szurubooru, Zerochan, shimmie2 and Philomena
- Each profile now can have its own download location
- Add a new `search` token for download filename formatter to include current search
- Android's Edge to Edge Mode is now enabled by default
- Improve image loading speed for some sites
- Minor bug fixes and UI adjustments

# 3.17.0
- Add Reduce Animations option in settings
- Add Image Viewer settings
- Minor bug fixes, UI adjustments and translation updates

# 3.16.0
- Add slideshow
- Allow users to remove all booru profiles
- Add a context menu for various places that display tags
- Various bug fixes and UI adjustments

# 3.15.2
- Add a way to bypass Cloudflare's anti-bot protection so some sites can be accessed again
- Attempt to fix blacklisted tags not working properly on some occasions
- Fix an issue where download notifications got stuck with random progress

# 3.15.1
- Fix a bug on landscape tablets that prevents users from searching.
- Fix a bug that causes autocomplete to not show up on some devices.
- Fix an issue where download notifications won't show up as completed on some devices.

# 3.15.0
- Track download progress in notification
- Add an option to blur explicit content when viewing posts
- Allow playback speed adjustment for videos
- Fix an issue where viewing video in landscape mode won't show the video controls
- Minor bug fixes and UI adjustments

# 3.14.1
- Fix an issue where bulk download won't start on some sites
- Minor bug fixes, UI adjustments and translation updates

# 3.14.0
- Allow users to delete the current selected profile
- Add a new accessibility page in settings
- Add some new options for boorru profiles
- Add a sort button for blacklisted tags page
- Support zooming in on videos using double-tap and pinch-to-zoom gestures
- Add a System theme
- Fix an issue with biometric lock not working properly on some devices
- Bug fixes, UI adjustments and translation updates

# 3.13.1
- Fix some color issues with light theme
- Attempt to fix an issue where the app fails to start up on some devices (again...)

# 3.13.0
- [Gelbooru] Support loading notes and child posts
- [Zerochan] Initial support for tag coloring
- [Danbooru] Fix grey screen issue when an API key is missing needed privileges
- Fix an issue where tapping on a tag won't search automatically
- Fix sharing image option disappearing on the first time it's used
- Attempt to fix an issue where the app fails to start up on some devices (again)

# 3.12.5
- Fix data loading issue on some sites
- Attempt to fix an issue where the app fails to start up on some devices

# 3.12.4
- Add translations for Thai and Norwegian Bokmål
- Add a way for users to report issues and contact the developer
- Fix an issue with importing/exporting bookmarks

# 3.12.3
- Add an error screen with information when the app fail to start up
- Fix an issue in shimmie2 where images are downloaded without an file extension
- Fix a bug that prevents grid's header from showing up in some sites
- Sharing image will now include the image's extension properly
- In paginated mode,refreshing the page will refresh the current page instead of going back to the first page

# 3.12.2
- Add a new profile option to show artist name in the image grid
- Included an option to adjust the image's aspect ratio for standard grid
- Expanded the range of values for posts per page selection.
- Bug fixes.

# 3.12.1
- Remove redundant phone permission
- Notification permission is now not required to download images
- Allow user to remove custom download location.
- Fix an issue where notifications stop showing after a while. Clear the app's data or reinstall the app are required.
- Fix performance issues when the user has a lot of blacklisted tags
- Minor bug fixes and UI adjustments

# 3.12.0
- Support Szurubooru
- Allow gestures and preview image's thumbnail button to be customized for each profile
- Add options to adjust the image grid padding and image viewer's UI overlay
- Improve the search page to make it more convenient to use
- Bug fixes and performance improvements

# 3.11.0
- Show original source for bookmarked posts and allow tapping on a tag to search for it
- Add a custom option for advance rating filtering
- Add a 'source' metatag for blacklisting posts with a specific source e.g. `source:*example.com* score:<0`
- [Moebooru] Allow logged-in users to favorite posts and view their favorites
- Improve the performance on certain sites
- Bug fixes and UI adjustments

# 3.10.1
- Add a toggle for changing page indicator postition
- Performance improvements and bug fixes

# 3.10.0
- Introduce swipe gesture for paginated mode.
- Enhance user experience for favorite tags with improved UI and additional options.
- Integrate Weblate for translation.
- Address issue where sound won't play on WebM files.
- Overall UI/UX improvements.

# 3.9.2
- Fix an issue where webm files cannot be played.
- Fix tag highlighting not working on some sites.

# 3.9.1
- Add an option to hide bookmarked posts from search results.
- Bug fixes and UI/UX improvements.

# 3.9.0
- Support exporting/importing booru profiles and settings.
- Centralize all export/import options into a new section in settings.
- Display more information in file details.
- Add an 'uploaderid' metatag to filter posts by uploader ID.
- Enable swipe-from-edge gesture to navigate back on most pages.
- Address several issues with the video player.

# 3.8.1
- Fix an issue where the download won't start in bookmark details.
- Add a button to display some statistics for the current query.
- Fix the crash issue on some devices using Android 8 and below.

# 3.8.0
- Migrate to Material 3, support dynamic theme color for Android 12+
- Show more information in bookmark details
- Add more privacy focus features like incognito keyboard, biometric lock
- Add an option to duplicate a profile
- Add an option to clear image cache on startup
- [Danbooru] Add a button to show a post version history
- [Gelbooru] Add a favorite tab
- A lot of bug fixes and UI adjustments

# 3.7.1
- Add a mute button for videos
- Add an option in profile settings to change default image resolution
- Minor bug fixes

# 3.7.0
- Introduce custom filename formatting for downloaded files, which you can find in profile settings.
- Improve bookmark management, you can now filter and sort bookmarks.
- Allow the import/export of bookmarks as a file.
- Make search suggestions more responsive.
- [Danbooru] Add artist search page.
- Performance improvements and bug fixes.

# 3.6.0
- Add tag highlighing for various sites
- [Danbooru] Add support tag editting
- Fix an issue where downloading a video would result in an image file for some sites.
- Performance improvement and bug fixes

# 3.5.3
- Add Data and Storage settings
- [Gelbooru V2] Add tag highlighting in post details
- Resolve an issue with certain sites not functioning on Android 7 and below
- Address several minor bug fixes

# 3.5.2
- Fix reordering profiles not working again
- Fix filter won't be applied properly
- Add a default new when creating a new profile
- Update Spanish translation

# 3.5.1
- Minor bug fixes

# 3.5.0
- Add support for Gelbooru V1, Sankaku, Philomena, Shimmie2
- Support export bookmarks as file (Will add import feature in the future)
- [Zerochan] Allow bulk download
- [Danbooru] Add basic Dmail support
- Add a button to move to search page from favorites page
- Fix bulk download not working on some devices
- Fix image failing to load on some sites
- Fix reordering profiles not working properly
- Various bug fixes and UI adjustments

# 3.4.1
- Fix an issue where some buttons are not tappable
- Fix a bug that causes images to not load properly when switching between tabs

# 3.4.0
- [Danbooru] Add Profile page
- [Moebooru] Show parent/child posts in post details
- Add an option to import/export blacklisted tags as text
- Add support for all Gelbooru v0.2 sites (hopefully)
- Add support for Zerochan
- Only auto-blacklists censored tags on Danbooru, not other Danbooru-based sites
- Fix an issue where video don't display duration on some sites

# 3.3.5
- Fix an issue from the previous update that causes some sites to not load properly
- Minor bug fixes

# 3.3.4
- Fix an error that causes a certain site to not load properly
- [Danbooru] Add censored tags to the default blacklist if the user doesn't have the privilege to view them.
- Minor bug fixes.

# 3.3.3
- Autoplay MP4 videos.
- Add a button to retry a failed/canceled download in bulk download page
- Introduce a `downvotes` metatag to the global blacklist for filtering posts with more than a specified number of downvotes (e.g. `downvotes:>5`).
- Enhance loading speed in specific scenarios.
- [Danbooru] Enable users to share any links and redirect them to the upload page.
- Resolve an issue causing the app to crash when consecutively opening multiple videos.

# 3.3.2
- Include some text to make configuring sites less confusing
- Reintroduce video handle for skipping forward and backward.
- Show download toast when a download starts

# 3.3.1
- Fix an issue where a certain site does not parse data correctly.
- [Danbooru] Show artists' URLs on the artist page.
- Minor UI adjustments.

# 3.3.0
- Groundwork for desktop version
- Move all items in the bottom navigation bar to the side drawer
- Update overall UI, UX for creating/editing/selecting sites
- Blacklisted tags are now can be turned on/off in image list
- Global blacklisted tags are now using Danbooru's blacklist syntax. Also support filter using rating and score
- [Danbooru] Add related tags and tag cloud 
- Minor bug fixes and UI adjustments

# 3.2.1
- Fix an issue that causes users to be unable to select a download folder if the app is installed in a different user space
- Minor updates to Chinese (Simplified) translation

# 3.2.0
- Initial forum support for Danbooru
- Add comment support for Gelbooru
- Revamp the details page for Moebooru to match the other sites
- Add a recently popular tab for Moebooru
- Streamline the booru site selection process
- Revamp the UI for tag list
- Fix an issue where changing the booru site won't register until the app is restarted
- Fix an bug where blacklisted tags are not properly applied
- Add Chinese (Traditional) translation and update Spanish translation
- Minor UI adjustments and bug fixes

# 3.1.0
- Add support for e621/e926
- Add some translations for Turkish and Ukrainian
- Add and update translations for French and Chinese (Simplified)

# 3.0.3
- Adjust the sensitivity of the swipe to dismiss gesture
- Fix an issue where you can't tap on the translation notes
- Add a highest quality option for choosing image quality
- Update translations for German and Portuguese (BR)
- Fix a few UI glitches

# 3.0.2
- Fix a bug where '-' and '~' search operators don't work
- Add a quick action context menu for adding tags to global blacklist in post details
- Add a page input field when using pagination
- Add translation for Portuguese (BR)
- A few minor UI adjustments and bug fixes

# 3.0.1
- Fix display issues on tablets
- Various bug fixes

# 3.0.0
- Support other boorus sites
- Redesign details page
- Improve performance when loading images
- Bulk download is now out of beta, no need to stay in the screen to keep the download going
- Add a translation project for the app

# 2.11.2
- Fixed broken thumbnails

# 2.11.1
- Fixed issue with bulk download permissions not being granted correctly
- Resolved issue with bulk downloads not showing any progress
- Temporarily disabled related tags in the search page 
- Fixed some network security issue

# 2.11.0
- Add a user details page
- Add a new settings for performance
- You can long press a tag to quickly add it to blacklist in post details
- Add a view comments button in context menu
- Add compatibility support for Android 13
- Use higher quality images for animated posts' thumbnails

# 2.10.0
- Add support for favorite groups
- Add a search bar in search history page
- Reduce memory usage when loading images
- Fix a bug where pick a previous item with multiple tags in history will be meshed into 1 tag
- Fix the API access denied issue

# 2.9.0
- Replace preview menu with context menu when long press an image  
- Add a mode where you can select multiple images at once to perform actions on them. You can find it in the context menu  
- Open search page will now auto focus the search bar. You can turn it off in search settings  
- Add a rotate button in full image view  
- Partially support Japanese language  
- Show more useful error messages
- Fix an issue where download failed to start when using experimental download method  
- Fix a bug that caused pages to be skipped when browsing character/artist posts  

# 2.8.4
- Remove Curated section
- Posts with Flash format are hidden because the app can't play Flash files at all
- Minor compatibility fixes with animated posts

# 2.8.3
- Images in pools are now sorted in decreasing order, which means newer images are showed first
- Slightly increase pool loading speed
- Tapping on favorites count now will show a list of users that favorites a post correctly
- Fix an issue where pool cover images cannot be showed
- Fix a bug where the app failed to search for any tag combination that has fewer than 60 items 

# 2.8.2
- Fix an issue where images failed to load

# 2.8.1
- Fix an issue where search history cannot be cleared
- Fix various internal errors

# 2.8.0
- Improve overall performance when loading images
- Persist date selector at bottom in explore page
- Support pagination for search page
- Make search bar in search page scrollable
- Prevent adding duplicate tag in search page
- Show total results when searching for images
- Add a new screen to manage history tags
- Minor UI adjustment
- Fix an issue where user can't move cursor in search bar
- Fix an issue where only 20 translation notes can be loaded

# 2.7.0
- Add saved search. 
- Revamp post details, show more information by default.
- Add a button to switch to a gallery mode that focus only on image.
- Add a quick favorite button in image list.
- Add a button to view post in browser
- Add favorite tags. Now you can save your frequently used tag at ease. Support import/export tag string as text.

# 2.6.1
- Fix a bug where a download will fail if copyright tags are not present.

# 2.6.0
- Introduce bulk download images (BETA).
- The app now use masonry layout to display images.
- Allow deleting individual history tags
- Add a button to open up quick action menu for selected tags in search page.
- Buttons in character/artist page will stay in place when the body is scrolling up
- Increase animation speed when swiping between posts
- Add a "Changelog" section in Settings.
- Remove grid preview in Settings because it's a pain to maintain :(
- Fix an issue where zooming the image will also zoom all the buttons
- Fix a bug where favoriting a post that has a parent will cause blank screen

# 2.5.2
- Fix a weird issue where opening up a keyboard on the search page will make things slower to load.
- Fix an issue on the detail page where swiping left and right will cause the pools text to disappear and reappear 
- Fix a bug that causes the search timeout to be very slow to appear
- Fix a bug on the detail page that will make the screen appear blank when tapping on one of the preview images.
- Make the favorite button and vote buttons more responsive to input.

# 2.5.1
- Fix a huge bug that prevents logged-out users to see anything
- Fix an issue where the quick filters on top of the home page and search page don't work
- Fix an issue with typing quickly and press submit in the search bar won't display the result properly
- Fix the circular scrolling bug in Explore/Most Viewed page
- Minor UI adjustment.
- Add Belarusian translation.

# 2.5.0
- Add post voting for logged in user
- Add a "Hot" section on Explore page
- Add an option to switch to an alternative download method
- Make metatags easier to access on the search page, also list today's most trending tags.
- Show more stuff on the detail page.
- Tap on vote count and favorite count to see who favorites/votes for that post. 
- Add Russian translation.

# 2.4.0
- Highlight search terms in suggestions
- Add a favorite button in the image context menu
- Fix an issue where suggested tags on the search page aren't displaying properly
- Minor UI adjustments

# 2.3.0
- Support landscape mode, recommend for tablet users
- Improve tag search speed
- Show past searches in the suggestion
- Minor UI, UX adjustment
- Bug fixes and optimization

# 2.2.0
- Add a quick action to add a tag to the blacklist
- Add an option to edit a blacklisted tag entry
- Whitespace is automatically converted to underscore in the search bar so you don't have to manually type it.
- Add a home button to make it easier to get back to the home screen
- Add an option in settings to use original quality as default when viewing the image in full view
- Fix an issue where the parent-child UI won't display properly
