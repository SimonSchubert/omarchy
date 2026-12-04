-- On a phone, where every monitor is under 600 logical pixels wide (where the
-- shell shows its phone status bar and gesture bar), workspaces are compact,
-- the way a phone shows its apps: one window at a time filling the screen,
-- each new app on a workspace of its own, which the gesture bar swipes
-- between (default/hypr/workspace-modes.lua). With a wider monitor attached
-- as well, workspaces keep upstream's layouts on every monitor, since a
-- default covers workspaces on all of them.
--
-- Only while no default was chosen under Appearance > Workspace Layout: one
-- saved there, compact or not, applies as on any other screen. Loaded after
-- the saved layouts (default/hypr/workspace-layouts.lua), and checked again
-- as a monitor arrives, goes or turns narrow (the monitor rules applying as
-- the config loads). A workspace rule can't be taken back, so a wider monitor
-- plugged in once compact was chosen here reloads the config, which leaves
-- the default alone while it is attached. One of the monitors compact was
-- chosen on turning wide (a phone rotated) stays compact.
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

-- The monitors with a size, mirrors left out (they show another's workspaces).
local function sized_monitors()
  local list = {}
  for _, monitor in ipairs(hl.get_monitors()) do
    local width = logical_width(monitor)
    if width and not monitor.is_mirror then
      table.insert(list, { name = monitor.name, width = width })
    end
  end
  return list
end

local function all_narrow(monitors)
  for _, monitor in ipairs(monitors) do
    if monitor.width >= NARROW_WIDTH then
      return false
    end
  end
  return #monitors > 0
end

-- The monitors attached when compact was chosen here, by name; nil while it
-- wasn't.
local compact_on = nil

local function follow()
  local monitors = sized_monitors()

  if compact_on then
    for _, monitor in ipairs(monitors) do
      if not compact_on[monitor.name] and monitor.width >= NARROW_WIDTH then
        compact_on = nil
        hl.exec_cmd("hyprctl reload")
        return
      end
    end
    return
  end

  if workspace_modes.default_mode() or not all_narrow(monitors) then
    return
  end

  compact_on = {}
  for _, monitor in ipairs(monitors) do
    compact_on[monitor.name] = true
  end
  o.workspace_mode({ default = "compact" })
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
