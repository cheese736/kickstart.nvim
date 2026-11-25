-- Inline test runner: run/debug individual xUnit/NUnit/MSTest tests without
-- leaving the buffer, similar to Visual Studio's Test Explorer.
--
-- Loaded on the first <leader>t key press: neotest + neotest-dotnet add
-- ~23 ms to startup and are only needed when running tests.

local loaded = false
local function neotest()
  if not loaded then
    loaded = true
    vim.pack.add {
      -- Dependencies: plenary.nvim is added by telescope.lua at startup;
      -- nvim-nio also by kickstart.plugins.debug, which loads on demand too.
      'https://github.com/nvim-neotest/nvim-nio',
      'https://github.com/nvim-neotest/neotest',
      'https://github.com/Issafalcon/neotest-dotnet',
    }
    -- `strategy = 'dap'` runs through the `coreclr` adapter defined there.
    require 'kickstart.plugins.debug'
    require('neotest').setup {
      adapters = {
        require 'neotest-dotnet' { dap = { adapter_name = 'coreclr' } },
      },
    }
  end
  return require 'neotest'
end

require('which-key').add { { '<leader>t', group = '[T]est' } }
vim.keymap.set('n', '<leader>tr', function() neotest().run.run() end, { desc = '[T]est [R]un nearest' })
vim.keymap.set('n', '<leader>tf', function() neotest().run.run(vim.fn.expand '%') end, { desc = '[T]est run [F]ile' })
vim.keymap.set('n', '<leader>td', function() neotest().run.run { strategy = 'dap' } end, { desc = '[T]est [D]ebug nearest' })
vim.keymap.set('n', '<leader>ts', function() neotest().summary.toggle() end, { desc = '[T]est [S]ummary' })
vim.keymap.set('n', '<leader>to', function() neotest().output.open { enter = true } end, { desc = '[T]est [O]utput' })
