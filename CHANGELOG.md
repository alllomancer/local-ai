# Changelog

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
