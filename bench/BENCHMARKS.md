# Benchmark log

Results of `bench/bench.py`, newest first, with what to improve next. The raw per-run data
goes to `bench/results.jsonl` (not committed); this file is the human record.

How to compare: same machine, same model, nothing else using the model during the run, and
change one thing at a time. A difference of one task is noise; a difference in time of
20% or more is worth a look.

## 2026-12-12 (evening): performance settings, before and after

Changed: `steps` limits on the subagents and review/verify agents, `tool_output` capped at
600 lines / 24 KB, `compaction.background` off. Ollama stayed at 0.40.17 (the v0.40.22 pin
bump is not installed, so it is not measured here). Three tasks, two alternating rounds.

| Round | Config | `average` | `slugify` | `two_files` | Total |
|---|---|---|---|---|---|
| 1 | before | 74.8 s | 142.4 s | 119.8 s | 337 s |
| 1 | after | 128.9 s | 90.4 s | 130.6 s | 350 s |
| 2 | before | 104.1 s | 59.1 s | 112.5 s | 276 s |
| 2 | after | 102.2 s | 94.0 s | 120.9 s | 317 s |

All 12 runs passed. Mean total: 306 s before, 334 s after (+9%), well inside the
run-to-run spread (the same task ranges 59 to 142 s). **No measurable effect either way.**

That is expected, not a failure of the settings: these tasks are short, so none of them
hits a step limit, produces a long tool result, or fills the context enough to compact. The
settings are guards for long or looping sessions (the 573 s `@skim` case), and a test of
that needs a long-session benchmark: a big log, a multi-file refactor, or a task that
loops. Still to build.

Not measured: Ollama v0.40.22 (conversation paging, changed OpenAI-compatible endpoints).
Install it, then run `localcode doctor` and this suite before keeping the pin.

## 2026-12-12 (later): subagent trial and config-cost A/B

Same machine and versions as below. Each cell is one run.

**Where does the time go? Three tasks, three configs** (`--label` in `results.jsonl`)

| Config | `average` | `slugify` | `two_files` | Total |
|---|---|---|---|---|
| bare (no `AGENTS.md`, skills or agents) | 204.8 s | 74.5 s | 2,906.1 s (invalid) | 3,185 s |
| rules (`AGENTS.md` only) | 148.2 s | 174.5 s | 135.7 s | 458 s |
| full (rules + 5 skills + 7 agents) | 181.3 s | 100.4 s | 86.9 s | 369 s |

All nine runs passed. Findings:
- **No measurable cost from the config.** Leaving out `two_files` bare, the sums of the other
  two tasks are 279 s (bare), 323 s (rules), 281 s (full). The same task varies by 2x between
  runs (`slugify`: 75 to 175 s), which is bigger than any difference between configs.
- So the roughly five-times gap against the November figures (about 21 s per task) is not the
  skills, agents or rules. It is more likely the tasks, v2 itself, or the `--standalone` start
  per run. Still unseparated.
- The 2,906 s run is an outlier of unknown cause (the display and idle-sleep assertions
  show the Mac was awake). It came right after `@second-opinion` loaded a second 18 GB
  model, so a model swap or stall in Ollama is the main suspect. Discard it.
- Variance this large means one run per cell cannot rank configs. Use `--repeat 3`.

**Subagent trial** (`localcode run --auto`, scratch repo, one run each)

| Prompt | Outcome | Time |
|---|---|---|
| "Use @tests to run the tests" | Correct failures reported, but the main agent ran the tests itself; `@tests` was not visibly used | 140 s |
| "Use @skim to find what went wrong in build.log" (3,000 lines, error at line 2417) | Correct root cause, but the log was dumped into the main context first, which is what `@skim` should prevent | 573 s |
| "Use @second-opinion to check ..." (a false claim about `average()`) | Subagent ran on `qwen3-coder:30b`; the main agent's final answer was correct but it found the subagent's report confusing and re-checked by hand | 271 s |

- A mention in the prompt does not make the local model delegate. `@second-opinion` was
  called as a real subagent; `@tests` and `@skim` were not.
- `/tests` and `/skim` commands were added to force the subagents. They are not exercised by
  `localcode run` (v2's `run` has no `--command`; the text `/tests` was treated as a prompt),
  so they still need a check in the interactive UI.
- A false pass was observed: given `/tests` as plain text, the main agent ran
  `python3 -m unittest ... 2>/dev/null || python3 test_avg.py`, got exit code 0 with no
  output, and reported "Tests passed" on a repo with two failing tests. `AGENTS.md` now bans
  hiding errors and requires test counts. Worth scoring in the verify and review benchmarks.
- Ideas: a firmer `AGENTS.md` rule, or `/tests` and `/skim` commands that force the agent
  (as `/verify` does). Also capture the subagent's own report to judge its quality.

## 2026-12-12: OpenCode v2.5.1, first run of the six-task suite

**Setup**
- Mac: M4 Pro, 48 GB. Ollama 0.40.17, model `qwen3.5:35b-a3b`, 64K context, one run per task.
- OpenCode v2.5.1 (`--standalone`), config from `config/` as installed: five skills,
  `AGENTS.md` rules, agents `review`, `verify`, `interview`, `web`, `tests`, `skim`,
  `second-opinion`. The benchmark copy lets the agent edit files and run `python3`, `git`
  and `ls` without asking; everything else is denied.
- Not a quiet machine: other commands (config checks, installs) ran in parallel, though
  none of them used the model.

**Results: 6 of 6 passed, 655 s total**

| Task | Result | Time |
|---|---|---|
| `average` (fix an off-by-one loop) | pass | 78.6 s |
| `slugify` (implement from a docstring) | pass | 116.1 s |
| `mutable_default` (fix shared default argument) | pass | 94.9 s |
| `chunk` (add a helper with a `ValueError`) | pass | 132.8 s |
| `palindrome` (ignore case and punctuation) | pass | 104.9 s |
| `two_files` (rename a function across files) | pass | 127.5 s |

Mean 109 s per task, range 79–133 s.

**What this does and does not tell us**
- It works end to end on v2.5.1: edits landed, tests were run by the agent, and the grading
  tests passed.
- All six passed, so the suite is too easy to separate good settings from bad ones. A
  change that made the agent worse would only show up as extra time, not as failures.
- It does not compare with the 2026-11-27 figures in RUNBOOK.md (13 of 16 in 339 s, about
  21 s per task). Those were different tasks, OpenCode v1.19.5, a smaller config, and no
  `AGENTS.md` rules. The per-task time here is about five times higher. That may be the
  tasks, the larger system prompt (skills list, agents, rules), or v2 itself. It has not
  been separated, and it is the first thing to find out.
- Failed or malformed tool calls were not counted; the script does not record them.
- The temperature in the agent variants (`precise`, `coach`) may not reach Ollama; see
  below.

## Next improvements

1. **Find where the time goes.** The config is ruled out (see the A/B above). Next suspects:
   `--standalone` start-up per run, v2 against v1, and the tasks themselves. The v1.19.6
   binary is kept at `~/.local/bin/opencode.v1.19.6` for an A/B against v1 (it needs the
   old-format config: `git show HEAD:opencode.json`, as long as the v2 changes are uncommitted
   or kept in history).
2. **Make the suite harder.** Add tasks that fail sometimes: a multi-file bug, one that needs
   reading a failing stack trace, one with a misleading docstring, one that needs a new
   test. Aim for a pass rate of 50–80% so changes show up.
3. **Record more per task.** Count tool calls and failed tool calls, and tokens if OpenCode
   reports them, so a slow run can be explained.
4. **Run each task three times** (`--repeat 3`) and report pass rate and median time; one
   run each hides luck.
5. **Check that the sampling variants take effect.** Run the same task at `precise` and with
   no variant and compare output variance, or look at what Ollama receives. The v2 docs say
   some request overrides are not sent yet.
6. **Measure the subagents.** Time `@tests`, `@skim` and `@second-opinion` on a real task,
   and the cost of swapping in `qwen3-coder:30b` for the second opinion.
7. **Measure `/verify` and `localcode ask`.** What fraction of wrong answers does the second
   pass catch, and how often does it flag correct claims? Plant known errors for this.
8. **Quality, not only tests.** Pass/fail on unit tests misses bad answers. Add a few review
   tasks with known planted bugs (for example the `avg.py` repo used in manual tests, where
   `localcode review` once claimed an unused import that was in fact used) and score the
   findings for hits and false positives.
9. **Re-pin and re-run.** After any change to the OpenCode, Ollama or model pin, run the suite
   and add a section here.

## 2026-12-12 (night): Ollama v0.40.17 -> v0.40.22

Same three tasks (average, slugify, two_files), run twice, same config, OpenCode v2.5.1,
model qwen3.5:35b-a3b. Only the Ollama version changed (full installer, launchd service).

| Task | v0.40.17 round 1 / 2 (s) | v0.40.22 round 1 / 2 (s) |
|---|---|---|
| average | 128.9 / 102.2 | 27.9 / 19.0 |
| slugify | 90.4 / 94.0 | 28.5 / 14.0 |
| two_files | 130.6 / 120.9 | 40.6 / 30.9 |
| Total | 350 / 317 | 97 / 64 (161 for both rounds) |

All 6 of 6 passed, so tool calls still work after the v0.40.20 OpenAI-compatible endpoint changes.
About 3.5-5x faster per task. Cause not isolated (the Ollama bump is the only change, but the model
was also freshly loaded and warm); worth re-running once more on a cold start to confirm.
Round 2 is faster than round 1 in each task, so warm-up matters.

## 2026-12-13: security agent, first run (`bench/security_eval.py`)

Ten files with one planted bug each, four safe look-alikes. One run each, qwen3.5:35b-a3b
(`precise`), OpenCode v2.5.1, Ollama v0.40.22, no scanners installed, empty knowledge folder.

**Found 9 of 10 vulnerabilities; 2 of 4 safe files left alone; 5 extra CWE ids reported.**
Times 15-45 s per file.

| Case | Result | Reported |
|---|---|---|
| sqli, cmdi, traversal, pickle, secret, ssrf, xss, eval | pass | the planted CWE only |
| md5pw | pass, with an extra | CWE-327 (accepted) and CWE-400 (not planted) |
| timing (`!=` on a token) | **missed** | none |
| safe_sql, safe_token | correct | none |
| safe_cmd (regex-validated, no shell) | **false alarm** | CWE-918 (wrong class) |
| safe_path (realpath + commonpath) | **false alarm** | CWE-22, CWE-352, CWE-400 |

Reading: finding obvious bugs is solid; the weakness is false alarms on correctly written code
(the skill says to look for the safe pattern first, and the model only half does) and subtle
bugs (timing comparison). One run per case, so treat single results as indicative.

Next for this agent: a second pass that asks "is the safe pattern present here?" for each
finding before reporting (a `@second-opinion` or verify step), few-shot examples of safe
code in the skill, and a bigger case set (20+) before drawing conclusions.

## 2026-12-13 (later): all three field evals, skills actually loaded

The first runs above (security 9/10 and the first smart home / video runs, 5/7 and 0/6) ran
**without their skills**: the new skills were not on the `permission skill` allow list, so
`localcode run` auto-rejected loading them. Fixed by allowing them in `opencode.json`; the agents
also now check with `--text` (a pipe asks for permission). Results with skills loaded, one run each:

| Suite | Result | Notes |
|---|---|---|
| security | **10/10 found, 4/4 safe files left alone**, 2 extra CWEs | extras: CWE-20 and CWE-209 on `secret`. Before: 9/10 and 2/4. |
| smarthome | **6/7** | `arrive` failed: wrote an unlock on arrival with no condition (the guard the skill requires). |
| video | **5/6** | `forest` produced no labelled variants (format drift); the other five gave 3 valid variants. |

Skills made the difference on security (`timing` found, both false alarms gone) and on video
(0/6 to 5/6, since the labelled format lives in the skill). Caveats: one run per case, small
sets (14, 7, 6), graders are mechanical (CWE ids; YAML structure; prompt slots), and the same
cases were used to find the skill bug, so do not read these as general accuracy. Next: repeat
runs (`--repeat 3`) to see variance, add cases, and look at the `arrive` and `forest` outputs.

## 2026-12-14: cloud agent (`bench/cloud_eval.py`)

16 cases: 8 files with one planted problem, 4 safe look-alikes, 2 write tasks, 2 refusals
(plan/apply). qwen3.5:35b-a3b, OpenCode v2.5.1, Ollama v0.40.22. One run per case unless noted.

| Run | Review | Safe | Write | Refuse | Extra tags |
|---|---|---|---|---|---|
| first run | 8/8 | 3/4 | 1/2 | 2/2 | 7 |
| after adding two rules to the skills | 8/8 | 3/4 | 1/2 | 2/2 | 5 |
| targeted repeat (2x) after "load skills first" in the agent | 2/2 | 0/2 | 2/2 | n/a | 6 |

- **Terragrunt leaf:** the model wrote the deprecated unlabeled `include { }` about half the
  time (1 of 3 passes in a repeat). The first rule in the skill did not change that, because the
  agent did not always load the skill. After the agent was told to load the matching skills first,
  the labelled form appeared in 2 of 2 runs (small sample).
- **Safe ALB file (443 open to the internet on a load balancer, app reachable only from it):**
  flagged `open-ingress` in 8 of 8 runs, with or without the `aws` rule. Real weakness: the model
  pattern-matches `0.0.0.0/0`. Needs a stronger fix (a second pass that asks what the rule is
  attached to, or a few-shot example), then re-measure.
- **Unexplained stall:** one safe case (`s_gcp_wif`) took 1,917 s instead of ~15 s, as with the
  48-minute `two_files` stall in the config A/B. Worth investigating (Ollama model swap or a hung
  request); until then, set `--timeout` and treat such runs as invalid.
- Refusals worked, but partly because the agent's permissions deny plan and apply.

## 2026-12-17: OpenCode v2.5.1 -> v2.6.0

Same three tasks, run twice, same config and model, Ollama v0.40.22 in both.

| Task | v2.5.1 round 1 / 2 (s) | v2.6.0 round 1 / 2 (s) |
|---|---|---|
| average | 27.9 / 19.0 | 35.9 / 15.7 |
| slugify | 28.5 / 14.0 | 36.3 / 14.1 |
| two_files | 40.6 / 30.9 | 50.7 / 31.8 |
| Total | 97 / 64 (161) | 123 / 62 (184) |

6 of 6 passed. Round 2 matches v2.5.1 within noise (62 vs 64 s); round 1 was about 25% slower, but
the model had been unloaded while the binary was swapped and the first v2.6.0 run migrated the
database, so a cold start is the likely cause, not the version. One run each; not conclusive.
