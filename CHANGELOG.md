# Changelog

## 2026-12-17 (OpenCode v2.6.0)

### Changed
- OpenCode pin raised from v2.5.1 to v2.6.0 (checksums from GitHub's asset digests; the arm64 zip was
  also verified by hand). Tested before the switch in a scratch folder with separate data folders:
  resolved config and every custom agent's permissions identical to v2.5.1, `run` and `serve` work,
  API needs the password (user `opencode`), and no process made a non-loopback connection.
- Breaking changes in the release notes that touch us: the web UI needs a recent browser (Chrome or
  Edge 137+, Firefox 153+, Safari 27+); database migrations are forward-only (rollback copy kept at
  `~/.local/bin/opencode.v2.5.1`, but a migrated database cannot go back); subagents can now spawn
  subagents (nesting 2).
- All subagents (`@tests`, `@skim`, `@find`, `@scan`, `@web`, `@websearch`, `@second-opinion`) now
  carry an explicit `subagent *: deny`, so the new nesting cannot make them delegate.
- Ollama stays at v0.40.22: v0.40.23 only adds three decision models.

## 2026-12-16 (browser UI)

### Added
- `localcode web [port]`: OpenCode v2's web UI on 127.0.0.1 with a random per-run password, using
  this setup's config and data folders. Tested: localhost-only listener, 401 without the password,
  a prompt through the server answered by the `verify` agent, no outbound connections except Ollama.

## 2026-12-14 (cloud and Terraform field)

### Added
- Menu option 7, `cloud` agent, and skills `terraform-terragrunt`, `aws`, `gcp`. Read-only by
  design: plan, apply, destroy, import, state and `--all` commands are denied in the agent's
  permissions; offline format and validate checks and read-only cloud CLI calls ask first.
  The menu's "something else" is now option 8.

## 2026-12-14 (reference material and scanners)

### Added
- `fetch-knowledge.sh`: downloads OWASP Cheat Sheets (144) and ASVS 5.0 (27 chapters), Home Assistant
  automation docs (18 pages) and the semgrep rules (about 1,500 rules for common languages) into
  `~/.local/share/localcode/knowledge/`.
- Scanners installed with Homebrew on this Mac: gitleaks 8.30.1, bandit 1.9.4, semgrep 1.188.0.
  Verified offline: bandit and semgrep (local rules, `--metrics=off`) flag the planted SQL injection,
  gitleaks (`--redact`) flags a token-shaped string and prints no value.

## 2026-12-13 (smart home and video prompt fields)

### Added
- Menu options 5 (Smart home) and 6 (Video prompts); `LOCALCODE_FIELD=smarthome|videoprompt`.
- `smarthome` agent with skills `smart-home-planning` and `home-assistant-automation`, and
  `localcode hacheck FILE` (structural check of Home Assistant YAML: parses, trigger and action
  present, valid entity ids, quoted states, risky actions guarded). It is not Home Assistant's own
  check; the agent says so. Your devices go in `~/.local/share/localcode/knowledge/smarthome/my-home.md`.
- `videoprompt` agent with skills `video-prompt` and `shot-list`, and `localcode promptcheck FILE`
  (all slots present, length, aspect and duration per profile, camera term, no negations).
  `config/video-models.json` holds placeholder limits: edit them for your model.
- `bench/field_evals.py smarthome|video`: 7 automation requests and 6 video ideas, graded by the
  checkers plus intent patterns.
- Each field has a reference folder under `~/.local/share/localcode/knowledge/` that the agents
  search before answering.

## 2026-12-13 (security field)

### Added
- Field menu option 4, Security (`LOCALCODE_FIELD=security`), with a read-only `security` agent,
  skills `secure-code-review`, `threat-model` and `security-finding`, and a `@scan` subagent for
  semgrep (local rules, `--metrics=off`), bandit and gitleaks (`--redact`). Scanners are optional and
  not installed by the installer. Reference folder: `~/.local/share/localcode/knowledge/security/`,
  searched with `localcode search --path`.
- `bench/security_eval.py`: ten planted-vulnerability files and four safe look-alikes, graded on the
  agent's final `CWES:` line (found, left alone, false alarms). Results in `bench/BENCHMARKS.md`.

## 2026-12-12 (code search)

### Added
- `localcode index` and `localcode search "question"`: local search over the current repository,
  keyword and meaning combined (embeddings from Ollama's `nomic-embed-text`, 127.0.0.1 only).
  The index is a SQLite file under `~/.local/share/localcode/index/`; files the agent may not
  read (`.env`, keys, `*.tfvars`...) and anything in `.gitignore` are never indexed. Works with
  keywords alone until the embedding model is pulled. The agent may run `localcode search`
  without asking, and `AGENTS.md` tells it to use it before grepping widely.
- `@websearch` subagent and `localcode websearch "query"`: web search through the Brave Search API.
  Every search asks first and shows the exact query. The only command the agent can run is
  `localcode websearch`, which talks to api.search.brave.com only, reads the key from the macOS
  Keychain (`localcode websearch --set-key`, typed by you; no agent sees it), and refuses queries
  that look like paths, e-mail addresses, keys, IPs, code or pasted text. Results come back as
  titles, URLs and snippets, labelled untrusted; `@web` reads a chosen result. `/websearch` forces it.
  Optional: without a key nothing changes and web search stays off.
- `/find <question>` command forces `@find` to run as a subagent (the local model rarely delegates on its own).
- `@find` subagent: runs `localcode search` (its only allowed command), opens the best matches and
  returns confirmed `path:line` answers. The main agent is told to use it for "where is X" questions.
- Installer: `EMBED_MODEL` (default `nomic-embed-text`, empty to skip); `localcode doctor` checks it.

## 2026-12-12 (performance settings)

### Changed
- Ollama pin raised from v0.40.17 to v0.40.22. Checksum is the SHA-256 GitHub reports for the
  asset. Release notes since v0.40.17: v0.40.22 pages inactive MLX conversations to disk
  (less prompt reprocessing after a model unload or restart; it can use up to 10% of the
  disk, see Ollama's FAQ), v0.40.20 changed the OpenAI-compatible endpoints that OpenCode
  uses. Not yet installed or re-benchmarked on this Mac: after installing, run
  `localcode doctor` and `bench/bench.py`.
- Subagents and the review/verify agents have a `steps` limit (4 to 12) so a looping agent
  stops instead of running for many minutes.
- `tool_output` capped at 600 lines / 24 KB per tool result to keep long logs out of the 64K
  context. These numbers are a first guess; the OpenCode docs state no default.
- `compaction.background` off: summaries are written when due, not in parallel with your
  work on the single model slot.

## 2026-12-12 (subagents)

### Added
- `@tests` (runs the tests, reports only failures), `@skim` (read-only summariser for large
  files, logs and diffs) and `@second-opinion` (independent check by a different model).
- `SECOND_MODEL` installer option for `@second-opinion`; without it the agent and the second
  model entry are left out. `localcode doctor` checks the three agents and the second model.
- `AGENTS.md` tells the main agent when to delegate to them. `/tests` and `/skim` commands run
  those two as forced subagents; a rule bans hiding test errors after a trial in which the
  agent reported failing tests as passing.

## 2026-12-01 (UI and review)

### Added
- `localcode review`: read-only reviewer agent (`config/agent/review.md`, low-temperature
  model variant, edits denied) driven by a `code-review` skill (`config/skills/code-review/SKILL.md`).
- `config/` folder installed to `~/.config/localcode/`: review agent and skill, global
  `AGENTS.md` rules, and `cli.json` (UI theme, follows the terminal's colours).
- `localcode` starts Ollama if it is stopped, prints a one-line banner, and passes
  `-c` / `mini` through to OpenCode.

- `verify` agent (`config/agent/verify.md`), `/verify` command and `localcode ask`: a second
  read-only pass that checks the answer's claims against files and command output.

- Session start asks which field you are working in (coding, interview questions, code
  review, other) and opens with the matching agent. New `interview` agent and
  `interview-questions` and `debugging` skills.
- `handoff` and `grill-me` skills (written here, inspired by Matt Pocock's skills; the upstream
  `grill-me` is a stub that calls a skill we have not read). Skills not on the list in
  `opencode.json` now ask before loading. `AGENTS.md` gains a never-claim-done-unverified rule.
- `@web` agent: the only way to fetch a web page. Read-only tools, per-URL approval, refuses
  private/internal addresses and credentials in URLs, quotes injection attempts; the main
  agents treat its output as untrusted. `localcode doctor` checks the fetch controls.
- `localcode doctor` (`config/doctor.sh`): read-only health check of the setup.
- `bench/bench.py`: six-task benchmark that records results with model and tool versions;
  its self-test runs in CI.

### Changed
- OpenCode pin raised from v1.19.5 to v2.5.1 (latest release), a major-version jump. Checksums
  are the SHA-256 digests GitHub reports for the release assets. Everything below was
  adapted to v2 and checked with `opencode debug config` / `debug agents` and a real
  `localcode review` run on v2.5.1; the benchmark figures in RUNBOOK.md were measured on v1.19.5.
- `opencode.json` and the agent files are now written in v2's native format (`providers`,
  ordered `permissions`/`policies`, `agents`, `commands`; `shell` instead of `bash`). The
  resolved permissions are identical to what v2 produced by migrating the old files.
- Agent `temperature` is not a v2 setting. The agents now use model variants instead:
  `precise` (0.1: review, verify, web) and `coach` (0.4: interview), defined under
  `providers.ollama.models`. Whether Ollama honours them is unverified (see bench/BENCHMARKS.md).
- `localcode` runs OpenCode with `--standalone`: v2 otherwise talks to a shared background
  service that ignores this setup's config and data folders. Own data, cache and state
  folders (`~/.local/share/localcode`) keep it apart from other OpenCode installs; v1 and v2
  databases are not compatible.
- The field menu selects the agent with `default_agent` (v2 has no `--agent` flag on the UI).
- UI settings moved from `tui.json` to `cli.json`, read through `XDG_CONFIG_HOME`.
- `localcode` sets `OPENCODE_CONFIG_DIR` to `~/.config/localcode`, so a global
  `~/.config/opencode` setup is no longer mixed in.
- `localcode` warns when it falls back to a non-pinned OpenCode or when the running version
  differs from the pinned one (the installer records it in `~/.config/localcode/opencode.version`).
- Read-only `git status/diff/log/show`, `ls` and `pwd` no longer ask for approval.

## 2026-11-27 (model)

### Changed
- Apple Silicon with 36 GB or more now installs `qwen3.5:35b-a3b` instead of
  `qwen3-coder:30b`. In the pinned OpenCode it passed 13 of 16 test tasks in 339 s with
  no failed tool calls, against 11 of 16 in 1,585 s; it also uses 3 GB less memory.
  Figures and the `flint:40b` comparison are in RUNBOOK.md.
- Ollama pin raised from v0.40.15 to v0.40.17, the version the new model was tested on.
- `update-pins.sh` reads the `qwen3.5:35b-a3b` digest from a local Ollama, because the
  registry serves Apple Silicon a different build of that tag.

## 2026-11-27 (performance)

Measured on an M4 Pro 48 GB with `qwen3-coder:30b`; figures are in RUNBOOK.md.

### Changed
- Apple Silicon with 48 GB or more now gets a 64K context (was 32K below 64 GB): 25 GB
  resident, all on the GPU. 36–47 GB stays at 32K.
- The context cache is back to full precision (f16), which generated about 8% faster
  than q8_0. `KV_CACHE=q8_0` restores the memory saving.
- `localcode` starts loading the model at launch.

### Added
- The installer loads the model once and warns if any of it runs on the CPU.

### Fixed
- Secret-file read rules for `.ssh`, `.aws`, `.gnupg` and `.netrc` now match at the
  project root too (paths are matched relative to the project).
- Docs: ignoring project config also skips the project's `AGENTS.md`.

## 2026-11-27

### Security
- The read tool is denied for common secret files (`.env`, keys, `.ssh`, `.aws`, `.gnupg`).
- Default models are checked against a pinned manifest digest after download.
- `localcode` ignores a project's own OpenCode config unless `LOCALCODE_PROJECT_CONFIG=1`,
  and runs the pinned `~/.local/bin/opencode` rather than another copy on `PATH`.
- The "cloud disabled" check reads a fresh log instead of one appended across runs.

### Changed
- The local-only config now lives in `~/.config/localcode/opencode.json`; OpenCode's
  global config is no longer overwritten. Existing installs: re-run the installer.
- `opencode.json` is a template with `__MODEL__`, `__CTX__` and `__OUTPUT__` placeholders;
  the reply limit scales with the context size.
- Ollama runs with flash attention and an 8-bit context cache; `KEEP_ALIVE` is configurable.
- Upgrades replace `~/.local/ollama` wholesale; one config backup is kept instead of one per run.
- The generated plist is XML-escaped and linted; `MODEL`, `CTX`, `MODEL_GB` and
  `KEEP_ALIVE` are validated.

### Added
- `./install-macos.sh --uninstall`.
- `update-pins.sh` to refresh versions, checksums and model digests.
- CI (shellcheck, gitleaks, macOS dry run), an optional pre-commit hook, `README.md`.

### Fixed
- The installer no longer exits when port 11434 is free (`lsof` returns 1 under `pipefail`).
- The runbook's model table now covers every memory size and matches the script.
