{ self, inputs, ... }:
{
  flake.templates.vps = {
    path = ./vps/template;
    description = "Standalone x86_64 KVM deployment for nixos-anywhere";
  };

  flake.nixosModules = {
    vps = ./vps;
    vps-kvm.imports = [ inputs.disko.nixosModules.disko ./vps/kvm.nix ];
    vps-ec2 = ./vps/ec2.nix;
    vps-gce = ./vps/gce.nix;
  };

  perSystem = { system, ... }:
    let
      images = (inputs.nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ self.nixosModules.vps ./vps/images.nix ];
      }).config.system.build.images;
    in
    {
      packages.vps-gce-image = images.google-compute;
      packages.vps-ec2-image = images.amazon;
    };

  flake.nixosConfigurations =
    let
      nixosSystem = inputs.nixpkgs.lib.nixosSystem;
      mod = "${self}/modules";
      # pkgsUnstable = import inputs.nixpkgs-unstable {
      #   system = "x86_64-linux";
      #   config.allowUnfree = true;
      # };

      specialArgs = {
        inherit self inputs;
        # inherit pkgsUnstable;
      };

      sharedModules = with inputs; [
        home-manager.nixosModules.home-manager

        {
          home-manager = {
            backupFileExtension = "bak";
            useGlobalPkgs = true;
            useUserPackages = true;
            extraSpecialArgs = specialArgs;
          };
        }

        "${mod}/base/base.nix"
        "${mod}/base/i18n.nix"
        "${mod}/base/misc.nix"
        "${mod}/base/nix-ld.nix"
        "${mod}/base/nix.nix"

        "${self}/secrets"
      ];
    in
    {
      # NullPointer = nixosSystem {
      #   system = "x86_64-linux";
      #   inherit specialArgs;
      #   modules = [
      #     ./NullPointer

      #     "${mod}/base/network"
      #     "${mod}/base/memory.nix"

      #     "${mod}/desktop/programs/dm/ly.nix"
      #     "${mod}/desktop/niri.nix"

      #     { home-manager.users.nirlvy = "${self}/home/hosts/NullPointer.nix"; }
      #   ]
      #   ++ sharedModules;
      # };

      # WSL = nixosSystem {
      #   system = "x86_64-linux";
      #   inherit specialArgs;
      #   modules = [
      #     ./WSL

      #     { home-manager.users.nirlvy = "${self}/home/hosts/WSL.nix"; }
      #   ]
      #   ++ sharedModules;
      # };

      Runtime = nixosSystem {
        system = "x86_64-linux";
        inherit specialArgs;
        modules = [
          ./Runtime

          "${mod}/base/network"
          "${mod}/base/memory.nix"

          "${mod}/desktop/programs/dm/ly.nix"
          "${mod}/desktop/niri.nix"

          { home-manager.users.nirlvy = "${self}/home/hosts/Runtime.nix"; }
        ]
        ++ sharedModules;
      };
    };
}
