-- neo-tree source "tfvc": the workspace's TFVC pending changes as a tree,
-- like Visual Studio Team Explorer's Pending Changes pane. Registered in
-- kickstart/plugins/neo-tree.lua (the TFVC tab of the source selector);
-- opened with <leader>vp, or Tp in the Files tab.
--
-- Keys, on top of the usual neo-tree ones (<CR> open, / filter, P preview,
-- z collapse all, < > switch tabs, ? help):
--   <Space>  include/exclude the change under the cursor (on a folder: every
--            change below it; on the header line: everything)
--   a        include/exclude everything
--   c        check in the included changes (the comment is typed in a buffer)
--   d        diff with the workspace version
--   u        undo the change(s) under the cursor (asks first)
--
-- `tf status` takes ~0.9 s, so every open/refresh draws the last known list
-- right away (the header says it's updating) and redraws when tf returns.
-- Excluded changes are remembered across sessions, keyed by server path, in
-- stdpath('state')/tfvc-excluded.json. An entry is dropped once its change is
-- gone (checked in / undone), so a later checkout starts out included again,
-- the way Visual Studio's Excluded Changes list behaves.

local cc = require 'neo-tree.sources.common.commands'
local common_components = require 'neo-tree.sources.common.components'
local highlights = require 'neo-tree.ui.highlights'
local manager = require 'neo-tree.sources.manager'
local renderer = require 'neo-tree.ui.renderer'
local tfvc = require 'custom.tfvc'

local NAME = 'tfvc'

local M = {
  name = NAME,
  display_name = vim.g.have_nerd_font and ' 󰘬 TFVC ' or ' TFVC ',
}

local function notify(msg, level) vim.notify(msg, level or vim.log.levels.INFO, { title = 'TFVC' }) end

-- [[ Pending changes ]]

---@class TfvcChange
---@field key string lower-cased server path ($/...), or the local path if tf didn't report one
---@field local_path string W:\... as `tf status` reports it; what tf commands take
---@field path string the physical D:\Substitute\W\... path, which is what nvim uses
---@field chg string tf's change types, e.g. 'Edit Lock'
---@field label string short form shown in the tree, e.g. 'E'
---@field is_folder boolean

local data = {
  changes = nil, ---@type TfvcChange[]? nil until the first `tf status` returns
  by_key = {}, ---@type table<string, TfvcChange>
  error = nil, ---@type string?
}

local excluded_file = vim.fs.joinpath(vim.fn.stdpath 'state', 'tfvc-excluded.json')
local excluded ---@type table<string, true>? loaded on first use

local function get_excluded()
  if not excluded then
    excluded = {}
    local f = io.open(excluded_file, 'r')
    if f then
      local ok, keys = pcall(vim.json.decode, f:read '*a')
      f:close()
      if ok and type(keys) == 'table' then
        for _, key in ipairs(keys) do
          excluded[key] = true
        end
      end
    end
  end
  return excluded
end

local function save_excluded()
  local keys = vim.tbl_keys(get_excluded())
  table.sort(keys)
  local f = io.open(excluded_file, 'w')
  if not f then return notify('無法寫入 ' .. excluded_file, vim.log.levels.WARN) end
  f:write(vim.json.encode(keys))
  f:close()
end

local function is_included(c) return not get_excluded()[c.key] end

local function set_included(changes, included)
  local ex = get_excluded()
  for _, c in ipairs(changes) do
    ex[c.key] = (not included) or nil
  end
  save_excluded()
end

local function set_changes(changes)
  data.changes, data.by_key = {}, {}
  for _, ch in ipairs(changes) do
    local c = {
      key = (ch.item or ch.local_path):lower(),
      local_path = ch.local_path,
      path = tfvc.to_physical_path(ch.local_path) or ch.local_path,
      chg = ch.chg,
      label = ch.label,
      is_folder = ch.item_type == 'Folder',
    }
    table.insert(data.changes, c)
    data.by_key[c.key] = c
  end
  -- Forget exclusions whose change is gone (see the header comment).
  local ex, dropped = get_excluded(), false
  for key in pairs(ex) do
    if not data.by_key[key] then
      ex[key] = nil
      dropped = true
    end
  end
  if dropped then save_excluded() end
end

-- [[ Paths ]]

local function root_path() return tfvc.to_physical_path(tfvc.WORKSPACE_ROOT) or tfvc.WORKSPACE_ROOT end

--- Whether `path` is `dir` itself or lies below it (case-insensitive).
local function is_under(path, dir)
  path, dir = path:lower(), dir:lower()
  return path == dir or path:sub(1, #dir + 1) == dir .. '\\'
end

local function relative(path)
  local root = root_path()
  if #path > #root and is_under(path, root) then return path:sub(#root + 2) end
  return path
end

-- [[ Tree ]]

--- Build the neo-tree items: folders, then files, with chains of single-child
--- folders merged into one node (like neo-tree's group_empty_dirs), since the
--- working folders sit 6+ levels deep. Nodes only carry their change's key
--- (extra.tfvc_key): neo-tree's filter works on deep copies of the tree, so
--- the actual state lives in `data` and the exclusion list.
local function build_tree()
  local root_dir = root_path()
  local root = { id = root_dir, name = root_dir, path = root_dir, type = 'directory', loaded = true, children = {}, extra = { search_path = '' } }
  local dirs = { [root_dir:lower()] = root }

  local function get_dir(path) -- `path` is root_dir or below it
    local key = path:lower()
    if not dirs[key] then
      local parent, name = path:match '^(.*)\\([^\\]+)$'
      dirs[key] = { id = path, name = name, path = path, type = 'directory', loaded = true, children = {}, extra = { search_path = relative(path) } }
      table.insert(get_dir(parent).children, dirs[key])
    end
    return dirs[key]
  end

  for _, c in ipairs(data.changes or {}) do
    local inside = #c.path > #root_dir and is_under(c.path, root_dir)
    if c.is_folder and inside then
      get_dir(c.path).extra.tfvc_key = c.key
    else
      local parent, name = c.path:match '^(.*)\\([^\\]+)$'
      table.insert((inside and get_dir(parent) or root).children, {
        id = c.path,
        name = inside and name or c.path,
        path = c.path,
        type = c.is_folder and 'directory' or 'file',
        loaded = true,
        children = c.is_folder and {} or nil,
        extra = { tfvc_key = c.key, search_path = relative(c.path) },
      })
    end
  end

  local function arrange(dir)
    for i, child in ipairs(dir.children) do
      if child.type == 'directory' then
        -- A folder with a pending change of its own keeps its own node.
        while #child.children == 1 and child.children[1].type == 'directory' and not child.extra.tfvc_key do
          local only = child.children[1]
          only.name = child.name .. '\\' .. only.name
          child = only
        end
        dir.children[i] = child
        arrange(child)
      end
    end
    table.sort(dir.children, function(a, b)
      if (a.type == 'directory') ~= (b.type == 'directory') then return a.type == 'directory' end
      return a.name:lower() < b.name:lower()
    end)
  end
  arrange(root)

  local expanded = {}
  local function collect(dir)
    table.insert(expanded, dir.id)
    for _, child in ipairs(dir.children) do
      if child.type == 'directory' then collect(child) end
    end
  end
  collect(root)
  return root, expanded
end

local function render(state)
  local root, expanded = build_tree()
  state.path = root.path
  -- Everything expanded, like Team Explorer; `z` collapses.
  state.default_expanded_nodes = expanded
  renderer.show_nodes({ root }, state)
end

-- [[ Loading ]]

local fetching, refetch = false, false
local waiting = {} ---@type table<table, true> states to redraw when `tf status` returns

local function fetch()
  fetching, refetch = true, false
  tfvc.list_pending_changes(function(changes, err)
    -- Asked again while tf was running (e.g. right after an undo): this
    -- result may already be stale, so get a fresh one.
    if refetch then return fetch() end
    fetching = false
    if err then
      data.error = err
      notify(err, vim.log.levels.ERROR)
    else
      data.error = nil
      set_changes(changes)
    end
    local states = waiting
    waiting = {}
    for state in pairs(states) do
      state.tfvc_loading = false
      if renderer.window_exists(state) then
        -- Keep the cursor on the same node across the redraw.
        local ok, node = pcall(state.tree.get_node, state.tree)
        if ok and node then renderer.position.set(state, node:get_id()) end
        render(state)
      else
        state.dirty = true -- closed while tf was running; don't pop it back up
      end
    end
  end)
end

function M.navigate(state, _, path_to_reveal, callback)
  state.dirty = false
  if path_to_reveal then renderer.position.set(state, path_to_reveal) end
  -- Draw what we already have (this also opens the window), then refresh.
  state.tfvc_loading = true
  render(state)
  if type(callback) == 'function' then vim.schedule(callback) end

  waiting[state] = true
  if fetching then
    refetch = true
  else
    fetch()
  end
end

function M.refresh() manager.refresh(NAME) end

function M.setup() end

-- [[ Components ]]

local change_highlight = {
  A = highlights.GIT_ADDED,
  C = highlights.GIT_MODIFIED,
  D = highlights.GIT_DELETED,
  E = highlights.GIT_MODIFIED,
  R = highlights.GIT_RENAMED,
}

---@return TfvcChange?
local function change_of(node)
  local key = node.extra and node.extra.tfvc_key
  return key and data.by_key[key]
end

local function header(state)
  local text = 'TFVC 待簽入'
  if data.changes then
    local included = #vim.tbl_filter(is_included, data.changes)
    text = #data.changes == 0 and text .. '：沒有變更' or ('%s %d/%d'):format(text, included, #data.changes)
  end
  if state.tfvc_loading then
    text = text .. (data.changes and '（更新中…）' or '：讀取中…')
  elseif data.error then
    text = text .. '（讀取失敗）'
  end
  return text
end

--- Fit a (possibly merged) folder name into `width` cells: `first\…\last`,
--- else `…\last`, else the end of `last`, since the end of a path is what
--- tells folders apart.
local function fit(s, width)
  local function fits(t) return vim.fn.strdisplaywidth(t) <= width end
  if not width or fits(s) then return s end
  local first, last = s:match '^([^\\]+)\\.+\\([^\\]+)$'
  if first and fits(first .. '\\…\\' .. last) then return first .. '\\…\\' .. last end
  last = s:match '[^\\]+$'
  if last ~= s and fits('…\\' .. last) then return '…\\' .. last end
  local skip, nchars = 0, vim.fn.strchars(last)
  while skip < nchars and vim.fn.strdisplaywidth(vim.fn.strcharpart(last, skip)) > width - 1 do
    skip = skip + 1
  end
  return '…' .. vim.fn.strcharpart(last, skip)
end

M.components = vim.tbl_extend('force', common_components, {
  tfvc_checkbox = function(_, node)
    local c = change_of(node)
    if not c then return end
    local included = is_included(c)
    return { text = included and '[x]' or '[ ]', highlight = included and highlights.FILE_NAME or highlights.DIM_TEXT }
  end,

  tfvc_change = function(_, node)
    local c = change_of(node)
    if not c then return end
    return { text = c.label, highlight = change_highlight[c.label:sub(1, 1)] or highlights.GIT_CONFLICT }
  end,

  name = function(_, node, state, remaining_width)
    if node:get_depth() == 1 then return { text = header(state), highlight = highlights.ROOT_NAME } end
    local is_dir = node.type == 'directory'
    local c = change_of(node)
    local hl = is_dir and highlights.DIRECTORY_NAME or highlights.FILE_NAME
    if c and not is_included(c) then hl = highlights.DIM_TEXT end
    return { text = is_dir and fit(node.name, remaining_width) or node.name, highlight = hl }
  end,
})

-- [[ Commands ]]

--- The changes a command on `node` acts on: the header line means all of
--- them, a folder everything below it, a file just itself.
---@return TfvcChange[]
local function changes_under(node)
  if not node or not data.changes then return {} end
  if node:get_depth() == 1 then return data.changes end
  if node.type ~= 'directory' then return { change_of(node) } end
  return vim.tbl_filter(function(c) return is_under(c.path, node.path) end, data.changes)
end

--- After a checkin/undo, reload the files' unmodified buffers so 'readonly'
--- (which drives the checkout prompt in tfvc.lua) and undone content are
--- picked up; modified ones get the usual "changed on disk" check instead.
local function reload_buffers(paths)
  local wanted = {}
  for _, p in ipairs(paths) do
    wanted[vim.fs.normalize(p):lower()] = true
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if
      name ~= ''
      and vim.api.nvim_buf_is_loaded(buf)
      and vim.bo[buf].buftype == ''
      and wanted[vim.fs.normalize(tfvc.to_physical_path(name) or name):lower()]
    then
      if vim.bo[buf].modified then
        vim.cmd.checktime(buf)
      else
        vim.api.nvim_buf_call(buf, function() vim.cmd 'silent! edit' end)
      end
    end
  end
end

local COMMENT_BUF = 'tfvc://checkin-comment'
local last_comment ---@type string? comment of a checkin that failed, offered again next time
local submitting = false

local function submit(comment, changes, buf)
  local file = vim.fn.tempname() .. '.txt'
  local f = io.open(file, 'wb')
  if not f then return notify('無法寫入暫存檔 ' .. file, vim.log.levels.ERROR) end
  -- UTF-8 with a BOM so tf doesn't read it as Big5; CRLF line breaks.
  f:write('\239\187\191' .. (comment:gsub('\n', '\r\n')))
  f:close()

  submitting, last_comment = true, comment
  notify(('簽入 %d 個變更…'):format(#changes))
  tfvc.checkin_many(vim.tbl_map(function(c) return c.local_path end, changes), '@' .. file, function(ok)
    submitting = false
    os.remove(file)
    if not ok then return end -- tfvc.run already showed tf's error; the comment is kept for the next `c`
    last_comment = nil
    for _, win in ipairs(vim.fn.win_findbuf(buf)) do
      pcall(vim.api.nvim_win_close, win, true)
    end
    reload_buffers(vim.tbl_map(function(c) return c.path end, changes))
    require('neo-tree.command').execute { source = NAME }
  end)
end

--- Git-commit style: the comment is typed into a buffer and sent on :w;
--- lines starting with # (the list of files) are dropped, and an empty
--- comment cancels.
local function open_comment_buffer(changes)
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(b) == COMMENT_BUF then vim.api.nvim_buf_delete(b, { force = true }) end
  end

  local lines = last_comment and vim.split(last_comment, '\n') or { '' }
  vim.list_extend(lines, {
    '',
    '# 輸入簽入註解後 :w（或 :wq）送出；註解留空或用 :q! 離開則取消。',
    '# 以 # 開頭的行不會送出。',
    ('# 將簽入 %d 個變更：'):format(#changes),
  })
  for _, c in ipairs(changes) do
    table.insert(lines, ('#   %-2s %s'):format(c.label, relative(c.path)))
  end

  vim.cmd 'botright new'
  local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  vim.api.nvim_win_set_height(win, math.min(#lines + 1, 15))
  vim.bo[buf].buftype = 'acwrite'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.api.nvim_buf_set_name(buf, COMMENT_BUF)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modified = false
  vim.cmd [[syntax match Comment /^#.*/]]
  vim.api.nvim_set_option_value('winbar', ' TFVC 簽入註解　:wq 送出　:q! 取消', { win = win, scope = 'local' })

  vim.api.nvim_create_autocmd('BufWriteCmd', {
    buffer = buf,
    callback = function()
      local kept = vim.tbl_filter(function(l) return not l:match '^#' end, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
      local comment = vim.trim(table.concat(kept, '\n'))
      vim.bo[buf].modified = false
      if comment == '' then return notify('註解是空的，已取消簽入', vim.log.levels.WARN) end
      if submitting then return notify('上一個簽入還在進行中', vim.log.levels.WARN) end
      submit(comment, changes, buf)
    end,
  })

  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  vim.cmd 'startinsert!'
end

local function toggle(state, changes)
  if #changes == 0 then return end
  local any_excluded = vim.iter(changes):any(function(c) return not is_included(c) end)
  set_included(changes, any_excluded)
  renderer.redraw(state)
end

-- Names must differ from the T-prefixed tfvc_* commands that neo-tree.lua
-- also gives this source: commands from the user config replace a source's
-- own commands of the same name.
M.commands = {}

function M.commands.include_toggle(state) toggle(state, changes_under(state.tree:get_node())) end

function M.commands.include_toggle_all(state) toggle(state, data.changes or {}) end

function M.commands.checkin_included(state)
  if state.tfvc_loading then return notify('清單還在更新，請稍候再簽入', vim.log.levels.WARN) end
  local changes = vim.tbl_filter(is_included, data.changes or {})
  if #changes == 0 then return notify('沒有勾選任何變更', vim.log.levels.WARN) end
  -- Leave the tree first: a neo-tree float can't be split from.
  if vim.api.nvim_win_get_config(state.winid).relative ~= '' then
    renderer.close(state)
  else
    vim.cmd.wincmd 'p'
  end
  open_comment_buffer(changes)
end

function M.commands.diff_with_workspace(state)
  local node = state.tree:get_node()
  local c = node and change_of(node)
  if not (c and node.type == 'file') then return notify('請把游標移到檔案上', vim.log.levels.WARN) end
  if c.chg:find 'Add' then return notify('新增的檔案還沒有工作區版本可以比較', vim.log.levels.WARN) end
  if c.chg:find 'Delete' then return notify('已刪除的檔案無法比較', vim.log.levels.WARN) end
  -- Open the file in the editor window first (this also closes the float).
  state.commands.open(state)
  vim.schedule(function() require('custom.tfvc_diff').compare(c.path) end)
end

function M.commands.undo_changes(state)
  local changes = changes_under(state.tree:get_node())
  if #changes == 0 then return end
  local lines = {}
  for i, c in ipairs(changes) do
    if i > 10 then
      table.insert(lines, ('  …以及另外 %d 個'):format(#changes - 10))
      break
    end
    table.insert(lines, ('  %-2s %s'):format(c.label, relative(c.path)))
  end
  if vim.fn.confirm(('復原以下 %d 個變更？\n%s'):format(#changes, table.concat(lines, '\n')), '&Yes\n&No', 2) ~= 1 then return end
  tfvc.undo_many(vim.tbl_map(function(c) return c.local_path end, changes), function()
    reload_buffers(vim.tbl_map(function(c) return c.path end, changes))
    manager.refresh(NAME)
  end)
end

function M.commands.refresh() manager.refresh(NAME) end

function M.commands.filter(state) require('neo-tree.sources.common.filters').show_filter(state, true) end

function M.commands.filter_on_submit(state) require('neo-tree.sources.common.filters').show_filter(state, true, true) end

-- The generic tree/window commands (open, preview, folding, help, ...).
for _, pattern in ipairs { 'node', '^open', 'window_picker', 'preview', '_source$', '^show_', '^cancel$', '^close_window$', '^toggle_auto_expand_width$' } do
  cc._add_common_commands(M.commands, pattern)
end

M.default_config = {
  renderers = {
    directory = { { 'indent' }, { 'tfvc_checkbox' }, { 'tfvc_change' }, { 'icon' }, { 'name' } },
    file = { { 'indent' }, { 'tfvc_checkbox' }, { 'tfvc_change' }, { 'icon' }, { 'name' } },
  },
  window = {
    popup = { title = function() return 'Neo-tree TFVC' end },
    mappings = {
      ['<space>'] = { 'include_toggle', desc = '勾選/取消（資料夾：底下全部）' },
      ['a'] = { 'include_toggle_all', desc = '全部勾選/取消' },
      ['c'] = { 'checkin_included', desc = '簽入已勾選的變更' },
      ['d'] = { 'diff_with_workspace', desc = '與工作區版本比較' },
      ['u'] = { 'undo_changes', desc = '復原變更' },
      ['/'] = 'filter',
      ['f'] = 'filter_on_submit',
      ['i'] = 'show_file_details',
      -- File operations from the global mappings make no sense here.
      ['A'] = 'noop',
      ['r'] = 'noop',
      ['y'] = 'noop',
      ['x'] = 'noop',
      ['p'] = 'noop',
      ['m'] = 'noop',
      ['<C-r>'] = 'noop',
    },
  },
}

return M
