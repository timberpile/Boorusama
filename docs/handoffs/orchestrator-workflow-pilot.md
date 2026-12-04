# Orchestrator follow-up and first issue-to-PR pilot

## Scope and evidence

Continue the local-first evaluation on Orchestrator v0.15.9, with all implementation, review and tests on the existing WSL workstation. Read current AGENTS.md, the applicable skills, docs/development_workflow.md, docs/issue_workflow.md, docs/engineering_guidelines.md, and docs/android_emulator.md. Do not change project-wide workflow policy during this trial.

The initial [acceptance report](orchestrator-local-validation-results.md) is available at commit `21a2f65c7962bfb64ea7f2306af7faa1e4b46913` on `maintenance/orchestrator-local-validation`. Its full regression passed (8,877 app, 1,960 package, 59 shell, 149 Python checks passed; four skips), as did fresh setup, parallel isolation, two zero-finding analyses, a real red/green UI probe, dev APK builds and session resume. The runtime probe was reverted. Maestro and Windows-backed ADB discovery passed; actual device actions were not authorized. Cancellation of a turn did not stop its owned shell command. Native review rejected the local-only commit with REVIEW_INVALID because it had no open PR.

This handoff has two entry points. A continues the existing diagnostic worker and report. B is for a project orchestrator session when the maintainer supplies a real task. Do not implement the pilot on the diagnostic branch. Use a separate ordinary issue-linked task branch.

## A. Finish local acceptance

Continue the existing worktree on `maintenance/orchestrator-local-validation`. Fetch and inspect the new handoff and current branch tips; preserve local work and existing ignored artifacts. Fast-forward only when safe, never reset or create a competing copy of the active diagnostic branch.

### A1. Android

The remaining device retest is already detailed in the acceptance report under **Exact device retest**. Reuse its retained baseline/probe APKs and exact probe revision `586023c192222cc4079edd87a1624f35b979f726`, after verifying artifact identity. Do not rebuild or rerun the full suite merely for report edits.

- Obtain explicit maintainer designation of a disposable emulator (the earlier discovered serial was emulator-5554). Until then continue non-device work; do not act on any discovered physical device. A serial in the report is not permission.
- Preserve the Windows ADB bridge and existing scoped configuration. Follow the repository's lease procedure, using explicit device IDs, renewing before each operation and releasing on every exit. Keep each operation below the documented bound. Never print lease tokens or full device/config inventories.
- Preflight installed Dev app identity, signing compatibility and a data-preserving restore path. Retain the exact previous APK set safely. If incompatible, blocked; no uninstall, data reset, production install or signing-key change.
- Complete real Dev APK install and installed identity verification, native Maestro launch/navigation/assertions/safe screenshot, and targeted interactive Flutter run/debugger attach/hot reload. Use the existing dev flavor, pinned SDK, and documented local dev configuration. Preserve credentials and signed-in accounts. Use a disposable workspace for probe-source/hot-reload changes without switching another worker's branch.
- Restore pre-test source, installed compatible APK and observable app behavior. Stop only owned debug processes, preserve data, release the lease, and report any incomplete restoration.

### A2. Cancellation and recovery

Reproduce the known orphan-child behavior with a bounded harmless command and its own short-lived child tree, unique durable start/exit/signal markers, and no devices, network mutations or expensive build. Record exact AO/Codex versions, Chat or Terminal UI, process IDs/parent/group relationships and termination times without printing process environments or secret-bearing command lines. Compare normal turn interrupt with the supported stop/resume operation, if safe; distinguish a stopped turn from a stopped command. Verify a fresh retry and preserved worktree.

Investigate the cause against the installed versions and supported controls. Propose the minimal fix or supported workaround. If necessary use a task-owned process group, bounded timeouts and explicit targeted cleanup; verify identity and ownership before signaling, and never kill shared ADB, Gradle, daemon or other agents. Verify no owned child remains before retry or worktree cleanup. Do not modify global permissions or install an unreviewed patch to AO. Report a reproducible upstream bug draft if needed, not an actual new issue without approval.

Record PASS / FAIL / BLOCKED / NOT RUN for automatic cancellation separately from manual cleanup. A bounded command exiting later does not pass cancellation. Until automatic cleanup is verified, use attended sessions only and require owned-process cleanup before restarting cancelled work.

### A3. Record results

Append a dated follow-up to the existing acceptance report and commit it locally on the diagnostic branch. Record device and cancellation results, tested revisions, commands/exit codes, sanitized evidence and limitations. No remote push, merge, issue/PR creation or deletion is authorized for A. Keep all existing evidence and unrelated work.

## B. First real task — manually initiated, supervised PR lane

Goal: one real maintainer request becomes an agreed GitHub issue, a local worker implementation, a draft PR, independent review and fixes, and a final maintainer decision. No bespoke orchestration service, policy overhaul, scheduled automation or automatic issue intake is needed for this first trial.

The maintainer can initiate this from the project orchestrator's Chat. For a fast first test choose a small, well-defined, real bug or isolated behavior improvement without storage/migration, authentication, release/signing or device changes. An attended non-device pilot need not wait for Android qualification, but cancellation limitations must be respected. Do not invent an issue or feature just to fill the pilot.

### B1. Discuss, then obtain one scoped authorization

- Inspect the actual code, existing open/closed issues and branches. Discuss the requested behavior, propose concrete acceptance criteria, identify important tradeoffs and ask only necessary product questions. If an issue already exists, use its number and reconcile it with the agreed scope.
- Present a concise English issue draft using the existing issue workflow. The maintainer's explicit approval of the draft **and** implementation/push/draft-PR scope is the single admission gate. Merely discussing an idea or opening an issue does not authorize implementation.
- Suggested user authorization: "Approved. Create or update this issue, implement it locally, push its task branch, create a draft PR to develop and run independent reviews and scoped fixes. Stop for my final review; do not merge." This authorizes only this issue, its branch, PR and necessary review/metadata actions; no unrelated work, release or merge. If the agreed scope materially changes, stop and get a new decision.
- Create/reuse the approved issue, using real issue ID and existing labels/claim rules. Use the existing task branch/worktree if one is active; otherwise use the repository's branch grammar and current develop base. Do not invent IDs or let AO default branch names override repository policy.

### B2. Delegate to a real local worker

Use the project's existing role/model settings and normal permissions. Verify develop base, automatic setup, correct task branch and issue association. For a new branch, the tagged AO CLI documents `ao spawn --project <id> --kind worker --name <name> --issue <number> --branch <approved-branch> --prompt <task>`; use actual local help and current project/session IDs. Existing branches must use supported attachment/reuse rather than spawning a replacement. A PR claim does not switch the checkout. The supervisor must not implement instead of the worker just to claim delegation success.

Provide the worker the agreed scope, issue, acceptance criteria, project rules and publication authorization. It should inspect, implement, run targeted tests and final Dart analysis, commit scoped work and report evidence. Keep one owner per issue/branch. Use `ao report --needs-input --note ...` for genuine blockers or a missing user decision; report the question with a recommendation. Pause work rather than guessing; resume the same worker after the maintainer replies. Confirm delivery via actual session state, not just a successful message-send command.

### B3. Draft PR and independent review

- After local focused verification, reconcile with current origin/develop as required by repository policy. Push only the approved task branch. Create a draft PR targeting develop, with concise English title/body and `Refs #N`. Do not include raw logs or test-count claims in the PR body. Record local verification in the task report and use actual CI checks for hosted evidence.
- Link/claim the PR to its owning worker. Confirm the real remote head equals the intended local commit, the expected base, and correct PR ownership. The documented `ao session claim-pr <pr-url>` command can associate an existing PR; use no-takeover when ownership conflicts must be rejected.
- Use the separately configured native reviewer. Native scheduled auto-review pauses on drafts in v0.15.9; request explicit `ao review trigger <worker-session-id>` (or from the worker, `ao review trigger`). Inspect actual status using `ao review ls <worker-session-id>` and the Reviews inspector. Verify an independent run against the exact PR head with a real verdict. A review failure/timeout/cancel or stale head is not a pass.
- Enable the owning worker's review feedback delivery for this pilot. Verify a real required finding reaches the worker, if one arises. If no required findings arise, report that fact; exercise the routing path with one clearly labeled, maintainer-approved scoped follow-up comment instead of deliberately introducing a defect into production code. Do not fabricate reviewer findings or reviews.
- Worker addresses all confirmed required findings, reruns affected checks and pushes scoped corrections to the same PR. Resolve only addressed threads with evidence. Request a fresh review after each changed head. Limit automated repairs to two rounds for the first pilot, enforced by the supervisor stopping/requiring a decision; v0.15.9 has no configurable reaction retry budget. Do not let additional automatic feedback runs override this stop: disable auto-fix/auto-review for the session or pause it, and verify any already running work is stopped safely. Escalate unresolved disagreements, missing requirements, policy issues and repeated failures to the maintainer.
- Keep optional suggestions distinct from real blockers. Never substitute a model score, green policy CI, a reviewer comment or a worker's self-review for independent correctness evidence.

### B4. Final review and integration gate

- After review fixes, run final analysis and complete `./scripts/run_regression_tests.sh` on the actual combined candidate with current develop (and relevant device/compatibility acceptance if scope requires). Reuse unchanged-candidate evidence according to repo rules; a changed runtime/base requires requalification. Avoid running the full suite for every minor review round.
- Verify current exact head/base, independent review completion, required CI, unresolved required findings and local tests. Keep draft on any missing or failing required check. If all agreed checks pass, mark ready for review as authorized and send one concise maintainer handoff: issue and PR links, scope, head SHA, test/review summary, residual risks, proposed merge action. Use `ao report --done --note ... --pr-created <url>` where appropriate; verify current CLI semantics. Do not equate AO's merge-ready notification with permission or the repository's complete local gate.
- The maintainer either gives feedback (same worker/PR, rerun affected checks and fresh review) or explicitly authorizes integration. Stop before merge until that decision. After explicit approval only, follow current development_workflow.md: recheck candidate, required checks and actual head/base, manual squash merge to develop with an English Conventional Commit subject and real issue number. The human may merge directly; otherwise use a verified explicitly authorized squash operation. Do not use a generic merge action whose method or head is uncertain. No auto-merge, force-push, release, unrelated branch deletion or master changes. Close issue and clean up only within verified integration authorization and repository rules. Do not discard local changes.

### B5. Measure the pilot, not just the outcome

Record a short report of actual user touchpoints, time spent, manual interventions, review rounds, command/permission failures, result and observed head/base. Check issue creation, delegated ownership, PR linking, native review, feedback delivery, changed-head review, final notification and human gate separately. If a necessary event could not be exercised, mark it untested. Do not enable intake for ordinary public issues or start another task autonomously.

Keep the ordinary branch-only path available. In that path a distinct read-only reviewer can inspect the issue and exact local diff/SHA, the supervisor forwards findings, and the maintainer authorizes a verified local squash integration to develop. AO's native review lifecycle is PR-based, so this alternative needs manual/custom coordination. Compare after the first real PR trial before changing the project-wide default. Both paths retain the same local tests and squash history.

References (installed version):
- [Roles and spawning](https://github.com/OrchestratorInc/agent-orchestrator/blob/v0.15.9/frontend/src/docs/content/guides/per-role-agents.mdx)
- [Review loop and draft behavior](https://github.com/OrchestratorInc/agent-orchestrator/blob/v0.15.9/frontend/src/docs/content/guides/review-loop.mdx)
- [Feedback controls](https://github.com/OrchestratorInc/agent-orchestrator/blob/v0.15.9/frontend/src/docs/content/guides/reactions.mdx)
- [CLI and structured reports](https://github.com/OrchestratorInc/agent-orchestrator/blob/v0.15.9/frontend/src/docs/content/cli.mdx)

No new feature, issue, PR or merge is approved merely by publishing this handoff. The actual pilot authorization comes from the maintainer's scoped conversation in B1.
