# Local Orchestrator development acceptance results

Completed 2026-12-04 on the local diagnostic branch.

**Verdict: routine local development qualified with named limitations.** Automatic setup, worktree isolation, host analysis and the full regression gate, dev APK builds, and same-worker resume passed. Windows-backed ADB and native Maestro discovery passed. Real emulator interaction, independent exact-SHA review, and live issue-to-PR automation remain unqualified. Orchestrator interrupted a turn successfully, while explicit targeted SIGINT was needed to demonstrate stopping an owned command and retrying it safely.

## Revisions and environment

| Ref | SHA |
| --- | --- |
| `origin/develop` and merge base | `2401a763da3bf9d0ffab41467553aadc60a9deee` |
| Attached diagnostic baseline | `9f24e72791c10df3615b287c194f0714c2941051` |
| Local UI probe | `586023c192222cc4079edd87a1624f35b979f726` |
| Ordinary revert | `4ddf87fc7cfc589d46520806eab04fed2823e468` |

The diagnostic used `maintenance/orchestrator-local-validation` in its existing registered worktree, in Orchestrator Desktop Chat session `boorusama-5`. Orchestrator 0.15.9 (`b9504148a7f8`) used Codex CLI 0.173.0 and the session's default permission mode on Ubuntu 24.04.5 under WSL2 (kernel 6.18.58.1). FVM 4.3.1 resolved Flutter 3.47.2 (`d3b14c876900e553bc736ca19295fc09e3853e8e`) and Dart 3.13.2. Other observed versions were Java 21.0.13.1, Gradle wrapper 8.14, Android SDK/build tools 36/36.0.0, NDK 28.2.13676358, Rust and Cargo 1.98.1, WSL platform tools 37.0.1, Maestro executable 2.10.0 and GitHub CLI 2.45.0. The official runner defaulted to six detected physical cores with `TEST_CONCURRENCY` unset.

## Setup and probe

| Capability | Result | Observation |
| --- | --- | --- |
| Existing worktree attachment | PASS | Orchestrator registered the intended branch and path. Git confirmed the clean exact baseline before testing. The task branch was one handoff-only commit ahead of the live `develop` SHA. |
| Automatic setup of attached worker | PASS | The Orchestrator provision record showed `setup: done`. No separate subprocess exit code was exposed. Before manual commands, the FVM link, 330 app and 61 CLI package roots, generated localization and booru registry, and project-local Maestro config were present. The configured hook uses pinned FVM install, lockfile-enforced app and CLI dependency retrieval, and generation. No repair or approval was needed. |
| Fresh develop worker and cache isolation | PASS | Orchestrator supplied fresh peer `boorusama-6` evidence at the exact develop SHA. Setup recorded `done` in 37.861 seconds without repair or separate approval. FVM, app/CLI packages, generated files and native MCP were present before manual verification. The peer regenerated 28 outputs successfully with only localization generator timestamp differences and eight tracked lockfile hashes unchanged. The two workers had different config/generated file inodes and shared SDK/cache inodes. |
| Pinned SDK, prerequisites and dependencies | PASS | Pinned Flutter and Dart ran analysis, tests and generation. Gradle retrieved dependencies and produced a native dev debug APK with `arm64-v8a`, `armeabi-v7a` and `x86_64`. This exercised the existing warm toolchain and cache. |
| Baseline analyzer | PASS | `fvm flutter analyze --no-pub` exited 0 at the baseline with zero errors, warnings or infos. |
| Reversible localized UI change | PASS | Settings → Information still opens the existing About dialog. The dialog reuses `context.t.generic.version` from the Settings tile, displaying `Version <installed version>` in English. The probe touched only `lib/core/settings/src/pages/about_page.dart` and `test/core/settings/about_page_test.dart`. |
| Behavioral red/green and neighbors | PASS | Red ran the test on the old widget and exited 1 because it found zero matches for `Version 9.8.7`. It compiled and reached the intended assertion. Green ran the same test plus three neighboring files and exited 0 with eight passed, zero skipped and zero failed. |
| Regeneration and formatting | PASS | `BOORUSAMA_USE_FVM=true ./gen.sh` and `fvm dart format` on the two probe files both exited 0. Registry and language config hashes matched setup. Replacing the regenerated Slang header timestamp with its initial timestamp reproduced the initial `strings.g.dart` hash. Tracked lockfiles stayed unchanged. |
| Exact-SHA independent native review | BLOCKED | Orchestrator retried the probe SHA and received `REVIEW_INVALID`, exit 1, because the branch had no tracked or from-branch open PR. The review list was empty. There is no independent verdict. Candidate verification ran as authorized on the unreviewed probe. |
| Candidate analyzer | PASS | `fvm flutter analyze --no-pub` exited 0 on the exact clean probe with zero errors, warnings or infos. |

The red command was `fvm flutter test --no-pub --reporter expanded --concurrency=6 test/core/settings/about_page_test.dart`. The green command used the same options and added `test/application/settings_flow_test.dart`, `test/core/navigation/settings_navigation_insets_test.dart` and `test/settings/settings_adaptive_page_test.dart`.

## Lifecycle and concurrency

| Capability | Result | Observation |
| --- | --- | --- |
| Normal same-session stop and reopen | PASS | Orchestrator verified session/worktree identity, exact probe HEAD, clean tracked status and the same `resume.md` SHA-256 before exit, while exited and after reopen. The durable file hash was `84f2a3e33763886e0270ef1cb21203fb3f1fb87dae64476a0596c3023b5713c5`. |
| Orchestrator turn interruption and safe retry | PASS | Orchestrator accepted the interrupt after the start marker, observed idle twice and recorded the turn as interrupted. The owned bounded command timed out normally with its HEAD checks intact. The same read-only verification retried to exit 0. |
| Automatic command cancellation | FAIL | No signal reached the owned command when the turn was interrupted. It continued to its 60-second bound. The tool process appears to have its own lifetime beyond the turn. |
| Explicit stop of owned child and retry | PASS | Targeted SIGINT stopped only a disposable child. Its durable signal marker and exit 130 were verified, and its repeat completed normally with exit 0 and the same clean HEAD. This was an explicit local cleanup action. |
| Parallel worktree edits and tests | PASS | The peer's temporary README marker did not reach this worker, whose README matched its own index. Peer restored its README byte for byte and finished clean. Its five-test version-policy run exited 0 with zero skips and failures from 13:02:56.661 to 13:03:05.969 Europe/Vienna, entirely inside this worker's red Flutter run from 13:02:16 to 13:03:35. |
| Lease contention | PASS | The peer claimed synthetic `emulator-900056`, this worker received busy exit 2 with the peer as owner, and the peer released it and verified it available. These commands did not contact a device. |

## GitHub and publication policy

| Capability | Result | Observation |
| --- | --- | --- |
| Local GitHub CLI read access | PASS | Targeted GETs and queries for `timberpile/Boorusama` returned the repository, issue #197 and a merged PR targeting `develop`, all exit 0. The live protected `develop` SHA matched the local remote-tracking ref. |
| Current branch policy | PASS | `.github/scripts/test-pull-request-policy.sh` passed 39 cases. `validate-pull-request-policy.sh develop maintenance/orchestrator-local-validation` exited 0. The `master` variant exited 1 with the expected release-promotion restriction. Validator and workflow matched `origin/develop`, whose validator is the one a `develop` PR loads. |
| Human publication and merge policy | PASS | Repository policy requires explicit PR and merge authorization. GitHub reported auto-merge disabled, squash enabled, rebase merge disabled and admin enforcement on the protected branch. These were read-only observations. |
| Native PR creation/review callbacks, issue intake, user-question resume and publication gates | NOT RUN | These require a separate authorized live workflow. Native review preflight on this branch did not create an object. Read-only permissions do not qualify any write or merge gate. |

## Complete candidate regression

**PASS.** `./scripts/run_regression_tests.sh` completed at six physical workers, exit 0. The official serial runner started at 13:07:58 and ended at 13:34:42 Europe/Vienna on 2026-12-04. It used the exact clean probe at start and completion. The verified native review preflight supplied no independent verdict.

| Suite | Passed | Skipped | Failed |
| --- | ---: | ---: | ---: |
| App | 8,877 | 2 | 0 |
| `booru_clients` | 431 | 0 | 0 |
| `boorusama_cli` | 254 | 0 | 0 |
| `cache_manager` | 68 | 0 | 0 |
| `coreutils` | 191 | 0 | 0 |
| `dtext` | 59 | 0 | 0 |
| `extended_image` | 56 | 0 | 0 |
| `filename_generator` | 31 | 0 | 0 |
| `flutter_sqlite3_migration` | 58 | 0 | 0 |
| `foundation` | 66 | 0 | 0 |
| `go_router` | 436 | 2 | 0 |
| `i18n_cli` | 32 | 0 | 0 |
| `kurumi` | 262 | 0 | 0 |
| `retriable` | 16 | 0 | 0 |
| Package subtotal | 1,960 | 2 | 0 |
| PR policy shell checks | 39 | 0 | 0 |
| Android release shell checks | 20 | 0 | 0 |
| Python tooling | 149 | 0 | 0 |

The app's two skips are opt-in live read/search tests with their flags disabled. `go_router` declares two skipped routing tests. The Flutter native hook emitted the documented libavif `File modified during build. Build must be rerun.` notice on unchanged tracked source. The command exited successfully and all downstream suites ran. The APK builds also logged Android Gradle/Kotlin support notices and the libavif notice. The pinned versions were used for both builds.

## ADB, Maestro and emulator

| Capability | Result | Observation |
| --- | --- | --- |
| Windows-backed ADB discovery | PASS | Process-scoped WSL `adb devices -l` used the existing project-local Maestro ADB endpoint and returned exit 0. `emulator-5554` was online. `adb server-status` returned exit 0 and showed the Windows executable path. A read-only Windows query showed an `adb` listener on the configured port and the configured host address assigned to Windows. The ordinary WSL shell did not have an ADB endpoint set, so this direct check explicitly reused the existing socket for that process. |
| Native Maestro MCP host and discovery | PASS | Native `cheat_sheet` and `list_devices` succeeded. Native discovery returned connected Android emulator `emulator-5554`. The fresh develop peer independently exercised `cheat_sheet`. These were device-free host/discovery calls. |
| Real emulator reservation and package preflight | BLOCKED | No explicit maintainer designation arrived for the discovered emulator. No real lease was attempted. Installed APK identity, signer and version were not queried. |
| Candidate install and installed APK identity | BLOCKED | The device designation and in-place compatibility check are prerequisites. The candidate and baseline host APK metadata are available for comparison with the installed package. |
| Native Maestro launch, navigation, tap/scroll, assertion and screenshot | BLOCKED | Native discovery succeeded. Targeted UI calls require the designated, leased emulator and verified candidate install. No targeted direct or MCP device command ran, so no targeted device error was observed. |
| Interactive Flutter run, attach and hot reload | BLOCKED | Targeted interactive debug requires the same device authorization, compatible previous install and verified restore path. No Flutter session was started on a device. |
| Device restoration, data preservation and lease release | BLOCKED | No device operation or lease occurred, so the diagnostic left the emulator installation and data untouched and had no real lease to release. Restoration of an updated device remains an unexercised capability. |

### Exact device retest

1. Obtain the maintainer's explicit disposable emulator designation and confirm it is the serial returned by both discovery paths. Claim that serial with `python3 scripts/emulator_lease.py claim <serial> --owner <session>`. Use the existing Windows-backed endpoint and renew before each targeted ADB, Flutter or Maestro call. Keep each operation below 20 minutes.
2. With `adb -s <serial> shell pm path com.timberpile.boorusama.dev`, identify the installed Dev APK set. Save its exact binaries and hashes with targeted `adb pull`. Verify app ID, version, debuggable flag and signer with `aapt dump badging` and `apksigner verify --print-certs`. Proceed only with a compatible install and a confirmed data-preserving restore path. If the package or signer is incompatible, retain the installation and obtain an approved compatible test emulator.
3. Install the retained candidate with `adb -s <serial> install -r <candidate-apk>` and compare the installed APK SHA-256 with the retained candidate. Use native Maestro `inspect_screen` and `run` on the leased serial to launch Dev, open Settings and Information, exercise a tap or scroll, assert `Version 4.6.1-timberpile.4-dev` in the About dialog, and capture the safe dialog with `take_screenshot`.
4. Exercise `fvm flutter run --flavor dev --dart-define-from-file=env/dev.json --no-pub -d <serial>` with the same scoped ADB endpoint. Confirm the debugger attaches, then reload a temporary About label edit and assert its visible result through native Maestro. Return the source to the tested probe, verify the label, and stop only the owned Flutter run.
5. Reinstall the exact compatible pre-probe APK set via an in-place update preserving data. Verify restored hashes and pre-probe About behavior on the same serial. Confirm the prior app state is restored as far as the APK and UI checks establish, and release the lease in cleanup.

## Dev APKs and runtime restoration

| Capability | Result | Observation |
| --- | --- | --- |
| Candidate dev debug build | PASS | `fvm flutter build apk --debug --flavor dev --dart-define-from-file=env/dev.json --no-pub` exited 0 on the exact probe, with Gradle taking 320.9 seconds. `candidate-dev-debug.apk` SHA-256 is `0c55e6d9f82b6ad41c77b011fd4de5de9d88ab8c0d74178370bf34ae23bcc01b`. |
| Baseline dev debug build | PASS | The same build exited 0, with Gradle taking 47.0 seconds. After the gate completed, only the About runtime file was temporarily restored from the baseline. The rest of the tracked tree matched the baseline except for the probe test, which is outside the APK. The build cleanup restored the exact clean probe before the revert. `baseline-dev-debug.apk` SHA-256 is `b1b4bb4b2d9226d0db247989661cc1b43a0a16b13445aabeba8d353b54922ef7`. |
| Host APK identity and signature compatibility | PASS | Both are debuggable `com.timberpile.boorusama.dev` APKs, version code `193`, version name `4.6.1-timberpile.4-dev`, and support `arm64-v8a`, `armeabi-v7a` and `x86_64`. `apksigner verify` succeeded for both APK Signature Scheme v2 signatures. Their shared debug certificate SHA-256 is `671016e734ba672bead2493ba9b6c9e26a5edbcc5d565c32a52228793d2f3d2a`. This establishes compatibility between the two host APKs. |
| Local runtime restoration | PASS | `git revert --no-edit 586023c192222cc4079edd87a1624f35b979f726` produced `4ddf87fc7cfc589d46520806eab04fed2823e468`. `git diff --exit-code 9f24e72791c10df3615b287c194f0714c2941051 HEAD` exited 0 before adding this report. Both revisions have tree `3a983319efcc923558fcfb31ef36ac5d6e044b14`. |
| Cleanup and local-only scope | PASS | The diagnostic child, retry, test and build jobs exited. The worktree and branch were retained. Read-only `git ls-remote` verified that the remote diagnostic branch still pointed at its baseline and remote `develop` remained at the recorded base. Work stayed local with no push, merge, issue/PR mutation, release/signing configuration change, or physical-phone operation. |

## Remaining retests

- **Exact-SHA native review.** The review path requires an open PR, as shown by `REVIEW_INVALID` at the local-only head. Under separate authorization for a disposable PR, use the exact candidate as the PR head, trigger the native reviewer, and verify a real verdict attached to that SHA. An independent local review could instead inspect `git show 586023c192222cc4079edd87a1624f35b979f726` in a distinct read-only session.
- **Automatic owned-command cancellation.** Repeat the bounded foreground guard when tool cancellation forwards termination to its owned process. Require the signal marker and prompt nonzero exit after the Orchestrator interrupt, then retry successfully. Until then, explicit PID-targeted SIGINT and a clean retry are the verified workaround for this operation.
- **Emulator.** The pending authorization is an explicit disposable serial designation. The exact retest above preserves the Windows bridge, compares the retained APKs to the installed package before any write, and verifies restoration before release.
- **Future issue-to-PR workflow.** A separately authorized disposable GitHub task must exercise intake, the user decision and resume path, PR creation, exact-SHA review callbacks and delivery, and the explicit human merge gate. This diagnostic verified read-only capability and local policy only.

## Durable local evidence

Sanitized evidence is under the ignored worktree directory `.worktrees/_artifacts/orchestrator-local-validation/`. The retained APKs are in the same directory.

| Area | Evidence files |
| --- | --- |
| Setup and peer | `setup-observation.txt`, `toolchain.txt`, `additional-toolchain.txt`, `maestro-registration.json`, `project-policy-safe.json`, `orchestrator-observations.md` |
| Red/green, analysis and full gate | `probe-red.log`, `probe-green.log`, `probe-gen.log`, `generated-equivalence.txt`, `baseline-analysis.log`, `candidate-analysis.log`, `full-regression.log`, `full-regression-summary.txt`, `package-suite-plan.txt` |
| APKs and bridge | `candidate-build.log`, `baseline-build.log`, `baseline-runtime-provenance.txt`, `candidate-apk-identity.txt`, `baseline-apk-identity.txt`, `apk-compatibility.txt`, `adb-discovery.txt`, `adb-bridge.txt`, `native-discovery.json`, `native-cheat-sheet.json` |
| Lifecycle and isolation | `resume.md`, `lifecycle-interrupt-started.log`, `lifecycle-retry.log`, `lifecycle-owned-child-interrupted.log`, `lifecycle-owned-child-retry.log`, `lifecycle-targeted-sigint.log`, `concurrent-readme-isolation.txt`, `synthetic-lease-contention.txt` |
| Policy, restoration and cleanup | `github-*.log`, `local-pr-*.log`, `runtime-restore.txt`, `final-remote-refs.txt`, `background-cleanup.txt` |

## 2026-12-04 follow-up (A1–A3)

The existing diagnostic branch fast-forwarded from `21a2f65c7962bfb64ea7f2306af7faa1e4b46913` to the [pinned workflow handoff](orchestrator-workflow-pilot.md) at `c0e7bf8deea63c73b2a857a749a1361fee7af7b5`. That advance added only the handoff. The exact candidate `586023c192222cc4079edd87a1624f35b979f726` and restored runtime remain as recorded above. The existing analyzer, regression and APK build evidence was reused.

### A1 Android preparation

| Check | Result | Evidence |
| --- | --- | --- |
| Retained APK provenance and compatibility | PASS | Both retained files matched their recorded SHA-256 digests. Candidate `0c55e6d9f82b6ad41c77b011fd4de5de9d88ab8c0d74178370bf34ae23bcc01b`, baseline `b1b4bb4b2d9226d0db247989661cc1b43a0a16b13445aabeba8d353b54922ef7`. `aapt dump badging` and `apksigner verify --verbose --print-certs` exited 0 for each. Both are debuggable Dev APKs with ID `com.timberpile.boorusama.dev`, code `193`, name `4.6.1-timberpile.4-dev`, matching v2 signer and `arm64-v8a`, `armeabi-v7a` and `x86_64` libraries. Installed-package compatibility remains untested. |
| Disposable exact-probe source and tooling | PASS | At detached candidate `586023c192222cc4079edd87a1624f35b979f726`, FVM resolved Flutter 3.47.2 and Dart 3.13.2. The app and CLI `pub get --offline --enforce-lockfile` and `BOORUSAMA_USE_FVM=true ./gen.sh` each exited 0. Archive-only generation initially exited 1 because the project FVM link was missing. The detached workspace provided the pinned link and Git context, stayed tracked-clean and was removed after the final device disposition. |
| Windows bridge and native Maestro host | PASS | The existing socket was reachable. WSL `adb server-status` exited 0 and identified the Windows ADB server. WSL reported mirrored networking. Native Maestro `cheat_sheet` succeeded. These checks stayed on the host. |
| Stock Flutter run with protected app data | BLOCKED | The pinned Flutter SDK's `AndroidDevice.installApp` can call `uninstallApp` after a failed first install when the package is present. `startApp` takes that installation path even for a prebuilt APK. The data-preserving route is an explicit in-place APK replacement, native launch and targeted `flutter attach`. Attach/reload on the emulator remains untested. |
| Lease, install, on-device identity, native UI and screenshot, attach/reload, and restoration | BLOCKED | The maintainer did not designate a disposable emulator. Every device and installation stayed untouched, with no lease acquired. No on-device restoration or account-state claim follows from the offline checks. |

**Pending retest.** After explicit designation, confirm the serial through both discovery paths and apply the repository lease procedure for each targeted operation. Use `adb -s <serial> shell pm path com.timberpile.boorusama.dev` to identify the installed package, pull and hash its exact base and split APKs, and verify version, signing, ABI and a data-compatible rollback before any write. Preserve the existing package if compatibility or rollback is uncertain. After an in-place `adb -s <serial> install -r <retained-candidate>` and installed-hash verification, use native Maestro on that serial to launch without clearing state, navigate to Settings → Information, assert `Version 4.6.1-timberpile.4-dev`, and capture only the safe dialog.

Recreate the disposable exact-probe workspace for debug work. From it, use `fvm flutter attach -d <serial> --app-id com.timberpile.boorusama.dev --device-vmservice-port <verified-dev-process-port> --dart-define-from-file=env/dev.json` with the existing Windows socket scoped to the process. Verify the port against the installed Dev process without retaining VM service URLs or raw device logs. Reload a temporary About label, assert the visible result, then restore and reload the exact probe source and stop only the owned attach process. Restore the exact previous APK set using `adb install -r` or `adb install-multiple -r` on the leased serial as appropriate. Verify restored hashes, install continuity and safe pre-test app behavior while preserving signed-in data, then release the lease. Report separately if any restoration or signed-in-state observation is incomplete.

### A2 cancellation and recovery

Verified by the peer worker in Orchestrator Chat 0.15.9 (`b9504148a7f8`) with Codex 0.173.0 on WSL2. Its registered isolation worktree remained at `2401a763da3bf9d0ffab41467553aadc60a9deee`. Times are Europe/Vienna on 2026-12-04.

| Check | Result | Evidence |
| --- | --- | --- |
| Normal Chat turn interrupt | PASS | Session interrupt exited 0 at 14:15:25. The turn was interrupted and the session became idle. |
| Automatic command cancellation | FAIL | The owned launcher and child both remained live at 14:15:45.239, about 19.4 seconds after the first post-interrupt observation. Neither had a signal or exit marker, and the original process identities still matched. |
| PID-scoped cleanup and fresh retry | PASS | The peer verified both owned process identities and sent SIGTERM individually. Cleanup exited 0, each process recorded exit 143, and the absence check exited 0. The harmless retry and its absence check exited 0 on the same clean worktree and SHA. |
| Supported agent exit with live command, followed by resume | PASS | In a separate bounded trial, agent exit returned 0. Both original owned processes disappeared between 14:17:02.565 and 14:17:04.787, ahead of the deadline. The independent absence check and agent resume each returned 0, with the same clean branch, HEAD and evidence hashes after resume. |
| Exact termination signal under agent exit | BLOCKED | Agent exit removed the live processes before they wrote signal or exit markers. The exact signal and owned command exit codes are unverified. |
| Terminal UI and other versions | NOT RUN | Both trials used the installed Codex Chat worker. |

The peer compared the installed-version source paths. Normal interruption sends Codex `turn/interrupt`. Supported agent exit terminates the controller and provider host. These paths differ, and the deeper reason the foreground command survived turn interruption remains unverified. Use attended sessions and bounded commands while automatic command cancellation remains unresolved. Verify owned process absence before retry. Use PID-scoped cleanup of verified owned processes, or the tested agent exit, independent absence check and same-session resume when the whole worker can safely stop.

A1 follow-up evidence is under the existing ignored artifact directory in `follow-up-a1/`, including `offline-apk-verification.txt`, `bridge-host-verification.txt`, `detached-workspace-prep.txt`, `device-retest-prep.md` and `disposable-workspace-cleanup.txt`. The peer retained sanitized A2 `a2-findings.md`, `upstream-bug-draft.md` and timing/exit evidence under its ignored `.worktrees/_artifacts/orchestrator-isolation/cancellation-follow-up/` directory. The bug draft remains local. The dated follow-up changes only this report beyond the handoff fast-forward. Real device acceptance remains blocked pending designation, and automatic Chat command cancellation remains failed on the tested versions.
