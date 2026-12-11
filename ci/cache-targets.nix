{ flake }:
let
  runtime = flake.nixosConfigurations.Runtime;
  inherit (runtime) pkgs config;
  home = config.home-manager.users.nirlvy;
in
{
  inherit (pkgs)
    anime4k
    aris-plymouth
    catppuccin-gtk
    jetbrains-maple-mono
    mpv
    tela-icon-theme
    wl-shot-edit
    xwayland-satellite
    ;

  # Cache the actual configured packages, including the desktop wrappers.
  niri = config.programs.niri.package;
  mpv-with-scripts = home.programs.mpv.finalPackage;
  fcitx5 = config.i18n.inputMethod.package;
  noctalia = home.programs.noctalia.package;
}
