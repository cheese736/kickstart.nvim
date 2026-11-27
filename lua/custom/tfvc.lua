-- TFVC (Team Foundation Version Control) CLI wrapper
-- Used by lua/kickstart/plugins/neo-tree.lua to run tf.exe against the
-- node under the cursor in the neo-tree filesystem window, by the TFVC tab
-- (lua/custom/tfvc_tree.lua), and by the InsertEnter checkout prompt at the
-- bottom of this file. init.lua requires this module at startup so that
-- prompt is registered even if neo-tree is never loaded.

local M = {}

local TF_EXE = 'D:\\Program Files\\Microsoft Visual Studio\\2022\\Enterprise\\Common7\\IDE\\CommonExtensions\\Microsoft\\TeamFoundation\\Team Explorer\\TF.exe'
local SUBST_PREFIX = 'D:\\Substitute\\W\\'
local WORKSPACE_PREFIX = 'W:\\'

local COLLECTION = 'http://192.168.3.237:8080/teamnexgencollection'
local WORKSPACE = 'MIS_3420'
-- Common parent of all of MIS_3420's working folders (`tf workfold`:
-- ...\SourceCode, ...\Devsite, ...\TeamNexgen.Surgery\Com.TeamNexgen.Surgery_Dev).
-- Not itself a mapped folder, so it can't be passed to tf as an itemspec;
-- it's only stripped from paths for display (TFVC tab, diff buffer names).
M.WORKSPACE_ROOT = 'W:\\Visual Studio 2022'

--- tf.exe writes its output in the console code page (cp950/Big5 on this
--- machine, even for -format:xml), while Neovim works in UTF-8. Convert so
--- Chinese messages and paths aren't mojibake.
--- @param s string
--- @return string
local function decode(s)
  if s == '' then
    return s
  end
  return vim.iconv(s, 'cp950', 'utf-8') or s
end

--- Convert a physical path (D:\Substitute\W\...) to the TFVC workspace path (W:\...).
function M.to_tf_path(path)
  local prefix = vim.pesc(SUBST_PREFIX)
  local converted = path:gsub('^' .. prefix, WORKSPACE_PREFIX)
  return converted
end

--- The reverse: a W:\... path back to its physical D:\Substitute\W\... path
--- (slashes normalized, drive letter case-insensitive); nil if not under W:\.
--- @param path string
--- @return string?
function M.to_physical_path(path)
  local p = path:gsub('/', '\\')
  if p:sub(1, #WORKSPACE_PREFIX):lower() == WORKSPACE_PREFIX:lower() then return SUBST_PREFIX .. p:sub(#WORKSPACE_PREFIX + 1) end
end

--- Whether a physical path lives inside the TFVC-substituted workspace
--- (and thus `to_tf_path`/`checkout` etc. make sense to call on it).
--- @param path string
function M.is_tfvc_path(path) return path:sub(1, #SUBST_PREFIX):lower() == SUBST_PREFIX:lower() end

--- Like `is_tfvc_path`, but also accepts paths already in the W:\ form
--- (e.g. a buffer opened through a W:\ path, the form `tf status` reports).
--- @param path string
function M.is_workspace_path(path) return M.is_tfvc_path(path) or path:sub(1, #WORKSPACE_PREFIX):lower() == WORKSPACE_PREFIX:lower() end

--- Run `tf <args>` asynchronously and notify with the result.
--- @param args string[]
--- @param on_exit fun(ok: boolean, stdout: string, stderr: string)|nil
function M.run(args, on_exit)
  local cmd = { TF_EXE }
  vim.list_extend(cmd, args)

  vim.system(cmd, { text = true }, function(result)
    local ok = result.code == 0
    vim.schedule(function()
      local stdout, stderr = decode(result.stdout or ''), decode(result.stderr or '')
      local out = vim.trim(stdout .. stderr)
      vim.notify(out ~= '' and out or ('tf ' .. table.concat(args, ' ')), ok and vim.log.levels.INFO or vim.log.levels.ERROR, { title = 'TFVC' })
      if on_exit then
        on_exit(ok, stdout, stderr)
      end
    end)
  end)
end

--- Run `tf <args>` asynchronously without notifying (caller handles the result).
--- @param args string[]
--- @param on_exit fun(ok: boolean, stdout: string, stderr: string)
function M.run_raw(args, on_exit)
  local cmd = { TF_EXE }
  vim.list_extend(cmd, args)

  vim.system(cmd, { text = true }, function(result)
    vim.schedule(function()
      on_exit(result.code == 0, decode(result.stdout or ''), decode(result.stderr or ''))
    end)
  end)
end

local function chg_label(chg)
  local label = ''
  if chg:find 'Delete' then
    label = label .. 'D'
  end
  if chg:find 'Add' then
    label = label .. 'A'
  end
  if chg:find 'Rename' then
    label = label .. 'R'
  end
  if chg:find 'Edit' then
    label = label .. 'E'
  end
  if chg:find 'Encoding' and label == '' then
    label = label .. 'C'
  end
  return label ~= '' and label or '?'
end

local xml_entities = { lt = '<', gt = '>', quot = '"', apos = "'", amp = '&' }

--- Decode the escapes XML uses in attribute values (`&amp;`, `&#39;`, ...).
local function xml_unescape(s)
  return (
    s:gsub('&(#?)(x?)(%w+);', function(num, hex, name)
      if num == '#' then
        local code = tonumber(name, hex == 'x' and 16 or 10)
        return code and vim.fn.nr2char(code) or nil
      end
      return xml_entities[hex .. name]
    end)
  )
end

--- List all pending changes in the TFVC workspace.
--- No itemspec: with `-workspace:` alone, tf reports every pending change in
--- that workspace, across all of its working folders.
--- Each change: `local_path` (W:\...), `item` (server path), `item_type`
--- ('File' or 'Folder'), `chg` (e.g. 'Edit Lock') and its short `label`.
--- @param on_done fun(changes: table[]|nil, err: string|nil)
function M.list_pending_changes(on_done)
  local args = {
    'status',
    '-format:xml',
    '-collection:' .. COLLECTION,
    '-workspace:' .. WORKSPACE,
  }
  M.run_raw(args, function(ok, out, err)
    if not ok then
      on_done(nil, vim.trim(err ~= '' and err or out))
      return
    end
    local changes = {}
    for line in out:gmatch '[^\r\n]+' do
      local attrs_str = line:match '<PendingChange%s+(.-)%s*/>'
      if attrs_str then
        local chg, local_path, item, item_type
        for key, value in attrs_str:gmatch '(%w+)="([^"]-)"' do
          value = xml_unescape(value)
          if key == 'chg' then
            chg = value
          elseif key == 'local' then
            local_path = value
          elseif key == 'item' then
            item = value
          elseif key == 'type' then
            item_type = value
          end
        end
        if local_path then
          table.insert(changes, {
            local_path = local_path,
            item = item,
            item_type = item_type,
            chg = chg or '',
            label = chg_label(chg or ''),
          })
        end
      end
    end
    on_done(changes, nil)
  end)
end

--- Checkin multiple files in one call.
--- @param paths string[]
--- @param comment string the comment, or '@' .. path of a file holding it (multi-line)
--- @param on_done fun(ok: boolean, stdout: string, stderr: string)|nil
function M.checkin_many(paths, comment, on_done)
  local args = { 'checkin' }
  vim.list_extend(args, paths)
  vim.list_extend(args, { '-comment:' .. comment, '-noprompt', '-collection:' .. COLLECTION, '-workspace:' .. WORKSPACE })
  M.run(args, on_done)
end

--- Undo the pending changes of several items in one call. `-noprompt`:
--- callers confirm first.
--- @param paths string[] local paths as `tf status` reports them (W:\...)
--- @param on_done fun(ok: boolean, stdout: string, stderr: string)|nil
function M.undo_many(paths, on_done)
  local args = { 'undo' }
  vim.list_extend(args, paths)
  table.insert(args, '-noprompt')
  M.run(args, on_done)
end

--- Download one version of a file from the server into `out_file`.
--- Uses `-output:` (raw bytes) rather than `-console`, so the content isn't
--- run through the console code page (keeps UTF-8/BOM/Big5 intact).
--- `-collection:` is deliberately omitted: with a local W:\ itemspec tf
--- resolves the workspace from the path and only warns that it ignores it.
--- @param path string local file path (D:\Substitute\W\... or W:\...)
--- @param version string versionspec, e.g. 'W' (workspace version) or 'T' (latest)
--- @param out_file string
--- @param on_done fun(ok: boolean, stdout: string, stderr: string)
function M.view(path, version, out_file, on_done)
  M.run_raw({ 'view', M.to_tf_path(path), '-version:' .. version, '-output:' .. out_file, '-noprompt' }, on_done)
end

local function with_recursive(args, node_type)
  if node_type == 'directory' then
    table.insert(args, '-recursive')
  end
  return args
end

function M.status(path, node_type, on_done)
  local tf_path = M.to_tf_path(path)
  M.run(with_recursive({ 'status', tf_path }, node_type), function(ok, out, err)
    if on_done then
      on_done(ok, out, err)
    end
  end)
end

function M.checkout(path, node_type, on_done)
  local tf_path = M.to_tf_path(path)
  M.run(with_recursive({ 'edit', tf_path }, node_type), on_done)
end

function M.checkin(path, node_type, on_done)
  local tf_path = M.to_tf_path(path)
  vim.ui.input({ prompt = 'Checkin comment: ' }, function(comment)
    if comment == nil or vim.trim(comment) == '' then
      vim.notify('TFVC checkin cancelled', vim.log.levels.WARN, { title = 'TFVC' })
      return
    end
    local args = with_recursive({ 'checkin', tf_path, '-comment:' .. comment, '-noprompt' }, node_type)
    M.run(args, on_done)
  end)
end

function M.undo(path, node_type, on_done)
  local tf_path = M.to_tf_path(path)
  local choice = vim.fn.confirm('Undo changes to ' .. path .. '?', '&Yes\n&No', 2)
  if choice ~= 1 then
    return
  end
  M.run(with_recursive({ 'undo', tf_path }, node_type), on_done)
end

function M.delete(path, node_type, on_done)
  local tf_path = M.to_tf_path(path)
  local choice = vim.fn.confirm('TFVC delete ' .. path .. '? This removes it from disk and pends a delete.', '&Yes\n&No', 2)
  if choice ~= 1 then
    return
  end
  M.run(with_recursive({ 'delete', tf_path }, node_type), on_done)
end

-- Prompt to check out the current file whenever Insert mode is entered
-- while it's still read-only. Vim's 'readonly' only blocks `:w` (you can
-- still type into a readonly buffer), so without this you'd happily type
-- for a while before discovering — at save time — that you never checked
-- the file out.
vim.api.nvim_create_autocmd('InsertEnter', {
  group = vim.api.nvim_create_augroup('tfvc-checkout-prompt', { clear = true }),
  callback = function(event)
    if vim.bo[event.buf].buftype ~= '' or not vim.bo[event.buf].readonly then
      return
    end

    local path = vim.api.nvim_buf_get_name(event.buf)
    if path == '' or not M.is_tfvc_path(path) then
      return
    end

    -- Deliberately asks every time: as long as 'readonly' stays true (i.e.
    -- checkout hasn't happened yet), re-entering Insert mode re-prompts.
    vim.schedule(function()
      local choice = vim.fn.confirm('File is read-only. Run TFVC checkout?', '&Yes\n&No', 1)
      if choice ~= 1 then
        -- Declined: back out of Insert mode rather than leaving them typing
        -- into a buffer they just said they don't want checked out.
        vim.cmd 'stopinsert'
        return
      end

      M.checkout(path, 'file', function(ok)
        if not ok or not vim.api.nvim_buf_is_valid(event.buf) then
          return
        end
        vim.schedule(function()
          -- Leave Insert mode first so Neovim's own InsertLeave handler
          -- aborts any in-flight LSP inline-completion request before we
          -- reload the buffer out from under it — otherwise a response that
          -- arrives after `edit!` indexes stale per-client state and crashes
          -- (vim.lsp.inline_completion.lua's Completor:handler).
          if vim.api.nvim_get_current_buf() == event.buf then
            vim.cmd 'stopinsert'
          end
          -- Reload so 'readonly' is re-evaluated against the now-writable file.
          vim.api.nvim_buf_call(event.buf, function() vim.cmd 'edit!' end)
          if vim.api.nvim_get_current_buf() == event.buf then
            vim.cmd.startinsert()
          end
        end)
      end)
    end)
  end,
})

-- 先前的做法（除錯器 subst 修正，見 kickstart/plugins/debug.lua）把 v:oldfiles 改寫成
-- W:\... 並存進 shada，從 <leader>s. 開會得到 W: buffer。換回 D:\ 並去重，保留先出現的順序。
-- shada 在 init.lua 跑完之後才讀入，所以要等 VimEnter。（原本在 debug.lua，該檔改為按除錯鍵
-- 時才載入後移到這裡，確保啟動時一定會註冊。）
vim.api.nvim_create_autocmd('VimEnter', {
  group = vim.api.nvim_create_augroup('subst-real-oldfiles', { clear = true }),
  once = true,
  callback = function()
    local seen, files = {}, {}
    for _, f in ipairs(vim.v.oldfiles) do
      local p = M.to_physical_path(f) or f
      if not seen[p:lower()] then
        seen[p:lower()] = true
        files[#files + 1] = p
      end
    end
    vim.v.oldfiles = files
  end,
})

return M
