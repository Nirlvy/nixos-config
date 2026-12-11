{ pkgs, ... }:
{
  home.packages = with pkgs; [
    alsa-utils
    pavucontrol
    playerctl

    # mako
    wl-clipboard
    wl-shot-edit
    wlogout

    # hyprpaper
    # hypridle
    # hyprlock
  ];
}
