#!/usr/bin/env bash
set -euo pipefail
repo=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ssh-keygen -q -t ed25519 -N "" -f "$work/id"
mkdir "$work/host"
cd "$work/host"
nix flake init -t "$repo#vps"
for file in flake.nix local.nix install.sh; do test -s "$file"; done
bash -n install.sh
sed -i "s|github:Nirlvy/nixos-config/main|path:$repo|" flake.nix
nix flake lock
test -s flake.lock

# Exercise defaults on BIOS and the commented local.nix overrides on UEFI.
efi=${1:?pass true for UEFI or false for BIOS}
username=nirlvy
hostname=vps
if [[ $efi == true ]]; then
  username=opsadmin
  hostname=edge-01
  sed -i -e 's/# vps.username =/vps.username =/' \
         -e 's/# networking.hostName =/networking.hostName =/' local.nix
fi

# Fill in the generated template using an ephemeral VM key.
sed -e 's|# disko.devices.disk.main.device|disko.devices.disk.main.device|' \
    -e 's|# networking.useDHCP|networking.useDHCP|' \
    -e "s|# \"ssh-ed25519 ... wsl\"|\"$(cat "$work/id.pub")\"|" local.nix > machine.nix
cat > local.nix <<NIX
{
  imports = [ ./machine.nix ];
  disko.tests.efi = $efi;
  disko.tests.extraChecks = ''
    machine.wait_for_unit("sshd.service")
    machine.wait_until_succeeds("vnstat -i \$(ls /sys/class/net | grep -vx lo | head -1)", timeout=60)
    machine.wait_for_unit("vnstat.service")
    machine.succeed("test -x /run/current-system/sw/bin/vps-deploy")
    machine.succeed("grep -F '$(cut -d ' ' -f 2 "$work/id.pub")' /etc/ssh/authorized_keys.d/$username")
    machine.succeed("sudo -u $username sudo -n id -u | grep -x 0")
    machine.wait_until_succeeds("ps -t tty1 -o user= | grep -w $username", timeout=60)
    # NixOS test instrumentation reserves ttyS0 and explicitly masks its getty.
    machine.succeed("systemctl show serial-getty@ttyS0.service -p LoadState | grep -Fx LoadState=masked")
    machine.fail("systemctl show getty@tty2.service -p ExecStart | grep -F -- '--autologin'")
    machine.succeed("grep -x bbr /proc/sys/net/ipv4/tcp_congestion_control")
    machine.succeed("grep -x fq /proc/sys/net/core/default_qdisc")
  '';
}
NIX
# Check the rendered user, the opt-out and SSH independently of getty.
nix eval --json .#nixosConfigurations.vps --apply '
  system:
  let
    inherit (system) config;
    admin = builtins.getAttr config.vps.username config.users.users;
    off = (system.extendModules { modules = [ { vps.consoleAutologin = false; } ]; }).config;
    ssh = config.services.openssh.settings;
  in
  assert config.vps.username == "'"$username"'" && config.networking.hostName == "'"$hostname"'";
  assert admin.isNormalUser && admin.openssh.authorizedKeys.keys == config.vps.authorizedKeys;
  assert !(config.users.users ? vps);
  assert config.vps.consoleAutologin && config.services.getty.autologinUser == null;
  assert config.systemd.services."serial-getty@ttyS0".enable;
  assert builtins.elem "dev-ttyS0.device" config.systemd.services."serial-getty@ttyS0".wantedBy;
  assert !(off.systemd.services ? "getty@tty1") && !(off.systemd.services ? "serial-getty@ttyS0");
  assert ssh.AuthenticationMethods == "publickey" && ssh.PermitRootLogin == "no";
  assert !ssh.PasswordAuthentication && !ssh.KbdInteractiveAuthentication;
  true'
# Inspect the production unit before the VM test driver reserves its serial port.
serial=$(nix build --no-link --print-out-paths \
  '.#nixosConfigurations.vps.config.systemd.units."serial-getty@ttyS0.service".unit')
grep -F -- "--autologin $username " "$serial/serial-getty@ttyS0.service"
nix build --no-link --no-write-lock-file -L .#nixosConfigurations.vps.config.system.build.installTest
