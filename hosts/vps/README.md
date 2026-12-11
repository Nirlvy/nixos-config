# VPS

The repository has one VPS configuration: `nixosConfigurations.vps`. Boot and disk configuration
belong to the installed machine, not the common services. The existing
`vps-gce-image` package includes the GCE installation layer and a local flake.

## Installation

For a fresh installation, mount the target system at `/mnt` and run
`nixos-generate-config --root /mnt`. Put the checkout in `/mnt/etc/nixos/repo`
and create `/mnt/etc/nixos/flake.nix` below. On an already installed NixOS
machine, use `/etc/nixos` instead and rebuild rather than run `nixos-install`.

The same setup applies to AWS and other providers. Keep the machine's actual
disk, bootloader and provider networking settings in the local modules;
`hardware-configuration.nix` alone may not include the bootloader.

```nix
{
  inputs.base.url = "path:./repo";
  outputs = { base, ... }: {
    nixosConfigurations.vps = base.nixosConfigurations.vps.extendModules {
      modules = [ ./hardware-configuration.nix ./local.nix ];
    };
  };
}
```

In `local.nix`, keep the correct bootloader settings (UEFI or BIOS) and declare
the administrator's public keys. An offline backup key provides a second login
when the daily key is unavailable:

```nix
{
  users.users.vps.openssh.authorizedKeys.keys = [
    # Paste the actual daily SSH PUBLIC key as a quoted string.
    # Add a second public key whose private key is kept offline.
  ];
}
```

Install with `nixos-install --root /mnt --flake /mnt/etc/nixos#vps`. Keep the
configuration files on the target disk; after reboot they are under `/etc/nixos`.
Set the real administrator keys and confirm the provider recovery path before
rebooting.

### GCE images and existing GCE machines

New GCE images already include the local flake with `hosts/vps/gce.nix`.
Use the provider console or IAP to bootstrap. For an **existing GCE VM**,
before rebuilding, keep its existing configuration and keys backed up, move
the new checkout into `/etc/nixos/repo`, and use the local flake above with
`modules = [ (base.outPath + "/hosts/vps/gce.nix") ];` instead. Add `./local.nix`
to that list if declaring administrator keys there. Keep the recovery session
open while rebuilding with the GCE disk/boot layer.

## Upgrades

The GCE image contains a source snapshot in `/etc/nixos/repo`, without `.git`.
Before the first update, replace it with a real checkout and keep the snapshot
as a backup (the `.new` and `.image` paths below must be unused):

```bash
sudo git clone \
  https://github.com/Nirlvy/nixos-config.git /etc/nixos/repo.new
sudo mv /etc/nixos/repo /etc/nixos/repo.image
sudo mv /etc/nixos/repo.new /etc/nixos/repo
```

Once `/etc/nixos/repo` is a Git checkout, update and rebuild using the local
flake, which supplies the machine's disk/boot configuration:

```bash
sudo git -C /etc/nixos/repo pull --ff-only
sudo nix flake update base --flake /etc/nixos
sudo nixos-rebuild build --flake /etc/nixos#vps
sudo nixos-rebuild switch --flake /etc/nixos#vps
```

## SSH and recovery

For GCE run `bash hosts/vps/configure-gce.sh INSTANCE ZONE` from Cloud Shell to
keep the IAP recovery rule and open the service ports. Set `SSH_SOURCE_CIDR` to the
administrator's public IPv4 /32 if direct SSH is wanted. For other providers
allow TCP 22 from your administrator address (and provider recovery if needed),
TCP 80, 8443, 18443, and TCP/UDP 11010 in the provider firewall.
When your administrator address changes, rerun the script with the new
`SSH_SOURCE_CIDR`; it updates only this VM's dedicated direct-SSH rule.

After entering through the existing recovery account, install the actual public
keys for `vps` with `sudo vps-ssh-key < administrator.pub`, or
`cat daily.pub recovery.pub | sudo vps-ssh-key`. This replaces the local
bootstrap key file; keys declared in Nix remain. The command accepts one
ordinary `.pub` public key per line, rejecting private keys and
`authorized_keys` options. Verify `ssh vps@PUBLIC_IP` in a second terminal
before closing recovery. SSH accepts public keys only, with root login disabled.

## Subscription

The proxy initializes automatically, independently of the HTTPS certificate.
Initialization only restarts the proxy on first setup or when its credentials
change. Public IPv4 is detected automatically; if detection fails, put the
address in `/etc/vps/public-ip`. Run `sudo systemctl start vps-init` to check
the address again. The optional `/etc/vps/reality-peer` sets the peer only for
a fresh identity; existing identities are preserved.

Review and accept the [Let's Encrypt subscriber agreement](https://letsencrypt.org/repository/)
before enabling automatic public-IP certificates.
For non-GCE providers run `sudo mkdir -p /etc/vps && sudo touch /etc/vps/acme-agreed`.
The GCE setup script already records that opt-in. Existing GCE opt-ins remain valid.
Run `sudo systemctl start vps-subscription-acme.service` to issue now, then
`sudo vps-sub` to print the complete HTTPS link. It is a credential: do not
publish it. Renewal and initialization also run automatically. An IP change
preserves the UUID/key/token but requires a certificate for the new address
and importing the new subscription URL.

Check failures with `systemctl status vps-init vps-vless vps-subscription-acme vps-subscription`.
Back up `/var/lib/vps-credentials` securely; never put it in Git. After restoring
credentials and certificates, run `sudo systemctl restart vps-vless vps-subscription`
so both services reload their `LoadCredential` files.

EasyTier on the server is a public discovery node with data relay disabled.
Client network names/keys stay unchanged; configure the VPS as a shared peer.
Verify direct connectivity, as peers that cannot establish a direct path will
not be able to use this server as a data relay.
