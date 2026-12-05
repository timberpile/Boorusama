# Original file size coverage

The source audit builds on issue [#77](https://github.com/timberpile/Boorusama/issues/77)
and the sanitized API and HTML fixtures in `test/boorus/posts/fixtures/source_detail_live`.
The user selected local evidence only for [#127](https://github.com/timberpile/Boorusama/issues/127).

| Sources | Original byte-size evidence |
| --- | --- |
| Danbooru, e621, e-shuushuu, Hydrus, Moebooru, Philomena, Sankaku, Shimmie2 and Szurubooru | Existing original-size fields remain authoritative when supplied. |
| Gelbooru.com | The recorded authenticated response contains `file_url` and MD5 and omits original byte size. The viewer can verify resident bytes against MD5, or use a completed matching transfer. Content-addressed image cache entries can supply a count before the original is opened. |
| Gelbooru V2 presets | Reuse existing JSON, XML and Realbooru HTML size metadata. A verified transfer for a resolved original can fill an absent size. Unresolved listings and video-preview-only posts are ineligible. |
| Anime Pictures, HyBooru and Zerochan | Reuse size on responses that identify the original. Existing opened-post enrichment and explicit full-media fields establish where transfer evidence is usable. |
| Pixiv and nHentai | Use the exact original for the current page. Restricted placeholders and Ugoira rendition images are excluded. The guarded nHentai save can report the length of the completed original page. |
| Nozomi | Candidate resources are original GIFs and matching video originals. Converted static WebP images do not establish original size. |
| Gelbooru V1 and Rule34Video | Keep the size unknown for thumbnail-derived URLs and site playback encodes. |
| Local Media | Reuse the library's verified ingested byte count. |

Images can retain optional transfer evidence in the existing cache index.
Guarded video reads can establish length after a full response, and separate
playback ranges never contribute a size. The app
cache retains up to 1,024 verified counts. Both use hashed identifiers.
Existing post snapshots, backups and exports keep their current contracts.

The background downloader's completion update can represent HTTP 206 and does
not report the effective URL. Ordinary queued saves and video preloads that
have only this update cannot independently establish an original's byte count.
A previously cached file without transfer evidence or a matching checksum also
remains unverified. Device and fresh authenticated live-service verification
are separate from the host tests.
