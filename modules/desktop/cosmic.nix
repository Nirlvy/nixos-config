{ inputs, ... }:
{
  imports = [
    inputs.nixos-cosmic.nixosModules.default

    (import ./default.nix).de
  ];

  services = {
    displayManager.cosmic-greeter.enable = false;
    desktopManager.cosmic.enable = true;
  };
}
