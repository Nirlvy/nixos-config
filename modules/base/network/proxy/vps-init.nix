{ config, lib, pkgs, ... }:
{
  # Publish a single validated identity for both services. Only REALITY receives the private key.
  systemd.services.vps-init = {
    description = "Initialize and validate the VLESS identity";
    path = with pkgs; [ coreutils jq openssl wireguard-tools ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      PrivateNetwork = true;
      PrivateTmp = true;
      ProtectHome = true;
      NoNewPrivileges = true;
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
      for field in uuid serverName shortId; do
        jq -er ".$field" "$RUNTIME_DIRECTORY/node.json" > "$RUNTIME_DIRECTORY/$field"
      done
      # New optional identities also work with pre-migration state.
      ${lib.optionalString (config.vps.upstreamFile != null) ''
        if [[ ! -e "$src/upstream-uuid" ]]; then
          cat /proc/sys/kernel/random/uuid > "$src/upstream-uuid.tmp"
          mv -T "$src/upstream-uuid.tmp" "$src/upstream-uuid"
        fi
        jq -eRs --rawfile native "$RUNTIME_DIRECTORY/uuid" '
          rtrimstr("\n") | test("\\A[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}\\z")
          and . != ($native | ascii_downcase | rtrimstr("\n"))
        ' "$src/upstream-uuid" >/dev/null
      ''}
      ${lib.optionalString config.vps.hysteria2 ''
        if [[ ! -e "$src/hysteria2-password" ]]; then
          openssl rand -hex 32 > "$src/hysteria2-password.tmp"
          mv -T "$src/hysteria2-password.tmp" "$src/hysteria2-password"
        fi
      ''}
      chmod 0700 "$src"
      chmod 0600 "$src"/{vless-node.json,reality-private-key}
      if [[ -f "$src/subscription-token" ]]; then chmod 0600 "$src/subscription-token"; fi
      if [[ "$src" != "$dir" ]]; then mv -T -- "$src" "$dir"; fi
    '';
  };
}
