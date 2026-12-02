-- On a phone-sized monitor, under 600 logical pixels wide (where the shell
-- shows its phone status bar and gesture bar), workspaces are compact, the
-- way a phone shows its apps: one window at a time filling the screen, each
-- new app on a workspace of its own, which the gesture bar swipes between
-- (default/hypr/workspace-modes.lua).
--
-- Only while no default was chosen under Appearance > Workspace Layout: one
-- saved there, compact or not, applies as on any other screen. Loaded after
-- the saved layouts (default/hypr/workspace-layouts.lua), and checked again
-- as a monitor arrives or turns narrow (the monitor rules applying as the
-- config loads). A monitor that turns wide later (rotated, rescaled) stays
-- compact until the next reload, since a workspace rule can't be taken back;
-- a phone's screen does not change size.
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

local function any_narrow()
  for _, monitor in ipairs(hl.get_monitors()) do
    local width = logical_width(monitor)
    if width and width < NARROW_WIDTH then
      return true
    end
  end
  return false
end

local function follow()
  if workspace_modes.default_mode() or not any_narrow() then
    return
  end

  o.workspace_mode({ default = "compact" })
  workspace_modes.apply()
end

follow()

-- The event may carry the monitor before its mode is set, so it is read
-- again from the monitor list.
hl.on("monitor.added", follow)
hl.on("monitor.layout_changed", follow)
