{ config, lib, pkgs, ... }:
{
  boot.kernelModules = [ "tcp_bbr" "sch_fq" ];
  boot.kernel.sysctl = {
    "net.core.default_qdisc" = lib.mkDefault "fq";
    "net.ipv4.tcp_congestion_control" = lib.mkDefault "bbr";
  };

  nix = {
    settings = {
      auto-optimise-store = lib.mkDefault true;
      max-jobs = lib.mkDefault 1;
      cores = lib.mkDefault 2;
    };
    gc = {
      automatic = lib.mkDefault true;
      dates = lib.mkDefault "weekly";
      options = lib.mkDefault "--delete-older-than 14d";
    };
  };

  services.vnstat = {
    enable = lib.mkDefault true;
    settings.AlwaysAddNewInterfaces = lib.mkDefault 1;
  };
  # A hotplugged NIC can appear after network.target. vnstatd may exit
  # on the first boot when both the database and interface list are empty.
  systemd.services.vnstat = lib.mkIf config.services.vnstat.enable {
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  environment.systemPackages = [
    pkgs.iperf3
    (pkgs.writeShellApplication {
      name = "vps-deploy";
      runtimeInputs = [ config.nix.package pkgs.coreutils pkgs.systemd pkgs.util-linux ];
      text = builtins.readFile ./deploy.sh;
    })
  ];
}
