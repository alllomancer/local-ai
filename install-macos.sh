#!/bin/bash
# Local AI coding assistant installer for macOS (Apple Silicon or Intel).
#
# 1. Profiles this Mac (chip, memory, disk, macOS, existing installs).
# 2. Picks the coding model that fits it.
# 3. Shows the plan and asks before downloading anything.
# 4. Installs Ollama (model server: localhost only, cloud off, starts at login),
#    the model, and OpenCode (Claude Code-style terminal UI) with a local-only config.
#
# Usage:
#   ./install-macos.sh               profile, confirm, install
#   ./install-macos.sh --check       profile and show the plan only (changes nothing)
#   ./install-macos.sh --yes         don't ask for confirmation
#   ./install-macos.sh --uninstall   remove everything this script installed (keeps models)
#
# Overrides (environment):
#   MODEL=qwen3:14b      model to install (also set MODEL_GB, CTX; MODEL_DIGEST to pin it)
#   KEEP_ALIVE=5m        how long the model stays in memory after use (default 30m)
#   SECOND_MODEL=qwen3-coder:30b   optional second model for the @second-opinion agent (extra download,
#                        not digest-pinned; without it that agent is not installed)
#   KV_CACHE=q8_0        halve the context's memory for ~8% slower replies (default f16)
#
# No Homebrew, Node or admin password needed. Every binary download is checked
# against a pinned SHA-256, and the default models against a pinned manifest digest.
# Refresh the pins with ./update-pins.sh.
set -euo pipefail

# --- pins (rewritten by update-pins.sh) ---
OLLAMA_VERSION="v0.40.22"
OLLAMA_SHA256="52d17a0e4611b998c30aab437361a93503e0a9d0c9dc89e8f7eec21794aaa042"
OPENCODE_VERSION="v2.5.1"
OPENCODE_SHA256_ARM64="f24bb17c7176a9064827b5098d953583aed4df89b01432ae99abfe3e6068e5ca"
OPENCODE_SHA256_X64="efc0f085c91830c1de26c9022b1e0f4e620695a66f0ff4dc6070afa0236d14a2"
DIGEST_QWEN3_4B="359d7dd4bcdab3d86b87d73ac27966f4dbb9f5efdfcc75d34a8764a09474fae7"
DIGEST_QWEN3_8B="500a1f067a9f782620b40bee6f7b0c89e17ae61f686b92c24933e4ca4b2b8b41"
DIGEST_QWEN3_14B="bdbd181c33f2ed1b31c972991882db3cf4d192569092138a7d29e973cd9debe8"
# The build Ollama serves to Apple Silicon for this tag (MLX), as reported by a Mac that pulled it.
DIGEST_QWEN35_35B_A3B="26025611beeb3fe9e4850b1fdae686bebba7cdfa7f13ddb04955f19872ee022a"

CHECK_ONLY=0; ASSUME_YES=0; UNINSTALL=0
for a in "$@"; do case "$a" in
  --check) CHECK_ONLY=1 ;; --yes|-y) ASSUME_YES=1 ;; --uninstall) UNINSTALL=1 ;;
  -h|--help) awk 'NR>1 && /^#/{sub(/^# ?/,""); print; next} NR>1{exit}' "$0"; exit 0 ;;
  *) echo "Unknown option: $a"; exit 2 ;;
esac; done

HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$HOME/.local/bin"
OLLAMA_DIR="$HOME/.local/ollama"
CFG_DIR="$HOME/.config/localcode"
CFG="$CFG_DIR/opencode.json"
LABEL="com.local.ollama"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/ollama/server.log"
API="http://127.0.0.1:11434"

say()  { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33m!! %s\033[0m\n' "$*"; }
die()  { printf '\033[31mERROR: %s\033[0m\n' "$*"; exit 1; }
confirm() {  # confirm "question" -> returns 0 on yes
  [ "$ASSUME_YES" = 1 ] && return 0
  local reply=""
  printf '\n%s [y/N] ' "$1"
  read -r reply || reply=""
  [[ "$reply" =~ ^[Yy]$ ]]
}

[ "$(uname -s)" = "Darwin" ] || die "This script is for macOS."

# =====================================================================
# Uninstall
# =====================================================================
if [ "$UNINSTALL" = 1 ]; then
  say "Uninstall"
  cat <<EOF
  Stops and removes   $LABEL (login service) and $PLIST
  Deletes             $OLLAMA_DIR
                      $BIN/{ollama,opencode,localcode}
                      $CFG_DIR
                      $HOME/Library/Logs/ollama
  Keeps               $HOME/.ollama (downloaded models; may be shared with another Ollama)
                      $HOME/.config/opencode (OpenCode's own global config, if any)
EOF
  confirm "Remove these?" || { echo "Cancelled."; exit 0; }
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  # Only remove the ollama link if it is ours.
  if [ -L "$BIN/ollama" ] && [ "$(readlink "$BIN/ollama")" = "$OLLAMA_DIR/ollama" ]; then rm -f "$BIN/ollama"; fi
  rm -rf "$OLLAMA_DIR" "$CFG_DIR" "$HOME/Library/Logs/ollama"
  rm -f "$BIN/opencode" "$BIN/localcode"
  say "Uninstalled."
  echo "  To also delete the models: rm -rf ~/.ollama"
  exit 0
fi

# =====================================================================
# 1. Profile this Mac
# =====================================================================
# Real hardware, even if this shell runs under Rosetta.
if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ]; then ARCH=arm64; else ARCH=x86_64; fi
CHIP=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)
MODEL_ID=$(sysctl -n hw.model 2>/dev/null || echo unknown)
CORES=$(sysctl -n hw.physicalcpu)
RAM_GB=$(( $(sysctl -n hw.memsize) / 1073741824 ))
FREE_GB=$(df -g "$HOME" | awk 'NR==2{print $4}')
MACOS=$(sw_vers -productVersion)
MACOS_MAJOR=${MACOS%%.*}
GPU=$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Chipset Model/{print $2}' | paste -sd '/' - | sed 's#/# + #g' || true)

EXISTING=""
command -v ollama >/dev/null 2>&1 && EXISTING+=" ollama($(command -v ollama))"
[ -d /Applications/Ollama.app ] && EXISTING+=" Ollama.app"
command -v opencode >/dev/null 2>&1 && EXISTING+=" opencode($(command -v opencode))"
PORT_USER=$(lsof -nP -iTCP:11434 -sTCP:LISTEN 2>/dev/null | awk 'NR>1{print $1" on "$9}' | sort -u | paste -sd ', ' - || true)  # lsof exits 1 when the port is free

# =====================================================================
# 2. Choose the model
#    Rule of thumb: the model plus its working memory should use no more
#    than ~60% of RAM, so the Mac stays usable alongside it.
#    This table is the source of truth; RUNBOOK.md mirrors it.
# =====================================================================
if [ -n "${MODEL:-}" ]; then
  TIER="manual override"; CTX="${CTX:-16384}"; MODEL_GB="${MODEL_GB:-10}"; MODEL_DIGEST="${MODEL_DIGEST:-}"
elif [ "$ARCH" = "arm64" ] && [ "$RAM_GB" -ge 48 ]; then
  # Measured on an M4 Pro 48 GB: 22 GB resident at 64K context, all on the GPU.
  MODEL="qwen3.5:35b-a3b"; MODEL_GB=22; CTX=65536; MODEL_DIGEST=$DIGEST_QWEN35_35B_A3B; TIER="Apple Silicon, 48 GB+"
elif [ "$ARCH" = "arm64" ] && [ "$RAM_GB" -ge 36 ]; then
  MODEL="qwen3.5:35b-a3b"; MODEL_GB=22; CTX=32768; MODEL_DIGEST=$DIGEST_QWEN35_35B_A3B; TIER="Apple Silicon, 36-47 GB"
elif [ "$ARCH" = "arm64" ] && [ "$RAM_GB" -ge 24 ]; then
  MODEL="qwen3:14b";       MODEL_GB=10; CTX=16384; MODEL_DIGEST=$DIGEST_QWEN3_14B;       TIER="Apple Silicon, 24-35 GB"
elif [ "$RAM_GB" -ge 16 ]; then
  MODEL="qwen3:8b";        MODEL_GB=6;  CTX=16384; MODEL_DIGEST=$DIGEST_QWEN3_8B;        TIER="Apple Silicon 16-23 GB, or Intel 16 GB+"
else
  MODEL="qwen3:4b";        MODEL_GB=3;  CTX=8192;  MODEL_DIGEST=$DIGEST_QWEN3_4B;        TIER="under 16 GB"
fi
KEEP_ALIVE="${KEEP_ALIVE:-30m}"
SECOND_MODEL="${SECOND_MODEL:-}"
EMBED_MODEL="${EMBED_MODEL-nomic-embed-text}"   # for `localcode search`; EMBED_MODEL= (empty) skips it, search is then keyword-only
# f16 measured ~8% faster than q8_0 on generation; q8_0 saves ~3 GB at 64K context.
KV_CACHE="${KV_CACHE:-f16}"

# These values are written into JSON and a plist, so keep them boring.
[[ "$MODEL" =~ ^[A-Za-z0-9._/:-]+$ ]]    || die "MODEL '$MODEL' has unexpected characters (allowed: letters, digits, . _ / : -)."
[[ "$CTX" =~ ^[0-9]+$ ]]                 || die "CTX must be a number of tokens, got '$CTX'."
[[ "$MODEL_GB" =~ ^[0-9]+$ ]]            || die "MODEL_GB must be a whole number of GB, got '$MODEL_GB'."
[[ "$SECOND_MODEL" =~ ^([A-Za-z0-9._/:-]+)?$ ]] || die "SECOND_MODEL has unexpected characters (allowed: letters, digits, . _ / : -)."
[[ "$EMBED_MODEL" =~ ^([A-Za-z0-9._/:-]+)?$ ]] || die "EMBED_MODEL has unexpected characters (allowed: letters, digits, . _ / : -)."
[[ "$KEEP_ALIVE" =~ ^(-1|[0-9]+[smh])$ ]] || die "KEEP_ALIVE must look like 5m, 30m, 2h or -1, got '$KEEP_ALIVE'."
[[ "$KV_CACHE" =~ ^(f16|q8_0|q4_0)$ ]]    || die "KV_CACHE must be f16, q8_0 or q4_0, got '$KV_CACHE'."
[[ "$MODEL_DIGEST" =~ ^([0-9a-f]{64})?$ ]] || die "MODEL_DIGEST must be a 64-character SHA-256."

OUT_TOKENS=$(( CTX / 4 )); [ "$OUT_TOKENS" -le 16384 ] || OUT_TOKENS=16384
SPEED="fast (GPU via Metal)"
[ "$ARCH" = "x86_64" ] && SPEED="slow, roughly 5 words/sec (Intel: CPU only)"
NEED_GB=$(( MODEL_GB + 2 ))   # model + Ollama + OpenCode + headroom

say "Mac profile"
cat <<EOF
  Machine      $MODEL_ID
  Chip         $CHIP ($ARCH, $CORES cores)
  GPU          ${GPU:-unknown}
  Memory       ${RAM_GB} GB
  Free disk    ${FREE_GB} GB
  macOS        $MACOS
  Existing     ${EXISTING:- none}
  Port 11434   ${PORT_USER:-free}
EOF

say "Plan"
cat <<EOF
  Tier         $TIER
  Model        $MODEL  (~${MODEL_GB} GB download, $([ -n "$MODEL_DIGEST" ] && echo "digest pinned" || echo "digest NOT pinned"))
  Second model ${SECOND_MODEL:-none (the @second-opinion agent will not be installed)}
  Search model ${EMBED_MODEL:-none (localcode search will be keyword-only)}
  Context      $CTX tokens (replies up to $OUT_TOKENS), kept in memory $KEEP_ALIVE after use
  Expected     $SPEED
  Installs     Ollama $OLLAMA_VERSION  -> ~/.local/ollama  (login service, 127.0.0.1 only, cloud off)
               OpenCode $OPENCODE_VERSION -> ~/.local/bin/opencode (+ localcode launcher)
               Config   -> ~/.config/localcode/ (opencode.json, review agent, code-review skill; OpenCode's global config is not touched)
EOF

# --- blockers and warnings ---
[ "$MACOS_MAJOR" -ge 14 ] || die "macOS 14 (Sonoma) or newer required; this Mac has $MACOS."
[ "$FREE_GB" -ge "$NEED_GB" ] || die "Need ~${NEED_GB} GB free disk, only ${FREE_GB} GB available."
[ -f "$HERE/opencode.json" ] && [ -f "$HERE/localcode" ] \
  && [ -d "$HERE/config" ] \
  || die "Run this from the local-ai folder (opencode.json, localcode and config/ must sit next to it)."

# Render the config now, so --check also proves the template is sound.
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
sed -e "s#__MODEL__#$MODEL#g" -e "s#\"__CTX__\"#$CTX#g" -e "s#\"__OUTPUT__\"#$OUT_TOKENS#g" \
  "$HERE/opencode.json" > "$WORK/opencode.json"
if [ -n "$SECOND_MODEL" ]; then sed -i '' "s#__SECOND__#$SECOND_MODEL#g" "$WORK/opencode.json"
else plutil -remove providers.ollama.models.__SECOND__ "$WORK/opencode.json"; fi   # no second model: drop its entry
if grep -q '__[A-Z]*__' "$WORK/opencode.json"; then die "opencode.json has a placeholder this script doesn't fill."; fi
plutil -convert xml1 -o /dev/null "$WORK/opencode.json" 2>/dev/null || die "Rendered opencode.json is not valid JSON."

if [ -n "$PORT_USER" ] && ! launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
  warn "Something already listens on port 11434 ($PORT_USER)."
  warn "Quit the Ollama app (menu bar) or stop the other server, then re-run."
  [ "$CHECK_ONLY" = 1 ] || exit 1
fi
[ -d /Applications/Ollama.app ] && warn "Ollama.app is installed. Keep it quit (it auto-updates and has cloud sign-in); this setup uses its own copy."
[ "$ARCH" = "x86_64" ] && warn "Intel Mac: works, but agent tasks will take minutes per step."
[ -z "$MODEL_DIGEST" ] && warn "No pinned digest for $MODEL: whatever the registry serves under that tag will be installed."

[ "$CHECK_ONLY" = 1 ] && { say "Check only — nothing changed."; exit 0; }

confirm "Proceed with install and ~$((MODEL_GB + 1)) GB of downloads?" || { echo "Cancelled."; exit 0; }

verify() { local got; got=$(shasum -a 256 "$1" | awk '{print $1}')
  [ "$got" = "$2" ] || die "Checksum mismatch for $(basename "$1") (got $got)"; }
xml_escape() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }
installed_digest() {  # the manifest digest Ollama reports for model $1 (empty if absent)
  curl -fsS --max-time 10 "$API/api/tags" | tr '{' '\n' | grep -F "\"name\":\"$1\"" \
    | grep -o '"digest":"[0-9a-f]*"' | head -1 | cut -d'"' -f4 || true
}
mkdir -p "$BIN" "$HOME/.ollama" "$CFG_DIR" "$(dirname "$LOG")" "$(dirname "$PLIST")"

# =====================================================================
# 3. Ollama
# =====================================================================
say "Installing Ollama $OLLAMA_VERSION"
curl -fL --progress-bar -o "$WORK/ollama.tgz" \
  "https://github.com/ollama/ollama/releases/download/$OLLAMA_VERSION/ollama-darwin.tgz"
verify "$WORK/ollama.tgz" "$OLLAMA_SHA256"
# Stop the old copy first, then replace it wholesale so no stale files survive an upgrade.
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -rf "$OLLAMA_DIR"; mkdir -p "$OLLAMA_DIR"
tar xzf "$WORK/ollama.tgz" -C "$OLLAMA_DIR"
xattr -dr com.apple.quarantine "$OLLAMA_DIR" 2>/dev/null || true
ln -sf "$OLLAMA_DIR/ollama" "$BIN/ollama"

echo '{ "disable_ollama_cloud": true }' > "$HOME/.ollama/server.json"

XHOME=$(xml_escape "$HOME")
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$XHOME/.local/ollama/ollama</string><string>serve</string></array>
  <key>EnvironmentVariables</key><dict>
    <key>OLLAMA_HOST</key><string>127.0.0.1:11434</string>
    <key>OLLAMA_NO_CLOUD</key><string>1</string>
    <key>OLLAMA_CONTEXT_LENGTH</key><string>$CTX</string>
    <key>OLLAMA_KEEP_ALIVE</key><string>$KEEP_ALIVE</string>
    <key>OLLAMA_FLASH_ATTENTION</key><string>1</string>
    <key>OLLAMA_KV_CACHE_TYPE</key><string>$KV_CACHE</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$XHOME/Library/Logs/ollama/server.log</string>
  <key>StandardErrorPath</key><string>$XHOME/Library/Logs/ollama/server.log</string>
</dict></plist>
EOF
plutil -lint "$PLIST" >/dev/null || die "Generated $PLIST is not a valid plist."
: > "$LOG"   # fresh log, so the checks below read this start-up and not an old one
launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null \
  || { sleep 2; launchctl bootstrap "gui/$(id -u)" "$PLIST"; }   # the old service can take a moment to go away
for _ in $(seq 1 30); do curl -s --max-time 1 "$API/api/version" >/dev/null && break; sleep 1; done
curl -s --max-time 2 "$API/api/version" >/dev/null || die "Ollama didn't start; see $LOG"

# =====================================================================
# 4. Model
# =====================================================================
say "Downloading model $MODEL (one time; resumes if interrupted)"
"$BIN/ollama" pull "$MODEL"
GOT_DIGEST=$(installed_digest "$MODEL")
[ -n "$GOT_DIGEST" ] || die "Model $MODEL is missing after the download."
if [ -n "$MODEL_DIGEST" ] && [ "$GOT_DIGEST" != "$MODEL_DIGEST" ]; then
  die "Model $MODEL is not the pinned build (got $GOT_DIGEST, expected $MODEL_DIGEST).
The tag was probably updated upstream. Review and re-pin with ./update-pins.sh,
or remove it with: ollama rm $MODEL"
fi

if [ -n "$SECOND_MODEL" ]; then
  say "Downloading second model $SECOND_MODEL for @second-opinion (not digest-pinned)"
  "$BIN/ollama" pull "$SECOND_MODEL"
fi
if [ -n "$EMBED_MODEL" ]; then
  say "Downloading embedding model $EMBED_MODEL for localcode search (small, not digest-pinned)"
  "$BIN/ollama" pull "$EMBED_MODEL"
fi

# =====================================================================
# 5. OpenCode
# =====================================================================
if [ "$ARCH" = "arm64" ]; then OC_ASSET=opencode-darwin-arm64.zip; OC_SHA=$OPENCODE_SHA256_ARM64
else                           OC_ASSET=opencode-darwin-x64.zip;   OC_SHA=$OPENCODE_SHA256_X64; fi
say "Installing OpenCode $OPENCODE_VERSION"
curl -fL --progress-bar -o "$WORK/opencode.zip" \
  "https://github.com/anomalyco/opencode/releases/download/$OPENCODE_VERSION/$OC_ASSET"
verify "$WORK/opencode.zip" "$OC_SHA"
unzip -oq "$WORK/opencode.zip" -d "$WORK/oc"
install -m 755 "$(find "$WORK/oc" -type f -name opencode | head -1)" "$BIN/opencode"
xattr -d com.apple.quarantine "$BIN/opencode" 2>/dev/null || true

if [ -f "$CFG" ]; then cp "$CFG" "$CFG.bak"; fi   # one backup, replaced on each run
install -m 644 "$WORK/opencode.json" "$CFG"
install -m 755 "$HERE/localcode" "$BIN/localcode"
# Agents, the code-review skill, global rules and TUI settings (read via OPENCODE_CONFIG_DIR in localcode).
cp -R "$HERE/config/." "$CFG_DIR/"
sed -i '' "s#__MODEL__#$MODEL#g" "$CFG_DIR"/agent/*.md   # agents pick the installed model (and its sampling variant)
if [ -n "$SECOND_MODEL" ]; then sed -i '' "s#__SECOND__#$SECOND_MODEL#g" "$CFG_DIR/agent/second-opinion.md"
else rm -f "$CFG_DIR/agent/second-opinion.md"; fi   # that agent needs the second model
[ -z "$EMBED_MODEL" ] || echo "$EMBED_MODEL" > "$CFG_DIR/embed.model"   # doctor and search read this
mkdir -p "$HOME/.local/share/localcode/knowledge/security"   # your own reference material; see its README.md
for F in security smarthome videoprompt; do   # reference folders the field agents search; never overwritten
  mkdir -p "$HOME/.local/share/localcode/knowledge/$F"
  [ -f "$HOME/.local/share/localcode/knowledge/$F/README.md" ] || cp "$HERE/config/knowledge-$F-README.md" "$HOME/.local/share/localcode/knowledge/$F/README.md"
done
[ -f "$HOME/.local/share/localcode/knowledge/smarthome/my-home.md" ] || cp "$HERE/config/knowledge-smarthome-my-home.md" "$HOME/.local/share/localcode/knowledge/smarthome/my-home.md"
echo "$OPENCODE_VERSION" > "$CFG_DIR/opencode.version"   # localcode warns if the running OpenCode differs

case ":$PATH:" in *":$BIN:"*) ;; *)
  # shellcheck disable=SC2016  # the literal $HOME/$PATH belong in .zshrc
  grep -qs 'HOME/.local/bin' "$HOME/.zshrc" || echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.zshrc"
  export PATH="$BIN:$PATH"; warn "Added ~/.local/bin to PATH in ~/.zshrc — open a new Terminal window." ;;
esac

# =====================================================================
# 6. Verify
# =====================================================================
say "Verifying"
LISTEN=$(lsof -nP -iTCP:11434 -sTCP:LISTEN | awk 'NR>1{print $9}' | sort -u || true)
echo "  Ollama listens on: $LISTEN"
[ "$LISTEN" = "127.0.0.1:11434" ] || die "Ollama is reachable from outside this Mac — check OLLAMA_HOST."
if grep -q "Ollama cloud disabled: true" "$LOG"; then echo "  Ollama cloud: disabled"
else warn "Couldn't confirm cloud is disabled in the log."; fi
echo "  Model: $MODEL installed ($([ -n "$MODEL_DIGEST" ] && echo "matches pinned digest" || echo "unpinned, digest $GOT_DIGEST"))"
echo "  OpenCode: $("$BIN/opencode" --version)"
# Load the model once and confirm all of it sits on the GPU; any spill to CPU is very slow.
if curl -fsS --max-time 300 -o /dev/null -d "{\"model\":\"$MODEL\"}" "$API/api/generate"; then
  curl -fsS --max-time 10 -o "$WORK/ps.json" "$API/api/ps" || true
  SIZE=""; VRAM=""
  for i in 0 1 2 3 4 5 6 7; do
    NAME=$(plutil -extract "models.$i.name" raw -o - "$WORK/ps.json" 2>/dev/null) || break
    [ "$NAME" = "$MODEL" ] || continue
    SIZE=$(plutil -extract "models.$i.size" raw -o - "$WORK/ps.json" 2>/dev/null || true)
    VRAM=$(plutil -extract "models.$i.size_vram" raw -o - "$WORK/ps.json" 2>/dev/null || true)
    break
  done
  if [ -z "$SIZE" ] || [ -z "$VRAM" ]; then warn "Couldn't read how the model was loaded (ollama ps)."
  elif [ "$VRAM" -ge "$SIZE" ]; then echo "  Loaded: $(( SIZE / 1073741824 )) GB, 100% on the GPU"
  elif [ "$ARCH" = "arm64" ]; then
    warn "Only $(( VRAM * 100 / SIZE ))% of the model fits on the GPU; the rest runs on the CPU and will be slow."
    warn "Re-run with a smaller context (CTX=$(( CTX / 2 ))) or a smaller MODEL."
  else echo "  Loaded: $(( SIZE / 1073741824 )) GB on the CPU (Intel)"; fi
else warn "Couldn't load $MODEL to check GPU use; see $LOG"; fi

say "Done. In a new Terminal window: cd into a project and run  localcode"
