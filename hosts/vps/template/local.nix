{
  # Optional. Defaults: login nirlvy, host name vps. The flake target stays #vps.
  # vps.username = "opsadmin";
  # networking.hostName = "edge-01";

  # install.sh fills the three marked lines. Replace a marker to set it manually.
  # The installer derives the first public key from its identity. For additional
  # keys, repeat --authorized-key FILE.pub or add entries below. Keep private
  # keys outside this directory. Replace the entire example key before
  # uncommenting it. The preview and system build check each public key.
  vps.authorizedKeys = [
    # @key@
    # "ssh-ed25519 ... windows"
    # "ssh-ed25519 ... wsl"
  ];

  # @disk@
  # @network@

  # Manual examples. Remove the matching marker before uncommenting.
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
  # vps.dnsServer = "192.168.0.53"; # native REALITY and HY2 only; default is DoH
  # After installation, create this root-only file on the VPS (0600, tag "upstream").
  # This enables one AI group with built-in overseas AI rules and separate DNS
  # through the same outbound. No client AI lists or per-service settings needed.
  # Shared logins and Hugging Face downloads keep their ordinary routes.
  # vps.upstreamFile = "/etc/vps/upstream.json";

  # Single-account QQ (AstrBot + NeroNet). Already imported by the VPS module.
  # vps.qqBot.enable = true;
  # vps.qqBot.useUpstream = false; # defaults to true when vps.upstreamFile is set

  # tty1 and ttyS0 log in as vps.username with passwordless sudo by default.
  # vps.consoleAutologin = false; # disable on shared provider consoles
}
