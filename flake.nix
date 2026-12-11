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
        {
          packages.vps-gce-image =
            (inputs.nixpkgs.lib.nixosSystem {
              inherit system;
              modules = [
                self.nixosModules.vps
                self.nixosModules.vps-gce
                {
                  image.modules.google-compute = { pkgs, ... }: {
                    virtualisation.googleComputeImage.contents = [
                      {
                        source = pkgs.writeText "vps-flake.nix" ''
                          {
                            inputs.vps-config.url = "github:Nirlvy/nixos-config/main";
                            outputs = { vps-config, ... }: {
                              nixosConfigurations.vps = vps-config.inputs.nixpkgs.lib.nixosSystem {
                                system = "${system}";
                                modules = [
                                  vps-config.nixosModules.vps
                                  vps-config.nixosModules.vps-gce
                                  ./local.nix
                                ];
                              };
                            };
                          }
                        '';
                        target = "/etc/nixos/flake.nix";
                        mode = "0644";
                      }
                      {
                        source = pkgs.writeText "vps-local.nix" "{}";
                        target = "/etc/nixos/local.nix";
                        mode = "0644";
                      }
                    ];
                  };
                }
              ];
            }).config.system.build.images.google-compute;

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
