{ pkgs, ... }:
let
  gen-tracks = pkgs.callPackage ./nix/package.nix { };
in
{
  outputs.gen-tracks = gen-tracks;
  packages = [
    gen-tracks
    pkgs.clippy
    pkgs.rustfmt
    pkgs.nixfmt
    pkgs.jq
  ]
  ++ gen-tracks.nativeBuildInputs
  ++ gen-tracks.buildInputs;

  enterTest = ''
    package=$(nix build --no-link --no-write-lock-file --print-out-paths .)
    if [ "$package" != "${gen-tracks}" ]; then
      echo "The flake built $package and devenv built ${gen-tracks}" >&2
      exit 1
    fi
    nix flake check --no-write-lock-file
  '';
}
