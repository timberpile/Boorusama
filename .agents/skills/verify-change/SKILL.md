---
name: verify-change
description: Review a Boorusama change or independently verify its behavior and risks.
---

# Verify a change

Derive the user's goal and observable criteria from the request and approved
decisions. Compare the diff with callers and, when available, a working
alternative. Check likely regressions in lifecycle, access, nullable data,
invalidation, compatibility, localization and
[test coverage](../../../docs/engineering_guidelines.md#tests).

Trace the changed behavior through its real consumers. Check whether the
tests would fail for a plausible incorrect implementation, not merely whether
they exercise the new code. For data changes, compare what is written with
what another supported reader can recover. For shared or asynchronous state,
check who may publish a result after the original context changes.

For user-facing changes, follow the
[affected journey](../../../docs/engineering_guidelines.md#verifying-user-journeys)
through the controls available to the user. Check whether the intended action
is discoverable and reachable, whether its result is clear and whether the
next action still applies to the current item. Inspect rendered evidence for
visual claims. Distinguish an observed defect from a plausible risk or an
alternative design preference.

Use [AGENTS.md](../../../AGENTS.md) for check scope. State what remains unverified.

Review-only means no edits. For authorized fixes, recheck affected behavior.
This is not a routine second pass after implementation.
