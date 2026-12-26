#!/usr/bin/env bash
# Usage: ./release.sh test | windows | mac ...
# Builds the finished downloads into dist/. Needs Go; for Windows also the .NET SDK
# and NSIS (all in `nix develop`), for the Mac app a Mac with an Apple chip and the
# Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Everyone who gets the app must also get the licenses and the source code.
add_legal() {
  if [ -n "$(git status --porcelain)" ]; then
    echo "Please commit first: the downloads contain the source code of the last commit." >&2
    exit 1
  fi
  mkdir -p dist "$1"
  cp LICENSE THIRD_PARTY_LICENSES.txt "$1/"
  git archive --format=zip --prefix=local-translator/ -o "$1/source.zip" HEAD
}

run_test() {
  go vet ./...
  mkdir -p dist
  go test -coverpkg=./... -coverprofile=dist/coverage.out ./...
  go run github.com/boumenot/gocover-cobertura@v1.6.0 <dist/coverage.out >dist/coverage.xml
  go tool cover -func=dist/coverage.out | tail -1 # GitLab reads the figure from this line
}

run_windows() {
  add_legal "$work/win"
  CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -trimpath -ldflags='-s -w' -o "$work/win/local-translator-cli.exe" .
  # In a folder of its own: the build searches everything around it for libraries.
  mkdir "$work/cs"
  cp windows/*.cs windows/app.manifest windows/LocalTranslator.csproj "$work/cs/"
  dotnet build "$work/cs/LocalTranslator.csproj" -c Release -o "$work/out" --nologo -v quiet
  cp "$work/out/LocalTranslator.exe" "$work/win/"
  makensis -V2 "-DFILES=$work/win" "-DOUT=$PWD/dist/LocalTranslator-Setup.exe" windows/installer.nsi
}

run_mac() {
  add_legal "$work/mac"
  ./macos/build.sh --no-install
  cp -R "macos/build/Local Translator.app" "$work/mac/"
  ln -s /Applications "$work/mac/Applications"
  hdiutil create -quiet -ov -volname "Local Translator" -srcfolder "$work/mac" -format UDZO dist/LocalTranslator.dmg
}

for target in "$@"; do "run_$target"; done
