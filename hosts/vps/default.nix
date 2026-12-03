{ modulesPath, pkgs, ... }:
{
  imports = [
    (modulesPath + "/virtualisation/google-compute-config.nix")
  ];

  networking = {
    hostName = "vps";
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

  # IAP traffic arrives from Google's proxy ranges, not each user's real IP.
  # Do not add an sshd IP-ban jail in front of this shared management path.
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
  services.journald.settings.Journal.SystemMaxUse = "128M";
  environment.systemPackages = with pkgs; [
    curl
    htop
    iproute2
  ];

  # First NixOS installation of this host, not the Debian compatibility version.
  system.stateVersion = "26.05";
}
