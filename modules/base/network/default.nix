{ pkgs, ... }:
{
  imports = [
    ./proxy/clash-verge-rev.nix
    # ./proxy/mihomo

    ./hardware.nix
    ./ssh.nix
    ./easytier
  ];

  environment.systemPackages = with pkgs; [
    wget
    curl
    aria2
  ];
}
