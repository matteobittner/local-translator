#!/bin/bash
# Baut Uebersetzer.app und legt sie nach ~/Applications.
# Braucht die Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"
app=build/Uebersetzer.app
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"

if [ -x ../dist/uebersetzer-darwin-arm64 ] && [ "$(uname -m)" = arm64 ]; then
  cp ../dist/uebersetzer-darwin-arm64 "$app/Contents/Resources/uebersetzer"
else
  (cd .. && go build -trimpath -ldflags='-s -w' -o "macos/$app/Contents/Resources/uebersetzer" .)
fi

swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  Sources/*.swift -o "$app/Contents/MacOS/Uebersetzer"
codesign --force --sign - "$app/Contents/Resources/uebersetzer"
codesign --force --sign - "$app"

mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Uebersetzer.app"
cp -R "$app" "$HOME/Applications/"
echo "Fertig: ~/Applications/Uebersetzer.app"
