{ config, lib, ... }:
let
  cfg = config.vps.qqBot;
  upstream = config.vps.upstreamFile;
in
{
  imports = [
    ../../modules/services/qq-bot
    (lib.mkAliasOptionModule [ "vps" "qqBot" "enable" ] [ "services" "qqBot" "enable" ])
  ];

  options.vps.qqBot.useUpstream = lib.mkOption {
    type = lib.types.bool;
    default = upstream != null;
    description = "Use vps.upstreamFile for the private AstrBot model proxy.";
  };

  config = lib.mkIf (cfg.enable && cfg.useUpstream) {
    assertions = [{
      assertion = upstream != null;
      message = "Set vps.upstreamFile or disable vps.qqBot.useUpstream.";
    }];
    services.qqBot.upstreamFile = upstream;
  };
}
