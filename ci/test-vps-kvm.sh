#!/usr/bin/env bash
set -euo pipefail
repo=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ssh-keygen -q -t ed25519 -N "" -f "$work/id"
mkdir "$work/host"
cd "$work/host"
nix flake init -t "$repo#vps"
sed -i "s|github:Nirlvy/nixos-config/main|path:$repo|" flake.nix
nix flake lock

# Always use an ephemeral VM key, never a real operator key.
cat > local.nix <<NIX
{
  disko.devices.disk.main.device = "/dev/vda";
  networking.useDHCP = true;
  users.users.vps.openssh.authorizedKeys.keys = [ "$(cat "$work/id.pub")" ];
  disko.tests.efi = ${1:?pass true for UEFI or false for BIOS};
  disko.tests.extraChecks = ''
    machine.wait_for_unit("sshd.service")
    machine.wait_until_succeeds("vnstat -i \$(ls /sys/class/net | grep -vx lo | head -1)", timeout=60)
    machine.wait_for_unit("vnstat.service")
    machine.succeed("test -x /run/current-system/sw/bin/vps-deploy")
    machine.succeed("test -s /etc/ssh/authorized_keys.d/vps")
    machine.succeed("grep -x bbr /proc/sys/net/ipv4/tcp_congestion_control")
    machine.succeed("grep -x fq /proc/sys/net/core/default_qdisc")
  '';
}
NIX
nix build --no-link --no-write-lock-file -L .#nixosConfigurations.vps.config.system.build.installTest
