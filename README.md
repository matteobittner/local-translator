# Local Translator

Select text, click the small button, read the translation. Everything runs on
your own computer: the TranslateGemma model translates through Ollama (4B or
12B, selectable in the menu), and no text goes to the internet. On Android, the
4B model runs in the app itself.

### ⬇ [Download for Mac](https://github.com/matteobittner/local-translator/releases/latest/download/LocalTranslator.pkg)

### ⬇ [Download for Windows](https://github.com/matteobittner/local-translator/releases/latest/download/LocalTranslator-Setup.exe)

### ⬇ Download for Linux: [Debian and Ubuntu (.deb)](https://github.com/matteobittner/local-translator/releases/latest/download/LocalTranslator.deb) or [Fedora (.rpm)](https://github.com/matteobittner/local-translator/releases/latest/download/LocalTranslator.rpm)

### ⬇ [Download for Android](https://github.com/matteobittner/local-translator/releases/latest/download/LocalTranslator.apk)

The download starts right away. Then follow the few steps for [Mac](#mac-apple-chip-macos-13-or-later),
[Windows](#windows-10-22h2-or-later), [Linux](#debian-ubuntu-and-fedora-with-gnome)
or [Android](#android-11-or-later).

Main languages: German, English, Spanish, Italian, Japanese, Korean, Norwegian
(Bokmål), Russian. The list has 31 more.

## Install

Download the file above and open it. A computer needs about 15 GB of free disk
space. No account and, except on Linux, no terminal.

### Mac (Apple chip, macOS 13 or later)

1. Open `LocalTranslator.pkg`. macOS blocks it the first time, because it is not
   signed with a paid Apple account. Click **Done**, not "Move to Trash".
2. Open **System Settings > Privacy & Security**, scroll down and click
   **Open Anyway**.
3. Click **Continue** and **Install** and enter the password of your Mac. The app is
   then in your Applications folder and starts by itself.
4. A small window guides you through the rest.

After an update, macOS forgets the permission to read selected text. Under **Privacy
& Security > Accessibility**, remove Local Translator with the minus button and add
it again.

### Windows (10 22H2 or later)

1. Open `LocalTranslator-Setup.exe`. If Windows shows a blue warning, click
   **More info**, then **Run anyway**. It appears because the app is not signed.
2. Click **Install**, then **Finish**.
3. A small window guides you through the rest.

### Debian, Ubuntu and Fedora with GNOME

For Debian 13, Ubuntu 26.04 and Fedora 44 or later, on a PC with an Intel or AMD
processor. Older versions have a GNOME before 48; there, only the command
`local-translator` works. Open the app **Terminal** and type `cd ~/Downloads`. Then:

1. Install the package, and Ollama with it:
   - Debian and Ubuntu: `sudo apt install ./LocalTranslator.deb curl`, then
     [install Ollama](https://ollama.com/download/linux).
   - Fedora: `sudo dnf install ./LocalTranslator.rpm ollama`, then
     `sudo systemctl enable --now ollama`. If step 2 fails, Fedora's Ollama is too
     old; [install it from its website](https://ollama.com/download/linux) instead.
2. Download the model (3.3 GB): `local-translator setup`
3. Log out and back in, so that GNOME finds the extension. Then turn it on:
   `gnome-extensions enable local-translator@local`

Select text and click the small button, or press `Super + T`.

### Android (11 or later)

Needs a phone with about 8 GB of memory and 3 GB of free space.

1. Open `LocalTranslator.apk` and tap **Install**. Android first asks whether your
   browser may install apps.
2. Open Local Translator and tap **Download model** (2.5 GB, over Wi-Fi). After
   that, it also works without internet.

Select text in any app and choose **Local Translator** in the menu, sometimes
behind the three dots. Where the menu is missing, use **Share**.

A computer is faster and can use the larger model. To let it do the work, set up
Local Translator there and choose **Translate on: My computer** on the phone. This
connects the two for free:

1. Install [Tailscale](https://tailscale.com/download) on both and sign in to the
   same account. It is a private, encrypted connection between your own devices.
2. On the computer, run this once in a terminal. It lets only your own devices in:
   `tailscale serve --bg --tcp 11434 tcp://127.0.0.1:11434`
3. On the phone, enter the Tailscale address of the computer (it starts with
   `100.`) and tap **Test**.

Never open Ollama's port to the internet in your router: Ollama has no password.

### Use it on a computer

Select text in any app and click the small round button next to it, or press
`Control + Option + T` on the Mac and `Ctrl + Alt + T` on Windows. The first
translation takes a few seconds longer.

**Read Aloud** speaks the translation, also on Android; a second click stops. It
uses the voices of your device, so the text stays there. Not every device has a
voice for every language; you can add more in the system settings.
On Linux, the usual voices sound robotic and cannot read Japanese characters (kanji).

Something does not work? Click the icon of the app (Mac: top right in the menu
bar, Windows: the T at the bottom right of the taskbar) and choose **Set Up**.

The rest of this page is for people who use NixOS or build the app themselves.

## NixOS with GNOME

Add this to your own `flake.nix`:

```nix
inputs.local-translator.url = "gitlab:matteo-bittner/local-translator";
inputs.local-translator.inputs.nixpkgs.follows = "nixpkgs";

# in the modules of the system:
local-translator.nixosModules.default
{ programs.local-translator.enable = true; }
```

Then:

1. `sudo nixos-rebuild switch`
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

## Building on macOS

Needs [Ollama](https://ollama.com/download), the Xcode Command Line Tools
(`xcode-select --install`) and [Go](https://go.dev/dl/) 1.24 or later.

```sh
git clone https://gitlab.com/matteo-bittner/local-translator.git
cd local-translator
./macos/build.sh
open ~/Applications/"Local Translator.app"
```

On first start, turn on “Local Translator” under System Settings > Privacy &
Security > Accessibility. This has to be repeated after every new build, because
the app is not signed with an Apple account.

Shortcut: `⌃⌥T`. It also helps in apps where the button does not appear; the text
is then briefly read through the clipboard, which is restored afterwards.

## Building on Windows

Needs [Ollama](https://ollama.com/download) and [Go](https://go.dev/dl/) 1.24 or later; the C# compiler is part of Windows:

```powershell
powershell -ExecutionPolicy Bypass -File windows\build.ps1
& "$env:LOCALAPPDATA\Programs\Local Translator\LocalTranslator.exe"
```

Shortcut: `Ctrl+Alt+T`. If an app does not respond, the text is briefly read
through the clipboard, as on the Mac. It does not work in programs that run as
administrator.

## Building the downloads

`./release.sh windows linux mac` builds `LocalTranslator-Setup.exe`,
`LocalTranslator.deb`, `LocalTranslator.rpm` and `LocalTranslator.pkg` into `dist/`. The Mac app can only be built on a Mac. For
everything else, `nix develop` provides the tools.

GitHub Actions (`.github/workflows/ci.yml`) runs the same commands for every push:
it tests, builds and tries out the apps on all systems. Only the finished Mac app
needs a try by hand before a release: GitHub tries out a version for Intel Macs,
because it rarely has a Mac with an Apple chip free. A tag such as `v1.2` also
publishes a release on GitHub.

`./release.sh android` builds `LocalTranslator.apk`. It needs a JDK and the Android
SDK 36, but no Gradle. For a release, the GitHub secrets `ANDROID_KEY` (the keystore
in base64) and `ANDROID_KEY_PASSWORD` must be set; keep a copy of the key, because
without it nobody can update the app. Other builds use a throwaway key.

## Structure

- `main.go`, `internal/core`: core for all systems (detects languages, translates)
- `gnome/`: GNOME Shell extension
- `linux/`: packages for Debian, Ubuntu and Fedora
- `macos/`: menu bar app
- `android/`: Android app, runs the model with [llama.cpp](https://github.com/ggml-org/llama.cpp)
- `windows/`: app for the notification area of the taskbar
- `nix/`, `flake.nix`: packages and NixOS module

Models: `translategemma:4b` (faster, about 3.3 GB) and `translategemma:12b` (more
accurate, about 8.1 GB, needs much more memory). The default is 12B on Macs
with at least 16 GB of memory and 4B elsewhere. Switch in the menu of the app, or with `--model` in the
terminal. The environment variable `LOCAL_TRANSLATOR_MODEL` changes the default.

Tests: `./release.sh test`. They must reach every line of the core. The apps around it
are installed and tried out by the `check` scripts in their folders.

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
