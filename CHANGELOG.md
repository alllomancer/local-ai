# Changelog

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
