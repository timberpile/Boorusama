# Duration filtering verification

[Issue #128](https://github.com/timberpile/Boorusama/issues/128) adds view-scoped duration bounds to Browse, Search, Bookmarks, Favorites, Following, and Local Media. The shared grid keeps source pagination and reprojects retained posts when a local condition changes.

A local duration filter shows posts with verified positive playback timing within the selected bounds. A GIF can enter the results once its timing is read from the original in the library or cache. Group summaries lack member timing.

Public metadata probes on December 2, 2026 confirmed Danbooru upper and closed bounds, e926 lower, upper and closed bounds, Derpibooru lower and closed bounds, and the production Rule34Video client's closed range. The shared filter evaluates e621 and e926 locally because their parser counts the duration metatag against the search tag budget. The Derpibooru index represents still duration as zero, so its upper-only condition runs locally. Danbooru aliases without endpoint verification also use local filtering. Safebooru's public API returned 403 from this environment. Android device coverage remains pending.

The only snapshot addition is the optional source animation flag used to interpret Philomena metadata. The published `v4.6.1-timberpile.4` writer and reader at `45f3df6c3b2e2c977480b5ac3f3aef415765d218` were exercised with synthetic detail facts against the candidate reader and writer. Schema 2 retains its existing fields, and the published reader accepts the additional field. Older snapshots without the animation flag remain readable and their stored metadata is preserved. The compatibility check covers that serializer boundary.
