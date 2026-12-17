# Local AI coding assistant — runbook

A Claude Code–style coding agent that runs entirely on one Mac. Prompts never leave
the machine, and the model server only accepts connections from the machine itself.

| Piece | What it does |
|---|---|
| **Ollama** | Runs the model and serves it on `127.0.0.1:11434` |
| **OpenCode** | Terminal UI agent (chat, reads/edits files, runs commands) |
| **Model** | Chosen from the Mac's memory (table below) |

Versions and checksums are pinned at the top of `install-macos.sh`
(`./install-macos.sh --check` prints them). That file is the single source of truth.

## Install on a new Mac

1. Copy this whole `local-ai/` folder to the Mac (AirDrop, USB, shared drive). The
   script needs `opencode.json` and `localcode` next to it.
2. Optional — see what it would do without changing anything:
   ```bash
   cd ~/path/to/local-ai && ./install-macos.sh --check
   ```
3. Install:
   ```bash
   cd ~/path/to/local-ai && ./install-macos.sh
   ```
4. Open a new Terminal window, `cd` into a project, and run `localcode`.

### What the script does

1. **Profiles the Mac** — chip (real hardware, even under Rosetta), cores, GPU, memory,
   free disk, macOS version, any existing Ollama/OpenCode, and whether port 11434 is taken.
2. **Picks the model** from that profile (table below).
3. **Shows the plan and asks** before downloading. It stops if macOS is older than 14,
   disk is short, or another server already holds port 11434 (e.g. the Ollama menu-bar app).
4. **Installs** Ollama (login service, `127.0.0.1` only, cloud off), the model, OpenCode
   and the local-only config in `~/.config/localcode/opencode.json`. OpenCode's own
   global config (`~/.config/opencode`) is left alone. Re-running keeps one backup
   (`opencode.json.bak`).
5. **Verifies** Ollama listens on localhost only, cloud is off (from a fresh log), the
   model is the pinned build, and it loads entirely on the GPU.

It needs internet only for the one-time downloads (Ollama and OpenCode from GitHub, the
model from Ollama's registry). Both binaries are checked against pinned SHA-256s, and
the default models against a pinned manifest digest, so a re-tagged model stops the
install. No admin password, Homebrew or Node is needed.
Flags: `--check`, `--yes` (no prompt), `--uninstall`.

### Model by machine

This mirrors the tier table in `install-macos.sh`, which decides. Download sizes are
the rounded-up figures the script uses for its disk check.

| Mac profile | Model | Download | Context | What to expect |
|---|---|---|---|---|
| Any Mac under 16 GB | `qwen3:4b` | ~3 GB | 8K | Chat and small snippets only |
| Apple Silicon 16–23 GB, or Intel with 16 GB or more | `qwen3:8b` | ~6 GB | 16K | Usable; Intel is CPU-only whatever its memory (~5 words/sec, minutes per agent step) |
| Apple Silicon 24–35 GB | `qwen3:14b` | ~10 GB | 16K | Good for chat and small edits |
| Apple Silicon 36–47 GB | `qwen3.5:35b-a3b` | ~22 GB | 32K | Fast mixture-of-experts model on Apple's MLX engine, best for agent work |
| Apple Silicon 48 GB+ (e.g. M4 Pro 48 GB) | `qwen3.5:35b-a3b` | ~22 GB | 64K | Same model, longer sessions before the agent has to summarise |

The reply limit is a quarter of the context (capped at 16K tokens).

Override: `MODEL=devstral-small-2:24b MODEL_GB=16 CTX=32768 ./install-macos.sh`. An
override model is not digest-pinned unless you also pass `MODEL_DIGEST=<sha256>` (the
full ID from `curl -s http://127.0.0.1:11434/api/tags`).
To add another model later: `ollama pull <name>`, then add it under `provider.ollama.models`
in `~/.config/localcode/opencode.json`.

**Memory.** The model stays loaded for 30 minutes after the last request. Install with
`KEEP_ALIVE=5m ./install-macos.sh` to release it sooner; a longer value keeps the
prompt cache warm between sessions. `KV_CACHE=q8_0 ./install-macos.sh` stores the
context in 8 bits to save memory, at a cost in speed.

### Why this model (measured 2026-11-27)

M4 Pro 48 GB, Ollama 0.40.17, 64K context, 16 small Python bug-fix and feature tasks
with hidden checks, each run once. "In OpenCode" is the pinned OpenCode with this
repo's config, edits auto-approved and shell commands denied.

| Model | In OpenCode: passed / total time / failed tool calls | Reply speed | Cold read of a 9k-token prompt | Memory |
|---|---|---|---|---|
| `qwen3.5:35b-a3b` (default) | 13 of 16 / 339 s / 0 | 65 tokens/sec | 12.5 s | 21.9 GB |
| `flint:40b` | 16 of 16 / 832 s / 116 | 91 tokens/sec | 11.2 s | 22.6 GB |
| `qwen3-coder:30b` (previous default) | 11 of 16 / 1,585 s / 3 | 50 tokens/sec | 19.5 s | 25.2 GB |

- `qwen3.5:35b-a3b` is the default because it was the fastest end to end and never
  sent OpenCode a malformed tool call.
- `flint:40b` solved everything and generates fastest, but it keeps guessing OpenCode's
  argument names wrong (`path` for `filePath`) and retrying, which made it 2.5 times
  slower overall. To try it: `MODEL=flint:40b MODEL_GB=23 CTX=65536 ./install-macos.sh`.
- `qwen3-coder:30b` has had no update in a year and was the slowest; it leaned on
  sub-agents and timed out on two tasks.
- This is a small test: a difference of one or two tasks is noise. The speed and
  tool-call differences are large enough to trust. The smaller tiers (`qwen3:4b`,
  `8b`, `14b`) have not been re-evaluated; `qwen3.5:9b` passed 12 of 16 outside
  OpenCode and is the obvious candidate to test against `qwen3:8b`.

`KV_CACHE` was only measured with `qwen3-coder:30b` (GGUF): the default f16 cache
generated about 8% faster than `q8_0`, which saved 3 GB at 64K context. Its effect on
the default model, which runs on Ollama's MLX engine, has not been measured.

Reading a 9k-token prompt cold takes 12 seconds; follow-up turns that reuse it take
well under a second. So the first prompt of a session is the slow one, and anything
that changes the start of the prompt (a different `AGENTS.md`) pays it again. A second
request slot (`OLLAMA_NUM_PARALLEL=2`) was tested and made no difference, so it is not set.

## Using it

- `localcode` in a project folder opens the UI. Type a request; it reads files freely
  (except common secret files, see Guardrails), but **asks before every file edit or
  shell command**.
- `Tab` switches between **build** (can change things) and **plan** (read-only) agents.
- `/models` switches model, `/new` starts a fresh session, `/undo` reverts the last change.
- `localcode run "explain src/main.py"` runs one prompt without the UI.
- `localcode review` runs a **read-only code review** of your uncommitted changes (add text to
  steer it: `localcode review the auth changes on this branch`). It uses the `review` agent
  (low-temperature `precise` model variant, cannot edit) and the `code-review` skill: findings with file, line, the
  failing input and a fix, then a verdict. Edit `~/.config/localcode/skills/code-review/SKILL.md`
  to change what it checks. In the UI, pick the `review` agent with `Tab`.
- `/verify` (in the UI) runs a second, read-only pass that checks the last answer's claims against
  the files and command output, and marks each `verified`, `wrong` or `could not check`.
  `localcode ask "question"` does both in one go: answer, then verification. It doubles the
  time, so it is opt-in. The same model checks its own work, so the check is only as good as
  the evidence it reads; it is strongest on file contents and weakest on reasoning.
- `localcode doctor` checks the setup without changing it: Ollama is local-only, the model
  supports tools and is on the GPU, OpenCode's context limit matches Ollama's, the KV cache
  setting, the installed agents and skill, and that the running OpenCode is the pinned one.
- `bench/bench.py` runs six small Python fix-and-implement tasks through `localcode run` and
  appends pass/fail, time and tool versions to `bench/results.jsonl` (not committed). Run it
  before and after changing a pin or a setting; `--repeat 3` smooths out luck. It lets the
  agent edit and run `python3`/`git` in throwaway folders without asking, so use it on your
  own machine. `bench/bench.py --selftest` checks the tasks without the model. Results and next steps
  are logged in `bench/BENCHMARKS.md`.
- Every plain `localcode` asks **what field are we working on today** (coding, interview
  questions, code review, security, something else) and starts with the matching agent and an opening
  prompt that names the skill to use. Skills live in `~/.config/localcode/skills/`:
  `code-review`, `debugging`, `interview-questions`, `secure-code-review`, `threat-model`, `security-finding`; OpenCode loads one when its
  description matches the task. `LOCALCODE_FIELD=interview localcode` answers in advance;
  any argument (`-c`, `run`, `mini`) skips the question. Add a field by adding an agent in
  `config/agent/`, a skill in `config/skills/`, an `allow` rule for the skill in `opencode.json`
  (otherwise `localcode run` cannot load it), and a line in the `case` in `localcode`.
- `@web <url> <question>` reads one page through the locked-down web agent: you approve each
  URL, it cannot read your files or run commands, and what it returns is treated as untrusted
  (it quotes any text aimed at tricking an AI). Its rules are prompts a local model follows,
  not a hard wall: the hard limits are the tool restrictions and the per-URL approval, so read
  the URL before approving. Fetching leaves this Mac, so it is outside the local-only promise
  for that one request.
- Subagents, called with `@name` or delegated to by the main agent. Each runs in its own
  context and returns a short result, which keeps long output out of the 64K window:
  `@tests` runs the project's test command and reports only the failures (every command
  still asks); `@find` locates code with `localcode search` and confirms it by reading; `@skim` summarises a big file, log or diff and says what it did and did not
  read; `/find <question>`, `/tests [command]` and `/skim <question about a file or log>` force these to run as subagents
  (a plain `@mention` was not enough for the local model to delegate); they work in the
  interactive UI, not in `localcode run`. `@second-opinion` has a *different model* check a claim, diff or plan. It is
  installed only if you set `SECOND_MODEL` (e.g. `SECOND_MODEL=qwen3-coder:30b
  ./install-macos.sh`), an extra download that is not digest-pinned. Two big models in memory
  at once is tight on 48 GB, so Ollama may swap them and the first call can take a while.
- `localcode -c` continues the last session; `localcode mini` opens OpenCode's small interface.
- Read-only `git status/diff/log/show`, `ls` and `pwd` run without asking; every other
  command still asks. If Ollama is stopped, `localcode` starts it.

### Smart home and video prompt fields

**Smart home** (menu 5): plans hubs, protocols and devices, and writes Home Assistant YAML for
you to paste; it never touches a live system. List your rooms and entity ids in
`~/.local/share/localcode/knowledge/smarthome/my-home.md` so it uses real ids. Its YAML goes
through `localcode hacheck`, a structural check; still run Home Assistant's own configuration
check before reloading. Locks, alarms, garage doors and heaters need a condition.

**Video prompts** (menu 6): writes three variants per idea in a fixed format (subject, action,
setting, camera, lighting, style, aspect, duration, final prompt), checked by
`localcode promptcheck`. The limits in `~/.config/localcode/video-models.json` are placeholders:
set them from your video model's documentation. Save prompts that worked in
`~/.local/share/localcode/knowledge/videoprompt/`; it reuses them. It can't see the videos, so
tell it what worked. Evals: `bench/field_evals.py smarthome` and `video`.

### Browser UI (`localcode web`)

`localcode web [port]` (default 4096) serves the same agents, skills and config in a browser at
`http://127.0.0.1:<port>`, this Mac only, with a fresh random password printed when it starts
(user `opencode`). Pick the field with the page's agent selector. Checked on v2.5.1 and again on v2.6.0 (which needs Chrome/Edge 137+, Firefox 153+ or Safari 27+): the server
listens only on 127.0.0.1, the API answers 401 without the password, and its only outbound
connection while answering a prompt was Ollama on 127.0.0.1. Caveats: the page's own scripts contain a
few cosmetic links the browser may fetch (OpenCode's icon and theme files at opencode.ai), and the
HTML shell loads without a password, only the API is protected. Not checked visually.

### Cloud and Terraform field

Menu 7 (`LOCALCODE_FIELD=cloud`): the `cloud` agent with skills `terraform-terragrunt`, `aws` and
`gcp`. It designs, reviews and writes code; it never plans, applies or changes an account. The
agent config denies `terraform plan/apply/destroy/import/state`, `terragrunt plan/apply/destroy/run`
and anything with `--all`; plans are read on the pull request in CI. Allowed with a prompt:
`terraform fmt -check`, `terragrunt hcl format --check`, `terragrunt hcl validate`, and read-only
`aws` / `gcloud` calls (describe, list, get). It does not print or ask for credentials and uses
placeholders (`TODO_`) for ids it was not given. Not yet measured by an eval.

### Reference material and scanners

`./fetch-knowledge.sh` downloads the public reference material the field agents search (OWASP
Cheat Sheets and ASVS, Home Assistant automation docs) and the semgrep rules `@scan` uses; then
`localcode index ~/.local/share/localcode/knowledge/security` (and `.../smarthome`). Scanners come
from Homebrew: `brew install gitleaks bandit semgrep`. They run offline: semgrep only with the local
rules folder and `--metrics=off`, gitleaks only with `--redact`. Licences differ (Home Assistant docs
are non-commercial, semgrep rules are for internal use); `fetch-knowledge.sh` lists them.

### Security field

Choose "Security" in the menu (or `LOCALCODE_FIELD=security localcode`). The `security` agent is
read-only and defensive: secure code review (every finding traced from untrusted input to a
dangerous use and mapped to a CWE), STRIDE threat models, and learning. It declines offensive
requests against systems you don't own and doesn't write malware or exploit chains. Reference
material you add to `~/.local/share/localcode/knowledge/security/` (OWASP, ATT&CK, NIST, your
own notes) is searched and cited before it answers from memory. `@scan` runs semgrep (local rules
only, metrics off), bandit and gitleaks (always `--redact`, so secret values never reach the
model) if you install them; every run asks first. `bench/security_eval.py` measures it: ten files
with one planted bug each plus four safe look-alikes, scored on bugs found and false alarms.

### Web search (optional)

Off until you add a Brave Search API key: create a free key at brave.com/search/api, then run
`localcode websearch --set-key` yourself and paste it (it goes into the macOS Keychain; no
agent ever sees it). After that, `@websearch <what to look up>` (or `/websearch`) runs one search
and lists titles, URLs and snippets; you approve every search and see the exact query, which
must be short and generic (paths, e-mail addresses, keys, IPs, code and pasted text are refused
before anything is sent). To read a result, `@web <url> <question>`. Both treat web text as
untrusted. Only the query leaves your machine, to api.search.brave.com.

### Code search

`localcode index` (once per repository, then it only embeds what changed) and
`localcode search "where do we verify the checksum"` find code by meaning and by keyword. The
agent runs the same command on its own. It needs the small embedding model
(`ollama pull nomic-embed-text`, about 270 MB); without it, search is keyword-only. Results are
leads, not facts: the agent is told to open the file before relying on them.

## What keeps it local

| Control | Where |
|---|---|
| Ollama listens on `127.0.0.1` only (not reachable from the network) | `OLLAMA_HOST` in `~/Library/LaunchAgents/com.local.ollama.plist` |
| Ollama cloud models and web search off | `~/.ollama/server.json` + `OLLAMA_NO_CLOUD=1` |
| OpenCode can only use the local Ollama provider | `enabled_providers` in `~/.config/localcode/opencode.json` |
| A project's own `opencode.json` can't re-enable cloud providers or loosen permissions | `OPENCODE_DISABLE_PROJECT_CONFIG=1` in `localcode`. This also skips the project's `.opencode/` folder and `AGENTS.md`; `LOCALCODE_PROJECT_CONFIG=1 localcode` opts back in for a project you trust |
| OpenCode runs as a private `--standalone` server with its own data folders (`~/.local/share/localcode`), not through another install's background service | `--standalone` and `XDG_*_HOME` in `localcode` |
| `localcode` runs the pinned OpenCode, not another copy on `PATH` | `~/.local/bin/opencode` is preferred in `localcode` |
| Session sharing off | `"share": "disabled"` |
| Web search blocked except through `@websearch` (needs your Brave key, asks before every query, generic queries only); web fetch blocked everywhere except the `@web` agent, which has no file, shell or skill access and asks before every URL | `permission.webfetch/websearch: deny`, `"websearch": false`; `config/agent/web.md` |
| No update checks, model-catalogue fetch or language-server downloads | env vars in `localcode` |
| OpenCode's own server binds `127.0.0.1` | OpenCode default |

**Caveats.** The agent can still reach the internet *through shell commands it runs*
(e.g. `curl`, `pip install`) — that's why every command needs your approval. Read what
it proposes before approving. On first run, OpenCode fetches the small
`@ai-sdk/openai-compatible` package from npm once; after that it runs offline.
`localcode` points OpenCode at `~/.config/localcode` (`OPENCODE_CONFIG_DIR`), so a global
config in `~/.config/opencode` is not read. A skill you add is a text file and sends nothing,
but a skill or plugin that *installs* via `curl | bash`, bundles scripts, or phones home
(telemetry) is outside this promise: read it first. New skills ask before they load
(a `skill` permission rule); the ones shipped here are pre-approved. OpenCode also lists
skills found in `~/.agents/skills` (for example Qodo's); they ask before loading too.

## Verify (any time)

```bash
lsof -nP -iTCP:11434 -sTCP:LISTEN          # must show 127.0.0.1:11434 only
grep "cloud disabled" ~/Library/Logs/ollama/server.log
curl -s http://127.0.0.1:11434/api/version
```

For a stronger guarantee, block outbound traffic for `ollama` and `opencode` with a
firewall such as LuLu or Little Snitch after the first run.

## Guardrails — what the model will and won't do

- **Built into the model:** the vendor's safety training. It will refuse some requests,
  but these refusals are weaker than a hosted service's and can be bypassed. There is no
  content filter, abuse monitoring or usage policy enforcement — you are the operator.
- **Built into the tool (OpenCode):** permissions. Edits and commands need approval,
  web access is denied, and `external_directory: ask` makes it ask before touching files
  outside the project folder. The read tool is denied for common secret files: `.env`
  and `.env.*` (not `.env.example`), `*.pem`, `*.key`, `*.p12`, `*.pfx`, `*.kdbx`,
  SSH keys, and anything under `.ssh`, `.aws` or `.gnupg`. This is a seatbelt, not a
  sandbox: `grep` can still surface matching lines, and a shell command you approve can
  read anything.
- **Built into the setup:** network isolation (localhost only, cloud off).
- **Not provided:** audit logging, sandboxing, scanning of file contents for secrets. Don't point it at folders
  with credentials you wouldn't want an over-eager agent to read, and use the plan agent
  when you only want answers.

## Start, stop, uninstall

```bash
launchctl kickstart -k gui/$(id -u)/com.local.ollama     # restart
launchctl bootout gui/$(id -u)/com.local.ollama          # stop (until next login)
```

Uninstall: `./install-macos.sh --uninstall`. It lists what it will remove and asks
first. It stops the service and deletes the plist, `~/.local/ollama`,
`~/.local/bin/{ollama,opencode,localcode}`, `~/.config/localcode` and the logs. It keeps
the downloaded models (`~/.ollama`, which another Ollama install may share; delete it
yourself with `rm -rf ~/.ollama`) and OpenCode's global config (`~/.config/opencode`).
Installs made before the config moved wrote `~/.config/opencode/opencode.json`; delete
that file by hand if you no longer want it.

## Updating the pinned versions

```bash
./update-pins.sh                 # latest Ollama + OpenCode, current model digests
./update-pins.sh --models-only   # only re-pin the model digests
git diff install-macos.sh        # review, then run ./install-macos.sh --check
```

It only rewrites the pin block at the top of `install-macos.sh`. Read the release
notes before committing, test an install on one Mac, and add a `CHANGELOG.md` entry.

## Troubleshooting

- **`localcode` says Ollama isn't running** → `tail ~/Library/Logs/ollama/server.log`.
- **Very slow / Mac swapping** → use a smaller model, lower `OLLAMA_CONTEXT_LENGTH`
  or `OLLAMA_KEEP_ALIVE` in the plist, then restart.
- **Install stops with "not the pinned build"** → the model tag was updated upstream.
  Run `./update-pins.sh --models-only`, review the diff, and re-run the installer. For
  `qwen3.5:35b-a3b` the pin can only be refreshed on an Apple Silicon Mac that has
  pulled the model, because Ollama serves those Macs their own (MLX) build of the tag.
- **Slow on Apple Silicon** → `ollama ps` must show `100% GPU`. If it shows a CPU share,
  the context is too big for this Mac: re-install with a smaller `CTX`. Also check
  Low Power Mode is off.
- **First prompt after a break is slow** → the model was unloaded and the prompt cache
  went with it. Raise `KEEP_ALIVE`.
- **A project's `opencode.json`, `.opencode/` or `AGENTS.md` is ignored** → by design;
  run `LOCALCODE_PROJECT_CONFIG=1 localcode` if you trust that project.
- **Model doesn't call tools / loops** → small models do this; try `/new`, a clearer
  prompt, or a bigger model.
- **"permission requested: external_directory (/…)"** for a file that's in your project →
  small models sometimes guess a wrong absolute path (e.g. `/hello.py`). Deny it and
  name the file by its full path or with `@hello.py` in the prompt.
- **macOS blocks a binary ("can't be opened")** → `xattr -dr com.apple.quarantine ~/.local/ollama ~/.local/bin/opencode`.
