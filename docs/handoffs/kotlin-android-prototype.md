# Kotlin Android prototype and development-workflow qualification

Prepared 2026-12-12. Reference: `timberpile/Boorusama` develop at `34580dcfec7f989898f6076d153969bdb52511ed`.
Handoff branch: `maintenance/kotlin-android-prototype`. This branch contains documentation, not the new application. No Kotlin implementation or local test result is claimed here.

## 1. Objective and owner decisions

Build a working **V0 Kotlin/Jetpack Compose Android prototype** in a separate local project. Demonstrate that the owner and local coding agents can make, inspect, test and correct UI changes quickly and reliably before expanding the rewrite. This is an implementation assignment, not a request for another report-only investigation.

- Android only; use the owner's proposed **Android 13 / minSdk 33** as the prototype baseline. Select compatible current stable compileSdk/targetSdk/build tools separately; do not set targetSdk to 33 merely because minSdk is 33.
- Rebrand as a new product. Final name and remote repository are undecided; do not block the prototype on branding.
- Initial engines are **Danbooru, Pixiv and nhentai**. Do not substitute Gelbooru. All three must exercise the same common UI.
- **Toolbar action order remains configurable.** Other cosmetic customization is initially omitted. Ordering does not authorize arbitrary layouts, hiding controls, gesture remapping or per-profile themes.
- Shared navigation, timelines, grids, selection, viewers and standard controls belong to the app. Engines may add genuinely specialized functionality without replacing the shared screens.
- **V0 may be incomplete; V1 must replace Boorusama for the owner and cover every currently used function**, except the explicitly accepted changes such as Android-only and reduced cosmetic customization. Earlier proposed feature deferrals are NOT approved V1 exclusions.
- New formats have their own identifiers and may start at schema V1. No in-place legacy-storage migration is required. A one-way Boorusama converter remains a product requirement; its full implementation is not this workflow spike's exit criterion.
- The owner's desired experience is a fast edit/check/manual-try loop, comparable in convenience to their Python project. Speed and reliability must be measured, not inferred from the language.

## 2. Workspace, authority and first actions

Inspect applicable local instructions and existing work before creating anything. Fetch/read this handoff branch without modifying the owner's main Boorusama checkout. Reconcile the reference commit with current develop; do not pull unrelated changes into the prototype automatically.

Create or reuse an isolated **local** Git repository in an ordinary sibling directory outside Boorusama and outside temporary storage. Suggested provisional directory: `booru-android-prototype`; local task branch: `prototype/v0-workflow`. Use an unmistakably temporary display name and distinct application ID, e.g. `com.timberpile.booruprototype.dev`. Record actual absolute paths and branches. Never overwrite an existing directory or replace the installed Boorusama app. Read any ancestor/local instructions; Boorusama-specific Flutter verification does not become a requirement for an unrelated Kotlin-only repository.

Local scaffolding, scoped implementation, tests, debug builds, safe emulator installation and local commits are the requested work. No remote repository creation, code push, PR/issue creation, merge, release, production-data modification or deletion of the working WSL environment is authorized. Do not change global sandbox policy/ACLs or weaken security to make checks pass. Prefer the actual native-Windows Codex worker for qualification; a successful terminal or parent session is not equivalent. A WSL-only success must be reported as such, not as Windows acceptance.

Use the existing orchestrator's normal workflow. Keep changes and evidence in durable task-owned storage. Commit coherent increments locally; preserve unrelated work. Return an inspectable prototype and evidence, not an unrestricted follow-on rewrite.

## 3. License/provenance guardrails

Checked sources: fork [COPYING](https://github.com/timberpile/Boorusama/blob/34580dcfec7f989898f6076d153969bdb52511ed/COPYING) contains GPLv3; [README](https://github.com/timberpile/Boorusama/blob/34580dcfec7f989898f6076d153969bdb52511ed/README.md) declares GPLv3 and attributes Nguyen Duc Khoa. Upstream [COPYING](https://github.com/khoadng/Boorusama/blob/master/COPYING) had the same blob, `e72bfddabc15be5718a7cc061ac10e47741d8219`.

Treat copied/adapted/translated code as GPL-covered unless specific source provenance proves otherwise. Rebranding or translating Dart into Kotlin does not establish independent authorship. Preserve applicable notices, identify modifications, keep the license text and record reused files with source commit, author/license and destination. Treat a GPLv3-compliant project as the conservative recommendation; do not apply MIT/Apache-only/proprietary claims to derived code or invent an `or-later` grant. Check file/package exceptions and dependency compatibility before reuse/distribution. Local private development does not itself require public publication; distributing covered binaries entails corresponding-source and notice obligations.

Independent implementation of ideas/behavior is distinct from adapting protected expression, but this handoff does not certify a clean-room rewrite. Record uncertainty rather than guessing. Use original neutral artwork/fixtures; do not import Boorusama branding, screenshots, fonts or third-party media wholesale. Final branding/distribution/license statements require a provenance review before release. This is a technical compliance summary, not legal advice.

Primary references: [GPLv3 sections 0–6, GNU-hosted text](https://gcc.gnu.org/onlinedocs/libstdc++/manual/appendix_gpl.html), [GPLv3 at OSI](https://opensource.org/license/gpl-3.0), [EU Software Directive, Articles 1 and 4](https://eur-lex.europa.eu/eli/dir/2009/24/oj/eng). The GNU FAQ endpoint was inaccessible during preparation; no unverified FAQ quotation is relied upon.

## 4. Architecture sufficient for this experiment

Use a modest conventional stack: Kotlin, Compose/Material 3, ViewModel/StateFlow/coroutines, typed repositories/engine adapters, and a single appropriate local persistence solution. Pin a compatible toolchain with Gradle Wrapper and dependency versions; favor stable releases. Do not add Kotlin Multiplatform, Compose Desktop, Flutter embedding or a separate web UI to make previews easier. Avoid a large module/framework/plugin architecture before the shared flow works.

Expose shared composables as state plus events. Keep network, database, clock, media loading and account state injectable. The same production components must render in previews, fixture scenes, host tests and the Android app; do not create a parallel mock implementation.

Distinguish site instance, account, work/post and ordered media assets. Preserve work/gallery identity and page order instead of flattening everything into independent numeric image IDs. Keep local bookmarks separate from server favorites and account availability separate from engine support. Engine data modules do not import Compose. Specialized actions/metadata use bounded extension points; the shared UI must not acquire scattered engine-name conditionals.

For toolbar order use stable semantic action IDs, not indices/localized labels. A proposed default is one preference per toolbar context, shared across engines, with capability-aware filtering. Preserve preferences when an action is temporarily unavailable; newly introduced actions receive deterministic placement. Keep an accessible reorder/reset UI, persist across restart, and test that reordering changes placement rather than action meaning or target account. More elaborate ordering scopes remain a product decision.

## 5. Fast UI development is the first acceptance gate

Set up the following before substantial engine porting:

| Layer | Required purpose | Runtime |
| --- | --- | --- |
| Pure JVM tests | Models, capability decisions, toolbar ordering, state transitions and parsing | No device |
| Compose previews | Isolated production components with deterministic sample state; owner can inspect/interact in Studio | No live Android emulator |
| Robolectric + Compose UI tests | Click/select/reorder/state/error interactions with controlled dependencies | Host JVM, no emulator |
| One screenshot backend | Render actual UI, save PNGs and compare approved references; produce readable diffs | Host-side |
| Debug fixture mode | Owner opens a named screen/state without network/login/navigation setup | Same Android app, device/emulator |
| Instrumentation/Maestro smoke | Real input/insets, media, lifecycle and Android services | Android device/emulator |

Default candidate for combined interaction/screenshots: **Robolectric + Roborazzi**, subject to a small Windows compatibility check. Google's Compose Preview Screenshot Testing is an alternative, not a second mandatory stack. Its documentation currently exposes changing plugin/test-suite guidance; resolve the compatible supported route against the selected versions rather than copying an old alpha setup. Do not upgrade the entire toolchain to a canary solely for screenshot tooling.

Use a single canonical render environment for baseline comparison; control OS, fonts, locale, density, API, theme, clocks and image loading. Diagnose platform rendering differences rather than relaxing thresholds indiscriminately. Label host screenshots as host evidence; they do not prove device pixel accuracy or media-codec support.

Make a small deterministic debug scene gallery: timeline/grid, loading/empty/error, selected items, toolbar ordering, multi-page work/gallery and viewer controls. Use innocuous local fixtures, no credentials or explicit copyrighted media. Provide a direct debug-only route/intent to each scene; do not expose test controls in release builds. The actual owner must be able to open the result without operating agent-internal tools.

Provide a few documented, native-Windows commands (PowerShell wrapper or equivalent) for **targeted test, targeted render/diff, install-and-open a scene, and full verification**. Wrappers must propagate failures and accept explicit device serials. A named render must not require rebuilding/installing the APK or running the entire suite. Keep reference generation separate from verification: never bless screenshots automatically to silence failures. Export reference/actual/diff images plus stable scene names so agents can inspect the precise control being changed.

For manual iteration demonstrate Android Studio interactive Preview and supported Live Edit on a running emulator/device. Live Edit is an IDE convenience with limitations, not a guaranteed headless Codex hot-reload mechanism. Test externally written agent edits explicitly; retain incremental build/install as the reliable fallback. Do not promise Python-like response times before measuring. Do not routinely run `clean` or restart the emulator.

An optional Robolectric Simulator trial may be informative but must not gate progress: its own documentation calls it highly experimental/proof-of-concept. Do not build the main workflow around it.

References: [previews and interactive mode](https://developer.android.com/develop/ui/compose/tooling/previews), [Robolectric UI-test guidance and limits](https://developer.android.com/training/testing/local-tests/robolectric), [Roborazzi](https://github.com/takahirom/roborazzi), [screenshot testing](https://developer.android.com/training/testing/ui-tests/screenshot), [Google preview screenshot tooling](https://developer.android.com/studio/preview/compose-screenshot-testing), [Live Edit limitations](https://developer.android.com/develop/ui/compose/tooling/iterative-development), [optional simulator](https://robolectric.org/simulator/).

## 6. Prototype behavior and real engine coverage

After the first scene/tests/render succeed, implement one shared end-to-end browse/search → grid → content → viewer flow for all three engines, plus local bookmark persistence and toolbar ordering. A fixture-only engine does not count as working integration.

| Engine | Representative variation to demonstrate |
| --- | --- |
| Danbooru | Tag search/pagination, post metadata and account-dependent actions; representative image and video through the shared media pipeline |
| Pixiv | Auth/session states, single- and multi-page works with stable page order, and a representative Ugoira playback path rather than silently treating it as a static image |
| nhentai | Gallery discovery/search, cover/page count, ordered gallery pages and reopening the intended page through the same viewer |

Inspect current client/auth/media implementations and existing tests before reproducing behavior. Use legitimate access and authorized test accounts; respect provider limits and user-mediated challenges, with no bypass work. Keep live service checks separate from deterministic tests. Capture no tokens, private content or full account responses in reports. Remote write actions require an authorized test setup; do not alter the owner's real favorites as a smoke test.

Do not infer that these three exhaust all future requirements. Explicitly identify unproven areas such as Local Media, exports, Following, mixed-source groups, synchronization, background tasks and cross-profile behavior. They are candidates for the later V1 acceptance inventory, not automatically deleted features. If authentication/network access blocks a real engine, finish fixture/contract work, report that engine as blocked, and request only the necessary owner action; do not call the three-engine milestone complete.

Use Android-backed decoders where suitable and test real representative files early. Do not silently drop Ugoira/video/required formats to obtain a clean build or reintroduce a heavy Rust/FFmpeg toolchain without a demonstrated requirement and reviewed alternative. Complex media rendering may live behind a narrow renderer interface without forking the viewer/navigation.

## 7. Measure the actual edit/check/try loop

Record host/CPU, OS, JDK/Gradle/Kotlin/AGP/Compose/test versions, actual worker permission mode and warm/cold cache state. Separate dependency download/setup and initial compilation from ordinary incremental cycles.

Perform at least three real, scoped edit/check cycles: shared spacing/label change, toolbar-order behavior change, and multi-page selection/navigation change. Show before/after renders, expected test failure where applicable, the fix, and owner-visible output. Include at least one shared UI change demonstrated across all three engines **without editing their adapters**. A no-op cached test task is not an edit-loop measurement.

Measure: changed component → rendered image; changed interaction → targeted test result; changed app → installed/running named scene; broader suite runtime. Record a cold run and three warm samples for the small targeted operations, median/range, success/failure and intervention count. Provisional engineering targets, not promised results: warm targeted render within 10 seconds, targeted UI checks within 20 seconds, and incremental deploy/open within 60 seconds. Report actual bottlenecks and a justified attainable alternative if missed; do not relax tests or substitute static mockups to meet targets.

Run from a fresh native Codex worker as well as a control terminal when needed. Test a new worktree/checkout once to expose hidden caches/config assumptions. Use narrow supported permissions; a blanket Full Access run does not qualify the default worker. Two workers can run host checks in isolated worktrees; serialize device use under the existing lease procedure.

## 8. Device and owner acceptance

The existing Android emulator can run this app if its API is at least 33; no language-specific emulator exists. Use a separate AVD only for isolation or missing API coverage. Preserve existing app/device data and do not shut down a shared emulator without ownership. Follow the [existing emulator lease procedure](https://github.com/timberpile/Boorusama/blob/34580dcfec7f989898f6076d153969bdb52511ed/docs/android_emulator.md) when sharing that environment; all operations need an explicit serial. Verify that leases coordinate across involved hosts before using a shared device.

Exercise API 33 and one available newer Android version for the relevant platform smoke, using an emulator or authorized device. Check keyboard/insets/back, real image/video behavior, multi-page navigation, persistent toolbar order, restart and isolation from Boorusama. Use a physical-device check for decoder/performance claims an emulator cannot establish. Maestro is for these real-device flows, not a prerequisite for each component edit.

Deliver an APK plus a short native launch command and a ready-to-open debug scene. Preserve a safe owner review session only when it does not conflict with device leases; otherwise provide a command to reopen it. Human usability acceptance remains pending until the owner actually tries it.

## 9. Deliverables and stopping point

Commit the prototype, reproducible build/test scripts, representative fixtures, reviewed baseline images, license/provenance notes and concise setup instructions in the new local repo. Store large logs and intermediate images under ignored durable artifacts. Report exact project path, branch, commits, APK path/hash, commands, results, skips and missing checks.

Write one concise workflow report with the measurements above and a decision: suitable, suitable with named limitations, or not yet suitable. Distinguish environment qualification, host UI evidence, real-engine checks, Android acceptance and owner acceptance. An environment blocker is not proof Kotlin is unsuitable; a passing demo is not proof of V1 readiness.

Draft a **V1 user-workflow acceptance inventory**, using existing code/docs and known owner decisions; label unknown usage instead of guessing. Include Following, Local Media, MiteMite, bulk downloads, media editing, imports/exports, profile-specific operations and other existing workflows as questions to resolve, not approved removals. This document is a requirements/acceptance artifact, not a second task tracker. Do not implement the whole inventory now or delay the initial workflow demonstration for its completion.

Stop after the bounded V0 prototype and report. Do not declare V1, retire Boorusama, publish code or broaden the work without the next owner decision.

## 10. Repository reference map

All paths below are pinned to the inspected Boorusama commit; current source/tests remain the behavior evidence, not a requirement to copy its architecture.

- [Engine/UI replacement interface](https://github.com/timberpile/Boorusama/blob/34580dcfec7f989898f6076d153969bdb52511ed/lib/core/boorus/engine/src/booru_builder.dart) and [shared defaults](https://github.com/timberpile/Boorusama/blob/34580dcfec7f989898f6076d153969bdb52511ed/lib/core/boorus/defaults/src/base_booru_builder.dart): avoid reproducing broad per-engine screen replacement.
- [Danbooru](https://github.com/timberpile/Boorusama/tree/34580dcfec7f989898f6076d153969bdb52511ed/lib/boorus/danbooru), [Pixiv](https://github.com/timberpile/Boorusama/tree/34580dcfec7f989898f6076d153969bdb52511ed/lib/boorus/pixiv), [nhentai](https://github.com/timberpile/Boorusama/tree/34580dcfec7f989898f6076d153969bdb52511ed/lib/boorus/nhentai), [client package](https://github.com/timberpile/Boorusama/tree/34580dcfec7f989898f6076d153969bdb52511ed/packages/booru_clients), [tests](https://github.com/timberpile/Boorusama/tree/34580dcfec7f989898f6076d153969bdb52511ed/test).
- [Existing UI guide](https://github.com/timberpile/Boorusama/blob/34580dcfec7f989898f6076d153969bdb52511ed/docs/ui_style_guide.md): compactness and known interactions are reference material; porting Kurumi wholesale is not required.
- [Backup/converter reference](https://github.com/timberpile/Boorusama/tree/34580dcfec7f989898f6076d153969bdb52511ed/lib/core/backups) and [released-data policy](https://github.com/timberpile/Boorusama/blob/34580dcfec7f989898f6076d153969bdb52511ed/docs/release_compatibility.md): preserve old app data; isolate legacy interpretation in the converter.
- [Android architecture](https://developer.android.com/topic/architecture/recommendations), [Material 3](https://developer.android.com/develop/ui/compose/designsystems/material3), [platform formats](https://developer.android.com/media/platform/supported-formats), [Android API levels](https://developer.android.com/tools/releases/platforms).

Preparation limits: remote source/documentation research only; no local Kotlin build, benchmark, API login, media decoding or license audit of every dependency/asset has been performed. All prototype acceptance above remains to be demonstrated locally.
