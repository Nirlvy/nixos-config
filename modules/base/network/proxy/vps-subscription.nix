{ lib, pkgs, ... }:
let
  port = 8443;
  credentials = {
    "node.json" = "/var/lib/vps-credentials/vless-node.json";
    token = "/var/lib/vps-credentials/subscription-token";
    "public-ip" = "/etc/vps/public-ip";
  };
  # Validate the address before interpolating it into the Caddyfile or a URL.
  readIP = ''
    read_ip() {
      ${lib.getExe pkgs.jq} -erRs '
        rtrimstr("\n") as $ip
        | ($ip | split(".")) as $parts
        | if ($parts | length) == 4 and
            ($parts | all(.[]; test("\\A(0|[1-9][0-9]{0,2})\\z") and (tonumber <= 255)))
          then $ip else error("Expected a public IPv4 address") end
      ' "$1"
    }
  '';
  caddyfile = pkgs.writeText "vps-subscription.Caddyfile" ''
    {
      admin off
      persist_config off
      auto_https disable_redirects
      default_sni {$VPS_PUBLIC_IP}
      log {
        exclude http.log.access http.log.error
      }
      storage file_system {
        root {$STATE_DIRECTORY}
      }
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
    https://{$VPS_PUBLIC_IP}:${toString port} {
      tls {
        issuer acme https://acme-v02.api.letsencrypt.org/directory {
          profile shortlived
          disable_tlsalpn_challenge
        }
      }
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
    set -euo pipefail
    ${readIP}
    VPS_PUBLIC_IP=$(read_ip "$CREDENTIALS_DIRECTORY/public-ip")
    export VPS_PUBLIC_IP
    export XDG_DATA_HOME="$STATE_DIRECTORY" XDG_CONFIG_HOME="$STATE_DIRECTORY"
    VPS_SUB_TOKEN="$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/token")"
    if [[ ! "$VPS_SUB_TOKEN" =~ ^[0-9a-f]{64}$ ]]; then
      echo "Invalid subscription token" >&2
      exit 1
    fi
    export VPS_SUB_TOKEN
    ${pkgs.coreutils}/bin/install -d -m 0700 "$RUNTIME_DIRECTORY/site"
    ${lib.getExe pkgs.jq} -e -n \
      --slurpfile node "$CREDENTIALS_DIRECTORY/node.json" \
      --arg host "$VPS_PUBLIC_IP" \
      --rawfile token "$CREDENTIALS_DIRECTORY/token" '
      $node[0] as $n
      | ($token | rtrimstr("\n")) as $t
      | if ($n.serverName | type == "string" and test("^[A-Za-z0-9][A-Za-z0-9.-]*[.][A-Za-z]{2,63}$"))
          and ($n.publicKey | test("^[A-Za-z0-9_-]{43}$"))
          and ($n.uuid | test("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$"))
          and ($n.shortId | test("^[0-9a-fA-F]{16}$")) then
          ("https://" + $host + ":${toString port}/" + $t + "/") as $url
          | {
            mode: "rule",
            "mixed-port": 7890,
            "allow-lan": false,
            "geodata-mode": true,
            "geo-auto-update": false,
            "geox-url": {geoip: ($url + "geoip.dat"), geosite: ($url + "geosite.dat")},
            proxies: [{
              name: "VPS-REALITY", type: "vless", server: $host, port: 18443, uuid: $n.uuid,
              network: "tcp", flow: "xtls-rprx-vision", tls: true, servername: $n.serverName,
              "client-fingerprint": "chrome",
              "reality-opts": {"public-key": $n.publicKey, "short-id": $n.shortId}
            }],
            "proxy-groups": [{name: "VPS", type: "select", proxies: ["VPS-REALITY"]}],
            rules: [
              "PROCESS-NAME,easytier-core.exe,DIRECT",
              "PROCESS-NAME,easytier-gui.exe,DIRECT",
              "IP-CIDR," + $host + "/32,DIRECT,no-resolve",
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
  networking.firewall.allowedTCPPorts = [ 80 port ];
  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "vps-sub";
      runtimeInputs = with pkgs; [ curl coreutils ];
      text = ''
        if [[ $EUID != 0 ]]; then
          echo "请使用 sudo vps-sub" >&2
          exit 1
        fi
        ${readIP}
        ip=$(read_ip /etc/vps/public-ip)
        token=$(cat /var/lib/vps-credentials/subscription-token)
        if [[ ! $token =~ ^[0-9a-f]{64}$ ]]; then
          echo "订阅令牌无效。" >&2
          exit 1
        fi
        url="https://$ip:${toString port}/$token/config.yaml"
        if ! status=$(printf 'url = "%s"\n' "$url" \
          | curl -q --noproxy '*' --max-time 5 --fail --silent --show-error \
            --output /dev/null --write-out '%{http_code}' \
            --resolve "$ip:${toString port}:127.0.0.1" --config -) \
          || [[ $status != 200 ]]; then
          echo "订阅尚未就绪，请检查 journalctl -u vps-subscription。" >&2
          exit 1
        fi
        printf '%s\n' "$url"
      '';
    })
  ];

  systemd.services.vps-subscription = {
    description = "HTTPS Mihomo subscription";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    requires = [ "vps-init.service" ];
    after = [ "network-online.target" "vps-init.service" ];
    # Writing the public IP explicitly opts in to ACME.
    unitConfig.ConditionPathExists = "/etc/vps/public-ip";
    serviceConfig = {
      ExecStart = start;
      LoadCredential = lib.mapAttrsToList (name: path: "${name}:${path}") credentials;
      RuntimeDirectory = "vps-subscription";
      RuntimeDirectoryMode = "0700";
      StateDirectory = "vps-subscription";
      StateDirectoryMode = "0700";
      DynamicUser = true;
      NoNewPrivileges = true;
      PrivateDevices = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
      AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
      UMask = "0077";
      MemoryMax = "160M";
      TasksMax = 64;
      Restart = "on-failure";
      RestartSec = "15s";
    };
  };
}
