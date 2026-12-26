#!/bin/bash
# Builds Local Translator.app and puts it into ~/Applications.
# With --no-install it stays in macos/build. ARCH=arm64 builds for Apple chips on an Intel Mac.
# Needs the Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")"
app="build/Local Translator.app"
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp ../LICENSE ../THIRD_PARTY_LICENSES.txt "$app/Contents/Resources/"

arch=${ARCH:-$(uname -m)}
(cd .. && GOARCH=${arch/x86_64/amd64} go build -trimpath -ldflags='-s -w' -o "macos/$app/Contents/Resources/local-translator" .)
swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
  Sources/*.swift -o "$app/Contents/MacOS/LocalTranslator"
codesign --force --sign - "$app/Contents/Resources/local-translator"
codesign --force --sign - "$app"

[ "${1:-}" = --no-install ] && exit
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Local Translator.app"
cp -R "$app" "$HOME/Applications/"
echo "Done: ~/Applications/Local Translator.app"
