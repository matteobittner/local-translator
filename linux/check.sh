#!/usr/bin/env bash
# Installs the finished package, starts GNOME with the extension and removes the
# package. Run as root in a fresh container of Debian, Ubuntu or Fedora, never on
# your own computer.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -e /.dockerenv ] || [ -n "${CI:-}" ] || { echo "Only for containers." >&2; exit 1; }
id=local-translator@local
ok() { echo "ok: $1"; }

if command -v apt-get >/dev/null; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends ./dist/LocalTranslator.deb \
    gnome-shell dbus-daemon libgl1-mesa-dri xwayland python3-dbusmock >/dev/null
  remove() { apt-get remove -y -qq local-translator >/dev/null; }
else
  dnf install -y -q --setopt=install_weak_deps=False ./dist/LocalTranslator.rpm \
    gnome-shell dbus-daemon mesa-dri-drivers python3-dbusmock >/dev/null 2>&1
  remove() { dnf remove -y -q local-translator >/dev/null; }
fi
ok "installed on $(. /etc/os-release; echo "$PRETTY_NAME")"

local-translator languages | grep -q '"code":"de"'
(local-translator check --json || true) | grep -q '"code":"no_engine"' # Ollama is not there
ok "program runs"

mkdir -p /run/dbus
mkdir -p -m 1777 /tmp/.X11-unix
dbus-daemon --system --fork
# GNOME needs the login service, which containers do not have. This is a stand-in.
python3 -m dbusmock --system --template logind >/tmp/logind.log 2>&1 &
sleep 2
XDG_RUNTIME_DIR=$(mktemp -d)
export XDG_RUNTIME_DIR ID=$id
dbus-run-session -- bash -c '
  gnome-shell --version
  gnome-shell --headless --virtual-monitor 1280x800 >/tmp/gnome.log 2>&1 &
  for _ in $(seq 40); do gnome-extensions list 2>/dev/null | grep -q "$ID" && break; sleep 1; done
  gnome-extensions enable "$ID"
  sleep 3
  gnome-extensions info "$ID"
  kill %1
' 2>/tmp/session.log | tee /tmp/info || true
if ! grep -qE "State: (ACTIVE|ENABLED)" /tmp/info || grep -E "local-translator: |JS ERROR.*local-translator" /tmp/gnome.log; then
  tail -n 60 /tmp/logind.log /tmp/session.log /tmp/gnome.log >&2
  exit 1
fi
ok "GNOME runs the extension"

remove
[ ! -e /usr/bin/local-translator ] && [ ! -e "/usr/share/gnome-shell/extensions/$id" ]
ok "removed"
