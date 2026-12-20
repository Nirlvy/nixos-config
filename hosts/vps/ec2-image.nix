{ pkgs, ... }:
{
  image.modules.amazon = {
    imports = [ ./ec2.nix ];
    amazonImage.contents = [
      {
        source = pkgs.writeText "vps-flake.nix" ''
          {
            inputs.vps-config.url = "github:Nirlvy/nixos-config/main";
            outputs = { vps-config, ... }: {
              nixosConfigurations.vps = vps-config.inputs.nixpkgs.lib.nixosSystem {
                system = "${pkgs.stdenv.hostPlatform.system}";
                modules = [
                  vps-config.nixosModules.vps
                  vps-config.nixosModules.vps-ec2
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
