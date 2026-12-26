{
  description = "Local Translator: translates selected text locally";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s});
    in {
      packages = forAll (pkgs: rec {
        local-translator = pkgs.callPackage ./nix/local-translator.nix { };
        extension = pkgs.callPackage ./nix/extension.nix { inherit local-translator; };
        default = local-translator;
      });

      # Everything release.sh needs for the tests, the Windows app and the Linux packages.
      devShells = forAll (pkgs: {
        default = pkgs.mkShell { packages = with pkgs; [ git go dotnet-sdk_10 nsis nfpm glib ]; };
      });

      checks = forAll (pkgs: self.packages.${pkgs.stdenv.hostPlatform.system} // {
        module = pkgs.writeText "models" (toString (nixpkgs.lib.nixosSystem {
          modules = [
            self.nixosModules.default
            { nixpkgs.pkgs = pkgs; programs.local-translator.enable = true; }
          ];
        }).config.services.ollama.loadModels);
      });

      nixosModules.default = import ./nix/module.nix self;
    };
}
