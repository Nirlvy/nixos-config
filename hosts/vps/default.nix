{ config, lib, pkgs, ... }:
let
  ports = { subscription = 8443; proxy = 443; };
  guarded = "${toString ports.subscription}, ${toString ports.proxy}";
in
{
  imports = [
    ./options.nix
    ./maintenance.nix
    ../../modules/base/memory.nix
    ../../modules/base/network/proxy/vps-init.nix
    ../../modules/base/network/proxy/vps-server.nix
    ../../modules/base/network/proxy/vps-subscription.nix
    ../../modules/base/network/easytier-discovery.nix
  ];

  # Keep the listener, subscription and firewall ports in sync.
  _module.args.vpsPorts = ports;

  systemd.services = lib.genAttrs ([
    "sing-box"
    "vps-subscription"
    "vps-easytier-discovery"
  ] ++ lib.optional config.vps.hysteria2 "vps-hysteria2@") (name: {
    wantedBy = lib.mkDefault (lib.optional (name != "vps-hysteria2@") "multi-user.target");
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      DynamicUser = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      CapabilityBoundingSet = lib.mkDefault "";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = lib.mkDefault "5s";
      StateDirectory = lib.mkDefault (lib.removeSuffix "@" name);
      StateDirectoryMode = "0700";
    };
  });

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
            tcp dport { ${guarded} } tcp flags & (syn | ack) == syn meter syn4 size 16384 { ip saddr timeout 30s limit rate over 60/second burst 120 packets } counter drop
            tcp dport { ${guarded} } tcp flags & (syn | ack) == syn meter syn6 size 16384 { ip6 saddr timeout 30s limit rate over 60/second burst 120 packets } counter drop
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
    jails.vps-reality = {
      # Count only invalid REALITY handshakes, never a peer dial error or a bare SYN.
      filter.Definition = {
        journalmatch = "_SYSTEMD_UNIT=sing-box.service";
        failregex = ''^\S+ sing-box\[\d+\]: \S+ \[\S+ \S+\] inbound/vless\[reality\]: process connection from <ADDR>:\d+: TLS handshake: REALITY: processed invalid connection$'';
      };
      settings = {
        port = ports.proxy;
        protocol = "tcp";
        findtime = "1m";
        maxretry = 10;
        bantime = "10m";
      };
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
