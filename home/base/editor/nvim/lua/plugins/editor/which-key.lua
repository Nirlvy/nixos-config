return {
  {
    'folke/which-key.nvim',
    lazy = false,
    opts = {
      win = {
        height = { min = 6 },
      },
      spec = {
        { '<leader>b', group = 'Buffers', mode = { 'n', 'x' } },
        { '<leader>c', group = 'Code', mode = { 'n', 'x', 'o' } },
        { '<leader>cS', group = 'Surround', mode = { 'n', 'x', 'o' } },
        { '<leader>g', group = 'Git', mode = { 'n', 'x' } },
        { '<leader>q', group = 'Quit' },
        { '<leader>r', group = 'LSP Refactor' },
        { '<leader>s', group = 'Search' },
        { '<leader>t', group = 'File Tree' },
        { '<leader>u', group = 'UI & Toggles' },
        { '<leader>x', group = 'Diagnostics & Lists' },
      },
    },
  },
}
