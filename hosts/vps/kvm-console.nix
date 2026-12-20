{ config, lib, pkgs, ... }:
let
  # Override individual instances only. services.getty.autologinUser would
  # also affect other virtual terminals, serial ports and container gettys.
  console = {
    overrideStrategy = "asDropin";
    restartIfChanged = false;
    serviceConfig.ExecStart = [
      ""
      (lib.escapeShellArgs [
        (lib.getExe' pkgs.util-linux "agetty")
        "--login-program" config.services.getty.loginProgram
        "--autologin" "vps"
        "--noclear" "--keep-baud"
      ] + " %I 115200,38400,9600 $TERM")
    ];
  };
in
{
  options.vps.consoleAutologin = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Automatically log in as vps on KVM tty1 and ttyS0. Anyone with console
      access can use passwordless sudo. Disable for shared consoles.
    '';
  };

  config = lib.mkIf config.vps.consoleAutologin {
    systemd.services."getty@tty1" = console;
    systemd.services."serial-getty@ttyS0" = console // {
      # Do not delay boot on guests without a serial port.
      wantedBy = [ "dev-ttyS0.device" ];
    };
  };
}
