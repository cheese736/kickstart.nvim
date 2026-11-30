-- [[ render-markdown.nvim ]]
--  Renders Markdown in place (headings, code blocks, tables, lists,
--  checkboxes, callouts) using the treesitter `markdown` / `markdown_inline`
--  parsers installed in treesitter.lua. Icons come from nvim-web-devicons.
--
--  The rendering is cosmetic only: the cursor line and insert mode show the
--  raw text. `:RenderMarkdown toggle` switches it off/on for the buffer.
--
--  Loaded on the first Markdown buffer instead of at startup. The plugin's
--  own plugin/ script calls setup(vim.g.render_markdown_config) and attaches
--  to the current buffer (the one whose FileType event triggered this), so
--  the options go in that global rather than a second setup() call.

vim.api.nvim_create_autocmd('FileType', {
  pattern = 'markdown',
  once = true,
  callback = function()
    vim.g.render_markdown_config = {
      -- No latex parser / latex2text converter is installed; skip the
      -- feature so :checkhealth doesn't warn about it.
      latex = { enabled = false },
    }
    vim.pack.add { 'https://github.com/MeanderingProgrammer/render-markdown.nvim' }
  end,
})
