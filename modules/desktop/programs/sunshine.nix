{
  services.sunshine = {
    enable = true;
    autoStart = true;
    capSysAdmin = true;
    openFirewall = false; # Runtime opens only the streaming ports on its EasyTier interface.
  };
}
