#!/usr/bin/env bash
# Installs the finished disk image, starts the app, takes a picture of the screen
# and removes the app. Used by GitHub; do not run it where the app is in use.
set -euo pipefail
cd "$(dirname "$0")/.."
app="/Applications/Local Translator.app"
core="$app/Contents/Resources/local-translator"
ok() { echo "ok: $1"; }

[ ! -e "$app" ] || { echo "Local Translator is already installed here." >&2; exit 1; }
image=$(mktemp -d)
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$image" dist/LocalTranslator.dmg
cp -R "$image/Local Translator.app" /Applications/
hdiutil detach -quiet "$image"
codesign --verify --deep --strict "$app"
ok "installed, signature is intact"

[ "$("$core" languages | python3 -c 'import json, sys; print(len(json.load(sys.stdin)))')" = 39 ]
ok "knows 39 languages"
"$core" check --json | grep -q '"code":"no_engine"'
ok "notices that Ollama is missing"

open "$app"
sleep 10
pgrep -x LocalTranslator >/dev/null
ok "app keeps running"
mkdir -p screenshots
screencapture -x screenshots/first-start.png || echo "no picture: the screen is not available"

pkill -x LocalTranslator
rm -rf "$app"
ok "removed"
