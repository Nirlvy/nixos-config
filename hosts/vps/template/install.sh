#!/usr/bin/env bash
# Run from the standalone deployment directory on the administrator's machine.
set -euo pipefail
umask 077
die() { echo "$*" >&2; exit 1; }
prepare=false
if [[ ${1:-} == --prepare ]]; then prepare=true; shift; fi
usage() { die "Usage: bash install.sh [--prepare] root@HOST SSH_PRIVATE_KEY [--authorized-key FILE.pub]..."; }
[[ $# -ge 2 && $1 =~ ^[a-z_][a-z0-9_-]*@[a-zA-Z0-9._-]+$ ]] || usage
target=$1
identity=$2
shift 2
if ! $prepare && [[ $target != root@* ]]; then die "Only --prepare accepts a non-root login."; fi
key_files=()
while (( $# )); do
  [[ $1 == --authorized-key && $# -ge 2 ]] || usage
  [[ -f $2 && -r $2 ]] || die "Cannot read public key file: $2"
  key_files+=("$2")
  shift 2
done
installer=github:nix-community/nixos-anywhere/d4613c2d04de3d3e0208f8dc1fcbdd0b655b3d4a
[[ -f local.nix && ! -L local.nix && ! -L flake.lock ]] || die "Expected regular deployment files."
public=$(ssh-keygen -y -f "$identity" | cut -d ' ' -f 1-2)

# Only the payload directory reaches nixos-anywhere.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
dir=$stage/payload/etc/nixos
mkdir -p "$dir"
# The payload is unpacked at /. Do not apply the private staging umask to /etc.
chmod 755 "$stage/payload" "$stage/payload/etc" "$dir"
cp local.nix "$stage/original"
cp flake.nix local.nix "$dir/"
if [[ -f flake.lock ]]; then
  cp flake.lock "$stage/original.lock"
  cp "$stage/original.lock" "$dir/flake.lock"
fi
nix flake lock "$dir"
python=$(nix build --no-link --print-out-paths "$dir#nixosConfigurations.vps.pkgs.python3")
nix eval --json "$dir#nixosConfigurations.vps.config.vps.authorizedKeys" > "$stage/existing-keys"

probe() {
  ssh -T -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes -o PreferredAuthentications=publickey \
    -o ForwardAgent=no -i "$identity" "$target" bash -s <<'REMOTE'
set -euo pipefail
export LC_ALL=C
[[ $(uname -m) == x86_64 && $(cat /proc/sys/kernel/kexec_load_disabled) == 0 ]] \
  || { echo "Need x86_64 and kexec enabled" >&2; exit 1; }
awk '/^MemTotal:/ {mem=$2} END {exit (mem < 1572864)}' /proc/meminfo || { echo "Need 1.5 GiB RAM" >&2; exit 1; }

# Reject rescue media, stacked devices, RAID and ambiguous disk ordering.
root=$(findmnt -nro SOURCE /)
[[ -b $root ]] || { echo "Expected a block device mounted at /" >&2; exit 1; }
drive=$(lsblk -snrpo NAME,TYPE "$root" | awk '$2 == "disk" {print $1} $2 != "disk" && $2 != "part" {exit 1}') \
  || { echo "Expected a plain disk or partition for /" >&2; exit 1; }
[[ -b $drive ]] || { echo "Expected a single disk backing /" >&2; exit 1; }
disks=$(lsblk -dnrpo NAME,TYPE | awk '$2 == "disk" {print $1}')
size=$(lsblk -dnbo SIZE "$drive")
printf '%s\0' "$drive" "$size" "$disks"
for path in /dev/disk/by-id/*; do
  if [[ $path -ef $drive ]]; then printf '%s\n' "$path"; fi
done
printf '\0'
ip -j -d address show
printf '\0'
ip -j -4 route show default
printf '\0'
ip -j -6 route show default
printf '\0'
for file in /etc/resolv.conf /run/systemd/resolve/resolv.conf; do
  if [[ -r $file ]]; then awk '$1 == "nameserver" {print $2}' "$file"; fi
done
printf '\0'
for file in /etc/network/interfaces /etc/network/interfaces.d/*; do
  if [[ -f $file ]]; then
    awk '$1 == "iface" && $3 == "inet" && $4 ~ /^(dhcp|static)$/ {print $2, $4}' "$file"
  fi
done
REMOTE
}

probe > "$stage/inventory"
"$python/bin/python3" -I detect.py "$stage/original" "$stage/existing-keys" "$public" \
  "${key_files[@]}" < "$stage/inventory" > "$stage/plan"
jq -rj .local "$stage/plan" > "$dir/local.nix"
cfg=$(nix eval --json "$dir#nixosConfigurations.vps.config" --apply 'c: {
  disks = builtins.attrNames c.disko.devices.disk;
  disk = c.disko.devices.disk.main.device;
  username = c.vps.username;
  hostName = c.networking.hostName;
  consoleAutologin = c.vps.consoleAutologin;
  keys = c.vps.authorizedKeys;
  dhcp = c.networking.useDHCP;
  dns = c.networking.nameservers;
  gateway6 = c.networking.defaultGateway6;
  gateway = c.networking.defaultGateway;
  addresses = builtins.mapAttrs (_: i: {
    inherit (i) useDHCP;
    ipv4 = i.ipv4.addresses;
    ipv6 = i.ipv6.addresses;
  }) c.networking.interfaces;
  system = c.system.build.toplevel.drvPath;
}')
jq -e '.disks == ["main"]' <<<"$cfg" >/dev/null || die "Expected one disk (main)."
disk=$(jq -r .disk <<<"$cfg")
[[ $disk =~ ^/dev/[a-zA-Z0-9_./:+-]+$ && $disk != *..* ]] || die "Invalid disk path."
jq -e --arg disk "$disk" '.paths | index($disk) != null' "$stage/plan" >/dev/null \
  || die "The configured disk does not match the current root disk."
jq -e --slurpfile plan "$stage/plan" '
  [.keys[] | [scan("[^[:space:]]+")][0:2] | join(" ")] as $keys |
  ($plan[0].requested - $keys) == []
' <<<"$cfg" >/dev/null || die "Installer or additional key missing from vps.authorizedKeys. Check local.nix."
nix build --no-link "$dir#nixosConfigurations.vps.config.system.build.vpsAuthorizedKeysCheck"

# Save only an evaluated candidate. Preserve hand-written settings and avoid partial writes.
save() {
  local pending
  pending=$(mktemp "./.$1.XXXXXXXX")
  if ! cat "$dir/$1" > "$pending" || ! mv -f "$pending" "$1"; then
    rm -f "$pending"
    die "Cannot save $1"
  fi
}
if ! cmp -s local.nix "$stage/original" || ! cmp -s flake.nix "$dir/flake.nix"; then
  die "Deployment files changed during the check. Run again."
fi
if [[ -e flake.lock || -e $stage/original.lock ]]; then
  cmp -s flake.lock "$stage/original.lock" || die "flake.lock changed. Run again."
fi
if ! cmp -s flake.lock "$dir/flake.lock"; then save flake.lock; fi
if ! cmp -s local.nix "$dir/local.nix"; then save local.nix; fi

echo "原系统 $target"
jq '{disk: .paths[-1], sizeGiB: ((.bytes / 1073741824 * 100 | round) / 100), interfaces, ipv4, ipv6}' "$stage/plan"
echo "即将使用的 NixOS 配置 (local.nix)"
jq 'del(.keys,.system,.disks) + {keyCount:(.keys|length)}' <<<"$cfg"
echo "本次指定的 SSH 公钥指纹（第一把用于安装）"
jq -r '.requested[]' "$stage/plan" | ssh-keygen -lf -
if $prepare; then echo "已保存 local.nix 和 flake.lock，未启动安装。"; exit 0; fi

echo "请核对网络、备份和控制台入口。继续会清空整块系统盘，直接回车取消。"
read -r -p "输入 '$target $disk' 确认安装：" answer
[[ $answer == "$target $disk" ]] || die "Cancelled."
for file in flake.nix flake.lock local.nix; do
  cmp -s "$file" "$dir/$file" || die "$file changed. Run again to review the new configuration."
done
nix run "$installer" -- --flake "$dir#vps" --target-host "$target" -i "$identity" \
  --build-on local --extra-files "$stage/payload"
