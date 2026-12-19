{
  # Uncomment and adapt to the target. Never put a private key here.
  # disko.devices.disk.main.device = "/dev/vda";
  # networking.useDHCP = true; # or specify static networking below
  # networking.interfaces.ens3.ipv4.addresses = [{ address = "192.0.2.10"; prefixLength = 24; }];
  # networking.defaultGateway = { address = "192.0.2.1"; interface = "ens3"; };
  # networking.nameservers = [ "1.1.1.1" "9.9.9.9" ];
  users.users.vps.openssh.authorizedKeys.keys = [
    # "ssh-ed25519 ..."
  ];
}
