{ pkgs, ... }:
{
  # HTTP-01 validation; the subscription and VLESS modules open their own ports.
  networking.firewall.allowedTCPPorts = [ 80 ];

  systemd.timers.vps-subscription-acme = {
    description = "Check the VPS subscription IP certificate";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "90s";
      OnCalendar = "*-*-* 00,12:00:00";
      RandomizedDelaySec = "5min";
      Persistent = true;
    };
  };

  systemd.services.vps-subscription-acme = {
    description = "Obtain and deploy the VPS subscription IP certificate";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = with pkgs; [ certbot curl ];
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "vps-acme";
      StateDirectoryMode = "0700";
      RuntimeDirectory = "vps-acme";
      UMask = "0077";
    };
    script = ''
      set -euo pipefail
      metadata=http://169.254.169.254/computeMetadata/v1/instance
      get_metadata() {
        curl --noproxy '*' --silent --show-error --connect-timeout 3 --max-time 10 \
          --header 'Metadata-Flavor: Google' "$@"
      }

      status=$(get_metadata --output "$RUNTIME_DIRECTORY/address" --write-out '%{http_code}' \
        "$metadata/attributes/vps-subscription-ip")
      case "$status" in
        200) ;;
        404) echo "Automatic issuance is disabled. Run hosts/vps/configure-gce.sh to enable it."; exit 0 ;;
        *) echo "Could not read subscription metadata: HTTP $status" >&2; exit 1 ;;
      esac

      host=$(<"$RUNTIME_DIRECTORY/address")
      current=$(get_metadata --fail "$metadata/network-interfaces/0/access-configs/0/external-ip")
      if [[ -z "$host" || "$host" != "$current" ]]; then
        echo "Configured subscription IP '$host' differs from external IP '$current'. Check the reserved address and rerun configure-gce.sh." >&2
        exit 1
      fi
      peer=$(get_metadata --fail "$metadata/attributes/vps-reality-peer")

      certbot certonly --non-interactive --agree-tos --register-unsafely-without-email \
        --standalone --required-profile shortlived --keep-until-expiring \
        --cert-name "$host" --ip-address "$host" \
        --config-dir "$STATE_DIRECTORY/config" --work-dir "$STATE_DIRECTORY/work" \
        --logs-dir "$STATE_DIRECTORY/logs"

      live="$STATE_DIRECTORY/config/live/$host"
      /run/current-system/sw/bin/vps-init "$host" "$peer" "$live/fullchain.pem" "$live/privkey.pem"
    '';
  };
}
