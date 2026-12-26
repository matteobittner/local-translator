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

      nixosModules.default = import ./nix/module.nix self;
    };
}
