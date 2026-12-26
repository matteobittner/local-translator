# Local Translator

Select text, click the small button, read the translation. Everything runs on
your own computer: the TranslateGemma model translates through Ollama (4B or
12B, selectable in the menu), and no text goes to the internet.

Main languages: German, English, Spanish, Italian, Japanese, Korean, Norwegian
(Bokmål), Russian. The list has 31 more.

## NixOS with GNOME

The project is private. The NixOS computer therefore needs an SSH key that is
registered with GitLab (test: `ssh -T git@gitlab.com`). Add this to your own
`flake.nix`:

```nix
inputs.local-translator.url = "git+ssh://git@gitlab.com/matteo-bittner/local-translator.git";
inputs.local-translator.inputs.nixpkgs.follows = "nixpkgs";

# in the modules of the system:
local-translator.nixosModules.default
{ programs.local-translator.enable = true; }
```

Then:

1. Without `sudo` in front: `nixos-rebuild switch --sudo`. This way Nix
   downloads the project with your own SSH key; with `sudo` in front it would
   use the one of root.
2. Log out and back in, so that GNOME finds the extension.
3. `gnome-extensions enable local-translator@local`

The module turns on Ollama and downloads both models (about 11.4 GB) in the
background. `local-translator check` tells you whether everything is ready.

By default, Ollama on NixOS uses only the processor. With a graphics card it is
much faster; this takes one line, depending on the manufacturer:

```nix
services.ollama.package = pkgs.ollama-cuda; # NVIDIA; AMD: ollama-rocm, others: ollama-vulkan
```

To get a new version: `nix flake update local-translator`, then step 1 again.

Shortcut: `Super+T`. Supports GNOME 48 to 51, tested with 51.

## macOS

Needs [Ollama](https://ollama.com/download), the Xcode Command Line Tools
(`xcode-select --install`) and [Go](https://go.dev/dl/) 1.24 or later.

```sh
git clone git@gitlab.com:matteo-bittner/local-translator.git
cd local-translator
./macos/build.sh
~/Applications/"Local Translator.app"/Contents/Resources/local-translator setup
open ~/Applications/"Local Translator.app"
```

`setup` downloads the 12B model (about 8.1 GB), `setup --model translategemma:4b`
the smaller one (about 3.3 GB).

On first start, turn on “Local Translator” under System Settings > Privacy &
Security > Accessibility. This has to be repeated after every new build, because
the app is not signed with an Apple account.

Shortcut: `⌃⌥T`. It also helps in apps where the button does not appear; the text
is then briefly read through the clipboard, which is restored afterwards.

## Windows

Windows 10 22H2 or later, with [Ollama](https://ollama.com/download). Building
needs [Go](https://go.dev/dl/) 1.24 or later; the C# compiler is part of Windows:

```powershell
powershell -ExecutionPolicy Bypass -File windows\build.ps1
& "$env:LOCALAPPDATA\Programs\Local Translator\LocalTranslator.exe"
```

Then right-click the T icon at the bottom right of the taskbar and choose
“Download selected model” once. For the other model, select it first and then
download again.

Shortcut: `Ctrl+Alt+T`. If an app does not respond, the text is briefly read
through the clipboard, as on the Mac. It does not work in programs that run as
administrator.

## Structure

- `main.go`, `internal/core`: core for all systems (detects languages, translates)
- `gnome/`: GNOME Shell extension
- `macos/`: menu bar app
- `windows/`: app for the notification area of the taskbar
- `nix/`, `flake.nix`: packages and NixOS module

Models: `translategemma:4b` (faster, about 3.3 GB) and `translategemma:12b` (more
accurate, about 8.1 GB, needs much more memory). The default is 12B on the Mac
and 4B elsewhere. Switch in the menu of the app, or with `--model` in the
terminal. The environment variable `LOCAL_TRANSLATOR_MODEL` changes the default.

Tests: `go test ./...`

## License

Copyright (C) 2026 Matteo Bittner

Local Translator is free software: you can redistribute it and/or modify it under
the terms of the [GNU General Public License](LICENSE) as published by the Free
Software Foundation, either version 3 of the License, or (at your option) any
later version (`GPL-3.0-or-later`). It comes without any warranty.

The licenses of the libraries it uses are in
[THIRD_PARTY_LICENSES.txt](THIRD_PARTY_LICENSES.txt). Anyone who passes on the
finished app must include both files and the source code.

The models are not part of this project; TranslateGemma is subject to the
[Gemma Terms of Use](https://ai.google.dev/gemma/terms).
