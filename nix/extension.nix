{ stdenvNoCC, lib, glib, local-translator }:

stdenvNoCC.mkDerivation rec {
  pname = "gnome-shell-extension-local-translator";
  inherit (local-translator) version;
  # Store names cannot contain "@".
  src = builtins.path {
    path = ../gnome + "/${passthru.extensionUuid}";
    name = "local-translator-extension";
  };
  nativeBuildInputs = [ glib ];
  # The extension runs the program by its full path.
  postPatch = ''
    substituteInPlace schemas/*.gschema.xml \
      --replace-fail "'local-translator'" "'${lib.getExe local-translator}'"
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
  passthru.extensionUuid = "local-translator@local";
  meta = {
    description = "Übersetzt markierten Text in GNOME";
    license = lib.licenses.gpl3Plus;
  };
}
