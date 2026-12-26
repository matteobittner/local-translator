#!/usr/bin/env bash
# Usage: ./release.sh test | windows | linux | mac | android ...
# Builds the finished downloads into dist/. Needs Go; for Windows also the .NET SDK
# and NSIS, for Linux nfpm and glib (all in `nix develop`), for the Mac app a Mac with an Apple chip and the
# Xcode Command Line Tools; for Android a JDK and the Android SDK 36 in $ANDROID_HOME.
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
  go tool cover -func=dist/coverage.out | grep -v '\s100.0%$' || true # what still needs tests
  go tool cover -func=dist/coverage.out | tail -1 | tee dist/total      # GitLab reads the figure from this line
  grep -q '\s100.0%$' dist/total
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

run_linux() {
  add_legal "$work/linux/doc"
  CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags='-s -w' -o "$work/linux/local-translator" .
  cp -R gnome/local-translator@local "$work/linux/extension"
  glib-compile-schemas --strict "$work/linux/extension/schemas"
  for format in deb rpm; do
    (cd "$work/linux" && nfpm package --config "$OLDPWD/linux/nfpm.yaml" --packager $format --target "$OLDPWD/dist/LocalTranslator.$format")
  done
}

run_mac() {
  ./macos/build.sh --no-install
  local app="$work/mac/Local Translator.app"
  mkdir "$work/mac"
  cp -R "macos/build/Local Translator.app" "$work/mac/"
  add_legal "$app/Contents/Resources"
  codesign --force --sign - "$app" # again, because of the added files
  # Without this, macOS would update a copy of the app elsewhere instead of /Applications.
  pkgbuild --quiet --analyze --root "$work/mac" "$work/parts.plist"
  plutil -replace 0.BundleIsRelocatable -bool NO "$work/parts.plist"
  pkgbuild --quiet --root "$work/mac" --component-plist "$work/parts.plist" --install-location /Applications \
    --scripts macos/installer/scripts --identifier local.translator \
    --version "$(plutil -extract CFBundleShortVersionString raw macos/Info.plist)" "$work/app.pkg"
  productbuild --quiet --distribution macos/installer/distribution.xml --package-path "$work" dist/LocalTranslator.pkg
}

run_android() {
  local llama=b13723 # with a new version, also change the checksum below
  local app="$work/android" sdk="$ANDROID_HOME/platforms/android-36/android.jar" tools
  tools=$(ls -d "$ANDROID_HOME"/build-tools/36.* | tail -1)
  add_legal "$app/assets"
  sed -nE 's/^[[:space:]]+\{"(..)", "([^"]+)", (true|false)\},$/\1=\2/p' internal/core/languages.go >"$app/assets/languages.txt"
  [ "$(wc -l <"$app/assets/languages.txt")" -eq 39 ]

  # The engine that runs the model on the phone. Android only unpacks files named lib*.so.
  local engine="$app/llama-$llama" lib="$app/lib/arm64-v8a"
  curl -fsSL -o "$app/llama.tar.gz" \
    "https://github.com/ggml-org/llama.cpp/releases/download/$llama/llama-$llama-bin-android-arm64.tar.gz"
  echo "6847de4d0acd0a1f258879e99e3eaf6e299478360b0abc6ff1071e5b4c393104  $app/llama.tar.gz" | shasum -a 256 -c -
  tar xzf "$app/llama.tar.gz" -C "$app"
  mkdir -p "$lib"
  cp "$engine/llama-server" "$lib/libllama-server.so"
  cp "$engine"/lib{llama-server-impl,llama-common,llama,mtmd,ggml,ggml-base}.so "$engine"/libggml-cpu-*.so "$lib/"
  cp "$engine/LICENSE" "$app/assets/LICENSE-llama.cpp.txt"

  javac -encoding UTF-8 -d "$app/test" android/src/local/translator/Splitter.java android/test/local/translator/*.java
  java -cp "$app/test" local.translator.SplitterTest

  javac -encoding UTF-8 --release 11 -cp "$sdk" -d "$app/classes" android/src/local/translator/*.java
  "$tools/d8" --release --min-api 30 --lib "$sdk" --output "$app" "$app"/classes/local/translator/*.class
  "$tools/aapt2" compile --dir android/res -o "$app/res.zip"
  "$tools/aapt2" link -I "$sdk" --manifest android/AndroidManifest.xml -A "$app/assets" -o "$app/app.apk" "$app/res.zip"
  (cd "$app" && zip -qr app.apk classes.dex lib)
  "$tools/zipalign" -f 4 "$app/app.apk" "$app/aligned.apk"

  # Android only updates an app that is signed with the same key as before.
  export ANDROID_KEY_PASSWORD="${ANDROID_KEY_PASSWORD:-for-testing}"
  if [ -n "${ANDROID_KEY:-}" ]; then
    base64 -d <<<"$ANDROID_KEY" >"$app/key"
  elif [ -n "${CI_COMMIT_TAG:-}" ] || [ "${GITHUB_REF_TYPE:-}" = tag ]; then
    echo "A release needs the signing key in the CI variables ANDROID_KEY and ANDROID_KEY_PASSWORD." >&2
    exit 1
  else
    keytool -genkeypair -keystore "$app/key" -storepass:env ANDROID_KEY_PASSWORD -alias key -keyalg RSA \
      -keysize 2048 -dname "CN=Local Translator test" 2>/dev/null
  fi
  "$tools/apksigner" sign --ks "$app/key" --ks-pass env:ANDROID_KEY_PASSWORD \
    --v4-signing-enabled false --out dist/LocalTranslator.apk "$app/aligned.apk"
}

for target in "$@"; do "run_$target"; done
