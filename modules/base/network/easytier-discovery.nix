{ lib, pkgs, ... }:
let
  easytierPort = 11010;
  configFile = (pkgs.formats.toml { }).generate "vps-discovery.toml" {
    instance_name = "vps-discovery";
    listeners = [
      "tcp://0.0.0.0:${toString easytierPort}"
      "udp://0.0.0.0:${toString easytierPort}"
    ];
    dhcp = false;
    flags = {
      no_tun = true;
      private_mode = false;
      relay_network_whitelist = "";
      relay_all_peer_rpc = true;
      disable_relay_data = true;
      disable_upnp = true;
      enable_encryption = true;
      enable_ipv6 = false;
      enable_exit_node = false;
    };
  };
  hardening = {
    DynamicUser = true;
    NoNewPrivileges = true;
    PrivateDevices = true;
    PrivateTmp = true;
    ProtectHome = true;
    ProtectSystem = "strict";
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    CapabilityBoundingSet = "";
    UMask = "0077";
    Restart = "on-failure";
    RestartSec = "5s";
  };
  networkUnit = {
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
  };
in
{
  networking.firewall.allowedTCPPorts = [ easytierPort ];
  networking.firewall.allowedUDPPorts = [ easytierPort ];
  systemd.services.vps-easytier-discovery = networkUnit // {
    description = "EasyTier public discovery (no data relay)";
    environment.ET_CONSOLE_LOG_LEVEL = "warn";
    serviceConfig = hardening // {
      ExecStart = lib.escapeShellArgs [
        "${pkgs.easytier}/bin/easytier-core"
        "-c"
        configFile
        "--rpc-portal"
        "127.0.0.1:15888"
        "--rpc-portal-whitelist"
        "127.0.0.1"
      ];
      MemoryMax = "160M";
      TasksMax = 64;
      StateDirectory = "vps-easytier";
      StateDirectoryMode = "0700";
      WorkingDirectory = "/var/lib/vps-easytier";
    };
  };
}
