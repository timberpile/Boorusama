---
name: implement-change
description: Implement a clear Boorusama change or execute an approved plan or detailed design.
---

# Implement a change

1. Trace affected callers, concrete implementations, tests and nearby patterns.
   For changes to shared contracts or behavior, check alternate readers or
   writers that bypass the changed entry point.

2. Make the smallest cohesive change that preserves the surrounding
   contracts. For storage, import/export or sync changes, establish the released
   producer and required preservation behavior using
   [release compatibility](../../../docs/release_compatibility.md).
   A changed feature requirement does not by itself authorize dropping
   published data support.

3. For UI changes, inspect a comparable interaction and
   follow the [UI conventions](../../../docs/engineering_guidelines.md#ui-consistency).
   Localize visible text and accessible labels. Avoid explanatory copy that
   merely repeats an already clear control or state.

4. Protect meaningful behavior and edge cases with [tests](../../../docs/engineering_guidelines.md#tests).
   Review the result against the request and follow [AGENTS.md](../../../AGENTS.md)
   for verification, commits and reporting.

## When working from a plan

If execution is requested, read the plan and relevant design, then check the
intended end state against current source. Reuse the authorized task worktree.
Follow dependencies, batch related edits and adapt obsolete mechanics without
changing intent. Resolve material scope, product or architecture deviations
with the user. No per-step approvals, commits or progress ledger by default.
Compare the final behavior and diff with the plan; report deviations and
pending checks rather than replaying each step.
