return {
  ---@type LazyPluginSpec
  {
    'mason-org/mason.nvim',
    keys = {
      { '<leader>m', '<cmd>Mason<cr>', desc = 'Mason' },
    },
    ---@class MasonSettings
    opts = {
      PATH = 'append',
      registries = {
        'github:mason-org/mason-registry',
      },
    },
  },
  ---@type LazyPluginSpec
  {
    'WhoIsSethDaniel/mason-tool-installer.nvim',
    dependencies = { 'mason.nvim' },
    event = 'VimEnter',
    opts = {
      ensure_installed = {
        'clangd',
        'css-lsp',
        'lua-language-server',
        'json-lsp',
        'taplo',

        'prettier',
        'stylua',
      },
      auto_update = true,
    },
  },
  ---@type LazyPluginSpec
  {
    'neovim/nvim-lspconfig',
    lazy = false,
  },
}
