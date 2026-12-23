---
name: design-change
description: Resolve significant Boorusama UX, architecture or persistence decisions, or produce a requested design.
---

# Design a change

Describe the goal, current behavior and problem. Explain the trade-off behind
the recommendation. Distinguish approved decisions from proposals and ask
only about unresolved choices that materially affect the outcome.

For interaction design, compare the existing workflow with the smallest viable
alternative. Weigh the cost of another setting, mode, confirmation or step.
Describe what users see at entry, after acting and on return. Where relevant,
identify what previews change, when changes persist, what cancellation restores
and how interrupted work resumes. Account for meaningful differences between
sites, profiles and input methods.

For shared behavior, trace the existing producer and consumers before choosing
an abstraction. Distinguish content identity, source authorization, ownership
and lifetime where they differ. Identify which state is authoritative, what
can be reconstructed, and what must survive failure or restart. Keep
engine-specific behavior behind existing capabilities unless another real
consumer needs the same contract.

No automatic plan or implementation. For a requested persistent design use
`docs/designs/<date>-<name>.md`; preserve historical material. Apply
[AGENTS.md](../../../AGENTS.md) to repository edits.
