{ pkgs, vpsPorts, ... }:
let
  port = toString vpsPorts.subscription;
  template = (pkgs.formats.json { }).generate "vps-subscription.json" {
    mode = "rule";
    mixed-port = 7890;
    allow-lan = false;
    geodata-mode = true;
    geo-auto-update = false;
    proxies = [{
      name = "VPS-REALITY";
      type = "vless";
      port = vpsPorts.vless;
      network = "tcp";
      flow = "xtls-rprx-vision";
      tls = true;
      client-fingerprint = "chrome";
    }];
    proxy-groups = [{ name = "VPS"; type = "select"; proxies = [ "VPS-REALITY" ]; }];
    rules = [
      "PROCESS-NAME,easytier-core.exe,DIRECT"
      "PROCESS-NAME,easytier-gui.exe,DIRECT"
      "GEOSITE,private,DIRECT"
      "GEOSITE,cn,DIRECT"
      "GEOIP,private,DIRECT,no-resolve"
      "GEOIP,cn,DIRECT,no-resolve"
      # The server only allows TCP. Never fall through to DIRECT for other UDP.
      "NETWORK,UDP,REJECT"
      "MATCH,VPS"
    ];
  };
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
    https://{$VPS_PUBLIC_IP}:${port} {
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
in
{
  networking.firewall.allowedTCPPorts = [ 80 vpsPorts.subscription ];
  systemd.services.vps-subscription = {
    description = "HTTPS Mihomo subscription";
    requires = [ "vps-init.service" ];
    after = [ "vps-init.service" ];
    unitConfig.ConditionPathExists = "/etc/vps/public-ip";
    path = with pkgs; [ coreutils jq caddy ];
    serviceConfig = {
      LoadCredential = [
        "node.json:/run/vps-init/node.json"
        "token:/var/lib/vps-credentials/subscription-token"
        "public-ip:/etc/vps/public-ip"
      ];
      RuntimeDirectory = "vps-subscription";
      RuntimeDirectoryMode = "0700";
      CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
      AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
      MemoryMax = "160M";
      TasksMax = 64;
      RestartSec = "15s";
    };
    script = ''
      set -euo pipefail
      # Validate before expanding either value in the Caddyfile.
      VPS_PUBLIC_IP=$(jq -erRs '
        rtrimstr("\n") | select(split(".") | length == 4 and
          all(.[]; test("\\A(0|[1-9][0-9]{0,2})\\z") and (tonumber <= 255)))
      ' "$CREDENTIALS_DIRECTORY/public-ip") || { echo "Invalid IPv4 address" >&2; exit 1; }
      VPS_SUB_TOKEN=$(jq -erRs 'rtrimstr("\n") | select(test("\\A[0-9a-f]{64}\\z"))' \
        "$CREDENTIALS_DIRECTORY/token") || { echo "Invalid subscription token" >&2; exit 1; }
      export VPS_PUBLIC_IP VPS_SUB_TOKEN
      export XDG_DATA_HOME="$STATE_DIRECTORY" XDG_CONFIG_HOME="$STATE_DIRECTORY"
      site="$RUNTIME_DIRECTORY/site"
      install -d -m 0700 "$site"
      url="https://$VPS_PUBLIC_IP:${port}/$VPS_SUB_TOKEN/"
      url="$url" jq -e --slurpfile node "$CREDENTIALS_DIRECTORY/node.json" '
        $node[0] as $n | env.VPS_PUBLIC_IP as $host
        | ."geox-url" = {geoip: (env.url + "geoip.dat"), geosite: (env.url + "geosite.dat")}
        | .proxies[0] += {
            server: $host, uuid: $n.uuid, servername: $n.serverName,
            "reality-opts": {"public-key": $n.publicKey, "short-id": $n.shortId}
          }
        | .rules |= ["IP-CIDR,\($host)/32,DIRECT,no-resolve"] + .
      ' ${template} > "$site/config.yaml"
      ln -sfn ${pkgs.v2ray-geoip}/share/v2ray/geoip-only-cn-private.dat "$site/geoip.dat"
      ln -sfn ${pkgs.v2ray-domain-list-community}/share/v2ray/geosite.dat "$site/geosite.dat"
      printf '%sconfig.yaml\n' "$url" > "$RUNTIME_DIRECTORY/url"
      exec caddy run --adapter caddyfile --config ${caddyfile}
    '';
  };

  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "vps-sub";
      runtimeInputs = [ pkgs.curl ];
      text = ''
        if [[ $EUID != 0 ]]; then echo "请使用 sudo vps-sub" >&2; exit 1; fi
        # The service owns this file. Only pass a constrained URL to curl as root.
        if ! read -r url < /run/vps-subscription/url ||
           [[ ! $url =~ ^https://([0-9.]+):${port}/[0-9a-f]{64}/config\.yaml$ ]]; then
          echo "订阅地址不可用，请检查 vps-subscription。" >&2
          exit 1
        fi
        ip=''${BASH_REMATCH[1]}
        if ! status=$(printf 'url = "%s"\n' "$url" \
          | curl -q --noproxy '*' --max-time 5 --fail --silent --show-error \
            --output /dev/null --write-out '%{http_code}' \
            --resolve "$ip:${port}:127.0.0.1" --config -) || [[ $status != 200 ]]; then
          echo "订阅尚未就绪，请检查 journalctl -u vps-subscription。" >&2
          exit 1
        fi
        printf '%s\n' "$url"
      '';
    })
  ];
}
