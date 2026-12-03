// Policy for deciding whether an on-screen keyboard should be active, kept
// Qt-free so it can be unit tested under node (test/shell.d/osk-policy-test.sh).

// Hyprland reports power/volume buttons, GPIO keys, WMI hotkeys, virtual input
// devices, headset jacks, and AVRCP media endpoints under `keyboards`. None of
// those are physical keyboards someone types prose on, so filter them out before
// deciding whether a touch device needs an on-screen keyboard.
var NON_PHYSICAL_KEYBOARD_PATTERNS = [
  /^hl-virtual-keyboard/,
  /^virtual-?keyboard/,
  /^ydotool/,
  /^uinput/,
  /^omarchy-mobile-keyboard/,
  /^omarchy-osk/,
  /^squeekboard/,
  /^wvkbd/,
  /^maliit/,
  /^fcitx/,
  /^ibus/,
  /^power-?button/,
  /^sleep-?button/,
  /^lid-?switch/,
  /^video-?bus/,
  /^gpio[-_ ]?keys/,
  /^pm\d+[-_ ]?(pwrkey|resin)/,
  /pwrkey/,
  /(-|_| )wmi[-_ ]hotkeys(-\d+)?$/,
  /(-|_| )wireless[-_ ]radio[-_ ]control(-\d+)?$/,
  /(-|_| )hid[-_ ]events(-\d+)?$/,
  /consumer[-_ ]control/,
  /system[-_ ]control/,
  /headset[-_ ]?jack/,
  /button[-_ ]?jack/,
  /avrcp/,
  /(^|[-_ ])(power|sleep|volume)[-_ ](button|key|keys)($|[-_ ])/,
  /fingerprint/,
  /rfkill/,
  /acpi[-_ ]video/
]

function normalizeDeviceName(device) {
  if (!device) return ""
  if (typeof device === "string") return device.trim().toLowerCase()
  return String(device.name || "").trim().toLowerCase()
}

function isPhysicalKeyboard(device) {
  if (!device) return false
  if (typeof device === "object" && device.virtual === true) return false
  var name = normalizeDeviceName(device)
  if (!name) return false
  for (var i = 0; i < NON_PHYSICAL_KEYBOARD_PATTERNS.length; i++) {
    if (NON_PHYSICAL_KEYBOARD_PATTERNS[i].test(name)) return false
  }
  return true
}

function parseDevicesJson(raw) {
  if (!raw || typeof raw !== "string") {
    return { valid: false, keyboards: [], touch: [], tablets: [] }
  }
  var parsed
  try {
    parsed = JSON.parse(raw)
  } catch (e) {
    return { valid: false, keyboards: [], touch: [], tablets: [] }
  }
  if (!parsed || typeof parsed !== "object" || !Array.isArray(parsed.keyboards)) {
    return { valid: false, keyboards: [], touch: [], tablets: [] }
  }
  return {
    valid: true,
    keyboards: parsed.keyboards,
    touch: Array.isArray(parsed.touch) ? parsed.touch : [],
    tablets: Array.isArray(parsed.tablets) ? parsed.tablets : []
  }
}

function hasTouchInput(devices) {
  if (!devices || typeof devices !== "object") return false
  var touch = Array.isArray(devices.touch) ? devices.touch : []
  var tablets = Array.isArray(devices.tablets) ? devices.tablets : []
  return touch.length > 0 || tablets.length > 0
}

function physicalKeyboards(devices) {
  if (!devices || !Array.isArray(devices.keyboards)) return []
  return devices.keyboards.filter(isPhysicalKeyboard)
}

function hasPhysicalKeyboard(devices) {
  return physicalKeyboards(devices).length > 0
}

function normalizeMode(mode) {
  var value = String(mode || "").trim().toLowerCase()
  if (value === "on" || value === "off" || value === "auto") return value
  return "auto"
}

function parseModeFile(raw) {
  var text = String(raw || "").trim()
  if (!text) return "auto"
  if (text[0] === "{") {
    try {
      var parsed = JSON.parse(text)
      return normalizeMode(parsed && parsed.mode)
    } catch (e) {
      return "auto"
    }
  }
  return normalizeMode(text)
}

function shouldEnableOsk(devices, mode) {
  var normalized = normalizeMode(mode)
  if (normalized === "on") return true
  if (normalized === "off") return false
  if (!devices || devices.valid === false) return false
  return hasTouchInput(devices) && !hasPhysicalKeyboard(devices)
}

function nextToggledMode(currentlyEnabled) {
  return currentlyEnabled ? "off" : "on"
}

function isInputHotplugLine(line) {
  var text = String(line || "")
  return text.indexOf("UDEV") !== -1 && (text.indexOf(" add ") !== -1 || text.indexOf(" remove ") !== -1)
}

if (typeof module !== "undefined") {
  module.exports = {
    isPhysicalKeyboard: isPhysicalKeyboard,
    parseDevicesJson: parseDevicesJson,
    hasTouchInput: hasTouchInput,
    physicalKeyboards: physicalKeyboards,
    hasPhysicalKeyboard: hasPhysicalKeyboard,
    normalizeMode: normalizeMode,
    parseModeFile: parseModeFile,
    shouldEnableOsk: shouldEnableOsk,
    nextToggledMode: nextToggledMode,
    isInputHotplugLine: isInputHotplugLine
  }
}
