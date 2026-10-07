-- debug.lua
--
-- Debugging with nvim-dap + nvim-dap-ui, configured for C#/.NET via
-- netcoredbg. netcoredbg itself is installed by mason-tool-installer (see
-- `ensure_installed` in lua/custom/plugins/lspconfig.lua); the adapter and
-- launch configuration are defined at the bottom of this file.

-- subst 磁碟路徑修正（讓 netcoredbg 中斷點綁得上）
--
-- 背景：W: 是用 `subst W: D:\Substitute\W` 建出來的虛擬磁碟。Visual Studio / dotnet build
-- 都是從 W:\ 建置，所以 PDB 裡記的原始碼路徑是 W:\...。
--
-- 問題：netcoredbg 用「路徑字串」比對中斷點與 PDB，只要前綴不同（D:\Substitute\W\ vs W:\）
-- 中斷點就永遠停在 pending。而終端機會把起始目錄解成真實路徑，nvim 裡的 cwd、buffer 名稱都是 D:\...，
-- nvim-dap 的 setBreakpoints 又直接拿 buffer 名稱當 source.path 送出。
--
-- 已試過但無效：
--   - launch 設定的 sourceFileMap（兩個方向都試過），netcoredbg 不會用它來比對中斷點。
--   - 把 nvim 裡的 cwd / buffer 名稱整個改成 W:：buffer 改名後 Roslyn 以 W: 的 root_dir 再起一個 client，
--     與原本 D: 的 client 同時掛在 buffer 上（CodeLens 重複），tfvc.lua 等也都得跟著認 W: 路徑。
--
-- 做法：nvim 內部一律維持 D:\ 真實路徑，只在與除錯器溝通時轉換（送出 D: → W:、收到 W: → D:），
-- 實作在下方 dap.adapters.coreclr 附近。
local subst_real_prefix = 'D:\\Substitute\\W\\' -- 結尾含反斜線，避免誤配到 D:\Substitute\Wxxx
local subst_prefix = 'W:\\'

-- 把 path 的 from 前綴換成 to；不在 from 底下的路徑回傳 nil。
-- 先統一成反斜線、比對時忽略大小寫（Windows 路徑不分大小寫）。
local function swap_prefix(path, from, to)
  local p = path:gsub('/', '\\')
  if p:lower():sub(1, #from) == from:lower() then return to .. p:sub(#from + 1) end
end

local function to_subst(path) return swap_prefix(path, subst_real_prefix, subst_prefix) end
local function to_real(path) return swap_prefix(path, subst_prefix, subst_real_prefix) end

-- 先前的做法把 v:oldfiles 改寫成 W:\...並存進 shada，從 <leader>s. 開會得到 W: buffer。
-- 換回 D:\ 並去重，保留先出現的順序。shada 在 init.lua 跑完之後才讀入，所以要等 VimEnter。
vim.api.nvim_create_autocmd('VimEnter', {
  group = vim.api.nvim_create_augroup('subst-real-oldfiles', { clear = true }),
  once = true,
  callback = function()
    local seen, files = {}, {}
    for _, f in ipairs(vim.v.oldfiles) do
      local p = to_real(f) or f
      if not seen[p:lower()] then
        seen[p:lower()] = true
        files[#files + 1] = p
      end
    end
    vim.v.oldfiles = files
  end,
})

vim.pack.add {
  'https://github.com/mfussenegger/nvim-dap',
  'https://github.com/rcarriga/nvim-dap-ui',
  'https://github.com/nvim-neotest/nvim-nio',
}

-- Basic debugging keymaps, feel free to change to your liking!
vim.keymap.set('n', '<F5>', function() require('dap').continue() end, { desc = 'Debug: Start/Continue' })
vim.keymap.set('n', '<F11>', function() require('dap').step_into() end, { desc = 'Debug: Step Into' })
vim.keymap.set('n', '<F10>', function() require('dap').step_over() end, { desc = 'Debug: Step Over' })
vim.keymap.set('n', '<F9>', function() require('dap').step_out() end, { desc = 'Debug: Step Out' })
vim.keymap.set('n', '<leader>b', function() require('dap').toggle_breakpoint() end, { desc = 'Debug: Toggle Breakpoint' })
vim.keymap.set('n', '<leader>B', function() require('dap').set_breakpoint(vim.fn.input 'Breakpoint condition: ') end, { desc = 'Debug: Set Breakpoint' })
vim.keymap.set('n', '<leader>dx', function() require('dap').terminate() end, { desc = 'Debug: Stop' })
vim.keymap.set('n', '<leader>dX', function() require('dap').clear_breakpoints() end, { desc = 'Debug: Clear all breakpoints' })
-- 跳回目前停下的 frame（看別的檔案後回到執行位置）
vim.keymap.set('n', '<leader>dc', function() require('dap').focus_frame() end, { desc = 'Debug: Go to current frame' })

-- dapui 不自動開啟，需要時以畫面中央浮動視窗顯示變數（scopes）；在視窗內按 q / <Esc> 關閉。
-- 需要有進行中的 debug session，否則 dapui 會提示 No active debug session。
local function toggle_dapui_float()
  require('dapui').float_element('scopes', {
    width = math.floor(vim.o.columns * 0.6),
    height = math.floor(vim.o.lines * 0.6),
    enter = true,
    position = 'center',
  })
end
vim.keymap.set('n', '<F7>', toggle_dapui_float, { desc = 'Debug: Variables (float)' })

local dap = require 'dap'
local dapui = require 'dapui'

-- Dap UI setup
-- For more information, see |:help nvim-dap-ui|
---@diagnostic disable-next-line: missing-fields
dapui.setup {
  -- Set icons to characters that are more likely to work in every terminal.
  --    Feel free to remove or use ones that you like more! :)
  --    Don't feel like these are good choices.
  -- icons = { expanded = '▾', collapsed = '▸', current_frame = '*' },
  ---@diagnostic disable-next-line: missing-fields
  -- controls = {
  --   icons = {
  --     pause = '⏸',
  --     play = '▶',
  --     step_into = '⏎',
  --     step_over = '⏭',
  --     step_out = '⏮',
  --     step_back = 'b',
  --     run_last = '▶▶',
  --     terminate = '⏹',
  --     disconnect = '⏏',
  --   },
  -- },

  -- ramboe's minimal ui, see https://www.youtube.com/watch?v=UCA_OqPvBrs
  expand_lines = true,
  floating = { border = 'rounded' },

  -- Set dapui window
  render = {
    max_type_length = 60,
    max_value_lines = 200,
  },
  -- Only one layout: just the "scope" (variables) list at the bottom
  layouts = {
    {
      elements = {
        { id = 'scopes', size = 1.0 },
      },
      size = 15,
      position = 'bottom',
    },
  },
}

vim.keymap.set('n', '<leader>du', toggle_dapui_float, { desc = 'DAP UI (float)' })
vim.keymap.set({ 'n', 'v' }, '<leader>de', function() dapui.eval(nil, { enter = true }) end, { desc = 'DAP Add word under cursor to Watches' })
vim.keymap.set({ 'n', 'v' }, 'Q', function() dapui.eval() end, { desc = 'DAP Peek' })

-- Change breakpoint icons
-- Re-applied on ColorScheme: `:colorscheme` runs `:hi clear`, which would
-- otherwise drop these two groups and leave the signs uncolored.
local function set_breakpoint_highlights()
  vim.api.nvim_set_hl(0, 'DapBreak', { fg = '#e51400' })
  vim.api.nvim_set_hl(0, 'DapStop', { fg = '#ffcc00' })
end
set_breakpoint_highlights()
vim.api.nvim_create_autocmd('ColorScheme', {
  group = vim.api.nvim_create_augroup('dap-breakpoint-highlights', { clear = true }),
  callback = set_breakpoint_highlights,
})
local breakpoint_icons = vim.g.have_nerd_font
    and { Breakpoint = '', BreakpointCondition = '', BreakpointRejected = '', LogPoint = '', Stopped = '' }
  or { Breakpoint = '●', BreakpointCondition = '⊜', BreakpointRejected = '⊘', LogPoint = '◆', Stopped = '⭔' }
for type, icon in pairs(breakpoint_icons) do
  local tp = 'Dap' .. type
  local hl = (type == 'Stopped') and 'DapStop' or 'DapBreak'
  vim.fn.sign_define(tp, { text = icon, texthl = hl, numhl = hl })
end

-- 不在 event_initialized 自動開 dapui（改用 F7 / <leader>du 手動開浮動視窗），結束時仍收掉殘留視窗。
dap.listeners.before.event_terminated['dapui_config'] = dapui.close
dap.listeners.before.event_exited['dapui_config'] = dapui.close

-- Floating key-hint window shown while a debug session is active
local hint_lines = {
  ' F5          Continue      ',
  ' F10         Step Over     ',
  ' F11         Step Into     ',
  ' F9          Step Out      ',
  ' F7          Variables     ',
  ' <leader>b   Toggle break  ',
  ' <leader>dc  Go to current ',
  ' <leader>dx  Stop          ',
  ' <leader>dX  Clear breaks  ',
  ' <leader>du  Variables     ',
  ' <leader>de  Add Watches   ',
  ' Q           Peek          ',
}
-- 寬度取最長一行的顯示寬度，避免長行被截；高度隨行數，但不超出畫面。
local hint_width = 0
for _, l in ipairs(hint_lines) do
  hint_width = math.max(hint_width, vim.fn.strdisplaywidth(l))
end
local hint_buf, hint_win

local function hint_config()
  return {
    relative = 'editor',
    anchor = 'NE',
    row = 1,
    col = vim.o.columns - 1,
    width = hint_width,
    height = math.max(1, math.min(#hint_lines, vim.o.lines - 4)),
    style = 'minimal',
    border = 'rounded',
    focusable = false,
    zindex = 40,
  }
end

local function close_hints()
  if hint_win and vim.api.nvim_win_is_valid(hint_win) then
    vim.api.nvim_win_close(hint_win, true)
  end
  hint_win = nil
end

local function open_hints()
  if hint_win and vim.api.nvim_win_is_valid(hint_win) then
    return
  end
  if not (hint_buf and vim.api.nvim_buf_is_valid(hint_buf)) then
    hint_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(hint_buf, 0, -1, false, hint_lines)
    vim.bo[hint_buf].modifiable = false
  end
  hint_win = vim.api.nvim_open_win(hint_buf, false, hint_config())
end

dap.listeners.after.event_initialized['dap_hints'] = open_hints
dap.listeners.before.event_terminated['dap_hints'] = close_hints
dap.listeners.before.event_exited['dap_hints'] = close_hints
vim.api.nvim_create_autocmd('VimResized', {
  callback = function()
    if hint_win and vim.api.nvim_win_is_valid(hint_win) then
      vim.api.nvim_win_set_config(hint_win, hint_config())
    end
  end,
})

dap.adapters.coreclr = {
  type = 'executable',
  command = vim.fs.joinpath(
    vim.fn.stdpath 'data',
    'mason', 'packages', 'netcoredbg', 'netcoredbg',
    'netcoredbg' .. (vim.fn.has 'win32' == 1 and '.exe' or '')
  ),
  -- 診斷用：引擎 log 寫到 stdpath('cache')/netcoredbg.log，查完中斷點問題後可移除。
  args = { '--interpreter=vscode', '--engineLogging=' .. vim.fs.joinpath(vim.fn.stdpath 'cache', 'netcoredbg.log') },
}

-- 送出：中斷點路徑 D: → W:（見檔案開頭說明）。
-- nvim-dap 的 Session:set_breakpoints 直接拿 buffer 名稱組 payload，沒有可用的 hook，
-- 所以包住 Session.request（所有 session 透過 metatable 共用此方法）。
local Session = require 'dap.session'
local session_request = Session.request
function Session:request(command, arguments, on_result)
  if command == 'setBreakpoints' and arguments and arguments.source and arguments.source.path then
    arguments.source.path = to_subst(arguments.source.path) or arguments.source.path
  end
  return session_request(self, command, arguments, on_result)
end

-- 收到：堆疊路徑 W: → D:。before listener 在 nvim-dap 處理回應之前執行，
-- 跳到 frame 時才會開到既有的 D: buffer，而不是另開一個 W: buffer（會多起一個 Roslyn）。
dap.listeners.before.stackTrace['subst'] = function(_, err, response)
  if err or not response then return end
  for _, frame in ipairs(response.stackFrames or {}) do
    if frame.source and frame.source.path then frame.source.path = to_real(frame.source.path) or frame.source.path end
  end
end

-- 啟動專案（對應 VS 的「設定為啟動專案」）
--
-- nvim 的 cwd 放在方案（.sln）那層，讓 dotnet 指令讀得到方案設定。F5 選 launch 後：
--   1. 列出 cwd 下 .sln 裡可執行的專案（Web / Worker SDK 或 OutputType Exe，測試專案交給
--      neotest 的 <leader>td）讓你選；只有一個就直接用，上次選的排第一個。
--      cwd 下沒有 .sln 時改列 cwd 裡的 .csproj（cwd 就是專案資料夾的舊用法）。
--   2. 在 cwd 執行 dotnet build（建置整個方案）。
--   3. 以 `dotnet msbuild -getProperty:TargetPath` 取得該專案的 dll：AssemblyName 是
--      Com.$(MSBuildProjectName) 這類 MSBuild 運算式，自己拼檔名不可靠。
--   4. 程式的工作目錄設為專案資料夾（ASP.NET 的 ContentRoot，appsettings.json 從這裡讀），
--      launchSettings.json 也讀該專案的。
local solution = require 'custom.dotnet_solution'
local last_startup -- 這次開 nvim 最後選的啟動專案（.csproj 路徑）

-- 在 nvim-dap 準備設定的 coroutine 裡等待 callback 形式的非同步結果。resume 一律 schedule：
-- callback 可能被同步呼叫（例如內建的 vim.ui.select），那時 coroutine 還沒 yield；
-- vim.system 的 callback 則是在 fast event 裡。
local function await(start)
  local co = coroutine.running()
  start(function(result)
    vim.schedule(function() coroutine.resume(co, result) end)
  end)
  return coroutine.yield()
end

local function dotnet(args, cwd)
  return await(function(cb) vim.system(vim.list_extend({ 'dotnet' }, args), { text = true, cwd = cwd }, cb) end)
end

local function is_runnable(csproj)
  local ok, lines = pcall(vim.fn.readfile, csproj)
  if not ok then return false end
  local text = table.concat(lines, '\n')
  if text:find('Microsoft.NET.Test.Sdk', 1, true) or text:find('<IsTestProject>true', 1, true) then return false end
  local output_type = (text:match '<OutputType>%s*(%w+)%s*</OutputType>' or ''):lower()
  return text:find('Microsoft.NET.Sdk.Web', 1, true) ~= nil
    or text:find('Microsoft.NET.Sdk.Worker', 1, true) ~= nil
    or output_type == 'exe'
    or output_type == 'winexe'
end

local function startup_projects(root)
  local projects = solution.projects(root)
  if #projects == 0 then
    for _, csproj in ipairs(vim.fn.glob(root .. '/*.csproj', true, true)) do
      table.insert(projects, { name = vim.fn.fnamemodify(csproj, ':t:r'), path = vim.fs.normalize(csproj) })
    end
  end
  projects = vim.tbl_filter(function(p) return is_runnable(p.path) end, projects)
  table.sort(projects, function(a, b) return a.name < b.name end)
  for i, p in ipairs(projects) do
    if p.path == last_startup then
      table.insert(projects, 1, table.remove(projects, i))
      break
    end
  end
  return projects
end

-- netcoredbg 不會套用 launchSettings.json，這裡手動讀 https profile 的網址，避免退回預設 port 5000。
local function launch_env(project_dir)
  local env = { ASPNETCORE_ENVIRONMENT = 'Development' }
  local path = project_dir .. '/Properties/launchSettings.json'
  if vim.uv.fs_stat(path) then
    local ok, json = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), '\n'))
    local profile = ok and json.profiles and json.profiles.https
    if profile and profile.applicationUrl then env.ASPNETCORE_URLS = profile.applicationUrl end
  end
  return env
end

-- program / cwd / env 都取決於選到的專案，所以整份設定用 __call 產生：nvim-dap 在 coroutine 裡
-- 呼叫它（dap.lua 的 prepare_config），可以在裡面等選單與建置；任一欄位是 dap.ABORT 就中止。
local launch = setmetatable({ type = 'coreclr', name = 'launch - netcoredbg', request = 'launch' }, {
  __call = function(config)
    local function abort(msg)
      if msg then vim.notify(msg, vim.log.levels.ERROR) end
      return vim.tbl_extend('force', config, { program = dap.ABORT })
    end

    local root = vim.fn.getcwd()
    local projects = startup_projects(root)
    if #projects == 0 then return abort('在 ' .. root .. ' 找不到可執行的專案（.sln 或 .csproj）') end
    local project = #projects == 1 and projects[1]
      or await(function(cb) vim.ui.select(projects, { prompt = '啟動專案', format_item = function(p) return p.name end }, cb) end)
    if not project then return abort() end
    last_startup = project.path

    -- 先建置，避免 bin 內是舊 dll 導致中斷點綁不上。
    vim.notify 'dotnet build...'
    local build = dotnet({ 'build', '-c', 'Debug', '-v', 'q' }, root)
    if build.code ~= 0 then return abort('dotnet build 失敗:\n' .. (build.stdout or '')) end

    local prop = dotnet({ 'msbuild', project.path, '-getProperty:TargetPath', '-p:Configuration=Debug' }, root)
    local dll = vim.trim(prop.stdout or '')
    if prop.code ~= 0 or dll == '' or not vim.uv.fs_stat(dll) then
      return abort('找不到 ' .. project.name .. ' 的建置輸出:\n' .. (dll ~= '' and dll or prop.stderr or ''))
    end

    local project_dir = vim.fs.dirname(project.path)
    return vim.tbl_extend('force', config, {
      -- dll 路徑也轉成 W:，讓 netcoredbg 載入的模組路徑與 PDB 一致。
      program = to_subst(dll) or dll,
      cwd = project_dir,
      env = launch_env(project_dir),
    })
  end,
})

-- The "attach - netcoredbg" configuration is appended by custom.plugins.dotnet.
dap.configurations.cs = {
  launch,
}
