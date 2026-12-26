# Local Translator

Text markieren, auf den kleinen Knopf klicken, Übersetzung lesen. Alles läuft
auf dem eigenen Computer: Das Modell TranslateGemma übersetzt über Ollama
(4B oder 12B, im Menü wählbar), kein Text geht ins Internet.

Hauptsprachen: Deutsch, Englisch, Spanisch, Italienisch, Japanisch, Koreanisch,
Norwegisch (Bokmål), Russisch. Dazu kommen 31 weitere in der Liste.

## NixOS mit GNOME

Das Projekt ist privat. Auf dem NixOS-Rechner braucht es deshalb einen
SSH-Schlüssel, der bei GitLab hinterlegt ist (Test: `ssh -T git@gitlab.com`).
In der eigenen `flake.nix` eintragen:

```nix
inputs.local-translator.url = "git+ssh://git@gitlab.com/matteo-bittner/uebersetzer.git";
inputs.local-translator.inputs.nixpkgs.follows = "nixpkgs";

# bei den modules des Systems:
local-translator.nixosModules.default
{ programs.local-translator.enable = true; }
```

Danach:

1. Ohne `sudo` davor: `nixos-rebuild switch --sudo`. So lädt Nix das Projekt mit
   dem eigenen SSH-Schlüssel; mit `sudo` davor würde der von root benutzt.
2. Ab- und wieder anmelden, damit GNOME die Erweiterung findet.
3. `gnome-extensions enable local-translator@local`

Das Modul schaltet Ollama ein und lädt beide Modelle (rund 11,4 GB) im Hintergrund.
`local-translator check` sagt, ob alles bereit ist.

Ohne weitere Einstellung rechnet Ollama unter NixOS nur auf dem Prozessor. Mit
Grafikkarte geht es deutlich schneller, je nach Hersteller mit einer Zeile:

```nix
services.ollama.package = pkgs.ollama-cuda; # NVIDIA; AMD: ollama-rocm, sonst ollama-vulkan
```

Neue Version holen: `nix flake update local-translator`, dann wieder Schritt 1.

Tastenkürzel: `Super+T`. Unterstützt GNOME 48 bis 51, getestet mit 51.

## macOS

Braucht [Ollama](https://ollama.com/download), die Xcode Command Line Tools
(`xcode-select --install`) und [Go](https://go.dev/dl/) ab 1.24.

```sh
git clone git@gitlab.com:matteo-bittner/uebersetzer.git local-translator
cd local-translator
./macos/build.sh
~/Applications/"Local Translator.app"/Contents/Resources/local-translator setup
open ~/Applications/"Local Translator.app"
```

`setup` lädt das Modell 12B (rund 8,1 GB), `setup --model translategemma:4b` das
kleinere (rund 3,3 GB).

Beim ersten Start unter Systemeinstellungen > Datenschutz & Sicherheit >
Bedienungshilfen „Local Translator“ einschalten. Nach jedem neuen Bauen muss die
Freigabe erneuert werden, weil die App nicht mit einem Apple-Konto signiert ist.

Tastenkürzel: `⌃⌥T`. Es hilft auch in Apps, in denen der Knopf nicht erscheint;
dann wird der Text kurz über die Zwischenablage gelesen und diese danach
wiederhergestellt.

## Windows

Ab Windows 10 22H2, mit [Ollama](https://ollama.com/download). Zum Bauen
braucht es [Go](https://go.dev/dl/) ab 1.24; der C#-Compiler gehört zu Windows:

```powershell
powershell -ExecutionPolicy Bypass -File windows\build.ps1
& "$env:LOCALAPPDATA\Programs\Local Translator\LocalTranslator.exe"
```

Danach unten rechts in der Taskleiste auf das T-Symbol klicken (rechte
Maustaste) und einmal „Download selected model“ wählen. Für das andere Modell
zuerst dieses anklicken und dann noch einmal herunterladen.

Tastenkürzel: `Strg+Alt+T`. Antwortet eine App nicht, wird der Text wie auf dem
Mac kurz über die Zwischenablage gelesen. In Programmen, die als Administrator
laufen, geht es nicht.

## Aufbau

- `main.go`, `internal/core`: Kern für alle Systeme (Sprache erkennen, übersetzen)
- `gnome/`: GNOME-Shell-Erweiterung
- `macos/`: Menüleisten-App
- `windows/`: App für den Infobereich der Taskleiste
- `nix/`, `flake.nix`: Pakete und NixOS-Modul

Modelle: `translategemma:4b` (schneller, rund 3,3 GB) und `translategemma:12b`
(genauer, rund 8,1 GB, braucht deutlich mehr Speicher). Voreingestellt ist auf dem
Mac 12B, sonst 4B. Umschalten geht im Menü der App, im Terminal mit `--model`.
Die Umgebungsvariable `LOCAL_TRANSLATOR_MODEL` ändert die Voreinstellung.

Tests: `go test ./...`

## Lizenz

Copyright (C) 2026 Matteo Bittner

Local Translator ist freie Software unter der
[GNU General Public License](LICENSE), Version 3 oder (nach deiner Wahl) jeder
späteren Version (`GPL-3.0-or-later`). Es gibt keinerlei Gewährleistung.

Die Lizenzen der verwendeten Bibliotheken stehen in
[THIRD_PARTY_LICENSES.txt](THIRD_PARTY_LICENSES.txt). Wer die fertige App
weitergibt, muss beide Dateien und den Quellcode mitgeben.

Die Modelle gehören nicht zu diesem Projekt; für TranslateGemma
gelten die [Gemma-Nutzungsbedingungen](https://ai.google.dev/gemma/terms).
