{ config, lib, pkgs, ... }:
{
  # Publish only a validated change. A failed lookup leaves Caddy running.
  config = lib.mkIf (config.vps.publicHost == null) {
    systemd.timers.vps-address = {
      wantedBy = [ "timers.target" ];
      timerConfig = { OnBootSec = "5s"; OnUnitActiveSec = "15min"; };
    };
    systemd.services.vps-address = {
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      path = with pkgs; [ coreutils curl jq ];
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
        PrivateDevices = true;
        ProtectHome = true;
        NoNewPrivileges = true;
        RuntimeDirectory = "vps-address";
        RuntimeDirectoryPreserve = "yes";
        ExecCondition = pkgs.writeShellScript "vps-address" ''
          set -euo pipefail
          cd "$RUNTIME_DIRECTORY"
          if [[ -e /etc/vps/public-ip ]]; then
            ip=$(cat /etc/vps/public-ip)
          else
            get_ip() { curl -q -4fsS --max-time 8 --max-filesize 64 "$1"; }
            ip=$(get_ip https://api.ipify.org)
            [[ $ip == "$(get_ip https://checkip.amazonaws.com)" ]] || exit 1
          fi
          printf '%s' "$ip" | jq -eRs '
            split(".") | length == 4 and all(.[]; test("\\A(0|[1-9][0-9]{0,2})\\z") and tonumber <= 255)
          ' >/dev/null || { echo "Invalid public IPv4" >&2; exit 1; }
          [[ ! -f host || $ip != "$(cat host)" ]] || exit 1
          printf '%s\n' "$ip" > new
          mv -T new host
        '';
        ExecStart = "+${pkgs.systemd}/bin/systemctl --no-block restart vps-subscription.service";
      };
    };
  };
}
