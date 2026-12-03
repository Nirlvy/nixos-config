{ modulesPath, pkgs, ... }:
{
  imports = [
    (modulesPath + "/virtualisation/google-compute-image.nix")
    ./services.nix
  ];

  networking = {
    hostName = "tokyo-gce";
    nftables.enable = true;
    firewall = {
      enable = true;
      # Google IAP's IPv4 TCP-forwarding range. The VPC must also scope
      # ingress to this range and require IAM authorization for IAP.
      extraInputRules = ''
        ip saddr 35.235.240.0/20 tcp dport 22 accept
      '';
    };
  };

  services.openssh = {
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  time.timeZone = "Etc/UTC";
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  zramSwap = {
    enable = true;
    memoryPercent = 50;
    algorithm = "zstd";
  };
  services.journald.settings.Journal.SystemMaxUse = "128M";
  environment.systemPackages = with pkgs; [
    curl
    htop
    iproute2
  ];

  # First NixOS installation of this host, not the Debian compatibility version.
  system.stateVersion = "26.05";
}
