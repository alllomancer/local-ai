---
name: security-finding
description: Format for writing up one security finding with severity, evidence, impact and fix. Use whenever you report a vulnerability.
---
# Security finding format

One block per finding, in this shape:

**[SEVERITY] Short title (CWE-nnn)**
- **Where:** `path:line` (the sink) and the source of the untrusted value.
- **Evidence:** the exact lines, quoted. Say how attacker input gets from source to sink.
- **Impact:** what an attacker gains, in one sentence, and what they must already have.
- **Fix:** the smallest safe change, as a code snippet, and what to verify afterwards.
- **Confidence:** high (traced end to end) / medium (sink reached, source assumed) / low (pattern only).

Severity: Critical = remote, unauthenticated, full compromise or mass data loss. High = remote
with low privilege, or serious data exposure. Medium = needs unusual conditions or user action.
Low = hardening, little direct impact. Never rate by the pattern alone; rate by the real path.

Do not include working exploit payloads. A safe proof is a one-line description of the input that
would trigger the bug (for example "a `name` containing a single quote"). Never print secrets you
find: show the file and line and the first four characters at most.
