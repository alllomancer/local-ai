---
name: handoff
description: Write a handoff note so a fresh session can continue the current work. Use when asked to hand off, wrap up, summarise the session for later, or when the context is getting full.
---
# Handoff

Write one markdown file to the OS temp folder (`$TMPDIR`, else `/tmp`), not the project, and
tell the user its path.

Contents:
- **Written:** the date and time, and a warning that everything below was true then. The next
  session must re-check branches, files and test results before relying on them.
- **Goal:** what we are trying to achieve, in two sentences.
- **Done:** what changed, as file paths. Do not paste diffs or code that is already in files
  or commits; refer to them.
- **State:** what works, what fails (with the exact command and error), what was not checked.
- **Next:** the next three steps, in order.
- **Decisions:** choices made and why, so they are not re-argued.
- **Skills:** which skills to load in the next session.

Remove anything sensitive: keys, passwords, tokens, personal data. If the user passed
arguments, treat them as what the next session will focus on and shape the note around it.
