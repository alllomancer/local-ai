# local-ai

A Claude Code-style coding agent that runs entirely on one Mac: Ollama serves a local
model on `127.0.0.1`, and OpenCode is the terminal UI. Prompts never leave the machine.

```bash
./install-macos.sh --check   # show what it would do, change nothing
./install-macos.sh           # install
localcode                    # run it, from inside a project folder
localcode doctor             # check the setup
localcode review             # read-only review of your uncommitted changes
```

Everything else (model choice, what keeps it local, guardrails, uninstall,
troubleshooting) is in [RUNBOOK.md](RUNBOOK.md).

| File | Purpose |
|---|---|
| `install-macos.sh` | Installer; also holds the pinned versions, checksums and model tiers |
| `localcode` | Launcher that starts OpenCode with its network features off |
| `config/` | Review agent, `code-review` skill, global rules and TUI settings, installed next to the config |
| `bench/bench.py` | Six-task benchmark; run before and after changing a pin or setting. Results: `bench/BENCHMARKS.md` |
| `opencode.json` | Config template; the installer fills in `__MODEL__`, `__CTX__`, `__OUTPUT__` |
| `update-pins.sh` | Refreshes the pinned versions, checksums and model digests |
| `RUNBOOK.md` | How to install, use, verify and remove it |

## Contributing

- Enable the local checks once per clone: `git config core.hooksPath .githooks`
  (runs `shellcheck`, and `gitleaks` if installed).
- CI runs shellcheck, a secret scan and an installer dry run on macOS for every PR.
- Record user-visible changes in [CHANGELOG.md](CHANGELOG.md).
