vim.lsp.codelens.enable()
vim.lsp.inlay_hint.enable()

vim.lsp.config('*', {
  capabilities = require('blink.cmp').get_lsp_capabilities(),
})

vim.diagnostic.config({
  update_in_insert = true,
  severity_sort = true,
  float = { border = 'rounded', source = 'if_many' },
  underline = { severity = vim.diagnostic.severity.ERROR },
  signs = {
    text = {
      [vim.diagnostic.severity.ERROR] = '󰅚 ',
      [vim.diagnostic.severity.WARN] = '󰀪 ',
      [vim.diagnostic.severity.INFO] = '󰋽 ',
      [vim.diagnostic.severity.HINT] = '󰌶 ',
    },
  },
  virtual_text = {
    source = 'if_many',
    spacing = 2,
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
