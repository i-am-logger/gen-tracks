{
  description = "Gen Tracks music, podcast and radio studio";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      project = import ./devenv.nix { inherit pkgs; };
      inherit (project.outputs) gen-tracks;
      pin = file: (builtins.fromJSON (builtins.readFile file)).nodes.nixpkgs.locked;
    in
    {
      packages.${system} = {
        inherit gen-tracks;
        default = gen-tracks;
      };

      devShells.${system}.default = pkgs.mkShell { inherit (project) packages; };

      checks.${system}.studio =
        assert pkgs.lib.assertMsg (
          pin ./flake.lock == pin ./devenv.lock
        ) "Update the nixpkgs pin in flake.lock and devenv.lock together.";
        pkgs.callPackage ./nix/check.nix { inherit gen-tracks; };
    };
}
