let
  mesh = import ../../modules/base/network/easytier-network.nix;
in
{
  imports = [
    ./boot.nix
    ./graphics.nix

    ./hardware-configuration.nix
  ];

  hardware.enableAllFirmware = true;

  networking = {
    hostName = "Runtime";
    networkmanager.enable = true;
    firewall = {
      enable = true;
      # Until direct-path testing is complete, keep the current EasyTier listeners.
      allowedTCPPorts = [ 11010 ];
      allowedUDPPorts = [ 11010 11011 ];
      interfaces."${mesh.interface}" = {
        # SSH recovery and the Sunshine default ports, only on the overlay.
        allowedTCPPorts = [ 22 47984 47989 48010 ];
        allowedUDPPortRanges = [ { from = 47998; to = 48000; } ];
      };
    };
  };

  services.btrfs.autoScrub = {
    enable = true;
    interval = "weekly";
    fileSystems = [ "/" ];
  };

  services.fstrim.enable = true;

  system.stateVersion = "25.05";
}
