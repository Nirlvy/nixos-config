{ flake, system }:
let
  base = import flake.inputs.nixpkgs {
    inherit system;
    config = {
      allowUnfree = true;
      permittedInsecurePackages = [ ];
    };
  };
  overlays = import ../overlays { inherit (flake) inputs; };
  pkgs = base.extend (
    base.lib.composeManyExtensions (
      overlays
      ++ [
        flake.inputs.niri.overlays.default
        flake.inputs.xwayland-satellite.overlays.default
      ]
    )
  );
in
{
  inherit (pkgs)
    jetbrains-maple-mono
    mpv
    niri
    tela-icon-theme
    wl-shot-edit
    xwayland-satellite
    ;
  inherit (pkgs.qt6Packages) fcitx5-configtool;
  noctalia = flake.inputs.noctalia.packages.${system}.default;
}
