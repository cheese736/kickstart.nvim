-- .NET 方案相關的共用小工具：讀 .sln 的專案清單。
-- 給 kickstart.plugins.debug（F5 啟動專案）與 custom.plugins.telescope（方案範圍的搜尋）共用。
local M = {}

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
