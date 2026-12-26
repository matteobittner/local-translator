{
  description = "Lokaler Übersetzer für markierten Text";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s});
    in {
      packages = forAll (pkgs: rec {
        uebersetzer = pkgs.callPackage ./nix/uebersetzer.nix { };
        extension = pkgs.callPackage ./nix/extension.nix { inherit uebersetzer; };
        default = uebersetzer;
      });

      nixosModules.default = import ./nix/module.nix self;
    };
}
