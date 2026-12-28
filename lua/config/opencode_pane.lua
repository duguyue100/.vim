-- Open/reuse the OpenCode TUI pane in Rex (or tmux as a fallback).
local M = {}

local function rex_bin()
  return (vim.env.REX_BIN_DIR and (vim.env.REX_BIN_DIR .. "/rex")) or "rex"
end

local function rex_run(args)
  local out = vim.fn.system(vim.list_extend({ rex_bin() }, args))
  return out, vim.v.shell_error == 0
end

local function rex_json(args)
  local out, ok = rex_run(args)
  if not ok then return nil end
  local decoded_ok, decoded = pcall(vim.json.decode, out)
  if decoded_ok then return decoded end
end

-- Return the window info, session, and current block for this Neovim.
local function rex_window_info()
  local block_id = vim.env.REX_BLOCK
  if not block_id or block_id == "" then return nil end
  local block = rex_json({ "block", "inspect", block_id, "--json" })
  if not (block and block.session_id and block.block) then return nil end
  local info = rex_json({
    "window", "inspect",
    "-s", block.session_id,
    block.block.window_id,
    "--json",
  })
  if not info then return nil end
  return info, block.session_id, block_id
end

local function rex_find_opencode(info, current)
  for _, layer in ipairs((info and info.layers) or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if block.label == "opencode" and block.block_id ~= current then
        return block.block_id
      end
    end
  end
end

-- Prefer the sibling terminal below Neovim (the bottom pane) as the split
-- anchor, so opencode opens beside the bottom terminal rather than beside the
-- editor.
local function rex_split_anchor(info, current, existing)
  local rects = {}
  local function walk(node)
    if not node then return end
    if node.block_id then
      rects[node.block_id] = node.rect
    elseif node.split then
      walk(node.split.before)
      walk(node.split.after)
    end
  end
  for _, layer in ipairs(info.layers or {}) do
    walk(layer.layout)
  end

  local cur = rects[current]
  local best, best_score
  for _, layer in ipairs(info.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      local id = block.block_id
      if id ~= current and id ~= existing and block.label ~= "opencode" then
        local r = rects[id]
        local score = 1
        if cur and r then
          local below = cur[2] + cur[4]
          if r[2] >= below - 1e-6 then
            score = r[2] - below
          else
            score = 1000 + math.abs(r[2] - cur[2])
          end
        end
        if not best or score < best_score then
          best, best_score = id, score
        end
      end
    end
  end
  return best or current
end

local function rex_open(session)
  local info, session_id, current = rex_window_info()
  if not info then return end
  local existing = rex_find_opencode(info, current)
  local anchor = rex_split_anchor(info, current, existing)

  if existing then
    rex_run({ "block", "close", "-s", session_id, existing })
  end

  local args = {
    "split",
    "-s", session_id,
    "-b", anchor,
    "--split", "right",
    "--ratio", "50",
    "--label", "opencode",
    "--focus=false",
    "--cwd", vim.fn.getcwd(),
    "--", "opencode",
  }
  if session then
    vim.list_extend(args, { "--session", session })
  end
  rex_run(args)
end

local function rex_paste(text)
  local info, session_id, current = rex_window_info()
  local block_id = info and rex_find_opencode(info, current)
  if not block_id then return false end
  local payload = vim.json.encode({
    session_id = session_id,
    block_id = block_id,
    event = { type = "paste", payload = { text = text } },
  })
  local _, ok = rex_run({ "api", "call", "block.event", payload })
  if not ok then return false end
  _, ok = rex_run({ "send-key", "-s", session_id, "-b", block_id, "enter" })
  return ok
end

local function rex_kill()
  local info, session_id, current = rex_window_info()
  local block_id = info and rex_find_opencode(info, current)
  if not block_id then return end
  rex_run({ "block", "close", "-s", session_id, block_id })
end

local function tmux_has_pane()
  vim.fn.system("tmux list-panes -F '#{pane_index}' | grep -q '^2$'")
  return vim.v.shell_error == 0
end

local function tmux_open(session)
  local cmd = session and ("opencode --session " .. session) or "opencode"
  local quoted = vim.fn.shellescape(cmd)
  local script = table.concat({
    "if tmux list-panes -F '#{pane_index}' | grep -q '^2$';",
    "tmux respawn-pane -k -t 2 " .. quoted .. ";",
    "else;",
    "tmux split-window -h -t 1 -d " .. quoted .. ";",
    "end",
  }, " ")
  vim.fn.system({ "fish", "-c", script })
end

local function tmux_paste(text)
  if not tmux_has_pane() then return false end
  vim.fn.system({ "tmux", "set-buffer", "-b", "opencode-oa", text })
  if vim.v.shell_error ~= 0 then return false end
  vim.fn.system({ "tmux", "paste-buffer", "-p", "-d", "-b", "opencode-oa", "-t", "2" })
  if vim.v.shell_error ~= 0 then return false end
  vim.fn.system({ "tmux", "send-keys", "-t", "2", "Enter" })
  return vim.v.shell_error == 0
end

local function tmux_kill()
  local cmd = table.concat({
    "tmux list-panes -F '#{pane_index}' | grep -q '^2$'",
    "&&",
    "pane_pid=$(tmux display-message -p -t 2 '#{pane_pid}')",
    '&& pkill -TERM -P "$pane_pid"',
    "&& tmux kill-pane -t 2",
  }, " ")
  vim.fn.jobstart({ "bash", "-c", cmd }, { detach = true })
end

---Open or restart the OpenCode pane, attached to `session` if given.
---@param session? string
function M.open(session)
  if vim.env.REX_BLOCK and vim.env.REX_BLOCK ~= "" then
    rex_open(session)
  elseif vim.env.TMUX then
    tmux_open(session)
  end
end

---Paste text into the OpenCode pane and press Enter.
---@param text string
---@return boolean
function M.paste(text)
  if vim.env.REX_BLOCK and vim.env.REX_BLOCK ~= "" then
    return rex_paste(text)
  elseif vim.env.TMUX then
    return tmux_paste(text)
  end
  return false
end

---Close the OpenCode pane if it exists.
function M.kill()
  if vim.env.REX_BLOCK and vim.env.REX_BLOCK ~= "" then
    rex_kill()
  elseif vim.env.TMUX then
    tmux_kill()
  end
end

return M
