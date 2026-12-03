return {
  {
    'echasnovski/mini.surround',
    -- Register the mappings before Which-key builds the first menu.
    lazy = false,
    opts = {
      mappings = {
        add = '<leader>cSa', -- Add surrounding in Normal and Visual modes
        delete = '<leader>cSd', -- Delete surrounding
        find = '<leader>cSf', -- Find surrounding (to the right)
        find_left = '<leader>cSF', -- Find surrounding (to the left)
        highlight = '<leader>cSh', -- Highlight surrounding
        replace = '<leader>cSr', -- Replace surrounding
      },
    },
    config = function(_, opts)
      local surround = require('mini.surround')
      surround.setup(opts)
      vim.keymap.set('n', '<leader>cSn', surround.update_n_lines, { desc = 'Set Surround Search Range' })
    end,
  },
}
