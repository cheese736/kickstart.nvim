-- [[ Fuzzy Finder (files, lsp, etc) ]]
--
-- Telescope is a fuzzy finder that comes with a lot of different things that
-- it can fuzzy find! It's more than just a "file finder", it can search
-- many different aspects of Neovim, your workspace, LSP, and more!
--
-- There are lots of other alternative pickers (like snacks.picker, or fzf-lua)
-- so feel free to experiment and see what you like!
--
-- The easiest way to use Telescope, is to start by doing something like:
--  :Telescope help_tags
--
-- After running this command, a window will open up and you're able to
-- type in the prompt window. You'll see a list of `help_tags` options and
-- a corresponding preview of the help.
--
-- Two important keymaps to use while in Telescope are:
--  - Insert mode: <c-/>
--  - Normal mode: ?
--
-- This opens a window that shows you all of the keymaps for the current
-- Telescope picker. This is really useful to discover what Telescope can
-- do as well as how to actually do it!

---@type (string|vim.pack.Spec)[]
local telescope_plugins = {
  'https://github.com/nvim-lua/plenary.nvim',
  'https://github.com/nvim-telescope/telescope.nvim',
  'https://github.com/nvim-telescope/telescope-ui-select.nvim',
}
-- fzf-native is a C extension: it's built with make, or with gcc directly
-- when make isn't installed (see the PackChanged hook in init.lua). Probe for
-- a compiler only while it isn't installed yet: on Windows every executable()
-- lookup walks the whole PATH (10-17 ms each on this machine).
local fzf_native_dir = vim.fs.joinpath(vim.fn.stdpath 'data', 'site', 'pack', 'core', 'opt', 'telescope-fzf-native.nvim')
if vim.uv.fs_stat(fzf_native_dir) or vim.fn.executable 'make' == 1 or vim.fn.executable 'gcc' == 1 then
  table.insert(telescope_plugins, 'https://github.com/nvim-telescope/telescope-fzf-native.nvim')
end

-- NOTE: You can install multiple plugins at once
vim.pack.add(telescope_plugins)

-- Build output, package caches and test results never belong in file/grep
-- results. The TFVC workspace has no .git, so rg ignores every .gitignore in
-- it (e.g. the Vue apps' node_modules/dist) and doesn't understand .tfignore:
-- --no-require-git makes those .gitignore files count, and the globs drop
-- the .NET/npm output dirs on top. At the workspace root this cuts the file
-- list from ~194k to ~68k entries. Shared by find_files and live_grep /
-- grep_string (both run rg).
local excluded_dirs = { 'bin', 'obj', 'node_modules', 'packages', 'TestResults' }
local rg_filters = { '--no-require-git' }
for _, dir in ipairs(excluded_dirs) do
  table.insert(rg_filters, '--glob=!' .. dir)
end

-- See `:help telescope` and `:help telescope.setup()`
require('telescope').setup {
  -- You can put your default mappings / updates / etc. in here
  --  All the info you're looking for is in `:help telescope.setup()`
  defaults = {
    -- Truncate long paths from the left so the filename (right side) always stays visible
    path_display = { 'truncate' },
    -- telescope's default rg arguments, plus the filters above.
    vimgrep_arguments = vim.list_extend({ 'rg', '--color=never', '--no-heading', '--with-filename', '--line-number', '--column', '--smart-case' }, rg_filters),
    -- mappings = {
    --   i = { ['<c-enter>'] = 'to_fuzzy_refine' },
    -- },
    layout_config = {
      width = 0.95,
      height = 0.95,
      -- preview_width only applies to layout strategies that actually have a
      -- separate preview pane sized this way (horizontal/cursor/bottom_pane).
      -- It must NOT sit at the flat/top level, or every picker inherits it —
      -- including ones on strategies that don't support the key (e.g. the
      -- `center` strategy used by telescope-ui-select's dropdown theme for
      -- LSP code actions), which errors out.
      horizontal = {
        -- Fixed 60/40 Preview/Results split instead of the default dynamic
        -- sizing (which only gives Preview ~40% on narrow windows).
        preview_width = 0.6,
      },
    },
  },
  pickers = {
    find_files = {
      -- `rg --files` with the filters above (telescope still appends
      -- --hidden / --no-ignore etc. when those picker options are given).
      find_command = vim.list_extend({ 'rg', '--files', '--color', 'never' }, rg_filters),
    },
    live_grep = {
      -- The Preview pane already shows the full matched line, so
      -- repeating it in Results just eats width there for nothing.
      show_line = false,
    },
    buffers = {
      -- Start in normal mode: j/k to move, dd to close a buffer, i to filter.
      initial_mode = 'normal',
      -- Only here, not in `defaults.mappings`: a defaults mapping leaks into
      -- every picker (that's why the old insert-mode <C-d> delete_buffer,
      -- which shadowed live_grep's preview scroll, was dropped).
      mappings = {
        n = { ['dd'] = require('telescope.actions').delete_buffer },
      },
    },
  },
  extensions = {
    ['ui-select'] = { require('telescope.themes').get_dropdown() },
  },
}

-- Enable Telescope extensions if they are installed
pcall(require('telescope').load_extension, 'fzf')
pcall(require('telescope').load_extension, 'ui-select')

-- See `:help telescope.builtin`
local builtin = require 'telescope.builtin'

-- Custom entry_maker for LSP document/workspace symbol pickers: telescope's
-- default (make_entry.gen_from_lsp_symbols) gives the type column
-- `{ remaining = true }` (unbounded) width and hardcodes it to the full
-- lowercase kind name (e.g. "method"), which is why it eats huge trailing
-- padding. This collapses that column to one colored letter and never
-- shows a path column for either picker (lsp_document_symbols already
-- force-hides its path internally via opts.path_display = {'hidden'};
-- lsp_dynamic_workspace_symbols does not, so this is what hides it there).
local entry_display = require 'telescope.pickers.entry_display'
local make_entry = require 'telescope.make_entry'

-- Reuse telescope's own 8 TelescopeResults* group names (make_entry.lua's
-- local lsp_type_highlight) so any existing overrides of those keep
-- working, plus a few more kinds common in this repo's stack (C#, Lua,
-- TS/Vue) that telescope doesn't cover.
local symbol_kind_highlights = {
  Class = 'TelescopeResultsClass',
  Constant = 'TelescopeResultsConstant',
  Field = 'TelescopeResultsField',
  Function = 'TelescopeResultsFunction',
  Method = 'TelescopeResultsMethod',
  Property = 'TelescopeResultsOperator',
  Struct = 'TelescopeResultsStruct',
  Variable = 'TelescopeResultsVariable',
  Interface = 'TelescopeResultsInterface',
  Enum = 'TelescopeResultsEnum',
  EnumMember = 'TelescopeResultsEnumMember',
  Namespace = 'TelescopeResultsNamespace',
  Module = 'TelescopeResultsModule',
  Constructor = 'TelescopeResultsConstructor',
}
-- default = true: only applies if not already set, so these stay
-- user/colorscheme-overridable and auto-match the active theme. LSP
-- semantic tokens have no "module" or "constructor" type, so those two
-- fall back to the closest standard type (namespace / method).
-- Re-applied on ColorScheme: `:colorscheme` runs `:hi clear`, which drops
-- groups nothing else defines (e.g. Telescope's colorscheme preview).
local function set_symbol_kind_highlights()
  vim.api.nvim_set_hl(0, 'TelescopeResultsInterface', { link = '@lsp.type.interface', default = true })
  vim.api.nvim_set_hl(0, 'TelescopeResultsEnum', { link = '@lsp.type.enum', default = true })
  vim.api.nvim_set_hl(0, 'TelescopeResultsEnumMember', { link = '@lsp.type.enumMember', default = true })
  vim.api.nvim_set_hl(0, 'TelescopeResultsNamespace', { link = '@lsp.type.namespace', default = true })
  vim.api.nvim_set_hl(0, 'TelescopeResultsModule', { link = '@lsp.type.namespace', default = true })
  vim.api.nvim_set_hl(0, 'TelescopeResultsConstructor', { link = '@lsp.type.method', default = true })
end
set_symbol_kind_highlights()
vim.api.nvim_create_autocmd('ColorScheme', {
  group = vim.api.nvim_create_augroup('telescope-symbol-kind-highlights', { clear = true }),
  callback = set_symbol_kind_highlights,
})

local symbol_displayer = entry_display.create {
  separator = ' ',
  items = {
    { width = 1 },
    { remaining = true },
  },
}

-- Some servers (e.g. vue-language-server, typescript-language-server) bake
-- a trailing ": ReturnType" / ": FieldType" straight into the symbol name.
-- Drop it from the Results display (the preview pane already shows the
-- real signature) by cutting at the first top-level ':' — i.e. the one
-- not nested inside (), [], or {}, so parameter types like
-- `doQuery(a: string): Promise<string>` still cut after the `)`.
local function strip_return_type(name)
  local depth = 0
  for i = 1, #name do
    local c = name:sub(i, i)
    if c == '(' or c == '[' or c == '{' then
      depth = depth + 1
    elseif c == ')' or c == ']' or c == '}' then
      depth = depth - 1
    elseif c == ':' and depth == 0 then
      return name:sub(1, i - 1):gsub('%s+$', '')
    end
  end
  return name
end

local function lsp_symbol_display(entry)
  return symbol_displayer {
    { entry.symbol_type:sub(1, 1):upper(), symbol_kind_highlights[entry.symbol_type] },
    strip_return_type(entry.symbol_name),
  }
end

-- Mirrors telescope's own make_entry.gen_from_lsp_symbols, minus the path
-- column, with the type column collapsed to one letter.
local function lsp_symbol_entry_maker(entry)
  local symbol_type, symbol_name = entry.text:match '%[(.+)%]%s+(.*)'
  symbol_type = symbol_type or 'unknown'
  symbol_name = symbol_name or entry.text
  -- Filename isn't shown as a column, but keep it in `ordinal` so you can
  -- still fuzzy-filter a big workspace search (LW) by file, e.g.
  -- to disambiguate same-named symbols across files.
  local ordinal_prefix = entry.filename and (vim.fn.fnamemodify(entry.filename, ':t') .. ' ') or ''
  return make_entry.set_default_entry_mt({
    value = entry,
    ordinal = ordinal_prefix .. symbol_name .. ' ' .. symbol_type,
    display = lsp_symbol_display,
    filename = entry.filename,
    lnum = entry.lnum,
    col = entry.col,
    symbol_name = symbol_name,
    symbol_type = symbol_type,
    start = entry.start,
    finish = entry.finish,
  }, {})
end

-- Custom entry_maker for LSP location pickers (references /
-- implementations): telescope's default (make_entry.gen_from_quickfix)
-- renders `<path>:<lnum>:<col>:<line text>`, and with this repo's deep
-- TFVC paths that's mostly directories. This shows
-- `File.cs:lnum  K Member  usage` instead: the method/property/field the
-- hit sits in, its kind as one colored letter (same letters and colors
-- as LO), and how the hit uses the symbol (call / write / new / ...),
-- all found via treesitter.

-- The innermost of these around a hit names its Member column; the value
-- is its kind, keyed into symbol_kind_highlights (Event / Operator /
-- Delegate have no color there and just show the letter).
-- local_function_statement is left out on purpose, so a hit inside a
-- local function (or a lambda) still reports the outer method.
local member_node_kinds = {
  -- C#
  method_declaration = 'Method',
  constructor_declaration = 'Constructor',
  destructor_declaration = 'Method',
  property_declaration = 'Property',
  indexer_declaration = 'Property',
  event_declaration = 'Event',
  operator_declaration = 'Operator',
  conversion_operator_declaration = 'Operator',
  field_declaration = 'Field',
  event_field_declaration = 'Event',
  enum_member_declaration = 'EnumMember',
  delegate_declaration = 'Delegate',
  -- Lua / JS / TS
  function_declaration = 'Function',
  method_definition = 'Method',
}
-- A hit outside any member (base list, class attribute, ...) falls back
-- to the enclosing type's name.
local type_node_kinds = {
  class_declaration = 'Class',
  struct_declaration = 'Struct',
  interface_declaration = 'Interface',
  record_declaration = 'Class',
  enum_declaration = 'Enum',
}
-- Members whose syntax has no name identifier.
local fixed_member_names = {
  indexer_declaration = 'this[]',
  operator_declaration = 'operator',
  conversion_operator_declaration = 'operator',
}

local function member_node_name(node, source)
  local fixed = fixed_member_names[node:type()]
  if fixed then return fixed end
  local name_node = node:field('name')[1]
  if not name_node then
    -- C# fields: field_declaration > variable_declaration > variable_declarator(name)
    for child in node:iter_children() do
      if child:type() == 'variable_declaration' then
        for declarator in child:iter_children() do
          if declarator:type() == 'variable_declarator' then
            name_node = declarator:field('name')[1]
            break
          end
        end
        break
      end
    end
  end
  return name_node and vim.treesitter.get_node_text(name_node, source) or ''
end

-- Reads from the buffer when it's loaded (the LSP's line numbers reflect
-- unsaved edits there), otherwise straight from disk with a string
-- parser, so listing references never loads buffers (no BufRead /
-- LspAttach firing for every file that has a hit).
local function parse_location_file(item)
  local ft = vim.filetype.match { filename = item.filename }
  local lang = ft and vim.treesitter.language.get_lang(ft)
  if not lang or not vim.treesitter.language.add(lang) then return nil end

  -- locations_to_items already created (unloaded) buffers for every
  -- result uri, so this doesn't add any.
  local loc = item.user_data or {}
  local bufnr = vim.uri_to_bufnr(loc.uri or loc.targetUri or vim.uri_from_fname(item.filename))
  local parser, source
  if vim.api.nvim_buf_is_loaded(bufnr) then
    parser, source = vim.treesitter.get_parser(bufnr, lang, { error = false }), bufnr
  else
    local fd = io.open(item.filename, 'rb')
    if not fd then return nil end
    source = fd:read '*a'
    fd:close()
    parser = vim.treesitter.get_string_parser(source, lang)
  end
  if not parser then return nil end
  return { root = parser:parse()[1]:root(), source = source, lang = lang }
end

-- Which field of `parent` holds `node` (nil for an unnamed child).
local function field_of(parent, node)
  for child, field in parent:iter_children() do
    if child:equal(node) then return field end
  end
end

-- How a C# reference uses its symbol, read off the syntax around it.
-- First climb out of wrappers that don't change that (`a.Foo`, `a?.Foo`,
-- `Ns.Foo`, `Foo<T>`), then look at what the whole expression sits in.
local function csharp_reference_usage(node)
  local parent, field = node:parent(), nil
  while parent do
    field = field_of(parent, node)
    local parent_type = parent:type()
    local is_wrapper = (
      field == 'name' and (parent_type == 'member_access_expression' or parent_type == 'member_binding_expression' or parent_type == 'qualified_name')
    )
      or (parent_type == 'generic_name' and parent:named_child(0):equal(node))
      or (parent_type == 'conditional_access_expression' and field ~= 'condition')
    if not is_wrapper then break end
    node, parent = parent, parent:parent()
  end
  if not parent then return 'read' end

  local parent_type = parent:type()
  if parent_type == 'invocation_expression' and field == 'function' then return 'call' end
  if parent_type == 'object_creation_expression' and field == 'type' then return 'new' end
  -- Covers `=`, compound `+=` (incl. event subscribe) and object initializers.
  if parent_type == 'assignment_expression' and field == 'left' then return 'write' end
  if parent_type == 'prefix_unary_expression' or parent_type == 'postfix_unary_expression' then
    local op = parent_type == 'prefix_unary_expression' and parent:child(0) or parent:child(parent:child_count() - 1)
    return (op:type() == '++' or op:type() == '--') and 'write' or 'read'
  end
  if parent_type == 'argument' then
    local modifier = parent:child(0):type()
    return (modifier == 'out' or modifier == 'ref') and 'write' or 'read'
  end
  if parent_type == 'base_list' then return 'inherit' end
  if parent_type == 'attribute' then return 'attr' end
  if parent_type == 'using_directive' then return 'using' end
  if field == 'type' or field == 'returns' or parent_type == 'type_argument_list' then return 'type' end
  -- Anything else holding `node` as its `name` is the declaration itself
  -- (method/class/variable/parameter): the includeDeclaration hit, or LI.
  if field == 'name' then return 'decl' end
  return 'read'
end

-- `cache` is per picker call, so each file is parsed at most once per LR.
-- Returns member name, member kind (nil if none) and usage; '' when unknown.
local function describe_location(item, cache)
  local parsed = cache[item.filename]
  if parsed == nil then
    local ok, result = pcall(parse_location_file, item)
    parsed = ok and result or false
    cache[item.filename] = parsed
  end
  if not parsed then return '', nil, '' end

  local ok, name, kind, usage = pcall(function()
    local row, col = item.lnum - 1, math.max(item.col - 1, 0)
    local hit = parsed.root:named_descendant_for_range(row, col, row, col)
    -- The usage rules are written against the C# grammar; other
    -- languages leave that column blank rather than guess.
    local hit_usage = parsed.lang == 'c_sharp' and csharp_reference_usage(hit) or ''
    local node = hit
    while node do
      local node_kind = member_node_kinds[node:type()] or type_node_kinds[node:type()]
      if node_kind then return member_node_name(node, parsed.source), node_kind, hit_usage end
      node = node:parent()
    end
    return '', nil, hit_usage
  end)
  if not ok then return '', nil, '' end
  return name, kind, usage
end

-- Usage labels that should stand out; the rest are dimmed.
local usage_highlights = { write = 'DiagnosticWarn' }
-- <C-g> filter cycle order (only usages present in the results are visited).
local usage_order = { 'write', 'read', 'call', 'new', 'type', 'inherit', 'attr', 'using', 'decl' }

-- Returns fresh { entry_maker, attach_mappings } opts per picker call.
-- The displayer is built lazily on first render: finders.new_table runs
-- the entry_maker over every result up front, so by then loc_width /
-- member_width are the columns' true max and everything lines up. That
-- same up-front pass collects `entries`, which <C-g> re-filters by usage.
local function lsp_location_picker_opts()
  local cache, loc_width, member_width, displayer, entries = {}, 0, 1, nil, {}

  local function display(entry)
    -- One-space separator so the kind letter hugs its member name; the
    -- +1 widths give the other column gaps two spaces.
    displayer = displayer
      or entry_display.create {
        separator = ' ',
        items = {
          { width = loc_width + 1 },
          { width = 1 },
          { width = member_width + 1 },
          { remaining = true },
        },
      }
    local kind = entry.member_kind
    return displayer {
      entry.loc_text,
      { kind and kind:sub(1, 1) or ' ', symbol_kind_highlights[kind] },
      entry.member_name,
      { entry.usage, usage_highlights[entry.usage] or 'TelescopeResultsComment' },
    }
  end

  local function entry_maker(item)
    local loc_text = vim.fn.fnamemodify(item.filename, ':t') .. ':' .. item.lnum
    local member_name, member_kind, usage = describe_location(item, cache)
    loc_width = math.max(loc_width, vim.fn.strdisplaywidth(loc_text))
    member_width = math.max(member_width, vim.fn.strdisplaywidth(member_name))
    local entry = make_entry.set_default_entry_mt({
      value = item,
      -- The source line isn't shown anymore (the preview has it), but
      -- keep it filterable alongside file, member and usage. Fuzzy-typing
      -- a usage is loose (`read` also matches `NurseRecord...`); <C-g>
      -- is the exact usage filter.
      ordinal = loc_text .. ' ' .. member_name .. ' ' .. usage .. ' ' .. item.text,
      display = display,
      filename = item.filename,
      lnum = item.lnum,
      col = item.col,
      text = item.text,
      start = item.start,
      finish = item.finish,
      loc_text = loc_text,
      member_name = member_name,
      member_kind = member_kind,
      usage = usage,
    }, {})
    table.insert(entries, entry)
    return entry
  end

  -- <C-g>: cycle all -> write -> read -> call -> ... -> all, swapping in a
  -- finder over the already-built entries (columns stay aligned, typed
  -- query is kept). The prompt title shows the active filter and count.
  local filter_index, base_title = 0, nil
  local function attach_mappings(prompt_bufnr, map)
    map({ 'i', 'n' }, '<C-g>', function()
      local picker = require('telescope.actions.state').get_current_picker(prompt_bufnr)
      base_title = base_title or picker.prompt_title

      local present = vim.tbl_filter(function(usage)
        return vim.iter(entries):any(function(e) return e.usage == usage end)
      end, usage_order)
      filter_index = (filter_index + 1) % (#present + 1)
      local usage = present[filter_index]
      local results = usage and vim.tbl_filter(function(e) return e.usage == usage end, entries) or entries

      picker:refresh(require('telescope.finders').new_table { results = results, entry_maker = function(e) return e end }, { reset_prompt = false })
      if picker.layout.prompt.border then
        picker.layout.prompt.border:change_title(usage and ('%s · %s (%d/%d)'):format(base_title, usage, #results, #entries) or base_title)
      end
    end)
    return true
  end

  return { entry_maker = entry_maker, attach_mappings = attach_mappings }
end

vim.keymap.set('n', '<leader>sh', builtin.help_tags, { desc = '[S]earch [H]elp' })
vim.keymap.set('n', '<leader>sk', builtin.keymaps, { desc = '[S]earch [K]eymaps' })
vim.keymap.set('n', '<leader>sf', builtin.find_files, { desc = '[S]earch [F]iles' })
vim.keymap.set('n', '<leader>ss', builtin.builtin, { desc = '[S]earch [S]elect Telescope' })
vim.keymap.set({ 'n', 'v' }, '<leader>sw', builtin.grep_string, { desc = '[S]earch current [W]ord' })
vim.keymap.set('n', '<leader>sg', builtin.live_grep, { desc = '[S]earch by [G]rep' })
vim.keymap.set('n', '<leader>sd', function() builtin.diagnostics { severity = 'error' } end, { desc = '[S]earch [D]iagnostics' })
vim.keymap.set('n', '<leader>sr', builtin.resume, { desc = '[S]earch [R]esume' })
vim.keymap.set('n', '<leader>s.', builtin.oldfiles, { desc = '[S]earch Recent Files ("." for repeat)' })

-- Solution-wide variants of sf / sg, like searching Visual Studio's Solution
-- Explorer: a .sln may reference projects outside its folder (e.g.
-- ..\Com.TeamNexgen.Core\TeamNexgen.Core), which the cwd-scoped pickers never
-- see. Searches the cwd plus those project folders (dotnet_solution.lua); with
-- no .sln in the cwd it's just the cwd.
vim.keymap.set('n', '<leader>sF', function()
  builtin.find_files { search_dirs = require('custom.dotnet_solution').search_dirs(), prompt_title = 'Find Files (Solution)' }
end, { desc = '[S]earch [F]iles in solution' })
vim.keymap.set('n', '<leader>sG', function()
  builtin.live_grep { search_dirs = require('custom.dotnet_solution').search_dirs(), prompt_title = 'Live Grep (Solution)' }
end, { desc = '[S]earch by [G]rep in solution' })
vim.keymap.set('n', '<leader>sc', builtin.commands, { desc = '[S]earch [C]ommands' })
vim.keymap.set('n', '<leader><leader>', builtin.buffers, { desc = '[ ] Find existing buffers' })

-- Add Telescope-based LSP pickers when an LSP attaches to a buffer.
-- If you later switch picker plugins, this is where to update these mappings.
vim.api.nvim_create_autocmd('LspAttach', {
  group = vim.api.nvim_create_augroup('telescope-lsp-attach', { clear = true }),
  callback = function(event)
    local buf = event.buf

    -- Find references for the word under your cursor.
    -- See lsp_location_picker_opts above: shows `File.cs:lnum  K Member
    -- usage` instead of the full path; <C-g> in the picker cycles a usage
    -- filter (all -> write -> read -> call -> ...).
    vim.keymap.set('n', 'LR', function() builtin.lsp_references(lsp_location_picker_opts()) end, { buffer = buf, desc = '[R]eferences' })

    -- Jump to the implementation of the word under your cursor.
    -- Useful when your language has ways of declaring types without an actual implementation.
    -- Same `File.cs:lnum  K Member  usage` layout and <C-g> filter as LR.
    vim.keymap.set('n', 'LI', function() builtin.lsp_implementations(lsp_location_picker_opts()) end, { buffer = buf, desc = '[I]mplementation' })

    -- Jump to the definition of the word under your cursor.
    -- This is where a variable was first declared, or where a function is defined, etc.
    -- To jump back, press <C-t>.
    vim.keymap.set('n', 'LD', builtin.lsp_definitions, { buffer = buf, desc = '[D]efinition' })

    -- Fuzzy find all the symbols in your current document.
    -- Symbols are things like variables, functions, types, etc.
    -- entry_maker: see lsp_symbol_entry_maker above — collapses the
    -- unbounded, hardcoded-lowercase type column down to one colored
    -- letter, and hides the path column (redundant for document_symbols,
    -- necessary for dynamic_workspace_symbols below).
    vim.keymap.set(
      'n',
      'LO',
      function() builtin.lsp_document_symbols { entry_maker = lsp_symbol_entry_maker } end,
      { buffer = buf, desc = 'D[o]cument Symbols' }
    )

    -- Fuzzy find all the symbols in your current workspace.
    -- Similar to document symbols, except searches over your entire project.
    vim.keymap.set(
      'n',
      'LW',
      function() builtin.lsp_dynamic_workspace_symbols { entry_maker = lsp_symbol_entry_maker } end,
      { buffer = buf, desc = '[W]orkspace Symbols' }
    )

    -- Jump to the type of the word under your cursor.
    -- Useful when you're not sure what type a variable is and you want to see
    -- the definition of its *type*, not where it was *defined*.
    vim.keymap.set('n', 'LT', builtin.lsp_type_definitions, { buffer = buf, desc = '[T]ype Definition' })
  end,
})

-- Override default behavior and theme when searching
vim.keymap.set('n', '<leader>/', function()
  -- You can pass additional configuration to Telescope to change the theme, layout, etc.
  builtin.current_buffer_fuzzy_find(require('telescope.themes').get_dropdown {
    winblend = 10,
    previewer = false,
  })
end, { desc = '[/] Fuzzily search in current buffer' })

-- It's also possible to pass additional configuration options.
--  See `:help telescope.builtin.live_grep()` for information about particular keys
vim.keymap.set(
  'n',
  '<leader>s/',
  function()
    builtin.live_grep {
      grep_open_files = true,
      prompt_title = 'Live Grep in Open Files',
    }
  end,
  { desc = '[S]earch [/] in Open Files' }
)

-- Shortcut for searching your Neovim configuration files
vim.keymap.set('n', '<leader>sn', function() builtin.find_files { cwd = vim.fn.stdpath 'config' } end, { desc = '[S]earch [N]eovim files' })
