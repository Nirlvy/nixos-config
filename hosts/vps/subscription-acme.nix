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
    path = with pkgs; [ certbot systemd ];
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "vps-acme";
      StateDirectoryMode = "0700";
      RuntimeDirectory = "vps-acme";
      UMask = "0077";
    };
    script = ''
      set -euo pipefail
      vps=/run/current-system/sw/bin/vps-init
      systemctl start vps-init.service
      if ! "$vps" acme-enabled; then
        echo "Automatic issuance is disabled; review Let's Encrypt's agreement and enable it as documented."
        exit 0
      fi
      host=$("$vps" host)
      certbot certonly --non-interactive --agree-tos --register-unsafely-without-email \
        --standalone --required-profile shortlived --keep-until-expiring \
        --cert-name "$host" --ip-address "$host" \
        --config-dir "$STATE_DIRECTORY/config" --work-dir "$STATE_DIRECTORY/work" \
        --logs-dir "$STATE_DIRECTORY/logs"

      live="$STATE_DIRECTORY/config/live/$host"
      "$vps" install-cert "$live/fullchain.pem" "$live/privkey.pem"
    '';
  };
}
