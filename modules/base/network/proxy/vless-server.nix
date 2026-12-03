{
  lib,
  pkgs,
  ...
}:
let
  vlessPort = 18443;
  nodeFile = "/var/lib/vps-credentials/vless-node.json";
  keyFile = "/var/lib/vps-credentials/reality-private-key";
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
  vlessConfig = pkgs.writeText "vps-vless-template.json" (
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
          type = "vless";
          listen = "0.0.0.0";
          port = vlessPort;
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
  vlessStart = pkgs.writeShellScript "vps-vless-start" ''
    set -eu
    ${lib.getExe pkgs.jq} -e \
      --slurpfile node "$CREDENTIALS_DIRECTORY/node.json" \
      --rawfile privateKey "$CREDENTIALS_DIRECTORY/reality-key" '
      $node[0] as $n
      | ($privateKey | rtrimstr("\\n")) as $key
      | if (($n.uuid | test("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$"))
          and ($n.shortId | test("^[0-9a-fA-F]{16}$"))
          and ($n.serverName | test("^[A-Za-z0-9][A-Za-z0-9.-]*[.][A-Za-z]{2,63}$"))
          and ($key | test("^[A-Za-z0-9_-]{43}$"))) then
          .listeners[0] += {
            users: [{uuid: $n.uuid, flow: "xtls-rprx-vision"}],
            "reality-config": {
              dest: ($n.serverName + ":443"),
              "server-names": [$n.serverName],
              "private-key": $key,
              "short-id": [$n.shortId],
              "limit-fallback-upload": {"bytes-per-sec": 32768, "burst-bytes-per-sec": 65536},
              "limit-fallback-download": {"bytes-per-sec": 32768, "burst-bytes-per-sec": 65536}
            }
          }
        else error("Invalid VLESS identity") end
    ' ${vlessConfig} > "$RUNTIME_DIRECTORY/config.json"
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
  networking.firewall.allowedTCPPorts = [ vlessPort ];
  systemd.services.vps-vless = networkUnit // {
    description = "Personal VLESS + REALITY proxy";
    unitConfig.ConditionPathExists = [
      nodeFile
      keyFile
    ];
    serviceConfig = hardening // {
      ExecStart = vlessStart;
      RuntimeDirectory = "vps-vless";
      RuntimeDirectoryMode = "0700";
      StateDirectory = "vps-vless";
      StateDirectoryMode = "0700";
      LoadCredential = [
        "node.json:${nodeFile}"
        "reality-key:${keyFile}"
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
}
