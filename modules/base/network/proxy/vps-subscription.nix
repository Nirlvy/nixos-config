{ lib, pkgs, ... }:
let
  port = 8443;
  credentials = {
    "node.json" = "/var/lib/vps-credentials/vless-node.json";
    token = "/var/lib/vps-credentials/subscription-token";
    "tls.pem" = "/var/lib/vps-credentials/subscription-cert.pem";
    "tls.key" = "/var/lib/vps-credentials/subscription-key.pem";
  };
  caddyfile = pkgs.writeText "vps-subscription.Caddyfile" ''
    {
      admin off
      persist_config off
      auto_https off
      servers {
        protocols h1 h2
        timeouts {
          read_header 5s
          read_body 10s
          write 20s
          idle 30s
        }
      }
    }
    https://:${toString port} {
      tls {$CREDENTIALS_DIRECTORY}/tls.pem {$CREDENTIALS_DIRECTORY}/tls.key
      header {
        -Server
        Cache-Control "no-store"
        Referrer-Policy "no-referrer"
      }
      @subscription path /{$VPS_SUB_TOKEN}/config.yaml /{$VPS_SUB_TOKEN}/geoip.dat /{$VPS_SUB_TOKEN}/geosite.dat
      handle @subscription {
        uri strip_prefix /{$VPS_SUB_TOKEN}
        root * {$RUNTIME_DIRECTORY}/site
        file_server
      }
      handle {
        respond 404
      }
    }
  '';
  start = pkgs.writeShellScript "vps-subscription-start" ''
    set -eu
    VPS_SUB_TOKEN="$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/token")"
    if [[ ! "$VPS_SUB_TOKEN" =~ ^[0-9a-f]{64}$ ]]; then
      echo "Invalid subscription token" >&2
      exit 1
    fi
    export VPS_SUB_TOKEN
    ${pkgs.coreutils}/bin/install -d -m 0700 "$RUNTIME_DIRECTORY/site"
    ${lib.getExe pkgs.jq} -e -n \
      --slurpfile node "$CREDENTIALS_DIRECTORY/node.json" \
      --rawfile token "$CREDENTIALS_DIRECTORY/token" '
      $node[0] as $n
      | ($token | rtrimstr("\n")) as $t
      | if ([$n.server, $n.subscriptionHost, $n.serverName] | all(type == "string" and test("^[A-Za-z0-9][A-Za-z0-9.-]*$")))
          and ($n.publicKey | test("^[A-Za-z0-9_-]{43}$"))
          and ($n.uuid | test("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$"))
          and ($n.shortId | test("^[0-9a-fA-F]{16}$")) then
          ("https://" + $n.subscriptionHost + ":${toString port}/" + $t + "/") as $url
          | {
            mode: "rule",
            "mixed-port": 7890,
            "allow-lan": false,
            "geodata-mode": true,
            "geo-auto-update": false,
            "geox-url": {geoip: ($url + "geoip.dat"), geosite: ($url + "geosite.dat")},
            proxies: [{
              name: "VPS-REALITY", type: "vless", server: $n.server, port: 18443, uuid: $n.uuid,
              network: "tcp", flow: "xtls-rprx-vision", tls: true, servername: $n.serverName,
              "client-fingerprint": "chrome",
              "reality-opts": {"public-key": $n.publicKey, "short-id": $n.shortId}
            }],
            "proxy-groups": [{name: "VPS", type: "select", proxies: ["VPS-REALITY"]}],
            rules: [
              "PROCESS-NAME,easytier-core.exe,DIRECT",
              "PROCESS-NAME,easytier-gui.exe,DIRECT",
              (if ($n.subscriptionHost | test("^[0-9]+([.][0-9]+){3}$")) then
                "IP-CIDR," + $n.subscriptionHost + "/32,DIRECT,no-resolve"
              else
                "DOMAIN," + $n.subscriptionHost + ",DIRECT"
              end),
              "GEOSITE,private,DIRECT",
              "GEOSITE,cn,DIRECT",
              "GEOIP,private,DIRECT,no-resolve",
              "GEOIP,cn,DIRECT,no-resolve",
              "MATCH,VPS"
            ]
          }
        else error("Invalid subscription endpoint or node identity") end
    ' > "$RUNTIME_DIRECTORY/site/config.yaml"
    ${pkgs.coreutils}/bin/ln -sfn ${pkgs.v2ray-geoip}/share/v2ray/geoip-only-cn-private.dat "$RUNTIME_DIRECTORY/site/geoip.dat"
    ${pkgs.coreutils}/bin/ln -sfn ${pkgs.v2ray-domain-list-community}/share/v2ray/geosite.dat "$RUNTIME_DIRECTORY/site/geosite.dat"
    exec ${lib.getExe pkgs.caddy} run --adapter caddyfile --config ${caddyfile}
  '';
in
{
  networking.firewall.allowedTCPPorts = [ port ];

  systemd.services.vps-subscription = {
    description = "HTTPS Mihomo subscription";
    # vps-init starts this only after validating the certificate for the current address.
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    unitConfig.ConditionPathExists = builtins.attrValues credentials;
    serviceConfig = {
      ExecStart = start;
      LoadCredential = lib.mapAttrsToList (name: path: "${name}:${path}") credentials;
      RuntimeDirectory = "vps-subscription";
      RuntimeDirectoryMode = "0700";
      DynamicUser = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      CapabilityBoundingSet = "";
      UMask = "0077";
      MemoryMax = "160M";
      TasksMax = 64;
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };
}
