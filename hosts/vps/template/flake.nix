{
  inputs.vps-config.url = "github:Nirlvy/nixos-config/main";

  outputs = { vps-config, ... }: {
    nixosConfigurations.vps = vps-config.inputs.nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = with vps-config.nixosModules; [ vps vps-kvm ./local.nix ];
    };
  };
}
