-- .NET 方案相關的共用小工具：subst 磁碟路徑轉換，以及讀 .sln 的專案清單。
-- 給 kickstart.plugins.debug（F5 啟動專案、中斷點路徑）、custom.plugins.dotnet（dotnet 指令）
-- 與 custom.plugins.telescope（方案範圍的搜尋）共用；都是用到時才 require，不影響啟動時間。
local M = {}

-- subst 磁碟：W: 是 `subst W: D:\Substitute\W` 建出來的，nvim 內部的路徑則一律是 D:\ 真實路徑
-- （原因見 kickstart/plugins/debug.lua 開頭）。
--
-- dotnet 指令也要從 W: 執行：MSBuild 不會把 subst 解回真實路徑，從 D: 建置時 PDB 記的原始碼路徑
-- 就是 D:\Substitute\W\...，與 VS 建置的 W:\... 不同。除錯時中斷點是以 W: 路徑送出，對不上就綁不上；
-- 而且路徑一變，VS 與 nvim 交替建置時每次都會整個重新編譯。
local subst_real_prefix = 'D:\\Substitute\\W\\' -- 結尾含反斜線，避免誤配到 D:\Substitute\Wxxx
local subst_prefix = 'W:\\'

-- 把 path 的 from 前綴換成 to；不在 from 底下的路徑回傳 nil。
-- 先統一成反斜線、比對時忽略大小寫（Windows 路徑不分大小寫）。
local function swap_prefix(path, from, to)
  local p = path:gsub('/', '\\')
  if p:lower():sub(1, #from) == from:lower() then return to .. p:sub(#from + 1) end
end

---@param path string
---@return string? # path 換成 W:，不在 D:\Substitute\W 底下時為 nil
function M.to_subst(path) return swap_prefix(path, subst_real_prefix, subst_prefix) end

---@param path string
---@return string? # path 換回 D:\Substitute\W，不在 W: 底下時為 nil
function M.to_real(path) return swap_prefix(path, subst_prefix, subst_real_prefix) end

--- dotnet 指令的工作目錄：dir（預設 cwd）在 subst 底下時換成 W:，理由見上。
---@param dir? string
function M.build_cwd(dir)
  dir = dir or vim.fn.getcwd()
  return M.to_subst(dir) or dir
end

--- root（預設 cwd）底下 .sln 裡的 C# 專案，依 .sln 中的順序、去重。
--- path 是 vim.fs.normalize 過的絕對路徑（正斜線，.sln 裡 ..\Com.TeamNexgen.Core\... 的 .. 已消掉）。
---@param root? string
---@return { name: string, path: string }[]
function M.projects(root)
  root = root or vim.fn.getcwd()
  local projects, seen = {}, {}
  for _, sln in ipairs(vim.fn.glob(root .. '/*.sln', true, true)) do
    for _, line in ipairs(vim.fn.readfile(sln)) do
      local name, rel = line:match '^Project%(".-"%)%s*=%s*"(.-)"%s*,%s*"(.-%.csproj)"'
      if rel then
        local path = vim.fs.normalize(root .. '/' .. rel)
        if not seen[path:lower()] then
          seen[path:lower()] = true
          table.insert(projects, { name = name, path = path })
        end
      end
    end
  end
  return projects
end

--- 方案範圍的搜尋目錄：root 本身，加上 .sln 引用、但不在 root 底下的專案資料夾
--- （例如 ..\Com.TeamNexgen.Core\TeamNexgen.Core）。只取專案資料夾，不取它們所在的整個方案資料夾，
--- 才不會把沒加進這個方案的專案也搜進來。路徑用反斜線，與 cwd 一致。
---@param root? string
---@return string[]
function M.search_dirs(root)
  root = vim.fs.normalize(root or vim.fn.getcwd())
  local function inside(path, dir) return (path .. '/'):lower():sub(1, #dir + 1) == (dir .. '/'):lower() end

  local dirs = { root }
  for _, project in ipairs(M.projects(root)) do
    local dir = vim.fs.dirname(project.path)
    if not vim.iter(dirs):any(function(d) return inside(dir, d) end) then table.insert(dirs, dir) end
  end
  return vim.tbl_map(function(d) return (d:gsub('/', '\\')) end, dirs)
end

return M
