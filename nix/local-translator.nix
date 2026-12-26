{ lib, buildGoModule }:

buildGoModule {
  pname = "local-translator";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [ ../go.mod ../go.sum ../main.go ../main_test.go ../internal ];
  };
  vendorHash = "sha256-tqmZ5ZR4DMQuFbSpghs/1FLLfGe7OOEqEq1g4zg4bMU=";
  ldflags = [ "-s" "-w" ];
  meta = {
    description = "Translates text with a local model";
    license = lib.licenses.gpl3Plus;
    mainProgram = "local-translator";
  };
}
