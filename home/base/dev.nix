{ pkgs, ... }:
{
  home.packages = with pkgs; [
    # c/c++
    # autoconf
    # automake
    # bison
    # clang-tools
    # cmake
    gcc
    # gdb
    gnumake
    # pkgconf

    # lua
    # lua
    # lua-language-server
    # stylua

    # nix
    # nil
    # nixd
    nixfmt
    nixfmt-tree

    # node
    # eslint
    nodejs
    # pnpm
    # typescript
    # typescript-language-server
    # vtsls

    # python
    ruff
    # pyrefly
    python3
    uv

    # rust
    rustup
    # cargo
    # rustfmt
    # clippy

    # misc
    # devbox
    devenv
    glib
    lazygit
  ];

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  programs.opencode.enable = false;
}
