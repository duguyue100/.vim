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

-- File browser: ctrl+/ f opens one in a split, ctrl+/ g asks for a folder
-- path and jumps the browser there (opening one if none is in the session).
local FILES_BROWSER = "com.superlogical.fs.browser"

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
  title = "File Browser: Go to Folder…",
  description = "Ask for a folder path and show it in the file browser.",
  category = "Files",
  keywords = "files browser path goto cd folder",
  run = function(ctx)
    local path, why = rex.ui.input{
      title = "Go to folder",
      placeholder = "~/Downloads or /absolute/path",
      confirm = "Open folder",
    }
    if not path then
      if why == "cancelled" then return end
      error("go to folder: " .. tostring(why))
    end
    path = path:match("^%s*(.-)%s*$")
    if path == "" then return end

    local blocks = rex.session.list_blocks{}
    local browser
    for _, b in ipairs((blocks and blocks.blocks) or {}) do
      if b.flavor == FILES_BROWSER and b.placement == "placed" then
        browser = b
        if b.block_id == ctx.block_id then break end
      end
    end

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
  end,
}

-- Ctrl+/ is a prefix: ctrl+/ p opens the palette, ctrl+/ z zooms a pane,
-- ctrl+/ f opens the file browser, ctrl+/ g jumps it to a folder.
-- Direct ctrl+h/j/k/l still navigates panes (and splits inside vim).
rex.bind("ctrl+/>p", "client.palette.toggle")
rex.bind("ctrl+/>z", "pane.zoom")
rex.bind("ctrl+/>f", "open_file_browser")
rex.bind("ctrl+/>g", "file_browser_go_to")

rex.bind("cmd+t", "new_tab_split")

-- Themes live in the app, not the server, so they are imported with the CLI.
-- Our TokyoNight lives at ~/.vim/rex/themes/tokyonight and is imported with:
--   rex -C DGYMac do client.theme.import path=$HOME/.vim/rex/themes/tokyonight
