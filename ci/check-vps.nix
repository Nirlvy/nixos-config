{ flake, system ? builtins.currentSystem }:
let
  inherit (flake.inputs) nixpkgs;
  ec2 = nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      flake.nixosModules.vps
      (nixpkgs + "/nixos/modules/virtualisation/amazon-image.nix")
    ];
  };
  inherit (ec2) config pkgs;
  inherit (config.systemd.services) vps-init vps-vless vps-subscription;

  # Run the actual service scripts in the build sandbox, without starting listeners.
  check = unit: pkgs.writeShellScript "check-vps" (builtins.replaceStrings
    [ "/var/lib/" "/etc/vps/" "exec mihomo " "exec caddy run " ]
    [ "$TMPDIR/" "$TMPDIR/" "exec mihomo -t " "exec caddy adapt " ]
    unit.script);
in
assert config.system.build.toplevel.drvPath != "";
assert config.services.openssh.settings.PermitRootLogin == "no";
pkgs.runCommand "check-vps" {
  nativeBuildInputs = vps-init.path ++ vps-vless.path ++ vps-subscription.path;
} ''
  umask 077
  cd "$TMPDIR"
  export RUNTIME_DIRECTORY="$TMPDIR/identity" STATE_DIRECTORY="$TMPDIR/state"
  mkdir "$RUNTIME_DIRECTORY" "$STATE_DIRECTORY" server subscription
  ${check vps-init}
  cp "$RUNTIME_DIRECTORY/node.json" original.json
  mv vps-credentials/subscription-token token
  ${check vps-init}
  cmp original.json "$RUNTIME_DIRECTORY/node.json"

  export CREDENTIALS_DIRECTORY="$RUNTIME_DIRECTORY"
  RUNTIME_DIRECTORY="$TMPDIR/server" ${check vps-vless}
  mkdir client
  cp original.json client/node.json
  cp token client/token
  echo 203.0.113.10 > client/public-ip
  CREDENTIALS_DIRECTORY="$TMPDIR/client" RUNTIME_DIRECTORY="$TMPDIR/subscription" \
    ${check vps-subscription} >/dev/null
  jq -e --slurpfile server server/config.json '
    .proxies[0].uuid == $server[0].listeners[0].users[0].uuid and
    .proxies[0].server == "203.0.113.10" and
    .rules[-2:] == ["NETWORK,UDP,REJECT", "MATCH,VPS"]
  ' subscription/site/config.yaml
  mihomo -t -d "$TMPDIR/subscription/site" -f "$TMPDIR/subscription/site/config.yaml"
  touch "$out"
''
