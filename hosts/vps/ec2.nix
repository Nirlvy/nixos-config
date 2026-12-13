{ config, lib, modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/amazon-image.nix") ];

  # The AMI module copies the IMDSv2 key to root. Expose it only to vps
  # without replacing local authorized_keys or enabling root SSH.
  services.openssh.extraConfig = lib.mkAfter ''
    Match User vps
      AuthorizedKeysFile ${toString config.services.openssh.authorizedKeysFiles} /etc/ec2-metadata/public-keys-0-openssh-key
    Match all
  '';
}
