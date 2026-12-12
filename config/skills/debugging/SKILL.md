---
name: debugging
description: Find the cause of a bug or failing test before changing code. Use when something fails, throws, gives a wrong result, or a test is red.
---
# Debugging

1. **Reproduce.** Run the failing command or test and copy the exact error. If you cannot
   reproduce it, say so and stop guessing.
2. **Locate.** Read the code at the failing line and its callers. Use grep to find where the
   value comes from. Do not edit yet.
3. **Hypothesise.** State one cause in a sentence and what you would see if it were true.
4. **Test the hypothesis** with the cheapest check: print a value, run a smaller case, or read
   the data. If it is wrong, drop it and form the next one; do not stack guesses.
5. **Fix** the cause with the smallest change. Do not fix unrelated things.
6. **Prove it.** Re-run the original failing command and the project's tests. Report the real
   output. If a fix fails twice the same way, stop and explain what you learned.

Never claim a bug is fixed without running something that failed before and passes now.
