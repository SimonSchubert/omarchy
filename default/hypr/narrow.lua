-- On a phone-sized monitor, under 600 logical pixels wide (where the shell
-- shows its phone status bar and gesture bar), workspaces are compact, the
-- way a phone shows its apps: one window at a time filling the screen, each
-- new app on a workspace of its own, which the gesture bar swipes between
-- (default/hypr/workspace-modes.lua).
--
-- Only while no default was chosen under Appearance > Workspace Layout: one
-- saved there, compact or not, applies as on any other screen. Loaded after
-- the saved layouts (default/hypr/workspace-layouts.lua), and checked again
-- as monitors are added, removed, rotated, or rescaled.
--
-- Global compact default applies only when every active monitor is narrow
-- (an undocked phone). When a wide external monitor is attached (docked) or
-- the display turns wide, an auto-applied compact default steps back to
-- dwindle so desktop monitors are not trapped in phone mode; unplugging the
-- external monitor restores compact automatically.
--
-- Turn it off with omarchy_narrow_compact = false in hyprland.lua, before
-- Omarchy's defaults load.

local workspace_modes = require("default.hypr.workspace-modes")

-- The shell's Util.isNarrowWidth, kept in step.
local NARROW_WIDTH = 600

local auto_compact = false
local last_auto_mode = nil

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

local function all_narrow()
  local narrow, wide = 0, 0
  for _, monitor in ipairs(hl.get_monitors()) do
    local width = logical_width(monitor)
    if width then
      if width < NARROW_WIDTH then
        narrow = narrow + 1
      else
        wide = wide + 1
      end
    end
  end
  return narrow > 0 and wide == 0
end

local function follow()
  local current = workspace_modes.default_mode()
  if current ~= nil and current ~= last_auto_mode then
    return
  end

  if all_narrow() then
    if not auto_compact then
      auto_compact = true
      last_auto_mode = "compact"
      o.workspace_mode({ default = "compact" })
      workspace_modes.apply()
    end
  elseif auto_compact then
    auto_compact = false
    last_auto_mode = "dwindle"
    o.workspace_mode({ default = "dwindle" })
    workspace_modes.apply()
  end
end

follow()

-- The event may carry the monitor before its mode is set, so it is read
-- again from the monitor list.
hl.on("monitor.added", follow)
hl.on("monitor.removed", follow)
hl.on("monitor.layout_changed", follow)
