{ config, lib, ... }:
let
  ports = { subscription = 8443; proxy = 443; };
  guarded = "${toString ports.subscription}, ${toString ports.proxy}";
in
{
  imports = [
    ./options.nix
    ./init.nix
    ./address.nix
    ./server.nix
    ./subscription.nix
  ];

  # Keep the listener, subscription and firewall ports in sync.
  _module.args.vpsPorts = ports;

  systemd.services = lib.genAttrs (
    [ "sing-box" "vps-subscription" ] ++ lib.optional config.vps.hysteria2 "vps-hysteria2@"
  ) (import ../../vps-service.nix lib);

  # Limit bursts of new proxy/subscription connections per source before
  # the normal firewall accepts them. Leave established sessions alone.
  networking.nftables.tables.vps-ingress = {
    family = "inet";
    content = ''
      chain guard {
        type filter hook input priority -10; policy accept;
        tcp dport { ${guarded} } tcp flags & (syn | ack) == syn meter syn4 size 16384 { ip saddr timeout 30s limit rate over 60/second burst 120 packets } counter drop
        tcp dport { ${guarded} } tcp flags & (syn | ack) == syn meter syn6 size 16384 { ip6 saddr timeout 30s limit rate over 60/second burst 120 packets } counter drop
      }
    '';
  };
}
