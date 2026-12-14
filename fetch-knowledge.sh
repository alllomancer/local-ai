#!/usr/bin/env bash
# Download the public reference material the security and smart home agents search, and the
# semgrep rules @scan uses. Everything lands in ~/.local/share/localcode/knowledge/ (your Mac only).
# Sources (all public GitHub repositories, shallow clones):
#   OWASP Cheat Sheet Series (CC BY-SA 4.0), OWASP ASVS 5.0 (CC BY-SA 4.0),
#   Home Assistant docs: automation pages only (CC BY-NC-SA 4.0: personal use, not for resale),
#   semgrep-rules (Semgrep Rules License v1.0: internal use; read it before sharing the rules).
# Safe to re-run: it replaces the downloaded copies and never touches your own files
# (my-home.md, README.md, anything you added outside the folders named below).
set -euo pipefail
K="$HOME/.local/share/localcode/knowledge"
T=$(mktemp -d); trap 'rm -r "$T"' EXIT
mkdir -p "$K/security" "$K/smarthome" "$K/semgrep-rules"
clone() { git clone -q --depth 1 --filter=blob:none --sparse "$1" "$T/$2"; }

echo "OWASP Cheat Sheet Series..."
git clone -q --depth 1 --filter=blob:none https://github.com/OWASP/CheatSheetSeries.git "$T/cheat"
mkdir -p "$K/security/owasp-cheatsheets"; cp "$T"/cheat/cheatsheets/*.md "$K/security/owasp-cheatsheets/"

echo "OWASP ASVS..."
clone https://github.com/OWASP/ASVS.git asvs
git -C "$T/asvs" sparse-checkout set --no-cone '/5.0/en/*.md'
mkdir -p "$K/security/owasp-asvs"; cp "$T"/asvs/5.0/en/*.md "$K/security/owasp-asvs/"

echo "Home Assistant automation docs..."
clone https://github.com/home-assistant/home-assistant.io.git ha
git -C "$T/ha" sparse-checkout set --no-cone '/source/_docs/automation/*' '/source/_docs/automation.markdown' \
  '/source/_docs/scripts/*' '/source/_docs/blueprints/*' '/source/_docs/configuration/yaml.markdown'
mkdir -p "$K/smarthome/home-assistant-docs"
(cd "$T/ha" && find source -type f) | while read -r f; do
  cp "$T/ha/$f" "$K/smarthome/home-assistant-docs/$(echo "$f" | sed 's#source/##; s#/#__#g')"
done

echo "semgrep rules..."
clone https://github.com/semgrep/semgrep-rules.git rules
git -C "$T/rules" sparse-checkout set --no-cone /python /javascript /typescript /go /java /bash /generic /yaml /dockerfile /terraform
rsync -a --delete --prune-empty-dirs --exclude='.git' --exclude='*.test.yaml' --exclude='*.test.yml' \
  --include='*/' --include='*.yaml' --include='*.yml' --exclude='*' "$T/rules/" "$K/semgrep-rules/"

echo "Done. Index them: localcode index $K/security && localcode index $K/smarthome"
