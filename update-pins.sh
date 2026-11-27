#!/bin/bash
# Refresh the pinned versions and checksums in install-macos.sh.
#
# Usage:
#   ./update-pins.sh                                  latest Ollama and OpenCode releases
#   ./update-pins.sh --ollama v0.41.0 --opencode v1.20.0
#   ./update-pins.sh --models-only                    keep the versions, re-pin model digests
#
# It downloads the release files, computes their SHA-256, reads the current model
# manifest digests from Ollama's registry, and rewrites the pin block. Nothing is
# installed. This trusts whatever is published at that moment, so read the release
# notes and `git diff install-macos.sh` before committing.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TARGET="$HERE/install-macos.sh"
OLLAMA_V=""; OPENCODE_V=""; MODELS_ONLY=0
while [ $# -gt 0 ]; do case "$1" in
  --ollama)   OLLAMA_V="${2:?--ollama needs a version}"; shift 2 ;;
  --opencode) OPENCODE_V="${2:?--opencode needs a version}"; shift 2 ;;
  --models-only) MODELS_ONLY=1; shift ;;
  -h|--help) awk 'NR>1 && /^#/{sub(/^# ?/,""); print; next} NR>1{exit}' "$0"; exit 0 ;;
  *) echo "Unknown option: $1"; exit 2 ;;
esac; done

die() { echo "ERROR: $*" >&2; exit 1; }
[ -f "$TARGET" ] || die "install-macos.sh not found next to this script."
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

latest() {  # latest release tag of GitHub repo $1
  local url; url=$(curl -fsSL -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest")
  echo "${url##*/}"
}
sha_of() {  # SHA-256 of the file at URL $1
  curl -fsSL -o "$WORK/asset" "$1" || die "Download failed: $1"
  shasum -a 256 "$WORK/asset" | awk '{print $1}'
}
local_digest() {  # digest a local Ollama reports for installed model $1 (empty if absent or not running)
  curl -fsS --max-time 5 http://127.0.0.1:11434/api/tags 2>/dev/null | tr '{' '\n' | grep -F "\"name\":\"$1\"" \
    | grep -o '"digest":"[0-9a-f]*"' | head -1 | cut -d'"' -f4 || true
}
manifest_digest() {  # registry manifest digest of model name:tag $1 (what `ollama list` shows as ID)
  curl -fsS -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
    "https://registry.ollama.ai/v2/library/${1%%:*}/manifests/${1##*:}" > "$WORK/manifest" \
    || die "Couldn't read the manifest for $1"
  shasum -a 256 "$WORK/manifest" | awk '{print $1}'
}
set_pin() {  # set_pin NAME VALUE
  [[ "$2" =~ ^[A-Za-z0-9.]+$ ]] || die "Refusing to write unexpected value for $1: '$2'"
  grep -q "^$1=\"" "$TARGET" || die "No $1= line in install-macos.sh"
  sed -i '' "s|^$1=\".*\"|$1=\"$2\"|" "$TARGET"
  echo "  $1=$2"
}

if [ "$MODELS_ONLY" != 1 ]; then
  [ -n "$OLLAMA_V" ]   || OLLAMA_V=$(latest ollama/ollama)
  [ -n "$OPENCODE_V" ] || OPENCODE_V=$(latest anomalyco/opencode)
  echo "Ollama $OLLAMA_V, OpenCode $OPENCODE_V"
  set_pin OLLAMA_VERSION "$OLLAMA_V"
  set_pin OLLAMA_SHA256 "$(sha_of "https://github.com/ollama/ollama/releases/download/$OLLAMA_V/ollama-darwin.tgz")"
  set_pin OPENCODE_VERSION "$OPENCODE_V"
  set_pin OPENCODE_SHA256_ARM64 "$(sha_of "https://github.com/anomalyco/opencode/releases/download/$OPENCODE_V/opencode-darwin-arm64.zip")"
  set_pin OPENCODE_SHA256_X64 "$(sha_of "https://github.com/anomalyco/opencode/releases/download/$OPENCODE_V/opencode-darwin-x64.zip")"
fi

echo "Model digests"
set_pin DIGEST_QWEN3_4B        "$(manifest_digest qwen3:4b)"
set_pin DIGEST_QWEN3_8B        "$(manifest_digest qwen3:8b)"
set_pin DIGEST_QWEN3_14B       "$(manifest_digest qwen3:14b)"
# Ollama serves Apple Silicon a different (MLX) build of this tag than a plain registry
# request returns, so its digest has to come from a Mac that has pulled it.
D=$(local_digest qwen3.5:35b-a3b)
if [ -n "$D" ]; then set_pin DIGEST_QWEN35_35B_A3B "$D"
else echo "  DIGEST_QWEN35_35B_A3B unchanged: run 'ollama pull qwen3.5:35b-a3b' on an Apple Silicon Mac, then re-run."; fi

echo
echo "Done. Review with: git diff install-macos.sh"
echo "Then: ./install-macos.sh --check, a real install on one Mac, and a CHANGELOG.md entry."
