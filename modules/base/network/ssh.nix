{
  programs.ssh.hosts."github.com" = {
    order = 100;
    HostName = "ssh.github.com";
    Port = 443;
  };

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
