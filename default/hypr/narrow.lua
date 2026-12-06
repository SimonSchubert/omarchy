-- On a phone, where every monitor is under 600 logical pixels wide (where the
-- shell shows its phone status bar and gesture bar), workspaces are compact,
-- the way a phone shows its apps: one window at a time filling the screen,
-- each new app on a workspace of its own, which the gesture bar swipes
-- between (default/hypr/workspace-modes.lua). With a wider monitor attached
-- as well, workspaces keep their layouts on every monitor, since a default
-- covers workspaces on all of them.
--
-- The screen's size decides, over the layouts chosen with Super + L or under
-- Appearance > Workspace Layout: they are set aside, not forgotten, while
-- every monitor is narrow, and come back once one is wide again (a window
-- resized, a phone rotated, a monitor plugged in), which reloads the config.
-- A layout picked while narrow holds until the screens next change. Loaded
-- after the saved layouts (default/hypr/workspace-layouts.lua), and checked
-- again as a monitor arrives, goes or changes size (the monitor rules
-- applying as the config loads).
--
-- Turn it off with omarchy_narrow_compact = false in hyprland.lua, before
-- Omarchy's defaults load.

local workspace_modes = require("default.hypr.workspace-modes")

-- The shell's Util.isNarrowWidth, kept in step.
local NARROW_WIDTH = 600

-- The width the monitor shows in logical pixels. Width and height are the
-- panel's own, so a quarter turn (an odd transform) swaps them.
local function logical_width(monitor)
  local width, height, scale = monitor.width, monitor.height, monitor.scale
  if not width or not height or not scale or scale <= 0 then
    return nil
  end
  if (monitor.transform or 0) % 2 == 1 then
    width = height
  end
  return width / scale
end

-- The monitors' widths, mirrors left out (they show another's workspaces).
local function monitor_widths()
  local list = {}
  for _, monitor in ipairs(hl.get_monitors()) do
    local width = logical_width(monitor)
    if width and not monitor.is_mirror then
      table.insert(list, width)
    end
  end
  return list
end

local function all_narrow(widths)
  for _, width in ipairs(widths) do
    if width >= NARROW_WIDTH then
      return false
    end
  end
  return #widths > 0
end

-- Whether compact was chosen here during this config load.
local compact_on = false

local function follow()
  local narrow = all_narrow(monitor_widths())

  -- A workspace rule can't be taken back, so the saved layouts come back by
  -- loading the config again, which finds a wide monitor and leaves them be.
  if compact_on then
    if not narrow then
      compact_on = false
      hl.exec_cmd("hyprctl reload")
    end
    return
  end

  if not narrow then
    return
  end

  compact_on = true
  o.workspace_mode({ default = "compact" })
  for workspace, mode in pairs(workspace_modes.own_modes()) do
    if mode ~= "compact" then
      o.workspace_mode({ workspace = workspace, mode = "compact" })
    end
  end
  workspace_modes.apply()

  -- Moving between apps with the gesture bar slides, as a phone does.
  -- Hyprland animates every workspace alike, so this is only for a phone,
  -- never for a workspace made compact on a desktop; the config reload that
  -- a wide screen brings takes it back.
  hl.animation({ leaf = "workspaces", enabled = true, speed = 3, bezier = "easeOutQuint", style = "slide" })
end

follow()

-- The event may carry the monitor before its mode is set, so it is read
-- again from the monitor list; a removed one can still be listed as the
-- event arrives.
hl.on("monitor.added", follow)
hl.on("monitor.layout_changed", follow)
hl.on("monitor.removed", function()
  hl.timer(follow, { type = "oneshot", timeout = 1 })
end)
