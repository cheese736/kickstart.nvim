-- [[ Lua LSP for this config ]]
-- lazydev feeds lua_ls the Neovim runtime plus only the plugins a file
-- actually `require`s, on demand, instead of indexing every runtimepath
-- directory up front (see lua_ls in lspconfig.lua). Also provides a blink.cmp
-- source for `require` module paths (see blink.lua).
vim.pack.add { 'https://github.com/folke/lazydev.nvim' }
require('lazydev').setup {
  library = {
    -- Load luvit types when the `vim.uv` word is found
    { path = '${3rd}/luv/library', words = { 'vim%.uv' } },
  },
}
