{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/google-compute-config.nix") ];

  # IAP shares its source addresses across users. Keep recovery available.
  services.fail2ban.ignoreIP = [ "35.235.240.0/20" ];
}
