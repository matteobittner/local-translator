#!/usr/bin/env bash
# Runs the finished installer, which starts the app, takes a picture of the screen
# and removes the app. Used by GitHub; do not run it where the app is in use.
set -euo pipefail
cd "$(dirname "$0")/.."
app="/Applications/Local Translator.app"
core="$app/Contents/Resources/local-translator"
ok() { echo "ok: $1"; }

[ ! -e "$app" ] || { echo "Local Translator is already installed here." >&2; exit 1; }
sudo installer -pkg dist/LocalTranslator.pkg -target /
codesign --verify --deep --strict "$app"
ok "installed, signature is intact"

[ "$("$core" languages | python3 -c 'import json, sys; print(len(json.load(sys.stdin)))')" = 39 ]
ok "knows 39 languages"
("$core" check --json || true) | grep -q '"code":"no_engine"'
ok "notices that Ollama is missing"

sleep 10
pgrep -x LocalTranslator >/dev/null
ok "app was started by the installer and keeps running"
mkdir -p screenshots
screencapture -x screenshots/first-start.png || echo "no picture: the screen is not available"

pkill -x LocalTranslator
sudo rm -rf "$app"
ok "removed"
