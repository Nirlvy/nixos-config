{ lib, pkgs, self, ... }:
let
  vpsInit = pkgs.writeShellApplication {
    name = "vps-init";
    runtimeInputs = with pkgs; [ curl openssl systemd ];
    text = ''
      exec ${pkgs.python3.withPackages (ps: [ ps.cryptography ])}/bin/python3 ${./init-proxy.py} "$@"
    '';
  };
in
{
  imports = [
    ./subscription-acme.nix

    ../../modules/base/memory.nix
    ../../modules/base/network/proxy/vless-server.nix
    ../../modules/base/network/proxy/vps-subscription.nix
    ../../modules/base/network/easytier-discovery.nix
  ];

  # The image layer supplies GCE boot, disk and recovery settings; the
  # running host uses the same vps configuration extended by its local flake.
  image.modules.google-compute = { pkgs, ... }: {
    imports = [ ./gce.nix ];
    virtualisation.googleComputeImage.contents = [
      {
        source = self.outPath;
        target = "/etc/nixos/repo";
        mode = "u+rwX,go+rX,go-w";
      }
      {
        source = pkgs.writeText "vps-local-flake.nix" ''
          {
            inputs.base.url = "path:./repo";
            outputs = { base, ... }: {
              nixosConfigurations.vps = base.nixosConfigurations.vps.extendModules {
                modules = [ (base.outPath + "/hosts/vps/gce.nix") ];
              };
            };
          }
        '';
        target = "/etc/nixos/flake.nix";
        mode = "0644";
      }
    ];
  };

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
    firewall.enable = true;
  };

  users.users.vps = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
  };
  security.sudo.extraRules = [{
    users = [ "vps" ];
    commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
  }];

  services.openssh = {
    authorizedKeysFiles = [ "/etc/vps/authorized_keys/%u" ];
    enable = true;
    openFirewall = true;
    settings = {
      AuthenticationMethods = "publickey";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  services.fail2ban = {
    enable = true;
    jails.sshd.settings = {
      enabled = true;
      findtime = "10m";
      maxretry = 5;
      bantime = "1h";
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
    vpsInit
    (writeShellApplication {
      name = "vps-sub";
      text = ''
        exec ${lib.getExe vpsInit} url
      '';
    })
    (writeShellApplication {
      name = "vps-ssh-key";
      runtimeInputs = [ openssh coreutils ];
      text = ''
        if [[ $EUID != 0 ]]; then
          echo "Run as root; supply the administrator's PUBLIC key(s) on stdin." >&2
          exit 1
        fi
        umask 077
        key=$(mktemp)
        trap 'rm -f "$key"' EXIT
        cat > "$key"
        ssh-keygen -lf "$key" >/dev/null
        install -d -m 0755 /etc/vps/authorized_keys
        install -m 0644 "$key" /etc/vps/authorized_keys/vps.new
        mv -f /etc/vps/authorized_keys/vps.new /etc/vps/authorized_keys/vps
      '';
    })
  ];

  systemd.services.vps-init = {
    description = "Initialize the VPS proxy independently of HTTPS";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${lib.getExe vpsInit} prepare";
      UMask = "0077";
    };
  };

  # First NixOS installation of this host, not the Debian compatibility version.
  system.stateVersion = "26.05";
}
