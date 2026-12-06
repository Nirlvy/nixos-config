{ modulesPath, pkgs, self, ... }:
{
  imports = [
    (modulesPath + "/virtualisation/google-compute-config.nix")
    ./subscription-acme.nix

    ../../modules/base/memory.nix
    ../../modules/base/network/proxy/vless-server.nix
    ../../modules/base/network/proxy/vps-subscription.nix
    ../../modules/base/network/easytier-discovery.nix
  ];

  # Keep the flake editable for subsequent nixos-rebuild runs on the instance.
  image.modules.google-compute.virtualisation.googleComputeImage.contents = [
    {
      source = self.outPath;
      target = "/etc/nixos";
      mode = "u+rwX,go+rX,go-w";
    }
  ];

  networking = {
    hostName = "vps";
    nftables = {
      enable = true;
      # Limit bursts of new proxy/subscription connections per source before
      # the normal firewall accepts them. Leave established sessions alone.
      tables.vps-ingress = {
        family = "inet";
        content = ''
          chain guard {
            type filter hook input priority -10; policy accept;
            tcp dport { 8443, 18443 } tcp flags & (syn | ack) == syn meter syn4 size 16384 { ip saddr timeout 30s limit rate over 60/second burst 120 packets } counter drop
            tcp dport { 8443, 18443 } tcp flags & (syn | ack) == syn meter syn6 size 16384 { ip6 saddr timeout 30s limit rate over 60/second burst 120 packets } counter drop
          }
        '';
      };
    };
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
    (writeShellApplication {
      name = "vps-init";
      runtimeInputs = [ openssl systemd ];
      text = ''
        exec ${python3.withPackages (ps: [ ps.cryptography ])}/bin/python3 ${./init-proxy.py} "$@"
      '';
    })
  ];

  # First NixOS installation of this host, not the Debian compatibility version.
  system.stateVersion = "26.05";
}
