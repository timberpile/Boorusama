# Local Media Backup and Restore

[Issue #181](https://github.com/timberpile/Boorusama/issues/181) adds a portable backup of the managed Local Media library, including the original files and SQLite metadata.

## Export and import

Create Export offers a Local Media preset. Custom Export can select the entire Local Media library alongside other sources. Manual Full Export offers an unchecked Include Local Media switch. Automatic backups and Nearby exports use the ordinary source catalog.

Local Media-only exports show an estimated total size based on the library index, SQLite snapshot size, and ZIP records. Custom exports with Local Media and other selections show the estimated Local Media size. All manual exports show the finished archive size when available. Streamed exports show preparation, writing, and finalization progress. Cancellation is available through writing. The saved receipt includes the published filename and the destination folder name when Android provides it.

Import File accepts the same `.bsexport` files. Local Media appears as one source with Merge, Replace, and Skip. Merge is the default even for a Full Export. Replace requires confirmation for the reviewed plan. The review shows the incoming item count, estimates the required disk space, and includes a single Local Media row in Planned Changes for additions, repairs, replacements, and removals.

The Android picker stages the selected input as a seekable file. A media export writes directly into a temporary document in the selected folder and publishes the final name after the ZIP closes. The destination must support document rename. For large inputs, use Import File. Android's external Open with handoff has a 512 MiB input limit.

## Package contract

The ZIP uses the existing `boorusama-export` manifest and `.bsexport` extension. Media-bearing packages use envelope v2 and the `local_media` source at schema v1. All other packages continue to use envelope v1. The source declares one manifest part at `sources/local_media/library.db`, with its length and SHA-256. Its `media` table inventories the payload entries at `sources/local_media/media/<shard>/<sha256>.<extension>`. Other sources keep their existing part formats.

The writer takes a consistent SQLite snapshot under the Local Media writer queue. It writes media as STORE entries and calculates ZIP CRC during the copy. Existing SHA-256 and MD5 values come from the snapshot. Standard ZIP64 records cover large sizes, offsets, and entry counts. Missing or unreadable source files fail the export.

The reader checks ZIP directory bounds, local headers, entry ranges, canonical paths, the manifest, and the SQLite snapshot before extracting media. Limits include 100,000 media items, a 512 MiB snapshot, a 32 MiB ZIP directory, and the existing per-format file bounds. Ordinary source limits still apply. The snapshot is opened read-only and used as data. Restore verifies byte count, ZIP CRC, SHA-256, MD5, and media signatures during extraction.

## Restore transaction

Merge looks up existing SHA-256 identities using the live index. It keeps local metadata and IDs, restores verified files that are missing, and allocates new IDs for new entries. Suspicious occupied paths are checked individually. Replace stages a validated library using the trusted app schema and the archived IDs and metadata relationships.

Local Media participates in the package import transaction. The writer queue stays held through staging, publication and rollback. Merge's journal records only newly published file paths and its previous SQLite metadata snapshot. Replace retains the old root in the transaction directory and swaps same-volume directories while the database is quiescent. The startup recovery gate uses the package journal to restore every selected source after an interrupted import. A committed transaction retires its recovery files.

SHA-based bookmark references survive exports with or without the library. A committed restore refreshes Local Media views and bookmark resolutions.

## Android verification

The Android x86-64 Dev build and export transfer unit tests passed. The installed APK on the leased emulator matched the build produced before the final picker cleanup fix. Maestro timed out on hierarchy inspection and app launch. Device verification of picker save and restore, cancellation, and cold reopen remains pending.

For the size and preview update, the backup suite verified that a 120-file archive plans and restores 60 additions after half the library is deleted. A repeat Merge plans no changes. Maestro inspected the leased emulator but timed out during navigation before reaching Export and Import. Verification of the new export receipt and planned-change display on Android remains pending.
