{ lib, pkgs, ... }:
{
  imports = [
    ../../modules/base/memory.nix
    ../../modules/base/network/proxy/vless-server.nix
    ../../modules/base/network/proxy/vps-subscription.nix
    ../../modules/base/network/easytier-discovery.nix
  ];

  networking = {
    hostName = "vps";
    nftables = {
      enable = true;
      # Limit bursts of new proxy/subscription connections per source before
      # the normal firewall accepts them. Leave established sessions alone.
      tables.vps-ingress = {
        family = "inet";
        content = ''
          chain guard {
            type filter hook input priority -10; policy accept;
            tcp dport { 8443, 18443 } tcp flags & (syn | ack) == syn meter syn4 size 16384 { ip saddr timeout 30s limit rate over 60/second burst 120 packets } counter drop
            tcp dport { 8443, 18443 } tcp flags & (syn | ack) == syn meter syn6 size 16384 { ip6 saddr timeout 30s limit rate over 60/second burst 120 packets } counter drop
          }
        '';
      };
    };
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
      PermitRootLogin = "no";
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
