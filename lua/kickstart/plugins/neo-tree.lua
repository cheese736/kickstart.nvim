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

require('neo-tree').setup {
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
  },
  filesystem = {
    window = {
      mappings = {
        ['\\'] = 'close_window',
      },
    },
  },
}
