{ config, lib, pkgs, ... }:
{
  boot.kernelParams = [ "nvidia-drm.fbdev=1" ];
  hardware.nvidia = {
    dynamicBoost.enable = false;
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = false;
    open = true;
    nvidiaSettings = false;
    package = config.boot.kernelPackages.nvidiaPackages.beta;
    prime = {
      sync.enable = false;
      intelBusId = "PCI:0:2:0";
      nvidiaBusId = "PCI:1:0:0";
    };
  };
  hardware.nvidia-container-toolkit.enable = true;

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver # LIBVA_DRIVER_NAME=iHD
      # has been marked insecure
      # intel-media-sdk
      intel-compute-runtime-legacy1
      # intel-vaapi-driver # LIBVA_DRIVER_NAME=i965 (older but works better for Firefox/Chromium)
      libvdpau-va-gl
    ];
    extraPackages32 = with pkgs.pkgsi686Linux; [ intel-vaapi-driver ];
  };

  services.xserver.videoDrivers = [ "modesetting" "nvidia" ];

  environment.systemPackages = [ pkgs.nvtopPackages.full ];
  # Preserve the previous custom NVIDIA module's effective override.
  environment.sessionVariables.LIBVA_DRIVER_NAME = lib.mkForce "nvidia";
}
