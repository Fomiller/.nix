rex.set("resume.trust.claude.flags.--dangerously-skip-permissions", "keep")
rex.set("resume.trust.claude.flags.--name", "drop")
rex.set("resume.trust.claude.flags.--messaging-socket-path", "drop")

-- The Nix nvim wrapper adds --cmd itself, so the restart drops it.
local editor_flags = { ["--cmd"] = { "drop", values = 1 } }
for _, prog in ipairs({ "nvim", "vim" }) do
  rex.set("resume.trust." .. prog, { command = { prog }, flags = editor_flags, detect = true })
  rex.set("resume.trust." .. prog .. "-file", { command = { prog, rex.match.any }, flags = editor_flags, detect = true })
end

rex.set("resume.trust.k9s", {
  command = { "k9s" },
  flags = {
    ["-n"] = { "keep", values = 1 },
    ["--namespace"] = { "keep", values = 1 },
    ["--context"] = { "keep", values = 1 },
    ["-c"] = { "keep", values = 1 },
    ["--command"] = { "keep", values = 1 },
    ["-A"] = "keep",
    ["--all-namespaces"] = "keep",
    ["--readonly"] = "keep",
  },
  detect = true,
})

local function go_back(ctx, scope)
  if not ctx.session_id then return end
  local view = rex.call("session.view", { session_id = ctx.session_id })
  local req = {}
  if scope == "window" then
    req.session_id = ctx.session_id
    req.not_window_id = view.active_window_id
  else
    req.not_session_id = ctx.session_id
  end
  local res = rex.call("focus_history.reverse", req)
  if res.reversed then
    pcall(rex.client.queue, "session.select", { session_id = res.session_id, window_id = res.window_id })
  end
  return res
end

rex.action{ name = "last_window", title = "Last Window", run = function(ctx) return go_back(ctx, "window") end }
rex.action{ name = "last_session", title = "Last Session", run = function(ctx) return go_back(ctx, "session") end }

local prefix = "ctrl+a"
local function bind(key, action, args)
  rex.bind(prefix .. ">" .. key, action, args)
end

bind("ctrl+a", "pane.send_key", { key = "ctrl+a" })

bind("c", "client.tab.new")
bind("n", "client.tab.next")
bind("p", "client.tab.previous")
bind(",", "client.tab.rename")
bind("shift+7", "client.tab.close")
for i = 1, 9 do
  bind(tostring(i), "client.tab.goto", { index = i })
end

bind("shift+'", "pane.split", { direction = "down" })
bind("shift+5", "pane.split", { direction = "right" })
bind("x", "pane.close")
bind("z", "pane.zoom")
bind("o", "pane.focus_next")
bind("[", "pane.copy_mode.enter")
for _, dir in ipairs({ "left", "down", "up", "right" }) do
  bind(dir, "pane.focus", { direction = dir })
  bind("ctrl+" .. dir, "pane.resize", { direction = dir })
end

bind("s", "session.switch")
bind("w", "session.switch")
bind("shift+t", "session.switch")
bind("shift+4", "session.rename")
bind("shift+9", "session.previous")
bind("shift+0", "session.next")

bind("l", "last_window")
bind("shift+l", "last_session")

bind("shift+r", "client.config.reload")
