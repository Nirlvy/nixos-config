# VPS

The repository has one VPS configuration: `nixosConfigurations.vps`. Boot and disk configuration
belong to the installed machine, not the common services. The existing
`vps-gce-image` package includes the GCE installation layer and a local flake.

## Installation and upgrades

Use the provider console/recovery system to install NixOS and generate its
hardware configuration. For generic providers (including AWS), put the checkout
in `/etc/nixos/repo` and use this local `/etc/nixos/flake.nix`:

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

The local hardware module must describe the real disk and bootloader. In
`local.nix`, configure the correct bootloader (UEFI or BIOS) and the initial
administrator's public key:

```nix
{
  users.users.vps.openssh.authorizedKeys.keys = [
    # Paste your actual SSH PUBLIC key here.
  ];
}
```

Install with `nixos-install --flake /etc/nixos#vps`. Do not reboot until an
administrator key and a provider recovery path are in place. For subsequent
updates, update the checkout and run `nix flake lock --update-input base /etc/nixos`
(or `nix flake update base --flake /etc/nixos`) followed by
`sudo nixos-rebuild switch --flake /etc/nixos#vps`.

New GCE images already include the local flake with `hosts/vps/gce.nix`.
Use the provider console or IAP to bootstrap. For an **existing GCE VM**,
before rebuilding, keep its existing configuration and keys backed up, move
the new checkout into /etc/nixos/repo, and use the same local flake above with
modules = [ (base.outPath + "/hosts/vps/gce.nix") ]; instead. Do not switch
directly to the bare repository #vps without the disk/boot layer. Run
`nixos-rebuild build --flake /etc/nixos#vps` first and keep the recovery session open.

For GCE run configure-gce.sh INSTANCE ZONE from Cloud Shell to keep the
IAP recovery rule and open the service ports. Set SSH_SOURCE_CIDR to the
administrator's public IPv4 /32 if direct SSH is wanted. For other providers
allow TCP 22 from your administrator address (and provider recovery if needed),
TCP 80, 8443, 18443, and TCP/UDP 11010 in the provider firewall.

After entering through the existing recovery account, install the actual public
key(s) for vps with `sudo vps-ssh-key < administrator.pub` (replaces the
local bootstrap key file, not declarative keys). Then verify `ssh vps@PUBLIC_IP`
in a second terminal before closing recovery. No passwords or root SSH.

## Subscription

The proxy initializes automatically, independently of the HTTPS certificate.
Pin the provider's public IPv4 address; if automatic detection cannot confirm it,
set /etc/vps/public-ip to the IPv4 address. The optional /etc/vps/reality-peer
sets the peer only for a fresh identity; existing identities are preserved.

Review and accept the Let's Encrypt subscriber agreement before enabling
automatic public-IP certificates: https://letsencrypt.org/repository/.
For non-GCE providers run `sudo mkdir -p /etc/vps && sudo touch /etc/vps/acme-agreed`.
The GCE setup script already records that opt-in. Existing GCE opt-ins remain valid.
Run `sudo systemctl start vps-subscription-acme.service` to issue now, then
`sudo vps-sub` to print the complete HTTPS link. It is a credential: do not
publish it. Renewal and initialization also run automatically. An IP change
preserves the UUID/key/token but requires importing the new subscription URL.

Check failures with `systemctl status vps-init vps-vless vps-subscription-acme vps-subscription`.
Back up /var/lib/vps-credentials securely; never put it in Git.

EasyTier on the server is a public discovery node with data relay disabled.
Client network names/keys stay unchanged; configure the VPS as a shared peer.
Verify direct connectivity, as peers that cannot establish a direct path will
not be able to use this server as a data relay.
