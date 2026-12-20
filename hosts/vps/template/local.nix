{
  # Optional. Defaults: login nirlvy, host name vps. The flake target stays #vps.
  # vps.username = "opsadmin";
  # networking.hostName = "edge-01";

  # Required. Paste at least the public key matching the installer identity.
  # Never put a private key here.
  vps.authorizedKeys = [
    # "ssh-ed25519 ... windows"
    # "ssh-ed25519 ... wsl"
  ];

  # Required. Select the whole system disk and one network configuration.
  # disko.devices.disk.main.device = "/dev/vda";
  # Use DHCP only if the provider supports it, or adapt the static example.
  # networking.useDHCP = true;
  # networking.interfaces.ens3.ipv4.addresses = [{ address = "192.0.2.10"; prefixLength = 24; }];
  # networking.defaultGateway = { address = "192.0.2.1"; interface = "ens3"; };
  # networking.nameservers = [ "1.1.1.1" "9.9.9.9" ];
  # networking.interfaces.ens3.ipv6.addresses = [{ address = "2001:db8::10"; prefixLength = 64; }];
  # networking.defaultGateway6 = { address = "2001:db8::1"; interface = "ens3"; };

  # Optional overrides for automatic public IPv4 discovery and proxy defaults.
  # vps.publicHost = "vps.example.com";
  # vps.hysteria2 = false;
  # vps.upstreamFile = "/etc/vps/upstream.json";

  # tty1 and ttyS0 log in as vps.username with passwordless sudo by default.
  # vps.consoleAutologin = false; # disable on shared provider consoles
}
