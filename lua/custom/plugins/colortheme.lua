-- [[ Colorscheme ]]
-- Loaded first in SECTION 3 of init.lua, so the UI plugins set up after it
-- see the final palette. To try another theme, `vim.pack.add` it here and
-- change the `vim.cmd.colorscheme` call below (`:Telescope colorscheme`
-- previews the installed ones).
vim.pack.add { 'https://github.com/catppuccin/nvim' }
require('catppuccin').setup {
  flavour = 'frappe', -- latte, frappe, macchiato, mocha
}

vim.cmd.colorscheme 'catppuccin'
