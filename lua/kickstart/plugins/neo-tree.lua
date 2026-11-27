-- Neo-tree is a Neovim plugin to browse the file system
-- https://github.com/nvim-neo-tree/neo-tree.nvim

local plugins = {
  { src = 'https://github.com/nvim-neo-tree/neo-tree.nvim', version = vim.version.range '*' },
  'https://github.com/nvim-lua/plenary.nvim',
  'https://github.com/MunifTanjim/nui.nvim',
}

if vim.g.have_nerd_font then
  table.insert(plugins, 'https://github.com/nvim-tree/nvim-web-devicons') -- not strictly required, but recommended
end

vim.pack.add(plugins)

vim.keymap.set('n', '\\', '<Cmd>Neotree reveal<CR>', { desc = 'NeoTree reveal', silent = true })

local tfvc = require 'custom.tfvc'
local manager = require 'neo-tree.sources.manager'

local function tfvc_command(action)
  return function(state)
    local node = state.tree:get_node()
    tfvc[action](node.path, node.type, function() manager.refresh(state.name) end)
  end
end

-- The T-prefixed TFVC commands, available in both the Files tab and the
-- TFVC tab (lua/custom/tfvc_tree.lua: the pending changes as a tree).
local tfvc_commands = {
  tfvc_checkout = tfvc_command 'checkout',
  tfvc_checkin = tfvc_command 'checkin',
  tfvc_undo = tfvc_command 'undo',
  tfvc_delete = tfvc_command 'delete',
  tfvc_status = tfvc_command 'status',
  tfvc_pending = function() require('neo-tree.command').execute { source = 'tfvc' } end,
  tfvc_diff = function(state)
    local node = state.tree:get_node()
    if node.type ~= 'file' then
      vim.notify('TFVC diff works on files only', vim.log.levels.WARN, { title = 'TFVC' })
      return
    end
    local path = node.path
    -- Open the file in the editor window first (this also closes the
    -- float), then diff it once neo-tree has finished switching windows.
    state.commands.open(state)
    vim.schedule(function() require('custom.tfvc_diff').compare(path) end)
  end,
}

local function tfvc_mappings()
  return {
    ['\\'] = 'close_window',
    ['T'] = { 'show_help', config = { title = 'TFVC', prefix_key = 'T' }, nowait = false },
    ['Tc'] = { 'tfvc_checkout', nowait = false },
    ['Ti'] = { 'tfvc_checkin', nowait = false },
    ['Tu'] = { 'tfvc_undo', nowait = false },
    ['Td'] = { 'tfvc_delete', nowait = false },
    ['Ts'] = { 'tfvc_status', nowait = false },
    ['Tp'] = { 'tfvc_pending', nowait = false },
    ['TD'] = { 'tfvc_diff', nowait = false },
  }
end

require('neo-tree').setup {
  sources = { 'filesystem', 'buffers', 'git_status', 'custom.tfvc_tree' },
  -- Global commands/mappings apply to every source (Files, Buffers, Git, ...).
  -- Press `?` in the tree for a popup listing every key of the current tab.
  commands = {
    -- `y` is neo-tree's own file clipboard (for `p` paste), not a path copy.
    copy_path = function(state)
      local path = state.tree:get_node().path
      if not path then return end
      vim.fn.setreg('+', path)
      vim.notify('Copied: ' .. path, vim.log.levels.INFO, { title = 'Neo-tree' })
    end,
  },
  window = {
    position = 'float',
    mappings = {
      ['Y'] = { 'copy_path', desc = 'copy absolute path' },
    },
  },
  source_selector = {
    winbar = true,
    sources = {
      { source = 'filesystem' },
      { source = 'buffers' },
      { source = 'git_status' },
      { source = 'tfvc' },
    },
  },
  filesystem = {
    commands = tfvc_commands,
    window = { mappings = tfvc_mappings() },
  },
  tfvc = {
    commands = tfvc_commands,
    window = { mappings = tfvc_mappings() },
  },
}
