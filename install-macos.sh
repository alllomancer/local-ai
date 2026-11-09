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
#   MODEL=qwen3:14b ./install-macos.sh   override the model choice
#
# No Homebrew, Node or admin password needed. Every binary download is checked
# against a pinned SHA-256.
set -euo pipefail

OLLAMA_VERSION="v0.40.15"
OLLAMA_SHA256="607c79d5d6315ef9d896db83adde736a4c0057196329843544e79b95afb260a8"
OPENCODE_VERSION="v1.19.5"
OPENCODE_SHA256_ARM64="c1c9e62521192192ef4c3ed1355ada2144055bddb61682217e997b03c55203c1"
OPENCODE_SHA256_X64="b0212efa6db347187225a17fa3a31c6b261bf4c9f1589a290b0ca902d720d250"

CHECK_ONLY=0; ASSUME_YES=0
for a in "$@"; do case "$a" in
  --check) CHECK_ONLY=1 ;; --yes|-y) ASSUME_YES=1 ;;
  -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
  *) echo "Unknown option: $a"; exit 2 ;;
esac; done

HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$HOME/.local/bin"
say()  { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33m!! %s\033[0m\n' "$*"; }
die()  { printf '\033[31mERROR: %s\033[0m\n' "$*"; exit 1; }

# =====================================================================
# 1. Profile this Mac
# =====================================================================
[ "$(uname -s)" = "Darwin" ] || die "This script is for macOS."

# Real hardware, even if this shell runs under Rosetta.
if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ]; then ARCH=arm64; else ARCH=x86_64; fi
CHIP=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)
MODEL_ID=$(sysctl -n hw.model 2>/dev/null || echo unknown)
CORES=$(sysctl -n hw.physicalcpu)
RAM_GB=$(( $(sysctl -n hw.memsize) / 1073741824 ))
FREE_GB=$(df -g "$HOME" | awk 'NR==2{print $4}')
MACOS=$(sw_vers -productVersion)
MACOS_MAJOR=${MACOS%%.*}
GPU=$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Chipset Model/{print $2}' | paste -sd '/' - | sed 's#/# + #g')

EXISTING=""
command -v ollama >/dev/null 2>&1 && EXISTING+=" ollama($(command -v ollama))"
[ -d /Applications/Ollama.app ] && EXISTING+=" Ollama.app"
command -v opencode >/dev/null 2>&1 && EXISTING+=" opencode($(command -v opencode))"
PORT_USER=$(lsof -nP -iTCP:11434 -sTCP:LISTEN 2>/dev/null | awk 'NR>1{print $1" on "$9}' | sort -u | paste -sd ', ' -)

# =====================================================================
# 2. Choose the model
#    Rule of thumb: the model plus its working memory should use no more
#    than ~60% of RAM, so the Mac stays usable alongside it.
# =====================================================================
if [ -n "${MODEL:-}" ]; then
  TIER="manual override"; CTX="${CTX:-16384}"; MODEL_GB="${MODEL_GB:-10}"
elif [ "$ARCH" = "arm64" ] && [ "$RAM_GB" -ge 64 ]; then
  MODEL="qwen3-coder:30b"; MODEL_GB=19; CTX=65536; TIER="Apple Silicon, 64 GB+"
elif [ "$ARCH" = "arm64" ] && [ "$RAM_GB" -ge 36 ]; then
  MODEL="qwen3-coder:30b"; MODEL_GB=19; CTX=32768; TIER="Apple Silicon, 36-48 GB"
elif [ "$ARCH" = "arm64" ] && [ "$RAM_GB" -ge 24 ]; then
  MODEL="qwen3:14b";       MODEL_GB=10; CTX=16384; TIER="Apple Silicon, 24-32 GB"
elif [ "$RAM_GB" -ge 16 ]; then
  MODEL="qwen3:8b";        MODEL_GB=6;  CTX=16384; TIER="16 GB (or Intel)"
else
  MODEL="qwen3:4b";        MODEL_GB=3;  CTX=8192;  TIER="under 16 GB"
fi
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
  Model        $MODEL  (~${MODEL_GB} GB download)
  Context      $CTX tokens
  Expected     $SPEED
  Installs     Ollama $OLLAMA_VERSION  -> ~/.local/ollama  (login service, 127.0.0.1 only, cloud off)
               OpenCode $OPENCODE_VERSION -> ~/.local/bin/opencode (+ localcode launcher)
               Config   -> ~/.config/opencode/opencode.json (existing file backed up)
EOF

# --- blockers and warnings ---
[ "$MACOS_MAJOR" -ge 14 ] || die "macOS 14 (Sonoma) or newer required; this Mac has $MACOS."
[ "$FREE_GB" -ge "$NEED_GB" ] || die "Need ~${NEED_GB} GB free disk, only ${FREE_GB} GB available."
[ -d "$HERE" ] && [ -f "$HERE/opencode.json" ] && [ -f "$HERE/localcode" ] \
  || die "Run this from the local-ai folder (opencode.json and localcode must sit next to it)."
if [ -n "$PORT_USER" ] && ! launchctl print "gui/$(id -u)/com.local.ollama" >/dev/null 2>&1; then
  warn "Something already listens on port 11434 ($PORT_USER)."
  warn "Quit the Ollama app (menu bar) or stop the other server, then re-run."
  [ "$CHECK_ONLY" = 1 ] || exit 1
fi
[ -d /Applications/Ollama.app ] && warn "Ollama.app is installed. Keep it quit (it auto-updates and has cloud sign-in); this setup uses its own copy."
[ "$ARCH" = "x86_64" ] && warn "Intel Mac: works, but agent tasks will take minutes per step."

[ "$CHECK_ONLY" = 1 ] && { say "Check only — nothing changed."; exit 0; }

if [ "$ASSUME_YES" != 1 ]; then
  printf '\nProceed with install and ~%s GB of downloads? [y/N] ' "$((MODEL_GB + 1))"
  read -r reply; [[ "$reply" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }
fi

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
verify() { local got; got=$(shasum -a 256 "$1" | awk '{print $1}')
  [ "$got" = "$2" ] || die "Checksum mismatch for $(basename "$1") (got $got)"; }
mkdir -p "$BIN" "$HOME/.local/ollama" "$HOME/.ollama" "$HOME/.config/opencode" "$HOME/Library/Logs/ollama"

# =====================================================================
# 3. Ollama
# =====================================================================
say "Installing Ollama $OLLAMA_VERSION"
curl -fL --progress-bar -o "$WORK/ollama.tgz" \
  "https://github.com/ollama/ollama/releases/download/$OLLAMA_VERSION/ollama-darwin.tgz"
verify "$WORK/ollama.tgz" "$OLLAMA_SHA256"
tar xzf "$WORK/ollama.tgz" -C "$HOME/.local/ollama"
xattr -dr com.apple.quarantine "$HOME/.local/ollama" 2>/dev/null || true
ln -sf "$HOME/.local/ollama/ollama" "$BIN/ollama"

echo '{ "disable_ollama_cloud": true }' > "$HOME/.ollama/server.json"

PLIST="$HOME/Library/LaunchAgents/com.local.ollama.plist"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.local.ollama</string>
  <key>ProgramArguments</key><array><string>$HOME/.local/ollama/ollama</string><string>serve</string></array>
  <key>EnvironmentVariables</key><dict>
    <key>OLLAMA_HOST</key><string>127.0.0.1:11434</string>
    <key>OLLAMA_NO_CLOUD</key><string>1</string>
    <key>OLLAMA_CONTEXT_LENGTH</key><string>$CTX</string>
    <key>OLLAMA_KEEP_ALIVE</key><string>30m</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/ollama/server.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/ollama/server.log</string>
</dict></plist>
EOF
launchctl bootout "gui/$(id -u)/com.local.ollama" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
for _ in $(seq 1 30); do curl -s --max-time 1 http://127.0.0.1:11434/api/version >/dev/null && break; sleep 1; done
curl -s --max-time 2 http://127.0.0.1:11434/api/version >/dev/null || die "Ollama didn't start; see ~/Library/Logs/ollama/server.log"

# =====================================================================
# 4. Model
# =====================================================================
say "Downloading model $MODEL (one time; resumes if interrupted)"
"$BIN/ollama" pull "$MODEL"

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

CFG="$HOME/.config/opencode/opencode.json"
[ -f "$CFG" ] && cp "$CFG" "$CFG.bak.$(date +%s)"
sed -e "s#qwen3:8b#$MODEL#g" -e "s#\"context\": 16384#\"context\": $CTX#" \
    -e "s#Qwen3 8B (local)#$MODEL (local)#" "$HERE/opencode.json" > "$CFG"
install -m 755 "$HERE/localcode" "$BIN/localcode"

case ":$PATH:" in *":$BIN:"*) ;; *)
  grep -qs 'HOME/.local/bin' "$HOME/.zshrc" || echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.zshrc"
  export PATH="$BIN:$PATH"; warn "Added ~/.local/bin to PATH in ~/.zshrc — open a new Terminal window." ;;
esac

# =====================================================================
# 6. Verify
# =====================================================================
say "Verifying"
LISTEN=$(lsof -nP -iTCP:11434 -sTCP:LISTEN | awk 'NR>1{print $9}' | sort -u)
echo "  Ollama listens on: $LISTEN"
[ "$LISTEN" = "127.0.0.1:11434" ] || die "Ollama is reachable from outside this Mac — check OLLAMA_HOST."
grep -q "Ollama cloud disabled: true" "$HOME/Library/Logs/ollama/server.log" \
  && echo "  Ollama cloud: disabled" || warn "Couldn't confirm cloud is disabled in the log."
"$BIN/ollama" list | grep -q "^$MODEL" && echo "  Model: $MODEL installed" || die "Model missing."
echo "  OpenCode: $("$BIN/opencode" --version)"

say "Done. In a new Terminal window: cd into a project and run  localcode"
