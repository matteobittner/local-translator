self:
{ config, lib, pkgs, ... }:

let
  cfg = config.programs.uebersetzer;
  packages = self.packages.${pkgs.stdenv.hostPlatform.system};
in {
  options.programs.uebersetzer.enable =
    lib.mkEnableOption "den lokalen Übersetzer für markierten Text";

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ packages.uebersetzer packages.extension ];
    services.ollama = {
      enable = true;
      # Downloaded once in the background after the system starts.
      loadModels = [ "translategemma:4b" ];
    };
  };
}
