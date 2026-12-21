{ config, lib, pkgs, vpsPorts, ... }:
let
  cfg = config.vps;
  upstream = cfg.upstreamFile != null;
  port = toString vpsPorts.subscription;
  readHost = ''
    VPS_HOST=${if cfg.publicHost == null then ''$(cat "$CREDENTIALS_DIRECTORY/host")'' else lib.escapeShellArg cfg.publicHost}
    [[ $VPS_HOST =~ ^[a-z0-9][a-z0-9.-]*[.][a-z0-9]+$ ]] || exit 1
  '';
  reality = {
    name = "VPS-REALITY";
    type = "vless";
    port = vpsPorts.proxy;
    network = "tcp";
    flow = "xtls-rprx-vision";
    tls = true;
    client-fingerprint = "chrome";
  };
  proxies = [ reality ] ++ lib.optional upstream (reality // { name = "VPS-REALITY-ISP"; })
    ++ lib.optional cfg.hysteria2 {
      name = "VPS-HY2";
      type = "hysteria2";
      port = vpsPorts.proxy;
      skip-cert-verify = false;
    };
  nodes = map (p: p.name) proxies;
  native = [ "VPS-REALITY" ] ++ lib.optional cfg.hysteria2 "VPS-HY2";
  # Clients may reuse a GeoSite database without these categories. Expand the
  # pinned lists at build time, preserving exact, suffix and regex matching.
  aiRules = pkgs.runCommand "vps-ai-rules.jsonl" {
    nativeBuildInputs = [ pkgs.yq-go pkgs.jq ];
  } ''
    set -o pipefail
    yq -o=json '.lists' ${pkgs.v2ray-domain-list-community}/share/v2ray/geosite.dat_plain.yml |
      jq -ec '
        INDEX(.[]; .name) as $lists
        | ("openai", "anthropic", "google-gemini", "github-copilot") as $name
        | ($lists[$name].rules | select(length > 0) // error("Missing GeoSite list: " + $name))[]
        | split(":@")[0]
        | (index(":") // error("Invalid GeoSite rule")) as $sep
        | ({domain:"DOMAIN-SUFFIX", full:"DOMAIN", regexp:"DOMAIN-REGEX", keyword:"DOMAIN-KEYWORD"}
            [.[:$sep]] // error("Unknown GeoSite rule type")) as $type
        | .[$sep+1:] as $value
        | if $value == "" or ($value | contains(",")) then error("Invalid Mihomo domain rule")
          else $type + "," + $value + ",AI" end
      ' > "$out"
  '';
  template = (pkgs.formats.json { }).generate "vps-subscription.json" {
    mode = "rule";
    mixed-port = 7890;
    allow-lan = false;
    geodata-mode = true;
    geo-auto-update = false;
    inherit proxies;
    proxy-groups = [
      {
        name = "VPS";
        type = "select";
        proxies = [ "VPS-AUTO" ] ++ nodes ++ [ "DIRECT" ];
      }
      {
        name = "VPS-AUTO";
        type = "url-test";
        proxies = native;
        url = "https://www.gstatic.com/generate_204";
        interval = 300;
        timeout = 5000;
        tolerance = 50;
        lazy = true;
      }
    ] ++ lib.optional upstream {
      name = "AI";
      type = "select";
      proxies = [ "VPS-REALITY-ISP" "VPS" ] ++ native;
    };
    rules = [
      "PROCESS-NAME,easytier-core.exe,DIRECT"
      "PROCESS-NAME,easytier-gui.exe,DIRECT"
      "PROCESS-NAME-WILDCARD,easytier*.exe,DIRECT"
      "PROCESS-NAME,easytier-core,DIRECT"
      "IP-CIDR,${(import ../../easytier/network.nix).subnet},DIRECT,no-resolve"
      "GEOSITE,private,DIRECT"
      "GEOSITE,cn,DIRECT"
      "GEOIP,private,DIRECT,no-resolve"
      "GEOIP,cn,DIRECT,no-resolve"
      # Hysteria2 is a UDP transport. The destination policy remains TCP-only.
      "NETWORK,UDP,REJECT"
    ];
  };
  caddyfile = pkgs.writeText "vps-subscription.Caddyfile" ''
    {
      admin off
      persist_config off
      auto_https disable_redirects
      default_sni {$VPS_HOST}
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
    https://{$VPS_HOST}:${port} {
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
        ${lib.optionalString cfg.hysteria2 ''
          @hy2 {
            path /{$VPS_SUB_TOKEN}/config.yaml
            file {
              root /run/vps-hysteria2
              try_files /ready-{$VPS_HOST}
            }
          }
          rewrite @hy2 /hy2.yaml
        ''}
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
    unitConfig.ConditionPathExists = lib.mkIf (cfg.publicHost == null) "/run/vps-address/host";
    path = with pkgs; [ coreutils jq caddy ];
    serviceConfig = {
      LoadCredential = [
        "node.json:/run/vps-init/node.json"
        "token:/var/lib/vps-credentials/subscription-token"
      ] ++ lib.optional (cfg.publicHost == null) "host:/run/vps-address/host"
        ++ lib.optional upstream "external:/var/lib/vps-credentials/upstream-uuid"
        ++ lib.optional cfg.hysteria2 "hy2:/var/lib/vps-credentials/hysteria2-password";
      RuntimeDirectory = "vps-subscription";
      RuntimeDirectoryMode = "0700";
      CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
      AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
      MemoryMax = "160M";
      TasksMax = 64;
      RestartSec = "15s";
      # Arm the watch for this address only. Certificate failures leave Caddy running.
      ExecStartPost = lib.mkIf cfg.hysteria2 ("-+" + pkgs.writeShellScript "vps-watch-cert" ''
        set -eu
        ${readHost}
        exec ${pkgs.systemd}/bin/systemctl --no-block start "vps-certificate@$VPS_HOST.path"
      '');
    };
    script = ''
      set -euo pipefail
      # Validate before expanding either value in the Caddyfile.
      ${readHost}
      VPS_SUB_TOKEN=$(jq -erRs 'rtrimstr("\n") | select(test("\\A[0-9a-f]{64}\\z"))' \
        "$CREDENTIALS_DIRECTORY/token") || { echo "Invalid subscription token" >&2; exit 1; }
      export VPS_HOST VPS_SUB_TOKEN
      export XDG_DATA_HOME="$STATE_DIRECTORY" XDG_CONFIG_HOME="$STATE_DIRECTORY"
      site="$RUNTIME_DIRECTORY/site"
      install -d -m 0700 "$site"
      url="https://$VPS_HOST:${port}/$VPS_SUB_TOKEN/"
      cd "$CREDENTIALS_DIRECTORY"
      url="$url" jq -e --slurpfile node node.json \
        --slurpfile ai ${if upstream then aiRules else "/dev/null"} \
        --rawfile external ${if upstream then "external" else "/dev/null"} \
        --rawfile hy2 ${if cfg.hysteria2 then "hy2" else "/dev/null"} '
        $node[0] as $n | env.VPS_HOST as $host
        | ."geox-url" = {geoip: (env.url + "geoip.dat"), geosite: (env.url + "geosite.dat")}
        | .proxies[] |= (.server = $host |
            if .type == "hysteria2" then
              .password = ($hy2 | rtrimstr("\n")) | .sni = $host
            else
              .uuid = (if .name == "VPS-REALITY-ISP" then ($external | rtrimstr("\n")) else $n.uuid end)
              | .servername = $n.serverName
              | ."reality-opts" = {"public-key": $n.publicKey, "short-id": $n.shortId}
            end)
        | .rules |= [(if ($host | test("^[0-9.]+$")) then "IP-CIDR,\($host)/32,DIRECT,no-resolve"
                      else "DOMAIN,\($host),DIRECT" end)] + . + $ai + ["MATCH,VPS"]
      ' ${template} > "$site/config.yaml"
      ${lib.optionalString cfg.hysteria2 ''
        mv "$site/config.yaml" "$site/hy2.yaml"
        jq 'del(.proxies[] | select(.type == "hysteria2")) |
            del(."proxy-groups"[].proxies[] | select(. == "VPS-HY2"))' "$site/hy2.yaml" > "$site/config.yaml"
      ''}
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
           [[ ! $url =~ ^https://([a-z0-9][a-z0-9.-]*[.][a-z0-9]+):${port}/[0-9a-f]{64}/config\.yaml$ ]]; then
          echo "订阅地址不可用，请检查 vps-subscription。" >&2
          exit 1
        fi
        host=''${BASH_REMATCH[1]}
        if ! status=$(printf 'url = "%s"\n' "$url" \
          | curl -q --noproxy '*' --max-time 5 --fail --silent --show-error \
            --output /dev/null --write-out '%{http_code}' \
            --resolve "$host:${port}:127.0.0.1" --config -) || [[ $status != 200 ]]; then
          echo "订阅尚未就绪，请检查 journalctl -u vps-subscription。" >&2
          exit 1
        fi
        printf '%s\n' "$url"
      '';
    })
  ];
}
