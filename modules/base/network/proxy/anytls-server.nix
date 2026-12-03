{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.vps-anytls;
  anytlsPort = 18443;
  # Destination checks are enforced by both Mihomo rules and systemd.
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
  anytlsConfig = pkgs.writeText "vps-anytls-template.json" (
    builtins.toJSON {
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
      rules = [
        "DOMAIN,metadata.google.internal,REJECT"
      ]
      ++ map (range: "IP-CIDR,${range},REJECT") deniedIPv4
      ++ [
        "IP-CIDR6,::/0,REJECT"
        "AND,((NETWORK,TCP),(DST-PORT,80)),DIRECT"
        "AND,((NETWORK,TCP),(DST-PORT,443)),DIRECT"
        "MATCH,REJECT"
      ];
    }
  );
  anytlsStart = pkgs.writeShellScript "vps-anytls-start" ''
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
  options.services.vps-anytls.enable = lib.mkEnableOption "the authenticated personal AnyTLS proxy";

  config = lib.mkIf cfg.enable {
    networking.firewall.allowedTCPPorts = [ anytlsPort ];
    systemd.services.vps-anytls = networkUnit // {
      description = "Personal AnyTLS proxy";
      serviceConfig = hardening // {
        ExecStart = anytlsStart;
        RuntimeDirectory = "vps-anytls";
        RuntimeDirectoryMode = "0700";
        StateDirectory = "vps-anytls";
        StateDirectoryMode = "0700";
        LoadCredential = [
          "password:/var/lib/vps-credentials/anytls-password"
          "cert.pem:/var/lib/vps-credentials/anytls-cert.pem"
          "key.pem:/var/lib/vps-credentials/anytls-key.pem"
        ];
        IPAddressDeny = deniedIPv4 ++ [ "::/0" ];
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
        ];
        MemoryMax = "200M";
        TasksMax = 96;
      };
    };
  };
}
