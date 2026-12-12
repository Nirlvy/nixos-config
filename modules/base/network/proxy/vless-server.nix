{ pkgs, vpsPorts, ... }:
let
  # Destination checks are enforced by both Mihomo rules and systemd.
  deniedIPv4 = [
    "0.0.0.0/8" "10.0.0.0/8" "100.64.0.0/10" "127.0.0.0/8"
    "169.254.0.0/16" "172.16.0.0/12" "192.0.0.0/24" "192.0.2.0/24"
    "192.168.0.0/16" "198.18.0.0/15" "198.51.100.0/24" "203.0.113.0/24" "224.0.0.0/3"
  ];
  fallback = { bytes-per-sec = 32768; burst-bytes-per-sec = 65536; };
  template = (pkgs.formats.json { }).generate "vps-vless.json" {
    mode = "rule";
    ipv6 = false;
    log-level = "warning";
    dns = {
      enable = true;
      ipv6 = false;
      enhanced-mode = "redir-host";
      default-nameserver = [ "1.1.1.1" ];
      nameserver = [ "https://1.1.1.1/dns-query" ];
    };
    listeners = [{
      name = "personal";
      type = "vless";
      listen = "0.0.0.0";
      port = vpsPorts.vless;
      allow-insecure = false;
      reality-config = {
        limit-fallback-upload = fallback;
        limit-fallback-download = fallback;
      };
    }];
    rules = [ "DOMAIN,metadata.google.internal,REJECT" ]
      ++ map (range: "IP-CIDR,${range},REJECT") deniedIPv4
      ++ [
        "IP-CIDR6,::/0,REJECT"
        "AND,((NETWORK,TCP),(DST-PORT,80)),DIRECT"
        "AND,((NETWORK,TCP),(DST-PORT,443)),DIRECT"
        "MATCH,REJECT"
      ];
  };
in
{
  networking.firewall.allowedTCPPorts = [ vpsPorts.vless ];

  # Publish a single validated identity for both services. Only VLESS receives the key.
  systemd.services.vps-init = {
    description = "Initialize and validate the VLESS identity";
    path = with pkgs; [ coreutils jq openssl wireguard-tools ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      RuntimeDirectory = "vps-init";
      RuntimeDirectoryMode = "0700";
      UMask = "0077";
    };
    script = ''
      set -euo pipefail
      dir=/var/lib/vps-credentials
      # wg reads padded base64 on stdin. REALITY uses unpadded base64url X25519 keys.
      base64url() { tr -- '+/' '-_' | tr -d '='; }
      if [[ -e "$dir" || -L "$dir" ]]; then
        src=$dir
      else
        src=$(mktemp -d /var/lib/.vps-credentials.XXXXXX)
        trap 'rm -rf -- "$src"' EXIT
        wg genkey | base64url > "$src/reality-private-key"
        openssl rand -hex 32 > "$src/subscription-token"
      fi
      key=$(jq -erRs 'rtrimstr("\n") | select(test("\\A[A-Za-z0-9_-]{43}\\z"))' "$src/reality-private-key")
      public=$(printf '%s=\n' "$key" | tr -- '-_' '+/' | wg pubkey | base64url)
      if [[ "$src" != "$dir" ]]; then
        peer=www.microsoft.com
        if [[ -f /etc/vps/reality-peer ]]; then peer=$(cat /etc/vps/reality-peer); fi
        read -r uuid < /proc/sys/kernel/random/uuid
        short=$(openssl rand -hex 8)
        printf '%s\n' "$uuid" "$public" "$short" "$peer" \
          | jq -Rn '[inputs] | {uuid: .[0], publicKey: .[1], shortId: .[2], serverName: .[3]}' \
          > "$src/vless-node.json"
      fi

      jq -es --arg public "$public" '
        if length != 1 then error("Expected one VLESS identity") else .[0] end
        | select(.publicKey == $public
            and (.uuid | test("\\A[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}\\z"))
            and (.shortId | test("\\A[0-9a-fA-F]{16}\\z"))
            and (.serverName | test("\\A[A-Za-z0-9][A-Za-z0-9.-]*[.][A-Za-z]{2,63}\\z")))
        | {uuid, publicKey, shortId, serverName}
      ' "$src/vless-node.json" > "$RUNTIME_DIRECTORY/node.json" || {
        echo "Invalid VLESS identity. Restore the matching node and private key." >&2
        exit 1
      }
      printf '%s\n' "$key" > "$RUNTIME_DIRECTORY/reality-key"
      chmod 0700 "$src"
      chmod 0600 "$src"/{vless-node.json,reality-private-key}
      if [[ -f "$src/subscription-token" ]]; then chmod 0600 "$src/subscription-token"; fi
      if [[ "$src" != "$dir" ]]; then mv -T -- "$src" "$dir"; fi
    '';
  };

  systemd.services.vps-vless = {
    description = "Personal VLESS + REALITY proxy";
    requires = [ "vps-init.service" ];
    after = [ "vps-init.service" ];
    path = with pkgs; [ jq mihomo ];
    serviceConfig = {
      RuntimeDirectory = "vps-vless";
      RuntimeDirectoryMode = "0700";
      LoadCredential = [
        "node.json:/run/vps-init/node.json"
        "reality-key:/run/vps-init/reality-key"
      ];
      IPAddressDeny = deniedIPv4 ++ [ "::/0" ];
      RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" ];
      MemoryMax = "200M";
      TasksMax = 96;
    };
    script = ''
      set -eu
      config="$RUNTIME_DIRECTORY/config.json"
      jq -e --slurpfile node "$CREDENTIALS_DIRECTORY/node.json" \
        --rawfile key "$CREDENTIALS_DIRECTORY/reality-key" '
        $node[0] as $n
        | .listeners[0].users = [{uuid: $n.uuid, flow: "xtls-rprx-vision"}]
        | .listeners[0]."reality-config" += {
            dest: ($n.serverName + ":443"), "server-names": [$n.serverName],
            "private-key": ($key | rtrimstr("\n")), "short-id": [$n.shortId]
          }
      ' ${template} > "$config"
      mihomo -t -d "$STATE_DIRECTORY" -f "$config"
      exec mihomo -d "$STATE_DIRECTORY" -f "$config"
    '';
  };
}
