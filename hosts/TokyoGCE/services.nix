{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.tokyoGce;
  anytlsPort = 18443;
  easytierPort = 11010;
  # Application rules reject non-public destinations by name/resolved IP;
  # systemd adds an independent restriction on actual socket addresses.
  deniedIPv4 = [
    "0.0.0.0/8"
    "10.0.0.0/8"
    "100.64.0.0/10"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "172.16.0.0/12"
    "192.0.0.0/24"
    "192.0.2.0/24"
    "192.168.0.0/16"
    "198.18.0.0/15"
    "198.51.100.0/24"
    "203.0.113.0/24"
    "224.0.0.0/3"
  ];
  anytlsConfig = pkgs.writeText "tokyo-anytls-template.json" (builtins.toJSON {
    mode = "rule";
    ipv6 = false;
    "log-level" = "warning";
    dns = {
      enable = true;
      ipv6 = false;
      "enhanced-mode" = "redir-host";
      "default-nameserver" = [ "1.1.1.1" ];
      nameserver = [ "https://1.1.1.1/dns-query" ];
    };
    listeners = [
      {
        name = "personal";
        type = "anytls";
        listen = "0.0.0.0";
        port = anytlsPort;
        "allow-insecure" = false;
      }
    ];
    rules =
      [ "DOMAIN,metadata.google.internal,REJECT" ]
      ++ map (range: "IP-CIDR,${range},REJECT") deniedIPv4
      ++ [
        "IP-CIDR6,::/0,REJECT"
        "AND,((NETWORK,TCP),(DST-PORT,80)),DIRECT"
        "AND,((NETWORK,TCP),(DST-PORT,443)),DIRECT"
        "MATCH,REJECT"
      ];
  });
  anytlsStart = pkgs.writeShellScript "tokyo-anytls-start" ''
    set -eu
    ${lib.getExe pkgs.jq} -e \
      --rawfile password "$CREDENTIALS_DIRECTORY/password" \
      --arg cert "$CREDENTIALS_DIRECTORY/cert.pem" \
      --arg key "$CREDENTIALS_DIRECTORY/key.pem" '
      ($password | rtrimstr("\n")) as $p
      | if ($p | test("^[0-9a-fA-F]{64}$") and length == 64) then
          .listeners[0] += {users: {personal: $p}, certificate: $cert, "private-key": $key}
        else error("AnyTLS requires a 64-character random hexadecimal password") end
    ' ${anytlsConfig} > "$RUNTIME_DIRECTORY/config.json"
    ${lib.getExe pkgs.mihomo} -t -d "$STATE_DIRECTORY" -f "$RUNTIME_DIRECTORY/config.json"
    exec ${lib.getExe pkgs.mihomo} -d "$STATE_DIRECTORY" -f "$RUNTIME_DIRECTORY/config.json"
  '';
  easytierStart = pkgs.writeShellScript "tokyo-easytier-start" ''
    set -eu
    secret="$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/network-secret")"
    if [[ ! "$secret" =~ ^[0-9a-fA-F]{64}$ ]]; then
      echo "EasyTier requires a separate 64-character random hexadecimal secret" >&2
      exit 1
    fi

    ${pkgs.coreutils}/bin/cat > "$RUNTIME_DIRECTORY/discovery.toml" <<EOF
    instance_name = "tokyo-discovery"
    listeners = ["tcp://0.0.0.0:${toString easytierPort}", "udp://0.0.0.0:${toString easytierPort}"]
    dhcp = false

    [network_identity]
    network_name = "tokyo-discovery"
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
  options.tokyoGce = {
    anytls.enable = lib.mkEnableOption "the authenticated personal AnyTLS proxy";
    easytierDiscovery.enable = lib.mkEnableOption "the dedicated EasyTier discovery node";
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.anytls.enable {
      networking.firewall.allowedTCPPorts = [ anytlsPort ];
      systemd.services.tokyo-anytls = networkUnit // {
        description = "Personal AnyTLS proxy";
        serviceConfig = hardening // {
          ExecStart = anytlsStart;
          RuntimeDirectory = "tokyo-anytls";
          RuntimeDirectoryMode = "0700";
          StateDirectory = "tokyo-anytls";
          StateDirectoryMode = "0700";
          LoadCredential = [
            "password:/var/lib/tokyo-credentials/anytls-password"
            "cert.pem:/var/lib/tokyo-credentials/anytls-cert.pem"
            "key.pem:/var/lib/tokyo-credentials/anytls-key.pem"
          ];
          IPAddressDeny = deniedIPv4 ++ [ "::/0" ];
          RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" ];
          MemoryMax = "200M";
          TasksMax = 96;
        };
      };
    })
    (lib.mkIf cfg.easytierDiscovery.enable {
      networking.firewall.allowedTCPPorts = [ easytierPort ];
      networking.firewall.allowedUDPPorts = [ easytierPort ];
      systemd.services.tokyo-easytier-discovery = networkUnit // {
        description = "Private EasyTier discovery node (no data relay)";
        serviceConfig = hardening // {
          ExecStart = easytierStart;
          LoadCredential = [ "network-secret:/var/lib/tokyo-credentials/easytier-secret" ];
          RuntimeDirectory = "tokyo-easytier";
          RuntimeDirectoryMode = "0700";
          StateDirectory = "tokyo-easytier";
          StateDirectoryMode = "0700";
          WorkingDirectory = "/var/lib/tokyo-easytier";
        };
      };
    })
  ];
}
