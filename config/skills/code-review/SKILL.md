---
name: code-review
description: Review code changes for real bugs, security problems and missing tests. Use when asked to review a diff, a branch, staged changes or specific files.
---
# Code review

## Steps
1. **Scope.** Run `git status`, then `git diff` and `git diff --staged`. For a branch, use
   `git diff <base>...HEAD`. If there is no diff, review the files the user named.
2. **Context.** For each changed function, read the whole function and its callers
   (use grep) before judging it.
3. **Check, in this order:**
   - Correctness: logic errors, off-by-one, wrong conditions, unhandled null/empty/error cases.
   - Security: injection, unvalidated input, secrets in code or logs, unsafe file or shell use,
     missing authorization checks.
   - Data and concurrency: lost updates, races, resources not closed, unbounded growth.
   - Tests: new behaviour or a fixed bug with no test that would fail without the change.
   - Compatibility: changed signatures, config, or output that other code depends on.
4. **Skip** style, naming and formatting unless they hide a bug.
5. **Run the tests** if the project has a test command and the user did not forbid it
   (this needs their approval). Report the real result.

## Output format
Findings first, most severe first. Each one:

```
[high|medium|low] path/to/file:LINE: one-line summary
  Code:    the exact line(s)
  Fails:   the input or state that triggers it and what goes wrong
  Fix:     the smallest change that resolves it
```

Then one line: `Verdict: ship | fix first | needs discussion`, and what you did not check.
If there are no real findings, write `No issues found` and list what you checked.
