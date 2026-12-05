{ inputs, pkgs, ... }:
{
  imports = [ (import ./default.nix).wm ];

  programs = {
    hyprland = {
      enable = true;
      package = inputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
    };
  };
}
