{ inputs, pkgs, ... }:
let
  # Update Codex independently of the project toolchain with
  # `devenv update codex-nixpkgs`.
  codexPkgs = inputs.codex-nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  packages = [ codexPkgs.codex ];
}
