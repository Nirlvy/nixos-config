#!/usr/bin/env bash
# Run from the standalone deployment directory on the administrator's machine.
set -euo pipefail
die() { echo "$*" >&2; exit 1; }
[[ $# == 2 && $1 =~ ^root@[a-zA-Z0-9._-]+$ ]] || die "Usage: bash install.sh root@HOST SSH_PRIVATE_KEY"
target=$1
identity=$2
installer=github:nix-community/nixos-anywhere/d4613c2d04de3d3e0208f8dc1fcbdd0b655b3d4a

# Evaluate and install the same snapshot. Never copy the whole working directory.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
dir=$stage/etc/nixos
mkdir -p "$dir"
cp flake.nix local.nix "$dir/"
if [[ -f flake.lock ]]; then cp flake.lock "$dir/"; fi
nix flake lock "$dir"
cp "$dir/flake.lock" .
cfg=$(nix eval --json "$dir#nixosConfigurations.vps.config" --apply 'c: {
  disks = builtins.attrNames c.disko.devices.disk;
  disk = c.disko.devices.disk.main.device;
  username = c.vps.username;
  hostName = c.networking.hostName;
  keys = c.vps.authorizedKeys;
  dhcp = c.networking.useDHCP;
  gateway = c.networking.defaultGateway;
  addresses = builtins.mapAttrs (_: i: i.ipv4.addresses) c.networking.interfaces;
  system = c.system.build.toplevel.drvPath;
}')
jq -e '.disks == ["main"]' <<<"$cfg" >/dev/null || die "Expected one disk (main)."
disk=$(jq -r .disk <<<"$cfg")
[[ $disk =~ ^/dev/[a-zA-Z0-9_./:+-]+$ && $disk != *..* ]] || die "Invalid disk path."
public=$(ssh-keygen -y -f "$identity" | cut -d ' ' -f 1-2)
jq -e --arg key "$public" 'any(.keys[]; . == $key or startswith($key + " "))' <<<"$cfg" >/dev/null \
  || die "SSH identity does not match any key in vps.authorizedKeys."

# Only support a normal Linux root on one physical/virtual disk. Fail closed
# for rescue images, RAID or a selected disk that is not the current root.
ssh -o StrictHostKeyChecking=yes -i "$identity" "$target" bash -s -- "$disk" <<'REMOTE'
set -euo pipefail
[[ $(uname -m) == x86_64 && $(cat /proc/sys/kernel/kexec_load_disabled) == 0 ]] \
  || { echo "Need x86_64 and kexec enabled" >&2; exit 1; }
awk '/^MemTotal:/ {exit ($2 < 1572864)}' /proc/meminfo || { echo "Need 1.5 GiB RAM" >&2; exit 1; }
lsblk -o NAME,TYPE,SIZE,MOUNTPOINT
root=$(findmnt -nro SOURCE /)
drive=$(lsblk -snrpo NAME,TYPE "$root" | awk '$2 == "disk" {print $1}')
[[ -b $1 && $drive == "$(readlink -e "$1")" ]] || { echo "Root disk mismatch" >&2; exit 1; }
ip -4 -brief address
ip -4 route show default | grep '^default '
REMOTE
jq '{username, hostName, disk, dhcp, addresses, gateway}' <<<"$cfg"
echo "Compare the network settings above and verify backup and console access."
read -r -p "This erases the entire disk. Type '$target $disk' to proceed: " answer
[[ $answer == "$target $disk" ]] || die "Cancelled."
nix run "$installer" -- --flake "$dir#vps" --target-host "$target" -i "$identity" \
  --build-on local --extra-files "$stage"
