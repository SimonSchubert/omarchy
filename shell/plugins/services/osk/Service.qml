import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "OskPolicy.js" as OskPolicy

// Tracks touch input and physical keyboards through Hyprland's device table so
// any on-screen keyboard surface (built-in or platform plugin) can follow one
// shared policy: auto-enable when touch is present and no physical keyboard is
// attached, or obey an explicit on/off override from Quick Settings / IPC.
Item {
  id: root

  // Injected by omarchy-shell (the first-party service loader).
  property var shell: null

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string settingsDir: homeDir + "/.local/state/omarchy/settings"
  readonly property string modeFilePath: settingsDir + "/osk-mode.json"

  property bool stateLoaded: false
  property var devicesState: ({ valid: false, keyboards: [], touch: [], tablets: [] })
  property string mode: "auto"

  readonly property bool touchAvailable: OskPolicy.hasTouchInput(devicesState)
  readonly property bool physicalKeyboardConnected: OskPolicy.hasPhysicalKeyboard(devicesState)
  readonly property bool enabled: OskPolicy.shouldEnableOsk(devicesState, mode)

  property bool refreshPending: false
  property bool hasPendingPersist: false
  property string pendingPersistMode: "auto"

  function refresh() {
    if (devicesProbe.running) {
      root.refreshPending = true
      return
    }
    root.refreshPending = false
    devicesProbe.running = true
  }

  function scheduleRefresh() {
    hotplugDebounce.restart()
  }

  function setMode(nextMode) {
    var normalized = OskPolicy.normalizeMode(nextMode)
    if (root.mode === normalized) return
    root.mode = normalized
    persistMode(normalized)
  }

  function toggle() {
    setMode(OskPolicy.nextToggledMode(root.enabled))
  }

  function resetAuto() {
    setMode("auto")
  }

  function persistMode(value) {
    if (modeWriter.running) {
      root.pendingPersistMode = value
      root.hasPendingPersist = true
      return
    }
    var payload = JSON.stringify({ mode: value })
    modeWriter.command = [
      "bash", "-c",
      "mkdir -p \"$1\" && printf '%s\\n' \"$2\" > \"$3.tmp\" && mv -f \"$3.tmp\" \"$3\"",
      "_",
      root.settingsDir,
      payload,
      root.modeFilePath
    ]
    modeWriter.running = true
  }

  function loadModeFromFile() {
    if (!modeFileReader.running) modeFileReader.running = true
  }

  function statusJson() {
    return JSON.stringify({
      stateLoaded: root.stateLoaded,
      mode: root.mode,
      enabled: root.enabled,
      touchAvailable: root.touchAvailable,
      physicalKeyboardConnected: root.physicalKeyboardConnected
    })
  }

  Timer {
    id: hotplugDebounce
    interval: 250
    repeat: false
    onTriggered: root.refresh()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event || !event.name) return
      var name = String(event.name)
      if (name === "activelayout" || name === "configreloaded"
          || name === "monitoradded" || name === "monitorremoved") {
        root.scheduleRefresh()
      }
    }
  }

  Process {
    id: devicesProbe
    command: ["hyprctl", "-j", "devices"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = OskPolicy.parseDevicesJson(text)
        if (parsed.valid) {
          root.devicesState = parsed
          root.stateLoaded = true
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0 && !root.stateLoaded) root.stateLoaded = true
      if (root.refreshPending) root.refresh()
    }
  }

  // Zero-polling input hotplug monitor so attaching/detaching a USB or Bluetooth
  // keyboard updates `physicalKeyboardConnected` immediately.
  Process {
    id: inputMonitor
    command: ["udevadm", "monitor", "--udev", "--subsystem-match=input"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        if (OskPolicy.isInputHotplugLine(line)) root.scheduleRefresh()
      }
    }
  }

  Process {
    id: modeFileReader
    command: ["bash", "-c", "cat \"$1\" 2>/dev/null || true", "_", root.modeFilePath]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.mode = OskPolicy.parseModeFile(text)
    }
  }

  Process {
    id: modeWriter
    onExited: function() {
      if (root.hasPendingPersist) {
        var next = root.pendingPersistMode
        root.hasPendingPersist = false
        root.persistMode(next)
        return
      }
      modeDirWatcher.reload()
    }
  }

  FileView {
    id: modeDirWatcher
    path: root.modeFilePath
    watchChanges: true
    printErrors: false
    onFileChanged: root.loadModeFromFile()
  }

  Component.onCompleted: {
    loadModeFromFile()
    refresh()
  }

  ShellIpc {
    target: "osk"

    function status(): string {
      return root.statusJson()
    }

    function refresh(): void {
      root.refresh()
    }

    function setMode(nextMode: string): string {
      root.setMode(nextMode)
      return root.mode
    }

    function toggle(): string {
      root.toggle()
      return root.mode
    }

    function resetAuto(): string {
      root.resetAuto()
      return root.mode
    }
  }
}
