# Local AI coding assistant — runbook

A Claude Code–style coding agent that runs entirely on one Mac. Prompts never leave
the machine, and the model server only accepts connections from the machine itself.

| Piece | What it does | Version |
|---|---|---|
| **Ollama** | Runs the model and serves it on `127.0.0.1:11434` | v0.40.15 |
| **OpenCode** | Terminal UI agent (chat, reads/edits files, runs commands) | v1.19.5 |
| **Model** | Chosen from the Mac's memory (table below) | — |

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
   and the local-only config. Existing OpenCode config is backed up first.
5. **Verifies** Ollama listens on localhost only, cloud is off, and the model is present.

It needs internet only for the one-time downloads (Ollama and OpenCode from GitHub, the
model from Ollama's registry). Both binaries are checked against pinned SHA-256s. No
admin password, Homebrew or Node is needed. Flags: `--check`, `--yes` (no prompt).

### Model by machine

| Mac profile | Model | Download | Context | What to expect |
|---|---|---|---|---|
| Under 16 GB | `qwen3:4b` | 2.5 GB | 8K | Chat and small snippets only |
| 16 GB, or any Intel Mac | `qwen3:8b` | 5.2 GB | 16K | Usable; Intel is CPU-only (~5 words/sec, minutes per agent step) |
| Apple Silicon 24–32 GB | `qwen3:14b` | 9.3 GB | 16K | Good for chat and small edits |
| Apple Silicon 36–48 GB (e.g. M4 Pro 48 GB) | `qwen3-coder:30b` | 18.6 GB | 32K | Fast mixture-of-experts coding model, best for agent work |
| Apple Silicon 64 GB+ | `qwen3-coder:30b` | 18.6 GB | 64K | Same model, room for bigger projects |

Override: `MODEL=devstral-small-2:24b MODEL_GB=16 CTX=32768 ./install-macos.sh`.
To add another model later: `ollama pull <name>`, then add it under `provider.ollama.models`
in `~/.config/opencode/opencode.json`.

## Using it

- `localcode` in a project folder opens the UI. Type a request; it reads files freely,
  but **asks before every file edit or shell command**.
- `Tab` switches between **build** (can change things) and **plan** (read-only) agents.
- `/models` switches model, `/new` starts a fresh session, `/undo` reverts the last change.
- `localcode run "explain src/main.py"` runs one prompt without the UI.

## What keeps it local

| Control | Where |
|---|---|
| Ollama listens on `127.0.0.1` only (not reachable from the network) | `OLLAMA_HOST` in `~/Library/LaunchAgents/com.local.ollama.plist` |
| Ollama cloud models and web search off | `~/.ollama/server.json` + `OLLAMA_NO_CLOUD=1` |
| OpenCode can only use the local Ollama provider | `enabled_providers` in `opencode.json` |
| Session sharing off | `"share": "disabled"` |
| Web fetch and web search tools blocked | `permission.webfetch/websearch: deny`, `"websearch": false` |
| No update checks, model-catalogue fetch or language-server downloads | env vars in `localcode` |
| OpenCode's own server binds `127.0.0.1` | OpenCode default |

**Caveats.** The agent can still reach the internet *through shell commands it runs*
(e.g. `curl`, `pip install`) — that's why every command needs your approval. Read what
it proposes before approving. On first run, OpenCode fetches the small
`@ai-sdk/openai-compatible` package from npm once; after that it runs offline.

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
  outside the project folder.
- **Built into the setup:** network isolation (localhost only, cloud off).
- **Not provided:** secret scanning, audit logging, sandboxing. Don't point it at folders
  with credentials you wouldn't want an over-eager agent to read, and use the plan agent
  when you only want answers.

## Start, stop, uninstall

```bash
launchctl kickstart -k gui/$(id -u)/com.local.ollama     # restart
launchctl bootout gui/$(id -u)/com.local.ollama          # stop (until next login)
```

Uninstall: stop it, then delete `~/Library/LaunchAgents/com.local.ollama.plist`,
`~/.local/ollama`, `~/.local/bin/{ollama,opencode,localcode}`, `~/.ollama` (models),
and `~/.config/opencode`.

## Troubleshooting

- **`localcode` says Ollama isn't running** → `tail ~/Library/Logs/ollama/server.log`.
- **Very slow / Mac swapping** → use a smaller model, or lower `OLLAMA_CONTEXT_LENGTH`
  in the plist, then restart.
- **Model doesn't call tools / loops** → small models do this; try `/new`, a clearer
  prompt, or a bigger model.
- **"permission requested: external_directory (/…)"** for a file that's in your project →
  small models sometimes guess a wrong absolute path (e.g. `/hello.py`). Deny it and
  name the file by its full path or with `@hello.py` in the prompt.
- **macOS blocks a binary ("can't be opened")** → `xattr -dr com.apple.quarantine ~/.local/ollama ~/.local/bin/opencode`.
