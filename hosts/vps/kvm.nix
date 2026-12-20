{ config, lib, modulesPath, ... }:
let
  net = config.networking;
  keys = config.users.users.vps.openssh.authorizedKeys.keys;
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disko.nix
    ./kvm-console.nix
  ];

  # Require an explicit choice. A working network in the installer does not
  # imply that DHCP will be available on the installed system.
  networking.useDHCP = lib.mkDefault false;
  assertions = [
    {
      assertion = keys != [ ] && config.services.openssh.enable
        && config.users.users.vps.isNormalUser;
      message = "KVM needs an SSH public key for vps in local.nix before installation.";
    }
    {
      assertion = net.useDHCP || lib.any (i: i.useDHCP == true) (lib.attrValues net.interfaces)
        || (net.defaultGateway != null && net.nameservers != [ ]
          && lib.any (i: i.ipv4.addresses != [ ]) (lib.attrValues net.interfaces));
      message = "Select DHCP or configure the KVM IPv4 address, gateway and DNS in local.nix.";
    }
  ];
}
