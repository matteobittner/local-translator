#!/usr/bin/env bash
# Installs the finished app on the connected Android device, sets it up by hand like
# a user, and translates twice: on the device with a tiny model, whose answers are
# nonsense, and against a stand-in for Ollama on this computer. Used by GitHub with
# an emulator; do not run it on a phone where the app is in use.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
mkdir -p screenshots
ok() { echo "ok: $1"; }
picture() { adb exec-out screencap -p >"screenshots/$1.png"; }

screen() { adb shell uiautomator dump /sdcard/screen.xml >/dev/null 2>&1 && adb shell cat /sdcard/screen.xml; }
wait_for() {
  for _ in $(seq 20); do
    if screen >"$work/screen.xml" && grep -qE "$1" "$work/screen.xml"; then return; fi
    sleep 2
  done
  picture failed
  echo "Not on the screen: $1" >&2
  cat "$work/screen.xml" "$work/ollama.log" >&2
  adb logcat -d -t 200 '*:E' >&2
  exit 1
}
tap() {
  wait_for "text=\"$1\""
  # The middle of the element with this text.
  adb shell input tap $(python3 - "$work/screen.xml" "$1" <<'P'
import re, sys, xml.etree.ElementTree as tree
for node in tree.parse(sys.argv[1]).iter("node"):
    if node.get("text") == sys.argv[2]:
        a, b, c, d = map(int, re.findall(r"\d+", node.get("bounds")))
        print((a + c) // 2, (b + d) // 2)
        break
P
)
}

# Answers with the languages it was asked for, so the check sees what the app chose.
cat >"$work/ollama.py" <<'P'
import http.server, json, re
class Ollama(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.send_response(200)
        self.end_headers()
        if self.path == "/api/chat":
            codes = re.findall(r"\((\w\w)\)", body["messages"][0]["content"])
            for text in ["\n", "from " + codes[0], " into ", codes[1], "\n"]:
                self.wfile.write((json.dumps({"message": {"content": text}, "done": False}) + "\n").encode())
            self.wfile.write(b'{"done": true}\n')
http.server.ThreadingHTTPServer(("127.0.0.1", 11434), Ollama).serve_forever()
P
python3 "$work/ollama.py" 2>"$work/ollama.log" &
trap 'kill %1; rm -rf "$work"' EXIT

translate() {
  adb shell "am start -W -a android.intent.action.PROCESS_TEXT -t text/plain -n local.translator/.TranslateActivity --es android.intent.extra.PROCESS_TEXT '$1'" >/dev/null
}

adb install dist/LocalTranslator.apk
ok "installed"

translate "Guten Morgen"
wait_for "open the Local Translator app once"
ok "asks to be set up first"
adb shell input keyevent BACK

# The real model is too large and slow for an emulator. This one shows that the engine
# in the app starts, loads a model and answers.
files=/sdcard/Android/data/local.translator/files
curl -fsSL -o "$work/tiny.gguf" https://huggingface.co/ggml-org/test-model-stories260K/resolve/479896ec924af6d40fd419ab8f4d1eb2101de00d/stories260K-f32.gguf
adb root >/dev/null
adb wait-for-device
adb shell am start -W -n local.translator/.SettingsActivity >/dev/null # creates the folder
wait_for "The model is not on the phone yet."
picture settings-phone
adb push "$work/tiny.gguf" "$files/model.gguf" >/dev/null
adb shell input keyevent HOME
translate "Guten Morgen, wie geht es dir heute?"
wait_for 'text="Copy"[^>]* enabled="true"'
picture translation-phone
ok "translates on the phone itself"
adb shell input keyevent BACK
adb shell rm "$files/model.gguf"

adb shell am start -W -n local.translator/.SettingsActivity >/dev/null
tap "This phone"
tap "My computer"
tap "Address of your computer"
adb shell input text 10.0.2.2 # this computer, seen from the emulator
adb shell input keyevent BACK # closes the keyboard
tap "Test"
wait_for "Everything is ready."
picture settings-computer
ok "reaches Ollama"
adb shell input keyevent HOME

translate "The weather is beautiful today and we are going to the lake."
wait_for "from en into de"
picture translation
ok "translates English into German"
adb shell input keyevent BACK

translate "Heute ist das Wetter schön und wir fahren zusammen an den See."
wait_for "from de into en"
ok "translates German into English"
adb shell input keyevent BACK

adb uninstall local.translator
ok "removed"
