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

-- The server's focus history is kept per principal, and these actions run on
-- the Mac's own server, so they can't see the app's tab switches. Track it here.
local last_window = {}
local last_session = nil

local function here(ctx)
  if not ctx.session_id then return nil end
  local view = rex.call("session.view", { session_id = ctx.session_id })
  return { session_id = ctx.session_id, window_id = view.active_window_id }
end

-- A queued session.select resolves the session on the Mac's server, so a
-- remote session isn't found. Ask the session's own server to tell the app.
local function app_client(ctx)
  local fallback
  for _, c in ipairs(rex.call("client.list", {}).clients or {}) do
    if c.client_id == ctx.client_id then return c.client_id end
    if not fallback and c.connection_state == "connected" and c.info
        and c.info.kind == "app" and c.info.platform == "macos" then
      fallback = c.client_id
    end
  end
  return fallback
end

local function show(ctx, spot)
  if spot.session_id == ctx.session_id then
    local view = rex.call("session.view", { session_id = spot.session_id })
    for i, w in ipairs(view.windows) do
      if w.window_id == spot.window_id then
        rex.client.queue("client.tab.goto", { index = i })
        return
      end
    end
    error("window gone")
  end
  -- Inside an action, client.perform waits on the app until it times out, so
  -- it runs once the action has returned.
  local client_id = app_client(ctx)
  rex.after(0, function()
    rex.call("client.perform", { client_id = client_id, action = "session.select", args = spot })
  end)
end

-- The Mac app runs these on its own server, which may not keep this file's
-- state between key presses. Run them on the session's server instead.
local function forwarded(ctx, name)
  if not ctx.server or not ctx.session_id then return false end
  local res = rex.call("client.action", { action = name, session_id = ctx.session_id, origin = "key" })
  for _, a in ipairs(res.client_actions or {}) do
    rex.client.queue(a.action, a.args)
  end
  return true
end

local function tracked(name, title, scope, action, args)
  rex.action{
    name = name,
    title = title,
    run = function(ctx)
      if forwarded(ctx, name) then return end
      local spot = here(ctx)
      if spot then
        if scope == "window" then
          last_window[spot.session_id] = spot.window_id
        else
          last_session = spot
        end
      end
      rex.client.queue(action, args)
    end,
  }
end

rex.action{
  name = "last_window",
  title = "Last Window",
  run = function(ctx)
    if forwarded(ctx, "last_window") then return end
    local spot = here(ctx)
    if not spot then return end
    local target = last_window[spot.session_id]
    if not target or target == spot.window_id then return end
    last_window[spot.session_id] = spot.window_id
    local ok = pcall(show, ctx, { session_id = spot.session_id, window_id = target })
    if not ok then last_window[spot.session_id] = nil end
  end,
}

rex.action{
  name = "last_session",
  title = "Last Session",
  run = function(ctx)
    if forwarded(ctx, "last_session") then return end
    local spot = here(ctx)
    if not spot or not last_session or last_session.session_id == spot.session_id then return end
    local target = last_session
    last_session = spot
    local ok = pcall(show, ctx, target)
    if not ok then last_session = nil end
  end,
}

tracked("tab_new", "New Tab (tracked)", "window", "client.tab.new")
tracked("tab_next", "Next Tab (tracked)", "window", "client.tab.next")
tracked("tab_previous", "Previous Tab (tracked)", "window", "client.tab.previous")
for i = 1, 9 do
  tracked("tab_goto_" .. i, "Go to Tab " .. i .. " (tracked)", "window", "client.tab.goto", { index = i })
end
tracked("session_pick", "Change Session (tracked)", "session", "session.switch")
tracked("session_prev", "Previous Session (tracked)", "session", "session.previous")
tracked("session_next", "Next Session (tracked)", "session", "session.next")

local prefix = "ctrl+a"
local function bind(key, action, args)
  rex.bind(prefix .. ">" .. key, action, args)
end

bind("ctrl+a", "pane.send_key", { key = "ctrl+a" })

bind("c", "tab_new")
bind("n", "tab_next")
bind("p", "tab_previous")
bind(",", "client.tab.rename")
bind("shift+7", "client.tab.close")
for i = 1, 9 do
  bind(tostring(i), "tab_goto_" .. i)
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

bind("s", "session_pick")
bind("w", "session_pick")
bind("shift+t", "session_pick")
bind("shift+4", "session.rename")
bind("shift+9", "session_prev")
bind("shift+0", "session_next")

bind("l", "last_window")
bind("shift+l", "last_session")

bind("shift+r", "client.config.reload")
