{
  lib,
  pkgs,
  ...
}:
let
  vlessPort = 18443;
  credentials = "/var/lib/vps-credentials";
  nodeFile = "${credentials}/vless-node.json";
  keyFile = "${credentials}/reality-private-key";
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
      | ($privateKey | rtrimstr("\n")) as $key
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

  systemd.services.vps-init = {
    description = "Initialize persistent proxy credentials";
    path = with pkgs; [ coreutils gnused jq mihomo openssl ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      UMask = "0077";
    };
    script = ''
      set -euo pipefail
      dir=${credentials}
      validate() {
        jq -es --rawfile private "$1/reality-private-key" --rawfile token "$1/subscription-token" '
          def matches($pattern): type == "string" and test($pattern);
          length == 1 and (.[0] | (.uuid | matches("\\A[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}\\z"))
          and (.shortId | matches("\\A[0-9a-fA-F]{16}\\z"))
          and (.publicKey | matches("\\A[A-Za-z0-9_-]{43}\\z"))
          and (.serverName | matches("\\A[A-Za-z0-9][A-Za-z0-9.-]*[.][A-Za-z]{2,63}\\z"))
          and ($private | rtrimstr("\n") | matches("\\A[A-Za-z0-9_-]{43}\\z"))
          and ($token | rtrimstr("\n") | matches("\\A[0-9a-f]{64}\\z")))
        ' "$1/vless-node.json" >/dev/null || return 1
        # RFC 8410 PKCS#8 wrapper for the stored raw X25519 private key.
        local public
        public=$(
          { printf '\x30\x2e\x02\x01\x00\x30\x05\x06\x03\x2b\x65\x6e\x04\x22\x04\x20'
            { tr -d '\n' < "$1/reality-private-key"; printf '='; } | tr -- '-_' '+/' | base64 -d
          } | openssl pkey -inform DER -pubout -outform DER | tail -c 32 \
            | base64 -w0 | tr -- '+/' '-_' | tr -d '='
        ) || return 1
        [[ "$public" == "$(jq -r .publicKey "$1/vless-node.json")" ]]
      }
      if [[ -e "$dir" || -L "$dir" ]]; then
        if ! validate "$dir"; then
          echo "Incomplete or invalid proxy credentials; restore a complete backup." >&2
          exit 1
        fi
        chmod 0700 "$dir"
        chmod 0600 "$dir"/{vless-node.json,reality-private-key,subscription-token}
        exit 0
      fi

      tmp=$(mktemp -d /var/lib/.vps-credentials.XXXXXX)
      trap 'rm -rf -- "$tmp"' EXIT
      keys=$(mihomo generate reality-keypair)
      printf '%s\n' "$keys" | sed -n 's/^PrivateKey: //p' > "$tmp/reality-private-key"
      public=$(printf '%s\n' "$keys" | sed -n 's/^PublicKey: //p')
      peer=www.microsoft.com
      if [[ -f /etc/vps/reality-peer ]]; then
        peer=$(cat /etc/vps/reality-peer)
      fi
      printf '%s\n' "$(mihomo generate uuid)" "$public" "$(openssl rand -hex 8)" "$peer" \
        | jq -Rn '[inputs] | {uuid: .[0], publicKey: .[1], shortId: .[2], serverName: .[3]}' \
        > "$tmp/vless-node.json"
      openssl rand -hex 32 > "$tmp/subscription-token"
      validate "$tmp"
      mv -T -- "$tmp" "$dir"
    '';
  };

  systemd.services.vps-vless = networkUnit // {
    description = "Personal VLESS + REALITY proxy";
    requires = [ "vps-init.service" ];
    after = networkUnit.after ++ [ "vps-init.service" ];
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
