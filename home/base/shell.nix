{ config, ... }:
{
  programs = {
    bash = {
      enable = true;
      historyControl = [
        "ignoredups"
        "erasedups"
      ];
    };

    zsh = {
      enable = true;
      defaultKeymap = "emacs";
      enableCompletion = true;
      enableVteIntegration = false;

      autocd = true;
      autosuggestion.enable = true;
      dotDir = "${config.xdg.configHome}/zsh";
      history = {
        size = 50000;
        expireDuplicatesFirst = true;
        ignoreAllDups = true;
        path = "$ZDOTDIR/zsh_history";
      };
      historySubstringSearch.enable = true;
      syntaxHighlighting.enable = true;

      shellAliases = {
        nfu = "nix flake update";
        sns = "sudo nixos-rebuild switch --show-trace -L -v";
        c = "clear";
        nix-locate = "nix run github:nix-community/nix-index-database --";
        nix-tree = "nix run nixpkgs#nix-tree -- /etc/nixos#nixosConfigurations.\"Runtime\".config.system.build.toplevel";
      };
    };

    starship = {
      enable = true;
      settings = {
        "$schema" = "https://starship.rs/config-schema.json";
      };
    };

    eza.enable = true;
    fzf =
      let
        command = "fd --type f --hidden -L -E .git -E node_modules --strip-cwd-prefix";
      in
      {
        enable = true;
        changeDirWidget = {
          command = "fd --type d --hidden -E .git";
          options = [ "--preview 'eza --tree --color=always {} | head -200'" ];
        };
        defaultCommand = command;
        defaultOptions = [
          "--color=bg+:#414559,bg:#303446,spinner:#f2d5cf,hl:#e78284"
          "--color=fg:#c6d0f5,header:#e78284,info:#ca9ee6,pointer:#f2d5cf"
          "--color=marker:#babbf1,fg+:#c6d0f5,prompt:#ca9ee6,hl+:#e78284"
          "--color=selected-bg:#51576d"
        ];
        fileWidget = {
          inherit command;
          options = [
            "--preview 'bat --color=always -- {}'"
            "--preview-window '~3'"
          ];
        };
      };
    zoxide.enable = true;
  };
}
