{ lib, pkgs, ... }:
{
  imports = [
    ./maintenance.nix
    ../../modules/base/memory.nix
    ../../modules/base/network/proxy/vps
    ../../modules/base/network/easytier-discovery.nix
  ];

  systemd.services.vps-easytier-discovery =
    import ../../modules/base/network/vps-service.nix lib "vps-easytier-discovery";

  networking = {
    hostName = "vps";
    nftables.enable = true;
    firewall.enable = true;
  };

  users.users.vps = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
  };
  security.sudo.extraRules = [{
    users = [ "vps" ];
    commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
  }];

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      AuthenticationMethods = "publickey";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      # Override amazon-image.nix's root key login, but allow a local mkForce.
      PermitRootLogin = lib.mkOverride 90 "no";
    };
  };

  services.fail2ban = {
    enable = true;
    jails.sshd.settings = {
      enabled = true;
      findtime = "10m";
      maxretry = 5;
      bantime = "1h";
    };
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
