#!/bin/bash
# Baut Local Translator.app und legt sie nach ~/Applications.
# Braucht die Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"
app="build/Local Translator.app"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp ../LICENSE ../THIRD_PARTY_LICENSES.txt "$app/Contents/Resources/"

if [ -x ../dist/local-translator-darwin-arm64 ] && [ "$(uname -m)" = arm64 ]; then
  cp ../dist/local-translator-darwin-arm64 "$app/Contents/Resources/local-translator"
else
  (cd .. && go build -trimpath -ldflags='-s -w' -o "macos/$app/Contents/Resources/local-translator" .)
fi

swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  Sources/*.swift -o "$app/Contents/MacOS/LocalTranslator"
codesign --force --sign - "$app/Contents/Resources/local-translator"
codesign --force --sign - "$app"

mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Local Translator.app"
cp -R "$app" "$HOME/Applications/"
echo "Fertig: ~/Applications/Local Translator.app"
