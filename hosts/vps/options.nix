{ lib, ... }:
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
    upstreamFile = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "/(etc|run|var/lib)/.+");
      default = null;
      description = "Absolute runtime path to one sing-box outbound JSON object tagged upstream.";
    };
  };
}
