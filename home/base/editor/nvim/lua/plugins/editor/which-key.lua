-- Menu metadata only. Define the actual shortcuts in config/keymaps.lua or the plugin that owns them.
local icons = {
  add = { icon = '󰐕', color = 'green' },
  buffer = { icon = '󰈔', color = 'cyan' },
  code = { icon = '󰅩', color = 'azure' },
  command = { icon = '', color = 'orange' },
  delete = { icon = '󰆴', color = 'red' },
  down = { icon = '', color = 'blue' },
  edit = { icon = '󰏫', color = 'yellow' },
  find = { icon = '', color = 'blue' },
  folder = { icon = '', color = 'yellow' },
  git = { icon = '', color = 'orange' },
  help = { icon = '󰋖', color = 'cyan' },
  info = { icon = '󰋼', color = 'cyan' },
  inspect = { icon = '󰍉', color = 'purple' },
  list = { icon = '󰉹', color = 'cyan' },
  next = { icon = '', color = 'blue' },
  notice = { icon = '󰂚', color = 'yellow' },
  plugin = { icon = '', color = 'green' },
  prev = { icon = '', color = 'blue' },
  quit = { icon = '󰈆', color = 'red' },
  save = { icon = '󰆓', color = 'green' },
  select = { icon = '󰒅', color = 'purple' },
  settings = { icon = '', color = 'grey' },
  surround = { icon = '󰅪', color = 'purple' },
  tools = { icon = '󰆍', color = 'orange' },
  up = { icon = '', color = 'blue' },
  warning = { icon = '', color = 'yellow' },
  window = { icon = '', color = 'azure' },
}

local nx = { 'n', 'x' }
local nxo = { 'n', 'x', 'o' }

local function group(keys, name, icon, mode)
  return { '<leader>' .. keys, group = name, icon = icons[icon], mode = mode }
end

local function hint(keys, icon, mode, desc)
  -- A hint must not create a fake entry when the underlying mapping is unavailable.
  return { '<leader>' .. keys, icon = icons[icon], mode = mode, desc = desc, real = true }
end

return {
  {
    'folke/which-key.nvim',
    lazy = false,
    opts = {
      win = { height = { min = 6 } },
      spec = {
        hint('?', 'help'),
        hint('l', 'plugin', 'n', 'Manage Plugins (Lazy)'),
        hint('m', 'tools', 'n', 'Manage Language Tools (Mason)'),
        hint('n', 'notice'),

        group('b', 'Buffers', 'buffer', nx),
        hint('bb', 'buffer'),
        hint('bd', 'delete'),
        hint('bD', 'window', 'n', 'Delete Buffer and Close Window'),
        hint('bf', 'edit', nx),
        hint('bl', 'prev', 'n', 'Close Buffers to the Left'),
        hint('bn', 'next'),
        hint('bo', 'delete'),
        hint('bp', 'prev'),
        hint('br', 'next', 'n', 'Close Buffers to the Right'),
        hint('bs', 'save'),

        group('c', 'Code', 'code', nxo),
        hint('ca', 'code', 'n', 'LSP Code Actions'),
        hint('cd', 'folder', 'n'),
        hint('cd', 'select', 'x', 'Shrink Syntax Selection'),
        hint('ci', 'select', 'x', 'Expand to Next Syntax Node'),
        hint('cI', 'select', 'x', 'Expand to Surrounding Scope'),
        hint('cl', 'warning'),
        hint('cn', 'add'),
        hint('cr', 'edit'),
        hint('cs', 'select', 'n', 'Start Syntax Selection'),
        group('cS', 'Surround', 'surround', nxo),
        hint('cSa', 'add', nx),
        hint('cSd', 'delete'),
        hint('cSdl', 'delete'),
        hint('cSdn', 'delete'),
        hint('cSf', 'next', nxo),
        hint('cSfl', 'next', nxo),
        hint('cSfn', 'next', nxo),
        hint('cSF', 'prev', nxo),
        hint('cSFl', 'prev', nxo),
        hint('cSFn', 'prev', nxo),
        hint('cSh', 'inspect'),
        hint('cShl', 'inspect'),
        hint('cShn', 'inspect'),
        hint('cSn', 'settings'),
        hint('cSr', 'edit'),
        hint('cSrl', 'edit'),
        hint('cSrn', 'edit'),

        group('g', 'Git', 'git', nx),
        hint('gb', 'info'),
        hint('gB', 'git', nx, 'Open in Git Host'),
        hint('gf', 'buffer', 'n', 'Git History for Current File'),
        hint('gg', 'git', 'n', 'Open Lazygit'),
        hint('gl', 'list', 'n', 'Git History for Working Directory'),

        group('h', 'Help & Health', 'help'),
        hint('hh', 'help'),
        hint('hk', 'list'),
        hint('hm', 'notice'),
        hint('hv', 'info'),

        group('q', 'Quit', 'quit'),
        hint('qq', 'quit'),
        group('r', 'LSP Refactor', 'edit'),
        hint('rn', 'edit'),

        group('s', 'Search', 'find'),
        hint('sb', 'buffer'),
        hint('sc', 'command'),
        hint('sf', 'folder'),
        hint('sF', 'folder'),
        hint('sg', 'find'),
        hint('sG', 'find'),
        hint('sl', 'find', 'n', 'Live Search File Contents'),
        hint('so', 'buffer'),
        hint('sq', 'list'),

        group('t', 'File Tree', 'folder'),
        hint('tt', 'folder'),
        group('u', 'UI & Toggles', 'settings'),
        -- Snacks supplies live enabled/disabled icons for its toggles.
        hint('ui', 'inspect'),
        hint('uI', 'code'),
        hint('un', 'notice'),

        group('w', 'Windows', 'window'),
        hint('wh', 'prev'),
        hint('wj', 'down'),
        hint('wk', 'up'),
        hint('wl', 'next'),
        hint('wc', 'delete'),
        hint('wo', 'window'),
        hint('ws', 'window'),
        hint('wv', 'window'),
        hint('w=', 'window'),

        group('x', 'Diagnostics & Lists', 'warning'),
        hint('xL', 'list', 'n', 'Toggle Location List'),
        hint('xQ', 'list', 'n', 'Toggle Quickfix List'),
        hint('xs', 'code', 'n', 'Toggle Document Symbols'),
        hint('xS', 'code', 'n', 'Toggle LSP References and Definitions'),
        hint('xx', 'warning', 'n', 'Toggle Workspace Diagnostics'),
        hint('xX', 'warning', 'n', 'Toggle Current Buffer Diagnostics'),
      },
    },
  },
}
