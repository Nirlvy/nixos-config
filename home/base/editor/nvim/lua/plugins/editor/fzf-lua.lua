return {
  {
    'ibhagwan/fzf-lua',
    dependencies = { 'nvim-tree/nvim-web-devicons' },
    cmd = 'FzfLua',
    keys = {
      { '<leader>sf', '<cmd>FzfLua files<cr>', desc = 'Find Files' },
      { '<leader>sF', '<cmd>FzfLua files cwd=/<cr>', desc = 'Find Files from /' },
      { '<leader>sg', '<cmd>FzfLua grep<cr>', desc = 'Search File Contents' },
      { '<leader>sG', '<cmd>FzfLua grep cwd=/<cr>', desc = 'Search File Contents from /' },
      { '<leader>sl', '<cmd>FzfLua live_grep_native<cr>', desc = 'Live Grep' },
      { '<leader>sb', '<cmd>FzfLua buffers<cr>', desc = 'Find Open Buffers' },
      { '<leader>so', '<cmd>FzfLua oldfiles<cr>', desc = 'Find Recent Files' },
      { '<leader>sc', '<cmd>FzfLua commands<cr>', desc = 'Find Commands' },
      { '<leader>sq', '<cmd>FzfLua quickfix<cr>', desc = 'Find Quickfix Entries' },
      { '<leader>ca', '<cmd>FzfLua lsp_code_actions<cr>', desc = 'Code Action' },

      { 'grr', '<cmd>FzfLua lsp_references<cr>', desc = '[G]oto [R]eferences' },
      { 'gri', '<cmd>FzfLua lsp_implementations<cr>', desc = '[G]oto [I]mplementation' },
      { 'grd', '<cmd>FzfLua lsp_definitions<cr>', desc = '[G]oto [D]efinition' },
      { 'gO', '<cmd>FzfLua lsp_document_symbols<cr>', desc = 'Open Document Symbols' },
      { 'gW', '<cmd>FzfLua lsp_workspace_symbols<cr>', desc = 'Open Workspace Symbols' },
      { 'grt', '<cmd>FzfLua lsp_typedef<cr>', desc = '[G]oto [T]ype Definition' },
    },
    opts = {
      files = {
        previewer = 'bat',
        hidden = false,
        follow = true,
        fd_opts = [[--type f -L -E .cache -E .git -E node_modules --strip-cwd-prefix]],
      },
      grep = {
        rg_opts = '--column --line-number --no-heading --color=always --smart-case --max-columns=4096 -L '
          .. "-g '!{.git,node_modules,*lock*,target,.orbstack,.cache,.vscode,.rustup}' ",
      },
    },
  },
}
