vim.lsp.codelens.enable()
vim.lsp.inlay_hint.enable()

vim.lsp.config('*', {
  capabilities = require('blink.cmp').get_lsp_capabilities(),
})

vim.diagnostic.config({
  virtual_text = true,
  underline = true,
  update_in_insert = false,
  severity_sort = true,
  float = {
    border = 'rounded',
  },
})

vim.api.nvim_create_autocmd('LspAttach', {
  group = vim.api.nvim_create_augroup('g_lsp_keymaps', { clear = true }),
  callback = function(event)
    local opts = {
      buffer = event.buf,
      silent = true,
    }
    local map = vim.keymap.set
    map('n', 'gd', vim.lsp.buf.definition, opts)
    map('n', 'gr', vim.lsp.buf.references, opts)
    map('n', 'gi', vim.lsp.buf.implementation, opts)
    map('n', 'K', vim.lsp.buf.hover, opts)

    map('n', '<leader>rn', vim.lsp.buf.rename, vim.tbl_extend('force', opts, { desc = 'Rename Symbol' }))
  end,
})

vim.lsp.config('pyrefly', {
  settings = {
    python = { pyrefly = { typeCheckingMode = 'default' } },
  },
})

vim.lsp.enable({ 'clangd', 'cssls', 'lua_ls', 'jsonls', 'taplo', 'nixd', 'pyrefly' })
