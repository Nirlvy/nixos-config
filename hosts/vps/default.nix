{ lib, pkgs, ... }:
{
  imports = [
    ./access.nix
    ./maintenance
    ./qq-bot.nix
    ../../modules/base/memory.nix
    ../../modules/base/network/proxy/vps
    ../../modules/base/network/easytier/discovery.nix
  ];

  systemd.services.vps-easytier-discovery =
    import ../../modules/base/network/vps-service.nix lib "vps-easytier-discovery";

  networking = {
    # Take precedence over cloud images' mkDefault, allow a normal local override.
    hostName = lib.mkOverride 900 "vps";
    nftables.enable = true;
    firewall.enable = true;
  };

  time.timeZone = "Etc/UTC";
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  services.journald.settings.Journal.SystemMaxUse = "128M";
  environment.systemPackages = with pkgs; [
    curl
    htop
    iproute2
  ];

  # First NixOS installation of this host, not the Debian compatibility version.
  system.stateVersion = lib.mkDefault "26.05";
}
