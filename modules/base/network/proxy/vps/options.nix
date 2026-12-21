{ lib, ... }:
let
  octet = "([0-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-5])";
in
{
  options.vps = {
    publicHost = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "[a-z0-9][a-z0-9.-]*[.][a-z0-9]+");
      default = null;
      description = "Fixed IPv4 address or lowercase DNS name. Otherwise read /etc/vps/public-ip or discover IPv4.";
    };
    hysteria2 = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Start Hysteria2 on UDP 443 when the subscription certificate is valid.";
    };
    dnsServer = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "${octet}([.]${octet}){3}");
      default = null;
      description = "Optional IPv4 UDP DNS resolver for native REALITY and Hysteria2 traffic. Defaults to public DoH.";
    };
    upstreamFile = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "/(etc|run|var/lib)/.+");
      default = null;
      description = "Runtime path to a sing-box outbound JSON object tagged upstream. Enables the AI selector and DNS over HTTPS through that outbound.";
    };
  };
}
