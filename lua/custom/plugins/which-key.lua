-- Useful plugin to show you pending keybinds.
vim.pack.add { 'https://github.com/folke/which-key.nvim' }
require('which-key').setup {
  -- Delay between pressing a key and opening which-key (milliseconds)
  delay = 0,
  icons = { mappings = vim.g.have_nerd_font },
  -- `<auto>` covers every other trigger via which-key's normal detection;
  -- `L` is added explicitly because which-key's auto-trigger scan refuses
  -- to shadow bare single-key builtins other than g/z/Z, and `L` (cursor
  -- to last line) doesn't qualify. Only activates where real `L*`
  -- keymaps exist (i.e. once an LSP attaches), so it's a no-op elsewhere.
  triggers = {
    { '<auto>', mode = 'nxso' },
    { 'L', mode = { 'n', 'x' } },
  },
  -- Document existing key chains
  -- (<leader>t [T]est, <leader>d [D]otnet / Debug and <leader>a [A]I are
  -- declared next to their keymaps in neotest.lua, dotnet.lua and claude.lua.)
  spec = {
    { '<leader>s', group = '[S]earch', mode = { 'n', 'v' } },
    -- TFVC keymaps (<leader>vp / <leader>vd) live in init.lua's SECTION 1,
    -- which runs before which-key is on the runtimepath, so the group is here.
    { '<leader>v', group = '[V]ersion control (TFVC)' },
    -- Bare `L` (no leader) rather than `<leader>l`: every submap below is
    -- buffer-local, only set once an LSP client attaches, so this only
    -- shadows the builtin `L` motion in buffers you're actively coding in.
    { 'L', group = '[L]SP Actions', mode = { 'n', 'x' } },
  },
}
