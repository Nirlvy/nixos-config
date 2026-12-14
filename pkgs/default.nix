{ inputs, ... }:
{
  perSystem = { system, ... }:
    let
      pkgs = import inputs.nixpkgs {
        inherit system;
        config.allowUnfreePackages = [ "wps-office-mui-zh-cn" ];
      };
    in
    {
      packages.wps-office-mui-zh-cn = pkgs.callPackage ./wps-office-mui-zh-cn { };
    };
}
