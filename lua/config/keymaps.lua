local function map(mode, lhs, rhs, opts)
  local keys = require("lazy.core.handler").handlers.keys
  ---@cast keys LazyKeysHandler
  -- do not create the keymap if a lazy keys handler exists
  if not keys.active[keys.parse({ lhs, mode = mode }).id] then
    opts = opts or {}
    opts.silent = opts.silent ~= false
    vim.keymap.set(mode, lhs, rhs, opts)
  end
end

-- C-h/j/k/l: move between vim splits, then between panes outside vim when
-- there is no split in that direction (Rex, or tmux when running inside it).
local pane_nav = {
  h = { wincmd = "h", rex = "left", tmux = "-L" },
  j = { wincmd = "j", rex = "down", tmux = "-D" },
  k = { wincmd = "k", rex = "up", tmux = "-U" },
  l = { wincmd = "l", rex = "right", tmux = "-R" },
}

local function navigate_pane(direction)
  local before = vim.fn.winnr()
  vim.cmd("wincmd " .. pane_nav[direction].wincmd)
  if vim.fn.winnr() ~= before then return end

  if vim.env.REX_BLOCK then
    local rex = vim.env.REX_BIN_DIR and (vim.env.REX_BIN_DIR .. "/rex") or "rex"
    pcall(vim.system, {
      rex, "api", "call", "-s", vim.env.REX_BLOCK,
      "session.focus_direction",
      vim.json.encode({ direction = pane_nav[direction].rex }),
    }, { detach = true })
  elseif vim.env.TMUX then
    vim.fn.system({ "tmux", "select-pane", pane_nav[direction].tmux })
  end
end

for key, direction in pairs({ ["<C-h>"] = "h", ["<C-j>"] = "j", ["<C-k>"] = "k", ["<C-l>"] = "l" }) do
  map("n", key, function() navigate_pane(direction) end, { desc = "Go to pane " .. direction })
end

-- Leader keymaps
map("n", "<leader>w", "<cmd>w!<cr>", { desc = "Fast write", silent = true })
map("n", "<leader>q", "<cmd>qall<cr>", { desc = "Fast quit" })
map({ "n", "x" }, "<leader>d", '"_d', { desc = "Actual delete" })

-- Telescope keymaps

map("n", "<leader>ff", "<cmd>Telescope find_files<cr>", { desc = "Find files", silent = true })
map("n", "<leader>fg", "<cmd>lua require('telescope').extensions.live_grep_args.live_grep_args()<cr>", { desc = "Live grep", silent = true })
map("n", "<leader>fp", "<cmd>Telescope git_files<cr>", { desc = "Git files", silent = true })
map("n", "<leader>fb", "<cmd>Telescope buffers<cr>", { desc = "Buffers", silent = true })
map("n", "<leader>fh", "<cmd>Telescope help_tags<cr>", { desc = "Help tags", silent = true })

-- LSP
map("n", "<leader>gd", function() vim.lsp.buf.definition() end, { desc = "Go to definition", silent = true })
map("n", "<leader>gh", function() vim.lsp.buf.hover() end, { desc = "Hover information", silent = true })
map("n", "<leader>gs", function() vim.lsp.buf.signature_help() end, { desc = "Signature help", silent = true })

-- BufferLine
map("n", "<leader>bn", "<cmd>BufferLineCycleNext<cr>", { desc = "Next buffer", silent = true })
map("n", "<leader>bp", "<cmd>BufferLineCyclePrev<cr>", { desc = "Previous buffer", silent = true })
map("n", "<leader>bd", "<cmd>Bdelete<cr>", { desc = "Delete buffer", silent = true })
map("n", "mn", "<cmd>BufferLineMoveNext<cr>", { desc = "Move buffer right", silent = true })
map("n", "mp", "<cmd>BufferLineMovePrev<cr>", { desc = "Move buffer left", silent = true })

-- New line below
map("n", "<cr>", "o<Esc>", { desc = "New line below", silent = true })

-- Use space as search
map("n", "<space>", "/", { desc = "Search", silent = true })

-- Persistence keymaps
map("n", "<leader>ss", "<cmd>lua require('persistence').load()<cr>", { desc = "Load session", silent = true })
map("n", "<leader>sl", "<cmd>lua require('persistence').load({ last = true })<cr>", { desc = "Load last session", silent = true })
map("n", "<leader>sd", "<cmd>lua require('persistence').stop()<cr>", { desc = "Stop saving on exit", silent = true })

-- OpenCode keymap
-- map({ "n", "x" }, "<leader>oa", function() require("opencode").ask("@this: ", { submit = true }) end, { desc = "Ask opencode…" })
map({ "n", "x" }, "<leader>oa", function() require("opencode").ask_multiline("@this: ", { submit = true }) end, { desc = "Ask opencode…" })
map({ "n", "x" }, "<leader>os", function() require("opencode").select() end, { desc = "Execute opencode action…" })
-- Open (or re-open) the opencode pane in the current Rex window, attached to
-- `session` if given. Reuses the pane labelled "opencode" by replacing it so
-- there is only one per window.
local pane = require("config.opencode_pane")
local function open_opencode(session)
    pane.open(session)
end

-- Ask the server for this project's sessions, newest first.
local function list_sessions()
    local raw = vim.fn.system({
        "opencode", "api", "get", "/api/session",
        "--param", "directory=" .. vim.fn.getcwd(),
        "--param", "order=desc",
        "--param", "parentID=null",
    })
    local ok, decoded = pcall(vim.fn.json_decode, raw)
    return (ok and decoded and decoded.data) or {}
end

-- Open a fresh opencode TUI without materializing a session yet. The draft
-- only becomes a real session when `<leader>oa` sends its first message.
map("n", "<leader>oc", function()
    _G.opencode_target = nil
    local sec, usec = vim.uv.gettimeofday()
    _G.opencode_pending = { since = sec * 1000 + math.floor(usec / 1000) }
    open_opencode(nil)
end, { desc = "Open opencode pane (new session)" })

-- Pick an existing session; it becomes the `<leader>oa` target and the TUI
-- re-opens attached to it. This is how you switch sessions (the TUI cannot
-- report which tab is focused back to Neovim).
map("n", "<leader>ol", function()
    local sessions = list_sessions()
    if #sessions == 0 then
        vim.notify("No opencode sessions for this project", vim.log.levels.WARN, { title = "opencode" })
        return
    end
    local items = {}
    for _, session in ipairs(sessions) do
        table.insert(items, {
            id = session.id,
            label = string.format("%s  (%s)", session.title or "(untitled)", session.id:sub(1, 12)),
        })
    end
    vim.ui.select(items, {
        prompt = "OpenCode session:",
        format_item = function(item) return item.label end,
    }, function(choice)
        if not choice then return end
        _G.opencode_target = choice.id
        _G.opencode_pending = nil
        open_opencode(choice.id)
    end)
end, { desc = "Switch opencode session" })
local function kill_opencode()
    pane.kill()
end
map("n", "<leader>ok", kill_opencode, { desc = "Kill opencode pane" })

-- Ticket desk: send selected ticket key(s) to the delegator opencode pane.
local function send_tickets_to_opencode(lines)
    local keys, seen = {}, {}
    for _, line in ipairs(lines) do
        for key in line:gmatch("PE%-%d+") do
            if not seen[key] then
                seen[key] = true
                table.insert(keys, key)
            end
        end
    end
    if #keys == 0 then
        vim.notify("No PE-<n> ticket key on this line", vim.log.levels.WARN, { title = "ticket-desk" })
        return
    end
    local text = "start " .. table.concat(keys, " ")
    if not require("config.opencode_pane").paste(text) then
        vim.notify("No opencode pane found", vim.log.levels.WARN, { title = "ticket-desk" })
    end
end

map({ "n", "x" }, "<leader>ot", function()
    local lines
    if vim.fn.mode():match("[vV\22]") then
        local first, last = vim.fn.line("v"), vim.fn.line(".")
        if first > last then first, last = last, first end
        lines = vim.api.nvim_buf_get_lines(0, first - 1, last, false)
        vim.cmd("normal! \27")
    else
        lines = { vim.api.nvim_get_current_line() }
    end
    send_tickets_to_opencode(lines)
end, { desc = "Send ticket(s) to delegator opencode" })

-- Competitive Programming keymap
map("n", "<leader>ct", function()
    local path = vim.fn.expand("~/.vim/cp_templates/cpp.cpp")
    if vim.fn.filereadable(path) == 1 then
        local lines = vim.fn.readfile(path)
        local row = vim.api.nvim_win_get_cursor(0)[1]
        vim.api.nvim_buf_set_lines(0, row - 1, row, false, lines)
    else
        vim.notify("Template not found at: " .. path, vim.log.levels.ERROR)
    end
end, { desc = "Insert CP Template" })

map("n", "<leader>cr", "<cmd>CompetiTest run<cr>", { desc = "Run tests", silent = true })
map("n", "<leader>cd", "<cmd>CompetiTest receive testcases<cr>", { desc = "Download test cases", silent = true })
map("n", "<leader>ca", "<cmd>CompetiTest add_testcase<cr>", { desc = "Download test cases", silent = true })

map("n", "<leader>cx", function()
    -- 1. Get the full path and name details of the currently active buffer
    local current_file = vim.api.nvim_buf_get_name(0)

    -- Safety check: Ensure it's actually a C++ file
    if current_file == "" or vim.bo.filetype ~= "cpp" then
        vim.notify("Not a valid C++ buffer to clean!", vim.log.levels.WARN)
        return
    end

    -- 2. Extract the base path and problem name (e.g., /path/to/faktor)
    local base_path = current_file:sub(1, -5)
    local problem_name = vim.fn.fnamemodify(current_file, ":t:r")
    local directory = vim.fn.fnamemodify(current_file, ":h")

    -- 3. Construct a shell command that targets ONLY this problem's clutter
    -- It deletes the binary ('faktor') and any inputs/outputs ('faktor_input*.txt')
    local cmd = string.format(
        "rm -f '%s' '%s'_input*.txt '%s'_output*.txt",
        base_path, base_path, base_path
    )

    -- 4. Execute asynchronously via Neovim's jobstart so it doesn't freeze your UI
    vim.fn.jobstart(cmd, {
        on_exit = function(_, exit_code)
            if exit_code == 0 then
                vim.notify("Cleaned up " .. problem_name .. " binaries and text files!", vim.log.levels.INFO)
            else
                vim.notify("Cleanup failed for " .. problem_name, vim.log.levels.ERROR)
            end
        end
    })
end, { desc = "Clean up current CP text files and binary" })
