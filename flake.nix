{
  description = "Nirlvy's flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # nixpkgs-unstable.url = "github:NixOS/nixpkgs/master";
    # nixos-wsl = {
    #   url = "github:nix-community/NixOS-WSL/main";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };
    secrets = {
      url = "github:Nirlvy/nix-secrets";
      flake = false;
    };

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-parts.url = "github:hercules-ci/flake-parts";

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # daeuniverse = {
    #   url = "github:daeuniverse/flake.nix";
    #   inputs.nixpkgs.follows = "nixpkgs";
    #   inputs.flake-parts.follows = "flake-parts";
    # };
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    niri = {
      url = "github:niri-wm/niri";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    noctalia.url = "github:noctalia-dev/noctalia";
    xwayland-satellite = {
      url = "github:Supreeeme/xwayland-satellite";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, flake-parts, ... }@inputs:
    flake-parts.lib.mkFlake { inherit inputs; } {
      debug = true;
      systems = [ "x86_64-linux" ];
      imports = [ ./hosts ];
      perSystem =
        { system, ... }:
        let
          images = (inputs.nixpkgs.lib.nixosSystem {
            inherit system;
            modules = [ self.nixosModules.vps ./hosts/vps/images.nix ];
          }).config.system.build.images;
        in
        {
          packages.vps-gce-image = images.google-compute;
          packages.vps-ec2-image = images.amazon;

          packages.wps-office-mui-zh-cn =
            let
              pkgs = import inputs.nixpkgs {
                inherit system;
                config.allowUnfreePredicate = pkg: inputs.nixpkgs.lib.getName pkg == "wps-office-mui-zh-cn";
              };
            in
            pkgs.callPackage ./pkgs/wps-office-mui-zh-cn { };
        };
    };
}
