#!/bin/sh
# shellcheck disable=SC2015  # "A && ok || fail" is intended: ok never fails
# localcode doctor: read-only health check. Changes nothing, sends nothing off this Mac.
URL=http://127.0.0.1:11434
DIR="${OPENCODE_CONFIG_DIR:-$HOME/.config/localcode}"
CFG="$DIR/opencode.json"
PLIST="$HOME/Library/LaunchAgents/com.local.ollama.plist"
bad=0
ok()   { printf '  ok    %s\n' "$1"; }
warn() { printf '  WARN  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; bad=1; }
plist_val() { [ -f "$PLIST" ] && /usr/libexec/PlistBuddy -c "Print :EnvironmentVariables:$1" "$PLIST" 2>/dev/null; }

echo "Ollama"
if v=$(curl -s --max-time 2 "$URL/api/version"); then ok "running $v"; else fail "not running on $URL (localcode starts it)"; fi
l=$(lsof -nP -iTCP:11434 -sTCP:LISTEN 2>/dev/null | awk 'NR>1{print $9}' | sort -u | tr '\n' ' ')
case "$l" in "127.0.0.1:11434 ") ok "listens on localhost only" ;; "") ;; *) fail "listening on: $l" ;; esac

echo "Config"
[ -f "$CFG" ] && ok "$CFG" || fail "missing $CFG (run install-macos.sh)"
MODEL=$(sed -n 's#.*"model": *"ollama/\([^"]*\)".*#\1#p' "$CFG" 2>/dev/null | head -1)
CFG_CTX=$(sed -n 's#.*"context": *\([0-9][0-9]*\).*#\1#p' "$CFG" 2>/dev/null | head -1)
[ -n "$MODEL" ] && ok "model $MODEL" || fail "no model in config"
SRV_CTX=$(plist_val OLLAMA_CONTEXT_LENGTH)
if [ -n "$CFG_CTX" ] && [ -n "$SRV_CTX" ]; then
  [ "$CFG_CTX" = "$SRV_CTX" ] && ok "context matches: OpenCode $CFG_CTX = Ollama $SRV_CTX" \
    || fail "context mismatch: OpenCode limit $CFG_CTX, Ollama $SRV_CTX (OpenCode's /v1 path cannot set it, so they must be edited together)"
else warn "could not compare context: ${PLIST##*/} not found, so this Ollama was not started by the installer (config says ${CFG_CTX:-?})"; fi
KV=$(plist_val OLLAMA_KV_CACHE_TYPE)
case "$KV" in
  "") warn "KV cache setting unknown (no installer plist)" ;;
  f16|q8_0) ok "KV cache $KV" ;;
  *) warn "KV cache $KV: tool calls reportedly degrade below q8_0" ;;
esac
[ "$(plist_val OLLAMA_FLASH_ATTENTION)" = 1 ] && ok "flash attention on" || warn "flash attention not confirmed on"
[ -f "$DIR/agent/review.md" ] && [ -f "$DIR/agent/verify.md" ] && ok "review and verify agents installed" || warn "agents missing in $DIR/agent"
if tr -d ' \n' < "$CFG" 2>/dev/null | grep -q '"action":"webfetch","resource":"\*","effect":"deny"'; then ok "web fetch denied for everything except the @web agent"; else fail "webfetch is not denied in $CFG"; fi
tr '\n' ' ' < "$DIR/agent/web.md" 2>/dev/null | grep -q 'action: webfetch *resource: "\*" *effect: ask' && ok "@web agent asks before every fetch" || warn "@web agent missing or not set to ask"
for a in tests skim find websearch security scan smarthome videoprompt cloud; do [ -f "$DIR/agent/$a.md" ] && ok "@$a agent installed" || warn "@$a agent missing"; done
if [ -f "$DIR/agent/second-opinion.md" ]; then
  SECOND=$(sed -n 's#^model: ollama/\(.*\)\#.*#\1#p' "$DIR/agent/second-opinion.md" | head -1)
  if curl -s --max-time 3 "$URL/api/tags" | grep -q "\"name\":\"$SECOND\""; then ok "@second-opinion uses $SECOND (installed)"
  else warn "@second-opinion needs $SECOND, which is not installed (ollama pull $SECOND)"; fi
else echo "  --    @second-opinion not installed (no SECOND_MODEL)"; fi
if [ -f "$DIR/embed.model" ]; then
  EMB=$(cat "$DIR/embed.model")
  if curl -s --max-time 3 "$URL/api/tags" | grep -q "\"name\":\"$EMB"; then ok "localcode search uses $EMB (installed)"
  else warn "localcode search is keyword-only: $EMB is not installed (ollama pull $EMB)"; fi
else echo "  --    localcode search: no embedding model configured (keyword-only)"; fi
if security find-generic-password -s localcode-brave >/dev/null 2>&1 || [ -n "${BRAVE_API_KEY:-}" ]; then ok "@websearch: Brave API key stored"
else echo "  --    @websearch: no Brave API key (optional; run: localcode websearch --set-key)"; fi
for t in semgrep bandit gitleaks; do
  if command -v "$t" >/dev/null 2>&1; then ok "security scanner $t installed"; else echo "  --    security scanner $t not installed (optional, for @scan)"; fi
done
for F in security smarthome videoprompt; do
  KN="$HOME/.local/share/localcode/knowledge/$F"
  [ -d "$KN" ] && echo "  --    $F knowledge folder: $(find "$KN" -type f ! -name README.md 2>/dev/null | wc -l | tr -d ' ') files"
done
[ -f "$DIR/skills/code-review/SKILL.md" ] && ok "code-review skill installed" || warn "skill missing in $DIR/skills"

echo "Model"
if [ -n "$MODEL" ] && curl -s --max-time 2 "$URL/api/version" >/dev/null; then
  SHOW=$(curl -s --max-time 5 -d "{\"model\":\"$MODEL\"}" "$URL/api/show")
  case "$SHOW" in
    *'"error"'*|"") fail "$MODEL is not installed (ollama pull $MODEL)" ;;
    *) case "$SHOW" in *'"tools"'*) ok "reports the tools capability" ;; *) fail "$MODEL does not report tools; tool calls will not work" ;; esac ;;
  esac
  PS=$(curl -s --max-time 3 "$URL/api/ps")
  SIZE=$(printf '%s' "$PS" | grep -o '"size":[0-9]*' | head -1 | cut -d: -f2)
  VRAM=$(printf '%s' "$PS" | grep -o '"size_vram":[0-9]*' | head -1 | cut -d: -f2)
  if [ -n "$SIZE" ] && [ "$SIZE" -gt 0 ]; then
    PCT=$(( ${VRAM:-0} * 100 / SIZE ))
    [ "$PCT" -ge 95 ] && ok "loaded, ${PCT}% on GPU" || warn "loaded but only ${PCT}% on GPU: lower the context or use a smaller model"
  else warn "model not loaded right now (first prompt will be slow)"; fi
fi

echo "OpenCode"
OC="$HOME/.local/bin/opencode"
if [ -x "$OC" ]; then
  GOT=v$("$OC" --version 2>/dev/null | sed -n 's/[^0-9]*\([0-9][0-9.]*\).*/\1/p' | head -1)
  WANT=$(cat "$DIR/opencode.version" 2>/dev/null)
  if [ -z "$WANT" ]; then warn "running $GOT, no pinned version recorded"
  elif [ "$GOT" = "$WANT" ]; then ok "running pinned $GOT"
  else fail "running $GOT but pinned to $WANT (re-run install-macos.sh)"; fi
else fail "pinned OpenCode missing at $OC (localcode would fall back to $(command -v opencode || echo nothing))"; fi

[ "$bad" = 0 ] && echo "All good." || { echo "Problems found."; exit 1; }
