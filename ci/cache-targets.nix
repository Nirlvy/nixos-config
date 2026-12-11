{
  flake,
  system ? builtins.currentSystem,
}:
let
  inherit (flake.inputs.nixpkgs) lib;
  hosts = lib.filter (
    host:
    host.pkgs.stdenv.hostPlatform.system == system
    && (host.config.home-manager.users or { }) != { }
  ) (lib.attrValues flake.nixosConfigurations);

  desktopPackages = [
    "anime4k"
    "aris-plymouth"
    "catppuccin-gtk"
    "jetbrains-maple-mono"
    "mpv"
    "tela-icon-theme"
    "wl-shot-edit"
    "xwayland-satellite"
  ];

  targetsFor =
    { pkgs, config, ... }:
    lib.optionals config.hardware.graphics.enable (
      map (name: pkgs.${name}) (lib.filter (name: builtins.hasAttr name pkgs) desktopPackages)
    )
    ++ lib.optional config.programs.niri.enable config.programs.niri.package
    ++ lib.optional (config.i18n.inputMethod.enable && config.i18n.inputMethod.type == "fcitx5")
      config.i18n.inputMethod.package
    ++ lib.concatMap (
      home:
      lib.optional (
        (home.programs.mpv.enable or false) && home.programs.mpv.finalPackage != null
      ) home.programs.mpv.finalPackage
      ++ lib.optional (home.programs.noctalia.enable or false) home.programs.noctalia.package
    ) (lib.attrValues config.home-manager.users);

  # The repository's Noctalia config check uses the pinned input.
  noctalia = flake.inputs.noctalia.packages.${system}.default;
in
{
  packages = lib.unique (lib.concatMap targetsFor hosts ++ [ noctalia ]);
  inherit noctalia;
}
