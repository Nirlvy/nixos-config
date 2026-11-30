{
  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      X11Forwarding = false;
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };
}
