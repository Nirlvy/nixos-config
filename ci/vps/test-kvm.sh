#!/usr/bin/env bash
set -euo pipefail
repo=$PWD
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ssh-keygen -q -t ed25519 -N "" -f "$work/id"
ssh-keygen -q -t ed25519 -N "" -f "$work/second"
ssh-keygen -q -t ed25519 -N "" -f "$work/spare"
printf '%s\r\n' "$(cat "$work/second.pub")" > "$work/windows key.pub"
mkdir "$work/host"
cd "$work/host"
nix flake init -t "$repo#vps"
for file in flake.nix local.nix install.sh detect.py; do test -s "$file"; done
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

# Use the actual installer and ephemeral key, replacing only the SSH transport.
# Exercise static dual stack separately so the VM can use its own NIC and DHCP.
mkdir "$work/bin"
cat > "$work/bin/ssh" <<'SSH'
#!/usr/bin/env bash
set -euo pipefail
cat >/dev/null
printf '%s\0' /dev/vda 32212254720 "$DISKS" ""
printf '%s\0' '[{"ifname":"eth0","address":"52:54:00:12:34:56","link_type":"ether","addr_info":[
  {"scope":"global","family":"inet","local":"192.0.2.10","prefixlen":24}'"$V6"']}]'
printf '%s\0' '[{"dev":"eth0","gateway":"192.0.2.1","protocol":"'"$MODE"'"}]' "$ROUTES6" "127.0.0.53 192.0.2.53"
SSH
chmod +x "$work/bin/ssh"
prepare() {
  PATH="$work/bin:$PATH" bash install.sh --prepare admin@192.0.2.10 "$work/id" "$@" </dev/null
}
cp local.nix template
export DISKS=$'/dev/vda\n/dev/zram0\n/dev/zram12'
export V6="" ROUTES6="[]" MODE="unknown"
if prepare >reject.log 2>&1; then echo "Accepted ambiguous network" >&2; exit 1; fi
grep -F 'unambiguous IPv4 mode' reject.log
cmp template local.nix
if [[ $efi == true ]]; then
  MODE=static
  V6=',{"scope":"global","family":"inet6","local":"2001:db8::10","prefixlen":64}'
  ROUTES6='[{"dev":"eth0","gateway":"fe80::1"}]'
  prepare
  grep -F 'matchConfig.MACAddress = "52:54:00:12:34:56"' local.nix
  grep -F 'networking.defaultGateway6 = { address = "fe80::1"' local.nix
  grep -F 'networking.nameservers = [ "192.0.2.53" ];' local.nix
  cp template local.nix
fi
MODE=dhcp V6="" ROUTES6="[]"
if [[ $efi == false ]]; then
  if DISKS="$DISKS"$'\n/dev/vdb' prepare >reject.log 2>&1; then exit 1; fi
  grep -F 'Expected a single system disk' reject.log
  if prepare --authorized-key "$work/second" >reject.log 2>&1; then exit 1; fi
  grep -F 'Expected plain OpenSSH public keys' reject.log
  cmp template local.nix
  # A valid installation key must not hide a broken hand-written backup key.
  sed -i '/# @key@/a\    "ssh-ed25519 ... backup"' local.nix
  cp local.nix invalid
  cp flake.lock original.lock
  if prepare >reject.log 2>&1; then echo "Accepted invalid backup key" >&2; exit 1; fi
  grep -F 'Invalid OpenSSH public key in vps.authorizedKeys (entry 2)' reject.log
  cmp invalid local.nix
  cmp original.lock flake.lock
  cp template local.nix
fi
prepare --authorized-key "$work/windows key.pub" --authorized-key "$work/spare.pub" \
  --authorized-key "$work/id.pub" --authorized-key "$work/second.pub"
grep -F 'networking.useDHCP = true;' local.nix
for name in id second spare; do
  test "$(grep -Fc "$(cut -d ' ' -f 1-2 "$work/$name.pub")" local.nix)" = 1
done
if [[ $efi == false ]]; then
  cp local.nix prepared
  if PATH="$work/bin:$PATH" bash install.sh root@192.0.2.10 "$work/id" \
    --authorized-key "$work/second.pub" <<<"yes" >cancel.log 2>&1; then
    echo "Expected an explicit disk confirmation" >&2
    exit 1
  fi
  grep -Fx 'Cancelled.' cancel.log
  cmp prepared local.nix
fi
mv local.nix machine.nix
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
    machine.succeed("grep -F '$(cut -d ' ' -f 2 "$work/second.pub")' /etc/ssh/authorized_keys.d/$username")
    machine.succeed("grep -F '$(cut -d ' ' -f 2 "$work/spare.pub")' /etc/ssh/authorized_keys.d/$username")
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
    dns = (system.extendModules { modules = [ { vps.dnsServer = "172.16.36.100"; } ]; }).config;
    service = dns.systemd.services.sing-box.serviceConfig;
    hy2 = dns.systemd.services."vps-hysteria2@".serviceConfig;
    settings = dns.services.sing-box.settings;
  in
  assert config.vps.username == "'"$username"'" && config.networking.hostName == "'"$hostname"'";
  assert admin.isNormalUser && admin.openssh.authorizedKeys.keys == config.vps.authorizedKeys;
  assert builtins.length config.vps.authorizedKeys == 3;
  assert builtins.elem config.system.build.vpsAuthorizedKeysCheck config.system.checks;
  assert !(config.users.users ? vps);
  assert config.vps.consoleAutologin && config.services.getty.autologinUser == null;
  assert config.systemd.services."serial-getty@ttyS0".enable;
  assert builtins.elem "dev-ttyS0.device" config.systemd.services."serial-getty@ttyS0".wantedBy;
  assert !(off.systemd.services ? "getty@tty1") && !(off.systemd.services ? "serial-getty@ttyS0");
  assert ssh.AuthenticationMethods == "publickey" && ssh.PermitRootLogin == "no";
  assert !ssh.PasswordAuthentication && !ssh.KbdInteractiveAuthentication;
  assert config.services.sing-box.settings.dns.servers == [{ type = "https"; tag = "doh"; server = "1.1.1.1"; }];
  assert config.systemd.services.sing-box.serviceConfig.IPAddressAllow == [];
  assert settings.dns.servers == [{ type = "udp"; tag = "provider-dns"; server = "172.16.36.100"; server_port = 53; }];
  assert settings.route.default_domain_resolver == "provider-dns";
  assert service.IPAddressAllow == [ "172.16.36.100/32" ] && hy2.IPAddressAllow == service.IPAddressAllow;
  assert builtins.elem "172.16.0.0/12" service.IPAddressDeny && hy2.IPAddressDeny == service.IPAddressDeny;
  assert settings.route.rules == config.services.sing-box.settings.route.rules;
  true'
# Inspect the production unit before the VM test driver reserves its serial port.
serial=$(nix build --no-link --print-out-paths \
  '.#nixosConfigurations.vps.config.systemd.units."serial-getty@ttyS0.service".unit')
grep -F -- "--autologin $username " "$serial/serial-getty@ttyS0.service"
nix build --no-link --no-write-lock-file -L .#nixosConfigurations.vps.config.system.build.installTest
