#!/bin/bash
# Builds the finished downloads into dist/: a .dmg for Macs with an Apple chip and
# a setup program for Windows. Runs on such a Mac and needs the Xcode Command Line
# Tools, Go, the .NET SDK and NSIS (brew install go dotnet makensis).
set -euo pipefail
cd "$(dirname "$0")"
if [ -n "$(git status --porcelain)" ]; then
  echo "Please commit first: the downloads contain the source code of the last commit." >&2
  exit 1
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p dist "$work/win" "$work/mac" "$work/cs"
git archive --format=zip --prefix=local-translator/ -o "$work/source.zip" HEAD

GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags='-s -w' -o dist/local-translator-darwin-arm64 .
./macos/build.sh --no-install
cp -R "macos/build/Local Translator.app" LICENSE THIRD_PARTY_LICENSES.txt "$work/source.zip" "$work/mac/"
ln -s /Applications "$work/mac/Applications"
hdiutil create -quiet -ov -volname "Local Translator" -srcfolder "$work/mac" -format UDZO dist/LocalTranslator.dmg

CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -trimpath -ldflags='-s -w' -o "$work/win/local-translator-cli.exe" .
# In a folder of its own: the build searches everything around it for libraries.
cp windows/*.cs windows/app.manifest windows/LocalTranslator.csproj "$work/cs/"
dotnet build "$work/cs/LocalTranslator.csproj" -c Release -o "$work/out" --nologo -v quiet
cp "$work/out/LocalTranslator.exe" LICENSE THIRD_PARTY_LICENSES.txt "$work/source.zip" "$work/win/"
makensis -V2 "-DFILES=$work/win" "-DOUT=$PWD/dist/LocalTranslator-Setup.exe" windows/installer.nsi

ls -lh dist/LocalTranslator.dmg dist/LocalTranslator-Setup.exe
