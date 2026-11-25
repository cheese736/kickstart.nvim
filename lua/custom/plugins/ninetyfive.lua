-- NinetyFive: cloud-backed ghost-text completion, replacing Supermaven and,
-- before that, Copilot (both removed; see git history). Accept keys carried
-- over from Supermaven. <Tab> itself is NOT bound here -- blink.cmp's own <Tab>
-- keymap (blink.lua) checks NinetyFive's suggestion as a fallback so blink's
-- menu always wins priority. These are just extra direct-access keys.

vim.pack.add { 'https://github.com/numerataz/ninetyfive.nvim' }

require('ninetyfive').setup {
  -- No nvim-cmp here (blink.cmp instead); always render inline ghost text.
  use_cmp = false,
  -- All built-in mappings off: the plugin binds accept_word/accept_line/reject
  -- in normal mode too, which would clobber <C-l>/<C-j> window navigation
  -- (init.lua), and its `accept` (<Tab>) would fight blink.cmp's <Tab>.
  mappings = { accept = false, accept_word = false, accept_line = false, reject = false },
  -- Answer the indexing consent up front: the default 'ask' fires
  -- vim.ui.select during startup, before the initial buffer steals focus
  -- back, so its picker can't be confirmed (<CR> lands in the file instead).
  indexing = { mode = 'on' },
}

-- Insert-mode keys. Accept-all is <C-k>, defined in blink.lua's keymap
-- (blink's buffer-local <C-k> signature toggle would shadow a map here).
vim.keymap.set('i', '<C-]>', '<Cmd>NinetyFiveReject<CR>', { desc = 'NinetyFive: Clear suggestion' })
-- Accept word. The plugin's accept_word stops at the first newline, so once
-- you've word-accepted to the end of a line (remaining suggestion starts with
-- "\n") it accepts nothing and <C-j> goes dead. In that case accept the line
-- break instead (accept_line takes text up to and including the first "\n"),
-- so repeated <C-j> keeps walking into the next line's suggestion.
vim.keymap.set('i', '<C-j>', function()
  local nf = require 'ninetyfive'
  local c = require('ninetyfive.completion').get()
  -- The suggestion arrives as streamed chunks (possibly empty, vim.NIL-terminated).
  local text = ''
  for _, chunk in ipairs(c and c.completion or {}) do
    if chunk == vim.NIL or #text > 0 then break end
    text = text .. tostring(chunk)
  end
  if text:sub(1, 1) == '\n' then
    nf.accept_line()
  else
    nf.accept_word()
  end
end, { desc = 'NinetyFive: Accept word' })

-- Quick on/off switch (e.g. before screen-sharing), alongside the existing
-- Claude keymaps under the same "[A]I / Claude" which-key group.
vim.keymap.set('n', '<leader>at', '<cmd>NinetyFive<cr>', { desc = 'NinetyFive: Toggle suggestions' })
