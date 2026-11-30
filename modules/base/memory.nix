{
  services.earlyoom.enable = true;
  systemd.oomd.enable = false;

  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
  };

  # zram already compresses pages; do not put zswap in front of it.
  boot.kernelParams = [ "zswap.enabled=0" ];
}
