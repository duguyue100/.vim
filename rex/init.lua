-- Rex configuration for DGYMac.
--
-- Lives here in the dotfiles repo and is symlinked to where Rex looks:
--   ~/.config/rex/init.lua -> ~/.vim/rex/init.lua
--
-- Apply changes with:
--   rex config reload
--
-- Validate without applying:
--   rex config check

local SHELL = "com.superlogical.terminal.shell"

-- Stacked 80/20 split: the shape of `split-window -v -l 20%`.
local function split_layout()
  return rex.layout.vertical(0.8,
    rex.layout.block{ flavor = SHELL },
    rex.layout.block{ flavor = SHELL })
end

-- A new tab that already has the default split.
rex.action{
  name = "new_tab_split",
  title = "New Tab (80/20)",
  description = "Open a tab with a large pane above a 20% pane.",
  category = "Layout",
  -- Known Rex bug: the app keeps showing the old tab even though the new window
  -- becomes the active window on the server. Queued session.select + a yield is
  -- dropped by the client, so leave this as the plain server-side new window.
  run = function()
    return rex.session.new_window{ layout = split_layout() }
  end,
}

-- The session picker is Rex's built-in Change Session… action (session.switch).
-- It lists sessions across this Mac and every connected remote host, grouped by
-- host, with search and status indicators.

-- The `m t` layout: session "main" with four tabs, each split 80/20.
rex.action{
  name = "main_layout",
  title = "Main Session (4 tabs)",
  description = "Create the main session: brain, memo, web, play.",
  category = "Layout",
  run = function(ctx)
    local list = rex.call("session.list", {})
    for _, s in ipairs((list and list.sessions) or {}) do
      if s.label == "main" then
        if ctx.client_id then
          rex.client.queue("session.select", { session_id = s.session_id })
        end
        return { session_id = s.session_id, existing = true }
      end
    end

    local windows = {}
    for _, label in ipairs({ "🧠", "🧾", "🌐", "🎮" }) do
      windows[#windows + 1] = { window_label = label, layout = split_layout() }
    end

    local res, err = rex.call("session.create", {
      label = "main",
      initial_windows = windows,
    })
    if not res then return nil, err end

    -- session.create activates the last window. Attach to the new session so
    -- the first tab can be focused, like `select-window -t 🧠`.
    local first = res.initial_windows and res.initial_windows[1]
    if first then
      rex.call("session.attach", { session_id = res.session_id })
      rex.call("session.focus_window", {
        session_id = res.session_id,
        window_id = first.window_id,
      })
    end
    if ctx.client_id then
      rex.client.queue("session.select", {
        session_id = res.session_id,
        window_id = first and first.window_id or nil,
      })
    end
    return res
  end,
}

-- ctrl+hjkl: inside vim/nvim the key is passed through so vim moves its own
-- splits; anywhere else it moves between panes. Returns false so the client
-- hands the key to the focused terminal.
local VIM = { vim = true, nvim = true, gvim = true, vi = true, view = true }

local function vim_focused(ctx)
  local opts = {}
  if ctx and ctx.block_id then opts.block_id = ctx.block_id end
  local proc = rex.block.call("com.superlogical.terminal", "process", opts)
  local fg = proc and proc.foreground
  if not fg then return false end
  local name = fg.name
  if not name or name == "" then
    name = (fg.argv0 or ""):match("([^/]+)$") or ""
  end
  name = name:gsub("^%-", "")
  return VIM[name] == true
end

local function nav_key(key, direction)
  rex.bind(key, function(ctx)
    if vim_focused(ctx) then return false end
    rex.session.focus_direction{ direction = direction }
    return true
  end)
end

nav_key("ctrl+h", "left")
nav_key("ctrl+j", "down")
nav_key("ctrl+k", "up")
nav_key("ctrl+l", "right")

-- File browser: ctrl+/ f opens one in a split, ctrl+/ g asks for a path.
-- A folder jumps the browser there (opening one if none is in the session);
-- a file opens in the viewer beside it (or beside the focused pane).
-- Actions on a Mac run on the Mac even for a remote session, so paths are
-- probed with a terminal block's list_dir on the session's host.
local FILES_BROWSER = "com.superlogical.fs.browser"
local TERMINAL = "com.superlogical.terminal"

local function browser_dir(block_id)
  local h = rex.block(block_id)
  if not h then return nil end
  local ok, res = pcall(function() return h:pwd{} end)
  if not ok or type(res) ~= "table" then return nil end
  local p = res.pwd or res.path
  if type(p) ~= "string" then return nil end
  return p:match("^file://[^/]*(/.*)$") or (p:sub(1, 1) == "/" and p or nil)
end

local function probe_path(terminal_id, path)
  local ok, res = pcall(function()
    return rex.block.call(TERMINAL, "list_dir", { block_id = terminal_id, path = path })
  end)
  if not ok or type(res) ~= "table" then return nil end
  local abs = res.path
  if type(abs) ~= "string" or abs == "" then abs = path end
  if res.status == "ok" then return abs, "directory" end
  if res.status == "not_dir" then return abs, "file" end
  return abs, "missing"
end

local function open_session_path(ctx, browser, kind, path)
  local opener = browser and browser.block_id or ctx.block_id

  if kind == "directory" then
    if browser then
      rex.session.focus_block{ block_id = browser.block_id }
      return rex.block(browser.block_id):go_to{ path = path }
    end
    return rex.session.new_split{
      direction = "horizontal",
      side = "after",
      focus = true,
      layout = {
        block = {
          flavor = FILES_BROWSER,
          label = "Files",
          options = { working_dir = path },
        },
      },
    }
  end

  if kind == "file" then
    return rex.session.open_items{
      items = { { path = path, kind = "file" } },
      opener = opener,
    }
  end

  if kind == "missing" then
    error("No such file or folder: " .. path)
  end

  -- No terminal block to probe with: let the viewer on the session's host
  -- open it. It resolves ~ itself and shows the reason if it can't.
  return rex.session.new_split{
    anchor_id = opener,
    direction = "horizontal",
    side = "after",
    focus = true,
    layout = {
      block = {
        flavor = "com.superlogical.viewer.file",
        options = { path = path },
      },
    },
  }
end

rex.action{
  name = "open_file_browser",
  title = "Open File Browser",
  description = "Split the focused pane and open the file browser.",
  category = "Layout",
  keywords = "files browser explorer folder",
  run = function()
    return rex.session.new_split{
      direction = "horizontal",
      side = "after",
      focus = true,
      layout = { block = { flavor = FILES_BROWSER, label = "Files" } },
    }
  end,
}

rex.action{
  name = "file_browser_go_to",
  title = "File Browser: Go to Path…",
  description = "Ask for a folder or file path: folders open in the file browser, files in the viewer.",
  category = "Files",
  keywords = "files browser path goto cd folder open image viewer",
  args = { path = "string?" },
  run = function(ctx, args)
    local input
    if args and args.path and args.path ~= "" then
      input = args.path
    else
      local why
      input, why = rex.ui.input{
        title = "Go to folder or open file",
        placeholder = "~/Downloads, /path/to/image.png",
        confirm = "Go",
      }
      if not input then
        if why == "cancelled" then return end
        error("go to path: " .. tostring(why))
      end
    end
    input = input:match("^%s*(.-)%s*$")
    if input == "" then return end

    local blocks = rex.session.list_blocks{}
    local browser
    local terminal_id
    for _, b in ipairs((blocks and blocks.blocks) or {}) do
      if b.flavor == FILES_BROWSER and b.placement == "placed" then
        if not browser or b.block_id == ctx.block_id then
          browser = b
        end
      elseif b.flavor == "com.superlogical.terminal.shell" and b.placement == "placed" then
        if b.block_id == ctx.block_id then
          terminal_id = b.block_id
        elseif not terminal_id then
          terminal_id = b.block_id
        end
      end
    end

    local path = input
    if input:sub(1, 1) ~= "/" and input:sub(1, 1) ~= "~" then
      local base = browser and browser_dir(browser.block_id)
      if base and base ~= "" then path = base .. "/" .. input end
    end

    local kind
    if terminal_id then
      path, kind = probe_path(terminal_id, path)
      if not path then path = input end
    end

    return open_session_path(ctx, browser, kind, path)
  end,
}

-- Ctrl+/ is a prefix: ctrl+/ p opens the palette, ctrl+/ z zooms a pane,
-- ctrl+/ f opens the file browser, ctrl+/ g goes to a folder or opens a file.
-- Direct ctrl+h/j/k/l still navigates panes (and splits inside vim).
rex.bind("ctrl+/>p", "client.palette.toggle")
rex.bind("ctrl+/>z", "pane.zoom")
rex.bind("ctrl+/>f", "open_file_browser")
rex.bind("ctrl+/>g", "file_browser_go_to")

-- In the file browser, o opens the selected item like Enter does, and
-- space filters like / does.
rex.bind("o", "com.superlogical.fs.open_entry")
rex.bind("space", "com.superlogical.fs.filter")

rex.bind("cmd+t", "new_tab_split")

-- Themes live in the app, not the server, so they are imported with the CLI.
-- Our TokyoNight lives at ~/.vim/rex/themes/tokyonight and is imported with:
--   rex -C DGYMac do client.theme.import path=$HOME/.vim/rex/themes/tokyonight
