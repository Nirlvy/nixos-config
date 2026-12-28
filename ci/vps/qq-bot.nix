{ flake, system, native }:
let
  inherit (flake.inputs.nixpkgs) lib;
  vps = settings: (native.extendModules { modules = [ { vps = settings; } ]; }).config;
  upstreamFile = "/etc/vps/test-upstream.json";
  off = vps { inherit upstreamFile; };
  direct = vps { qqBot.enable = true; };
  proxy = vps { inherit upstreamFile; qqBot.enable = true; };
  optOut = vps { inherit upstreamFile; qqBot = { enable = true; useUpstream = false; }; };
  standalone = (lib.nixosSystem {
    inherit system;
    modules = [ flake.nixosModules.qq-bot { services.qqBot.enable = true; } ];
  }).config;
  containers = c: c.virtualisation.oci-containers.containers;
  names = c: builtins.attrNames (containers c);
  firewall = c: { inherit (c.networking.firewall) allowedTCPPorts allowedUDPPorts; };
in
assert names off == [ ] && !(off.users.users ? astrbot) && !(off.users.users ? neronet);
assert !(standalone ? vps) && !(standalone.systemd.services ? sing-box);
assert lib.all (c: names c == [ "astrbot" "neronet" ]
  && !((containers c).astrbot.environment ? QQ_MODEL_PROXY)) [ standalone direct optOut ];
assert names proxy == [ "astrbot" "neronet" "qq-model-proxy" ];
assert proxy.services.qqBot.upstreamFile == upstreamFile;
assert (containers proxy).astrbot.environment ? QQ_MODEL_PROXY;
assert (containers proxy).qq-model-proxy.ports == [ ];
assert (containers proxy).astrbot.ports == [ "127.0.0.1:6185:6185/tcp" "127.0.0.1:6199:6199/tcp" ];
assert (containers proxy).neronet.ports == [ "127.0.0.1:5099:5099/tcp" ];
assert firewall proxy == firewall off && firewall direct == firewall native.config;
assert proxy.systemd.services.podman-neronet.unitConfig.ConditionPathExists == "/var/lib/qq-bot/prepared";
assert proxy.systemd.services.podman-astrbot.unitConfig.ConditionPathExists == "/var/lib/astrbot/cmd_config.json";
true
