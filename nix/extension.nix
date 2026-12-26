{ stdenvNoCC, lib, glib, uebersetzer }:

stdenvNoCC.mkDerivation rec {
  pname = "gnome-shell-extension-uebersetzer";
  inherit (uebersetzer) version;
  # Store names cannot contain "@".
  src = builtins.path {
    path = ../gnome + "/${passthru.extensionUuid}";
    name = "uebersetzer-extension";
  };
  nativeBuildInputs = [ glib ];
  # The extension runs the program by its full path.
  postPatch = ''
    substituteInPlace schemas/*.gschema.xml \
      --replace-fail "'uebersetzer'" "'${lib.getExe uebersetzer}'"
  '';
  buildPhase = ''
    runHook preBuild
    glib-compile-schemas --strict schemas
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gnome-shell/extensions
    cp -r . $out/share/gnome-shell/extensions/${passthru.extensionUuid}
    runHook postInstall
  '';
  passthru.extensionUuid = "uebersetzer@lokal";
  meta.description = "Übersetzt markierten Text in GNOME";
}
