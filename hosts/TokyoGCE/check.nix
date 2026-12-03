let
  host = (builtins.getFlake (toString ../..)).nixosConfigurations.TokyoGCE;
  default = host.config;
  enabled = (host.extendModules {
    modules = [
      {
        tokyoGce.anytls.enable = true;
        tokyoGce.easytierDiscovery.enable = true;
      }
    ];
  }).config;
in
assert default.networking.firewall.enable;
assert default.networking.nftables.enable;
assert !default.services.openssh.openFirewall;
assert default.services.openssh.settings.PermitRootLogin == "no";
assert !default.services.openssh.settings.PasswordAuthentication;
assert !builtins.elem 22 default.networking.firewall.allowedTCPPorts;
assert !builtins.elem 18443 default.networking.firewall.allowedTCPPorts;
assert !builtins.elem 11010 default.networking.firewall.allowedTCPPorts;
assert !builtins.elem 11010 default.networking.firewall.allowedUDPPorts;
assert !builtins.hasAttr "tokyo-anytls" default.systemd.services;
assert !builtins.hasAttr "tokyo-easytier-discovery" default.systemd.services;
assert builtins.elem 18443 enabled.networking.firewall.allowedTCPPorts;
assert builtins.elem 11010 enabled.networking.firewall.allowedTCPPorts;
assert builtins.elem 11010 enabled.networking.firewall.allowedUDPPorts;
assert !builtins.elem 22 enabled.networking.firewall.allowedTCPPorts;
assert !builtins.elem 15888 enabled.networking.firewall.allowedTCPPorts;
assert builtins.elem "169.254.0.0/16" enabled.systemd.services.tokyo-anytls.serviceConfig.IPAddressDeny;
enabled.system.build.toplevel.drvPath
