# Engineering and verification guidelines

Consult relevant sections when the current change needs additional engineering
conventions. [AGENTS.md](../AGENTS.md) defines workflow routing and required
verification; issue and integration guidance is loaded only when needed.

## Tools

- Always use `fvm` for `flutter` and `dart` commands. Run tests with
  `fvm flutter test`.
- Run `./gen.sh` to generate i18n, language configs, and booru client configs
  when outputs are missing or inputs have changed since the last generation,
  including after switching revisions. In a fresh worktree, first run
  `fvm dart pub get` from `packages/boorusama_cli`. Consult
  [build troubleshooting](build_troubleshooting.md) for the repeated native
  build warning.
- Use an Android emulator only when device/UI integration is necessary. Follow
  [lease procedure](android_emulator.md) and use Maestro MCP for UI control.
- Sample related code before writing new code so changes follow existing
  patterns. Run `fvm dart format` after creating or editing Dart files;
  batch formatting where practical.

## Registering Favorites support

Declare Favorites in the engine's existing `BooruComponents` registration.
Give every URL in the site catalog an explicit decision, including hosts
that share a client. Unknown public origins are unverified. For installable
engines, use the self-hosted declaration only with the engine's existing
authenticated protocol or feature discovery.

Declare account browsing and its credential, platform or extension gate,
add/remove actions, the identity being saved, and the sync adapter separately.
Use a concrete reason for unsupported or unverified operations. Preserve the
site's authentication and transport rules in its existing adapter. An additive
listing can be useful while completeness remains unverified. Filtering, a
missing cursor, or an empty page alone cannot establish that an entire account
was read. Exact reconciliation also requires completion evidence from the
specific authenticated run.

Enumerate real registrations in contract tests. Render the registered actions
for supported hosts and native targets. Test actual own-list observations,
thumbnail and Viewer controls, context menus, single and multi-selection,
saved and received Bookmark views, and sync where applicable. A missing
supported control must fail a test even when the adapter still exists.

Verify confirmed updates across views for the same actor and isolation on
profile changes. Include missing flags, partial pages, stale responses,
rejection, cancellation and retry. Preserve Work privacy, Gallery identity
and native video IDs. Document exceptions with their evidence and name
outstanding live or platform checks. Keep unsupported, unverified and
signed-out cases distinct. Include lookalike and unknown hosts.

## Scope-appropriate verification

During implementation, run relevant tests, format changed Dart files with
`fvm dart format`, and analyze affected code when useful. Expand the checks when
a change crosses a meaningful boundary; prefer the broader check if scope is
uncertain.

After implementation and review, make sure generated Dart matches the current
checkout, then run `fvm flutter analyze --no-pub` from the repository root
for changes that affect Dart or its analysis. Resolve all
errors, warnings, and informational findings. Recheck behavior affected by any
fixes, then rerun the full analysis and confirm `No issues found!` on the final
state. The table below determines which tests to run.

| Change | Required local checks |
| --- | --- |
| Documentation, issue metadata, comments, or other non-runtime-only files | Relevant documentation/tooling checks (for example, links and `git diff --check`); no Flutter/application suite. Executable scripts and configuration that alter runtime/build/test behavior are not documentation-only. |
| Clearly scoped application feature/fix | Directly affected test files or an entire affected directory, plus nearby/consumer tests when shared behavior is affected. Unrelated subsystems/packages need not run for local task verification. |
| Local package | That package's complete suite, plus relevant application/other-package consumer tests. |
| Broad/shared infrastructure or unclear scope | Complete local suite. This includes shared core models, dependencies/toolchain, generated-code infrastructure, test infrastructure and repository-wide behavior. |

For example, run affected application files with
`fvm flutter test --no-pub --concurrency="$(python3 scripts/physical_core_count.py)" <test-paths>` and package tests from
that package's directory. These checks establish local task confidence. State
which checks ran and whether integration verification is still pending.

### Verifying user journeys

Choose checks that distinguish the intended outcome from a plausible regression:

- **Appearance:** Render and inspect the candidate's production widget in
  context under representative constraints. Check the affected layout,
  legibility and available actions using the
  [UI change review checklist](ui_style_guide.md#ui-change-review-checklist).
- **Interaction:** Exercise the actual control from the user's entry point
  without resetting state. Inspect the affected sequence (for a drag, before
  movement, over the target and after release or cancellation) and the next
  relevant action after completion, dismissal or return.
- **Durable effects:** Check the resulting data or reopened state as well as
  the visible feedback. Include a relevant contrasting path, such as a
  cancelled save, a failed import or a deleted destination.
- **Shared behavior:** Check representative consumers with materially
  different constraints or capabilities.

Host-rendered widgets can establish layout and many interaction states.
Simulated insets do not verify native keyboard behavior, nor do synthetic
media fixtures verify platform decoding or export. Use authorized platform
or service checks when needed. Report what remains unverified.

These checks complement the scope-appropriate verification requirements.

### Selecting a feature, file or package

There is no separate test-module registry. Application features group tests in
folders under `test/`, and local packages have their own `test/` folders.
`fvm flutter test` from the repository root runs the application tests; it does
not automatically run every package. A path argument narrows discovery to that
file or directory (including descendant test files).

From the repository root, detect workers once for this shell:

```bash
test_workers="$(python3 scripts/physical_core_count.py)"
# Bookmark feature only
fvm flutter test --no-pub "--concurrency=$test_workers" test/core/bookmarks
# One file only
fvm flutter test --no-pub "--concurrency=$test_workers" test/core/bookmarks/bookmark_provider_test.dart
# Two affected feature directories
fvm flutter test --no-pub "--concurrency=$test_workers" test/core/bookmarks test/core/search
```

Use `--plain-name 'part of a test name'` with a file path to narrow a diagnostic
check to matching cases. Case-filtered checks do not replace the relevant whole
file/package checks when those are required.

Packages are separate test roots. For example:

```bash
(cd packages/cache_manager && fvm flutter test --no-pub "--concurrency=$test_workers")
(cd packages/filename_generator && fvm dart test "--concurrency=$test_workers")
```

Concurrency limits how many test files run at once, rather than parallelizing
all cases inside one file. Raising it usually offers little benefit for a
single-file check. Default ordinary Flutter and Dart test commands to detected
available physical cores, with at least one worker. On Linux the helper counts
unique socket/core identities within process CPU affinity; on macOS it queries
`hw.physicalcpu`. SMT siblings count once; non-SMT cores are not halved. Unknown
or incomplete topology conservatively uses one, with an explicit override for
constrained or unsupported environments.

To request a narrow check from an agent, say, for example, "Run the bookmark
feature tests and any directly affected consumer tests", or name
`test/core/bookmarks` explicitly. Local targeted verification and the complete
pre-integration gate remain separate.

## Complete local test suite

A complete local regression pass is mandatory before a task is considered safe
to integrate into `develop`. Run it once against the final integration candidate,
including its combination with the current develop base. Targeted verification
proves the task locally; full verification proves the integration candidate.
Broad/infrastructure changes also require this full check for local handoff.

Run from the task worktree, using its pinned FVM SDK and generated outputs:

- Application: `fvm flutter test --no-pub "--concurrency=$test_workers"` from the
  repository root, where `test_workers="$(python3 scripts/physical_core_count.py)"`.
- Every package with `test/**/*_test.dart`, including `packages/boorusama_cli`:
  run its complete suite from that package directory. Use
  `fvm flutter test --no-pub "--concurrency=$test_workers"` for Flutter packages
  and `fvm dart test "--concurrency=$test_workers"` for Dart-only packages; do not filter by path or test name.
- Repository tooling, from the repository root:

  ```bash
  .github/scripts/test-pull-request-policy.sh
  .github/scripts/test-android-release-scripts.sh
  python3 -m unittest discover -s scripts/tests
  ```

`./scripts/run_regression_tests.sh` runs all these commands serially and stops
on failure. It excludes the opt-in workloads under `benchmark/`. The default is
available physical core count for both application and package/CLI tests (six
on the measured 6-core/12-thread host). Use
`TEST_CONCURRENCY=2 ./scripts/run_regression_tests.sh` for an explicit override.
The release CI application and CLI commands use the same detector; CI coverage
and authorization rules are unchanged.

The earlier fixed-four recommendation addressed a share-copy test that assumed
native I/O finished within 150 ms. Its checks now await completion and lease
release, and timing contracts use controlled clocks where practical. Historical
concurrency measurements were host-specific; they do not justify a global
fixed worker count. Retired experiment records remain in Git history.

Inspect every result. A failed, skipped, or unrun suite does not satisfy the full
requirement; report existing individual test skips separately. Fix in-scope
failures and rerun affected checks; before integration the final candidate still
needs a complete pass. Targeted tests and CI do not replace this local gate.

A complete pass already checking the same integration candidate can be reused
when another agent takes over. Documentation, status, or report-only updates do
not invalidate it and must not trigger another application suite. Relevant code,
tests, dependencies, generated runtime output, or a changed combined develop
candidate require appropriate re-verification, including a complete pass on the
new final candidate before integration. Formatting/comments with no behavior
change need only relevant direct checks.

Record the checked commit/state, executed commands, results, skips and limits in
the normal task report or handoff. Do not add result caches, hashes or verification
metadata systems. Distinguish local tests from CI, device and upgrade acceptance;
report blockers without claiming integration readiness. Authorization to merge
or publish is separate from successful verification.

## Opt-in workload benchmarks

The high-volume tests under `benchmark/` remain outside ordinary application
discovery. Run `./scripts/run_test_benchmarks.sh` only when investigating post
snapshot serialization, bookmark cold loads, or following-feed deserialization.
It uses the pinned FVM SDK and concurrency one. These diagnostic workloads and
loose duration guards do not replace functional regression tests or constitute
stable performance budgets; compare repeated same-host measurements.

## Architecture and data boundaries

Start with the existing flow from source to consumer. Keep shared behavior
in the common contract and site-specific behavior in the integration that
owns it. A common interface does not guarantee identical capabilities,
storage semantics or cancellation behavior across implementations.

Identify the authority for each changed value. A saved record, a server
resource, a received mirror and a cached representation can describe the
same content without granting the same rights to edit, delete or publish it.
Do not infer ownership or access from a matching identifier, URL or file.

Bind work to its intended source and account. When that context can change
during asynchronous work, check that the result still belongs to the current
operation before publishing it or committing a mutation. Preserve unrelated
consumers of shared work. Cancellation, disposal and failure must release
resources owned by the operation.

For persistent changes, distinguish local storage, transferable data and
peer protocols. Trace each affected writer and reader, including recovery
paths. Preserve the last valid state when validation or preparation fails.
Follow [release compatibility](release_compatibility.md) for the applicable
published contracts.

## Code style

- For Riverpod, use `Notifier`/`AsyncNotifier` and manually declared
  providers; do not use code generation.
- Prefer factory methods or constructors for complex setup. Put constructors
  at the top of a class.
- Put business logic in state classes or dedicated files, not widgets.
- All code comments, documentation, commit messages, issues, design/merge plans,
  and agent handoffs must be written in English; only localization resources may
  contain other languages. Translate non-localization German prose before commit.
- Never hardcode user-facing text. Use `BuildContext` with `context.t`.
  Author new or changed translations in `packages/i18n/translations/en-US.json`
  only, unless other locales are explicitly requested. Preserve existing
  translations and English fallback, regenerate supported locales when inputs
  change, and never manually edit generated Dart.
- Use `equatable` for value equality when needed.
- Use pattern matching to make code more readable; use traditional
  `if`/`else` only when it improves readability.
- Treat external data as nullable and handle null cases explicitly.
- Comment only non-obvious logic or decisions, not what the code already says.

## UI consistency

Start with the closest existing interaction, not an isolated component.
Compare how users enter it, recognize the current state, complete the task
and return. Reuse Kurumi's public components and established interaction
patterns when they meet those needs. Explain exceptions in terms of behavior
or constraints that the existing component cannot satisfy.

Prefer `KurumiAnchor`, `KurumiPopupMenuItem` and `KurumiContextMenu` for
application menus. Keep rows within one popup visually consistent. Preserve
selection feedback, focus return, dismissal and disabled states when changing
the presentation. See [Choosing a menu or editor](ui_style_guide.md#choosing-a-menu-or-editor)
for component choices, routing and justified exceptions.

Keep the user's current item and intent explicit across asynchronous work
and navigation. A successful action may change which action is appropriate
next. Re-evaluate that choice when returning from a screen that can change
the underlying state. Do not equate an unavailable result with a confirmed
deletion, or a visible preview with a completed save.

Use `KurumiAppBar` and `KurumiSliverAppBar` for application toolbars. They fit
plain `Text` titles to the existing toolbar height and available width, retaining
fewer lines unless wrapping increases the rendered font size by at least 50%.
Each candidate fits the full title within its actual constraints, down to 12 sp;
only titles that cannot fit at that floor use a multiline ellipsis. They
preserve the original text scaler without restoring removed status-bar padding.
For compound titles, put each text label in `KurumiFittedText` with bounded
constraints (for example, inside `Flexible` in a `Row`); keep icons, buttons, and
editable search fields as controls. The toolbar preference is inherited by these
labels; outside toolbars (including bookmark cards), `KurumiFittedText` keeps
maximizing the fitting wrapped font size. These components are exported by Kurumi.

## Tests

- Focus on observable behavior rather than implementation details.
- Choose boundary cases that distinguish the expected behavior from a
  plausible regression. Depending on the change, this may mean two profiles
  on one site, repeated occurrences of one item, a late result after a
  source change, or a cold read after a successful write.
- Verify the relevant effect independently of its presentation. Inspect the
  restored records, outgoing payload, retained membership, released resource
  or absence of an unintended write when that is the behavior at risk.
  A successful UI action alone does not establish those properties.
- Keep functional tests independent of host speed and parallel scheduling. Use
  fake/injected clocks to assert exact timeout, cooldown, debounce or pacing
  behavior; use completers, events and explicit gates for async ordering.
- Await observable completion instead of sleeping for an assumed duration.
  Native I/O/widget decoding can use a bounded condition wait when no completion
  signal is exposed. Its timeout is a generous hang guard, not a latency budget.
- Preserve meaningful timing and cancellation coverage. Do not hide flakes by
  increasing fixed sleeps, retrying whole tests, deleting assertions or excluding
  tests. A timeout can be reevaluated as a hang guard when held work/state proves
  the behavioral contract independently of elapsed wall time.
- Keep strict elapsed-time budgets in explicitly justified performance tests,
  normally opt-in benchmarks with controlled conditions. Exercise changed async
  fixtures under the normal physical-core concurrency and relevant stress settings.
- Mock or stub external dependencies only; avoid mocking internal logic.
- Keep tests minimal and logically grouped. For repeated scenarios, use a loop
  over explicit test-case records with one `test()` per case.
- Do not test trivial language behavior, one-line getters/setters, or
  redundant validation. Protect meaningful logic and edge cases.
- Write clear sentence-style test names describing behavior and outcome,
  without function or class names.

For example:

```dart
final cases = [
  (input: 'valid@email.com', isValid: true),
  (input: 'invalid-email', isValid: false),
];
for (final c in cases) {
  test('returns ${c.isValid} for ${c.input}', () {
    expect(validate(c.input), c.isValid);
  });
}
```

## Persistent project knowledge

Before changing a non-obvious contract, read the relevant subsystem guide
from the [domain index](README.md) or a nearby README.

Keep durable decisions and their rationale in the relevant guide, not in
multiple workflow documents. Update that guide within scope when a change
invalidates its account of the current contract. Keep exact implementation
details in code and observable invariants in regression tests.

Distinguish current behavior and approved requirements from proposals,
historical handoffs and dated verification results. Recheck historical
assumptions against the relevant revision before relying on them. Do not
turn temporary observations or speculative future needs into project rules.
