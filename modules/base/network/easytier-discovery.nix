{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.vps-easytier-discovery;
  easytierPort = 11010;
  easytierStart = pkgs.writeShellScript "vps-easytier-start" ''
    set -eu
    secret="$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/network-secret")"
    if [[ ! "$secret" =~ ^[0-9a-fA-F]{64}$ ]]; then
      echo "EasyTier requires a separate 64-character random hexadecimal secret" >&2
      exit 1
    fi

    ${pkgs.coreutils}/bin/cat > "$RUNTIME_DIRECTORY/discovery.toml" <<EOF
    instance_name = "vps-discovery"
    listeners = ["tcp://0.0.0.0:${toString easytierPort}", "udp://0.0.0.0:${toString easytierPort}"]
    dhcp = false

    [network_identity]
    network_name = "vps-discovery"
    network_secret = "$secret"

    [flags]
    no_tun = true
    private_mode = true
    disable_relay_data = true
    disable_upnp = true
    enable_encryption = true
    enable_ipv6 = false
    enable_exit_node = false
    EOF
    unset secret
    exec ${pkgs.easytier}/bin/easytier-core -c "$RUNTIME_DIRECTORY/discovery.toml" \
      --rpc-portal 127.0.0.1:15888 --rpc-portal-whitelist 127.0.0.1
  '';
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
  options.services.vps-easytier-discovery.enable = lib.mkEnableOption "the EasyTier discovery-only node";

  config = lib.mkIf cfg.enable {
    networking.firewall.allowedTCPPorts = [ easytierPort ];
    networking.firewall.allowedUDPPorts = [ easytierPort ];
    systemd.services.vps-easytier-discovery = networkUnit // {
      description = "Private EasyTier discovery node (no data relay)";
      serviceConfig = hardening // {
        ExecStart = easytierStart;
        LoadCredential = [ "network-secret:/var/lib/vps-credentials/easytier-secret" ];
        RuntimeDirectory = "vps-easytier";
        RuntimeDirectoryMode = "0700";
        StateDirectory = "vps-easytier";
        StateDirectoryMode = "0700";
        WorkingDirectory = "/var/lib/vps-easytier";
      };
    };
  };
}
