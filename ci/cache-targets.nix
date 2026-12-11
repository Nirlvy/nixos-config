{
  flake,
  system ? builtins.currentSystem,
}:
let
  inherit (flake.inputs.nixpkgs) lib;
  hosts = lib.filter (
    host: host.pkgs.stdenv.hostPlatform.system == system
  ) (lib.attrValues flake.nixosConfigurations);

  # Enumerate overlay keys without constructing another package set.
  overlayPackages =
    { pkgs, config, ... }:
    let
      names = lib.unique (lib.concatMap (overlay: builtins.attrNames (overlay pkgs pkgs)) config.nixpkgs.overlays);
    in
    map (name: pkgs.${name}) names;

  # Module-specific wrappers may have different derivations from their base packages.
  configuredPackages =
    { config, ... }:
    lib.optional config.programs.niri.enable config.programs.niri.package
    ++ lib.optional (config.i18n.inputMethod.enable && config.i18n.inputMethod.type == "fcitx5")
      config.i18n.inputMethod.package
    ++ lib.concatMap (
      home:
      lib.optional ((home.programs.mpv.enable or false) && home.programs.mpv.finalPackage != null)
        home.programs.mpv.finalPackage
      ++ lib.optional (home.programs.noctalia.enable or false) home.programs.noctalia.package
    ) (lib.attrValues (config.home-manager.users or { }));

  # Do not extend the existing public cache to explicitly non-free applications.
  candidate = pkg:
    builtins.tryEval (
      if lib.isDerivation pkg
        && lib.all (license: !builtins.isAttrs license || (license.free or true))
          (lib.toList (pkg.meta.license or [ ]))
      then pkg.drvPath
      else null
    );

  candidates = lib.concatMap (
    host: map candidate (overlayPackages host ++ configuredPackages host)
  ) hosts;
in
{
  # CI intersects these candidates with the real system derivation closures.
  roots = map (host: host.config.system.build.toplevel.drvPath) hosts;
  packages = lib.unique (map (entry: entry.value) (lib.filter (entry: entry.success && entry.value != null) candidates));
  noctalia = flake.inputs.noctalia.packages.${system}.default;
}
