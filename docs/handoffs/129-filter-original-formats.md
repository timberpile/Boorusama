# Original format filtering verification

[Issue #129](https://github.com/timberpile/Boorusama/issues/129) adds File Type and Media Type to the existing Search Options and the collection timeline controls. File Type matches any selected original format. Media Type filters loaded Images, Videos, or GIFs. The filters combine with each other and the existing search conditions using AND.

Public metadata probes on December 2, 2026 confirmed the complete JPEG and PNG selection on Danbooru, e621, e926, and Derpibooru. The Danbooru probe used independent known JPEG, PNG, and GIF results. The combined format predicate returned both selected originals and excluded the GIF. The full format selection uses the loaded-post projection when the endpoint cannot express it as a whole or when it would exceed the e621/e926 tag budget.

File Type and Media Type require positive evidence from the original media. Pixiv Work listings can use known originals from partial page manifests. Ugoira matches the GIFs category and its poster supplies no file type. Saved Works with only summary metadata can match Images. Pools with only cover metadata remain available under All. Local Media bookmark records use the current library metadata while preserving their stored references.

Danbooru Favorites keeps a single grid and preserves matching cards during a server-side filter change. The new first page owns the continuation cursor. File Type and Media Type menus stay open when the selection changes. The filter is held in the view and uses the existing bookmark and search schemas.
