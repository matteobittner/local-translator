# Lokaler Übersetzer

Text markieren, auf den kleinen Knopf klicken, Übersetzung lesen. Alles läuft
auf dem eigenen Computer: Das Modell TranslateGemma übersetzt über Ollama
(12B auf dem Mac, 4B unter NixOS), kein Text geht ins Internet.

Hauptsprachen: Deutsch, Englisch, Spanisch, Italienisch, Japanisch, Koreanisch,
Norwegisch (Bokmål), Russisch. Dazu kommen 31 weitere in der Liste.

## NixOS mit GNOME

Das Projekt ist privat. Auf dem NixOS-Rechner braucht es deshalb einen
SSH-Schlüssel, der bei GitLab hinterlegt ist (Test: `ssh -T git@gitlab.com`).
In der eigenen `flake.nix` eintragen:

```nix
inputs.uebersetzer.url = "git+ssh://git@gitlab.com/matteo-bittner/uebersetzer.git";
inputs.uebersetzer.inputs.nixpkgs.follows = "nixpkgs";

# bei den modules des Systems:
uebersetzer.nixosModules.default
{ programs.uebersetzer.enable = true; }
```

Danach:

1. Ohne `sudo` davor: `nixos-rebuild switch --sudo`. So lädt Nix das Projekt mit
   dem eigenen SSH-Schlüssel; mit `sudo` davor würde der von root benutzt.
2. Ab- und wieder anmelden, damit GNOME die Erweiterung findet.
3. `gnome-extensions enable uebersetzer@lokal`

Das Modul schaltet Ollama ein und lädt das Modell (rund 3,3 GB) im Hintergrund.
`uebersetzer check` sagt, ob alles bereit ist.

Neue Version holen: `nix flake update uebersetzer`, dann wieder Schritt 1.

Tastenkürzel: `Super+T`. Unterstützt GNOME 48 bis 51, getestet mit 51.

## macOS

Braucht [Ollama](https://ollama.com/download), die Xcode Command Line Tools
(`xcode-select --install`) und [Go](https://go.dev/dl/) ab 1.24.

```sh
git clone git@gitlab.com:matteo-bittner/uebersetzer.git
cd uebersetzer
./macos/build.sh
~/Applications/Uebersetzer.app/Contents/Resources/uebersetzer setup
open ~/Applications/Uebersetzer.app
```

`setup` lädt das Modell (rund 8,1 GB).

Beim ersten Start unter Systemeinstellungen > Datenschutz & Sicherheit >
Bedienungshilfen „Uebersetzer“ einschalten. Nach jedem neuen Bauen muss die
Freigabe erneuert werden, weil die App nicht mit einem Apple-Konto signiert ist.

Tastenkürzel: `⌃⌥T`. Es hilft auch in Apps, in denen der Knopf nicht erscheint;
dann wird der Text kurz über die Zwischenablage gelesen und diese danach
wiederhergestellt.

## Aufbau

- `main.go`, `internal/core`: Kern für beide Systeme (Sprache erkennen, übersetzen)
- `gnome/`: GNOME-Shell-Erweiterung
- `macos/`: Menüleisten-App
- `nix/`, `flake.nix`: Pakete und NixOS-Modul

Anderes Modell: Umgebungsvariable `UEBERSETZER_MODEL`, zum Beispiel
`translategemma:4b` (schneller, braucht weniger Speicher) oder
`translategemma:12b` (genauer, braucht deutlich mehr Speicher).

Tests: `go test ./...`
