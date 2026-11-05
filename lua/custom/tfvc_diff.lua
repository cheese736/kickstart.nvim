-- TFVC "Compare with Workspace Version": opens the workspace version of the
-- current file (the version you last got, `tf view -version:W`) in a
-- read-only scratch buffer on the left and diffs it against the local
-- buffer using Neovim's built-in diff mode (]c / [c / do / dp all work).
-- Since the right side is the live buffer, unsaved edits show up too.

local tfvc = require 'custom.tfvc'

local M = {}

local function notify(msg, level) vim.notify(msg, level or vim.log.levels.INFO, { title = 'TFVC' }) end

local function same_path(a, b) return vim.fs.normalize(vim.fn.fnamemodify(a, ':p')):lower() == vim.fs.normalize(vim.fn.fnamemodify(b, ':p')):lower() end

--- Turn diff mode off in every window still showing `src`.
local function diffoff_source(src)
  for _, win in ipairs(vim.fn.win_findbuf(src)) do
    if vim.wo[win].diff then
      vim.api.nvim_win_call(win, function() vim.cmd 'diffoff' end)
    end
  end
end

--- Build the read-only scratch buffer from the downloaded file and start diffing.
local function open_diff(src, tmp_file, version)
  local src_win = vim.fn.bufwinid(src)
  if src_win == -1 then
    notify('Source buffer is no longer visible; diff cancelled', vim.log.levels.WARN)
    return
  end

  -- Re-running on the same file replaces the previous comparison.
  local old = vim.b[src].tfvc_diff_buf
  if old and vim.api.nvim_buf_is_valid(old) then
    vim.api.nvim_buf_delete(old, { force = true })
  end

  vim.api.nvim_set_current_win(src_win)
  vim.cmd 'leftabove vnew'
  local buf = vim.api.nvim_get_current_buf()
  vim.bo[buf].buftype = 'nofile' -- also keeps LSP (Roslyn) from attaching
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false

  local rel = tfvc.to_tf_path(vim.api.nvim_buf_get_name(src)):gsub('^' .. vim.pesc(tfvc.WORKSPACE_ROOT .. '\\'), ''):gsub('^%a:\\', ''):gsub('\\', '/')
  pcall(vim.api.nvim_buf_set_name, buf, 'tfvc://' .. version .. '/' .. rel)

  -- `++edit` lets Neovim detect encoding (BOM/UTF-8/...) and fileformat
  -- (CRLF) exactly as if the file were being edited. `:read` appends below
  -- line 1, so drop the initial empty line afterwards.
  vim.cmd('silent keepalt read ++edit ' .. vim.fn.fnameescape(tmp_file))
  vim.api.nvim_buf_set_lines(buf, 0, 1, false, {})

  vim.bo[buf].filetype = vim.bo[src].filetype
  vim.bo[buf].modified = false
  vim.bo[buf].modifiable = false
  vim.bo[buf].readonly = true

  vim.b[src].tfvc_diff_buf = buf
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      if vim.api.nvim_buf_is_valid(src) then
        vim.b[src].tfvc_diff_buf = nil
        diffoff_source(src)
      end
    end,
  })
  vim.keymap.set('n', 'q', function() vim.api.nvim_win_close(0, true) end, { buffer = buf, nowait = true, desc = 'Close TFVC diff' })

  vim.cmd 'diffthis'
  vim.api.nvim_set_current_win(src_win)
  vim.cmd 'diffthis'
end

--- Compare a file with its workspace version.
--- @param path string|nil file to compare; defaults to the current buffer.
---   When given and not already the current buffer, it is opened first.
function M.compare(path)
  if path and not same_path(path, vim.api.nvim_buf_get_name(0)) then
    vim.cmd.edit(vim.fn.fnameescape(path))
  end

  local src = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(src)
  if name == '' or vim.bo[src].buftype ~= '' then
    notify('Current buffer is not a file', vim.log.levels.WARN)
    return
  end
  if not tfvc.is_workspace_path(name) then
    notify('Not inside the TFVC workspace: ' .. name, vim.log.levels.WARN)
    return
  end

  local version = 'W'
  local tmp_dir = vim.fn.tempname()
  vim.fn.mkdir(tmp_dir, 'p')
  -- Keep the original file name (and extension) for the downloaded copy.
  -- Backslashes throughout, since the path goes to tf.exe's -output:.
  local tmp_file = tmp_dir:gsub('/', '\\') .. '\\' .. vim.fn.fnamemodify(name, ':t')

  notify('Fetching workspace version of ' .. vim.fn.fnamemodify(name, ':t') .. ' ...')
  tfvc.view(name, version, tmp_file, function(ok, out, err)
    if ok and vim.uv.fs_stat(tmp_file) then
      if vim.api.nvim_buf_is_valid(src) then
        open_diff(src, tmp_file, version)
      end
    else
      local msg = vim.trim(err ~= '' and err or out)
      notify(msg ~= '' and msg or 'tf view failed', vim.log.levels.ERROR)
    end
    vim.fn.delete(tmp_dir, 'rf')
  end)
end

return M
