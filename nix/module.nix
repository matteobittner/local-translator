self:
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.local-translator;
  packages = self.packages.${pkgs.stdenv.hostPlatform.system};
in {
  options.programs.local-translator.enable =
    lib.mkEnableOption "Local Translator, which translates selected text locally";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ packages.local-translator packages.extension ];
    services.speechd.enable = true; # reads aloud
    services.ollama = {
      enable = true;
      # Downloaded once in the background after the system starts.
      loadModels = [ "translategemma:4b" "translategemma:12b" ];
    };
  };
}
