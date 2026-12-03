# Native Windows Codex and Flutter development

## Objective

Make the complete Boorusama development workflow reliable from **native Windows Codex sessions**, including orchestrator workers, without requiring WSL. Keep Flutter and existing app behavior. This is a tooling/diagnostic task, not a Kotlin migration or a platform-support removal.

Base: `develop` at `2401a763da3bf9d0ffab41467553aadc60a9deee` (2026-12-03). Task branch: `maintenance/windows-native-development`. Reconcile with current develop before work; preserve other worktrees and the working WSL setup as a fallback. Follow AGENTS.md, the debug-issue skill, engineering guidelines and development workflow.

## Evidence and hypotheses

- Owner reports the blocker is Codex, not Flutter's general Windows support. An earlier Windows session restored Flutter 3.47.3 but analysis reported >10,000 unexpected findings and nearly all tests failed. Root cause remains unverified. Current develop pins **3.47.2** in .fvmrc; use the actual checkout's pin, not the previously installed SDK.
- init.sh, gen.sh, scripts/bootstrap.sh, scripts/toolchain.sh and scripts/run_regression_tests.sh currently assume Bash. README documents WSL; docs/build_troubleshooting.md describes an existing libavif/Rust build-hook cache issue.
- Codex issue [#15038](https://github.com/openai/codex/issues/15038) reports Flutter/Dart hangs and SDK/cache/command-resolution workarounds; [#53174](https://github.com/openai/codex/issues/53174) reports native directory access failures despite working PowerShell reads. [#53605](https://github.com/openai/codex/issues/53605) reports MXC-specific hangs. These are leads, not established causes on this host.
- Official [Windows sandbox guide](https://learn.chatgpt.com/docs/windows/windows-sandbox) documents MXC and legacy fallbacks. [MXC design](https://openai.com/index/inside-the-codex-sandbox/) explains filesystem/network boundaries; [implementation notes](https://github.com/openai/codex/blob/main/codex-rs/mxc-sandbox/README.md) describe selection, environment handling and child-process lifetime. Recheck against the installed version.

## 1. Isolate Codex from the toolchain

Use a disposable native NTFS worktree, preferably with a short path, not a WSL filesystem/UNC path. Identify the actual shell/OS of the orchestrator and every worker: a Windows executable invoked from WSL is not proof of a native Codex worker. If the current session cannot launch native sessions, request only the necessary owner action and continue independent work.

Record Windows build, Codex CLI/app versions, effective CODEX_HOME, session permissions/backend, PowerShell, Git, Python, FVM, SDK, JDK, Android SDK/NDK and cache locations. Resolve commands with Get-Command and where.exe. Inspect FVM links/junction targets, .dart_tool/package_config.json, generated outputs and native hook prerequisites. Compare only relevant sanitized environment values. Never dump tokens, secrets, credentials or full private config.

Run the same bounded probes on the same checkout:
1. Normal native PowerShell (outside Codex, owner-authorized).
2. Fresh native Codex CLI and actual orchestrator/worker sessions.
3. MXC and available legacy elevated/unelevated backends, respecting policy; compare effective selection rather than assuming saved settings are applied.
4. If needed, a narrowly scoped, explicitly approved out-of-sandbox invocation as a diagnostic control.

For supported CLI versions (official guide: 0.162.0+), try this from the project directory with a bounded timeout:

```powershell
codex -c windows.sandbox=mxc sandbox --include-managed-config --permission-profile :workspace -- cmd.exe /d /c echo MXC_OK
```

Check exit status, then probe noninteractive PowerShell, native filesystem traversal (including Git in the resolved SDK), workspace write/patch and read/write to required tool caches, FVM command resolution, and a tiny disposable Flutter project. Compare bare invocation with explicit resolved .bat/.exe paths as a diagnostic; inspect /status and /debug-config when available. Test network dependency resolution and ADB loopback separately. MXC can terminate child processes when a foreground command exits; confirm Gradle, ADB and MCP lifetimes. Do not select MXC merely because the echo probe succeeds.

Use bounded command timeouts, captured stdout/stderr/exit codes and process-tree evidence; distinguish lock contention, startup hangs, permission failures and compilation errors. Clean up only task-owned orphan processes. Never globally kill Dart/Java/ADB or disable security controls.

## 2. Establish reliable tool permissions

Prefer working sandboxed execution. Grant only the actual SDK/FVM, Pub, Gradle and required native-tool cache paths and necessary network access using the installed Codex version's supported permission settings. Check effective policy, junction targets, and inherited worker configuration. If required, use supported narrow command approvals for tool invocations; do not install broad allow rules or use permanent Full Access as the solution. Back up machine-local config before authorized reversible changes. Respect managed requirements; do not weaken ACLs, security policies or protection of unrelated files. Keep host-specific paths and approvals out of Git.

Run multiple independent fresh sessions (including workers) to prove the configuration persists and routine commands no longer need the owner to run them manually.

## 3. Repair the actual repository workflow

From a clean Windows worktree using the pinned SDK:
- Initialize root and packages/boorusama_cli dependencies; reproduce the existing code-generation pipeline. Verify generated outputs and Windows package-config paths before interpreting analyzer findings.
- Run fvm flutter doctor -v, fvm flutter analyze --no-pub, one representative Flutter test and one Dart package test. If the old mass diagnostics recur, classify the first causal errors (missing imports/generated files, SDK mismatch, permissions, native hooks, etc.). Do not mass-edit source or suppress diagnostics.
- Identify Windows-specific failures in native hooks, SDK symlinks, path quoting/length, Python tooling, worktree setup and Gradle. Fix the smallest demonstrated cause; do not casually upgrade Flutter or dependencies.
- Make initialization, generation, full regression, worktree and build commands usable from native PowerShell. Reuse existing Dart/Python implementations where practical; Git for Windows Bash is acceptable if native executables run without WSL. Keep Linux/CI semantics and all existing checks. Avoid duplicating workflows or rewriting unrelated scripts.
- Verify the full app/package/CLI/tooling regression gate and a dev debug Android APK build. Add focused regression tests for changed tooling; do not skip tests or treat a failed baseline as success. Document exact native commands in README/docs. Consider a focused Windows CI smoke job only if justified; do not dispatch release workflows.

## 4. Native Android/Maestro and orchestrator acceptance

Use the native Windows Android SDK, adb and a Windows-hosted emulator. Remove WSL-only ADB_SERVER_SOCKET/JAVA_HOME settings from the new session as appropriate, not from other active environments. Verify native [Maestro CLI installation](https://docs.maestro.dev/maestro-cli/how-to-install-maestro-cli) and [Maestro MCP](https://docs.maestro.dev/get-started/maestro-mcp); configure the actual native Codex host/worker using its supported MCP config, absolute executable/wrapper path if needed, and Windows Java. Inspect the actual worker's tool list: a registered server or a working parent session is not proof of worker access.

Follow docs/android_emulator.md: claim a specific serial, renew before each device operation, use explicit serials and release the lease. Verify lease/worktree coordination across any simultaneously active WSL and Windows agents before touching a shared emulator; if coordination cannot be established, stop device tests. Run a dev APK install, launch, a screenshot or hierarchy inspection and one meaningful Maestro UI smoke interaction from a native worker. Do not modify production data. Test two isolated native worktrees/workers for safe simultaneous host checks, then serial/exclusive device use. Preserve existing emulator state.

## Definition of done and report

- Fresh native Codex sessions and actual workers can read/edit, run pinned FVM/Dart/Flutter, initialize/generate, analyze, run complete regression and build a dev APK without WSL or recurring manual shell work.
- Native ADB and Maestro MCP work in a worker; leased device acceptance passes.
- Linux workflow remains supported, with evidence for any changed shared scripts.
- Provide the working sanitized configuration recipe, exact command/exit-code matrix, root cause or bounded remaining hypotheses, test results, commit IDs, and any unavoidable approvals/owner actions. Store durable diagnostic artifacts under the repository's ignored task artifact directory, without secrets. Do not claim completion for unrun gates.
- Commit scoped repository changes locally on this branch; do not push implementation, merge, open PRs/issues, release, or delete the working WSL environment without separate authorization. If a Codex product defect blocks the goal, document the minimal reproduction and the safest practical workaround; do not pretend repository changes fix it.
