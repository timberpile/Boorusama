---
name: debug-issue
description: Diagnose a Boorusama symptom whose cause is uncertain; fix only when authorized.
---

# Debug an issue

1. Reconstruct the shortest sequence that produces the reported outcome,
   starting from the user's actual entry point. Identify the last correct state
   and the first observable difference from a working path. Include the action
   immediately before the symptom, even if it occurred on another screen.
   For example, a broken Open action may originate in a deletion performed
   before returning to the result screen. Separate observed behavior from
   assumptions about its cause.

2. Compare plausible causes using evidence that distinguishes them. Trace
   the failing transition through the actual reader, provider or repository
   and compare a working path. Where relevant, distinguish missing data,
   incomplete metadata, filtering, denied access, stale state and failed
   transport. A visible symptom or suspicious code is not proof of cause.
   If the evidence is insufficient, report the remaining hypotheses and the
   smallest check that would distinguish them.

3. When authorized, fix the cause rather than masking the symptom. Add a focused
   regression where practical; observe it fail first when inexpensive. For parallel
   failures inspect fixture assumptions against the [test rules](../../../docs/engineering_guidelines.md#tests).
   Replay the trigger and control, including [rendered behavior](../../../docs/engineering_guidelines.md#verifying-user-journeys)
   for visible failures. Follow [AGENTS.md](../../../AGENTS.md); report the cause,
   confidence, actual checks and remaining uncertainty.
