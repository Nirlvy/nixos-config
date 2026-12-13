{ pkgs, ... }:
let
  contents = platform: [
    {
      source = pkgs.writeText "vps-flake.nix" ''
        {
          inputs.vps-config.url = "github:Nirlvy/nixos-config/main";
          outputs = { vps-config, ... }: {
            nixosConfigurations.vps = vps-config.inputs.nixpkgs.lib.nixosSystem {
              system = "${pkgs.stdenv.hostPlatform.system}";
              modules = [
                vps-config.nixosModules.vps
                vps-config.nixosModules.vps-${platform}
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
in
{
  image.modules = {
    google-compute = {
      imports = [ ./gce.nix ];
      virtualisation.googleComputeImage.contents = contents "gce";
    };
    amazon = {
      imports = [ ./ec2.nix ];
      amazonImage.contents = contents "ec2";
    };
  };
}
