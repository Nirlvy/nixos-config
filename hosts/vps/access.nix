{ config, lib, pkgs, ... }:
let
  cfg = config.vps;
  admin = config.users.users.${cfg.username};
  keys = lib.filter (key: builtins.match "[[:space:]]*(#.*)?" key == null) cfg.authorizedKeys;
  # ssh-keygen succeeds on a mixed file if just one key is readable.
  checkKeys = pkgs.runCommand "check-vps-authorized-keys" {
    passAsFile = [ "entries" ];
    entries = lib.concatLines keys;
  } ''
    index=0
    while IFS= read -r key; do
      index=$((index + 1))
      if ! ${lib.getExe' pkgs.openssh "ssh-keygen"} -lf - <<< "$key" >/dev/null 2>&1; then
        echo "Invalid OpenSSH public key in vps.authorizedKeys (entry $index)." >&2
        exit 1
      fi
    done < "$entriesPath"
    touch "$out"
  '';
in
{
  options.vps = {
    username = lib.mkOption {
      type = lib.types.addCheck (lib.types.strMatching "[a-z_][a-z0-9_-]{0,31}")
        (name: !builtins.elem name [ "root" "nobody" ]);
      default = "nirlvy";
      description = "Unprivileged login account with passwordless sudo access.";
    };

    authorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.singleLineStr;
      default = [ ];
      description = "OpenSSH public keys for the VPS administrator, one per entry.";
    };
  };

  config = {
    users.users.${cfg.username} = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
      openssh.authorizedKeys.keys = cfg.authorizedKeys;
    };
    security.sudo.extraRules = [{
      users = [ cfg.username ];
      commands = [{ command = "ALL"; options = [ "NOPASSWD" ]; }];
    }];

    assertions = [{
      assertion = config.services.openssh.enable && admin.isNormalUser
        && keys != [ ]
        && lib.all (key: builtins.elem key admin.openssh.authorizedKeys.keys) cfg.authorizedKeys;
      message = ''
        Enable SSH and set vps.authorizedKeys in local.nix.
        To keep the old vps account, also set vps.username = "vps".
      '';
    }];

    # Run the same check before saving an installation preview and on every rebuild.
    system.build.vpsAuthorizedKeysCheck = checkKeys;
    system.checks = [ checkKeys ];

    services.openssh = {
      enable = true;
      openFirewall = true;
      settings = {
        AuthenticationMethods = "publickey";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        # Override platform defaults while allowing a local mkForce.
        PermitRootLogin = lib.mkOverride 90 "no";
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
  };
}
