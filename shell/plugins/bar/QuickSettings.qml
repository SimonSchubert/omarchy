import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A phone's quick settings, under a phone status bar (Bar.compactScreen): a
// sheet pulled down from the bar that follows the finger (pull and release,
// from the bar), and pushed back up the same way from anywhere on it. Let go,
// it settles open or closed by how far it went and how fast. A tap below it
// or Escape closes it too.
//
// It holds the time and date, buttons for the Omarchy menu's Setup and
// System pages, switches for Wi-Fi, Bluetooth, Do Not Disturb, Night Light
// and Stay Awake, the focused workspace's layout, which a tap switches as
// the workspaces widget does (a long press opens the default layout's menu
// page), brightness and volume sliders, and below them the bar's
// widgets the status bar has no room for (Bar.qml's ShadeWidgets, as this
// item's children), each opening what it opens on the bar. The switches and
// sliders work through the widgets and services the bar already has, and
// leave out what this machine lacks: Wi-Fi without a radio, brightness
// without a display that takes it, or anything whose widget is not in the
// layout.
Item {
  id: root

  // The bar (Bar.qml), for its widgets and the shell.
  required property QtObject bar
  property var screen: null
  default property alias widgets: widgetHolder.data

  property bool opened: false
  // How far the sheet sits above its place: 0 open, sheetHeight gone.
  property real sheetOffset: 0
  // Whether a finger is moving it, rather than it settling.
  property bool sheetHeld: false
  // Whether that finger is on the status bar, pulling the sheet down. Until
  // it lifts the window takes neither the pointer nor the keyboard: either
  // would take the press from the bar, and the sheet would stop following.
  property bool pulledFromBar: false
  readonly property real sheetHeight: Math.min(content.implicitHeight, window.height > 0 ? window.height : content.implicitHeight)
  readonly property real sheetShown: sheetHeight <= 0 ? 0 : Math.max(0, Math.min(1, 1 - sheetOffset / sheetHeight))
  // A release this fast, in pixels a second, settles the sheet the way it
  // was going however far it went.
  readonly property real flingVelocity: Style.space(600)

  // What the switches and sliders work through, found as the sheet opens:
  // the widgets are made and remade with the bar.
  property var networkWidget: null
  property var cellularWidget: null
  property var bluetoothWidget: null
  property var monitorWidget: null
  property var audioWidget: null
  readonly property var shell: bar ? bar.shell : null
  readonly property var notificationService: shell ? shell.firstPartyServiceFor("omarchy.notifications") : null
  readonly property var nightlightService: shell ? shell.firstPartyServiceFor("omarchy.nightlight") : null
  readonly property var idleService: shell ? shell.firstPartyServiceFor("omarchy.idle") : null
  readonly property var oskService: shell ? shell.firstPartyServiceFor("omarchy.osk") : null

  readonly property int pad: Style.space(16)
  readonly property int gap: Style.spacing.sm
  // Drawn as the bar's panels are, which it opens over it.
  readonly property color text: Commons.Color.popups.text
  readonly property color tileFill: Util.alpha(Commons.Color.popups.text, 0.06)

  // The focused workspace's layout, as the workspaces widget shows it on a
  // larger screen, through the same commands: read as the sheet opens, and
  // again once a tap has switched it.
  property string layoutMode: ""
  readonly property var layoutNames: ({ dwindle: "dock.layoutTiling", floating: "dock.layoutFloating", scrolling: "dock.layoutScrolling", compact: "dock.layoutCompact" })
  readonly property var layoutGlyphs: ({ dwindle: "󱓻", floating: "󰔶", scrolling: "󰝥", compact: "󰄜" })

  function readLayout() {
    if (!layoutRead.running) layoutRead.running = true
  }

  Process {
    id: layoutRead
    command: ["omarchy-hyprland-workspace-layout-current"]
    stdout: StdioCollector {
      onStreamFinished: root.layoutMode = text.trim()
    }
  }

  Process {
    id: layoutCycle
    command: ["omarchy-hyprland-workspace-layout-toggle"]
    onExited: root.readLayout()
  }

  function findWidgets() {
    if (!bar || typeof bar.findPanelWidget !== "function") return
    root.networkWidget = bar.findPanelWidget("omarchy.network")
    root.cellularWidget = bar.findPanelWidget("omarchy.cellular")
    root.bluetoothWidget = bar.findPanelWidget("omarchy.bluetooth")
    root.monitorWidget = bar.findPanelWidget("omarchy.monitor")
    root.audioWidget = bar.findPanelWidget("omarchy.audio")
  }

  NumberAnimation {
    id: sheetSettle
    property bool closing: false
    target: root
    property: "sheetOffset"
    duration: Style.duration(220)
    easing.type: Easing.OutCubic
    onFinished: if (closing) root.finishClose()
  }

  function settleSheet(open) {
    sheetSettle.stop()
    sheetSettle.closing = !open
    sheetSettle.to = open ? 0 : Math.max(root.sheetHeight, 1)
    sheetSettle.start()
  }

  function open() {
    if (root.opened) return
    root.findWidgets()
    root.readLayout()
    root.sheetOffset = root.sheetHeight
    root.opened = true
  }

  // The sheet follows a finger: distance is how far down from closed it is.
  function pull(distance) {
    root.sheetHeld = true
    if (!root.opened) {
      root.pulledFromBar = true
      root.open()
    }
    sheetSettle.stop()
    root.sheetOffset = Math.max(0, Math.min(root.sheetHeight, root.sheetHeight - distance))
  }

  // The finger lets go, moving velocity pixels a second downward (negative is
  // up). The sheet goes the way it was pulled once that is a third of its
  // height (down from the bar, or up from open), or flung either way.
  function release(velocity) {
    var opening = root.pulledFromBar
    root.pulledFromBar = false
    if (!root.sheetHeld) return
    root.sheetHeld = false
    var shown = root.sheetHeight - root.sheetOffset
    var openPast = opening ? root.sheetHeight / 3 : root.sheetHeight * 2 / 3
    root.settleSheet(velocity > root.flingVelocity || (velocity > -root.flingVelocity && shown > openPast))
  }

  // The sheet goes up first, then closes.
  function close() {
    if (!root.opened || (sheetSettle.running && sheetSettle.closing)) return
    root.sheetHeld = false
    root.pulledFromBar = false
    root.settleSheet(false)
  }

  function finishClose() {
    sheetSettle.stop()
    root.sheetHeld = false
    root.pulledFromBar = false
    root.opened = false
  }

  // One of the Omarchy menu's pages, in place of the sheet.
  function openMenu(route) {
    if (root.shell) root.shell.summon("omarchy.menu", JSON.stringify({ menu: route }))
    root.close()
  }

  // Opening a KeyboardPanel from Quick Settings (a long-pressed switch or a
  // ShadeWidgets tile) replaces the shade so two overlay surfaces do not stack.
  // PopupCard (xdg-popup, identified by triggerMode) needs its parent surface
  // to stay mapped while open, so leave the shade up for those.
  Connections {
    target: root.bar
    function onActivePopoutChanged() {
      var popout = root.bar ? root.bar.activePopout : null
      if (!popout || !root.opened) return
      if ("triggerMode" in popout) return
      root.finishClose()
    }
  }

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
    enabled: root.opened
  }

  PanelWindow {
    id: window

    screen: root.screen
    visible: root.opened
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }
    WlrLayershell.namespace: "omarchy-quick-settings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.pulledFromBar ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand
    mask: root.pulledFromBar ? noInput : allInput

    Region { id: noInput }
    Region { id: allInput; item: window.contentItem }

    Item {
      anchors.fill: parent
      focus: root.opened
      Keys.onEscapePressed: root.close()

      // Below the sheet: a tap there closes it.
      Rectangle {
        anchors.fill: parent
        color: Commons.Color.menu.scrim
        opacity: root.sheetShown

        MouseArea {
          anchors.fill: parent
          onClicked: root.close()
        }
      }

      Rectangle {
        id: sheet

        width: parent.width
        height: root.sheetHeight
        y: -Math.round(root.sheetOffset)
        color: Commons.Color.popups.background
        clip: true

        // Takes the taps that miss its controls, so they do not reach the
        // area behind it.
        MouseArea { anchors.fill: parent }

        Flickable {
          id: flick
          anchors.fill: parent
          contentHeight: content.implicitHeight
          interactive: contentHeight > height
          boundsBehavior: Flickable.StopAtBounds

          Column {
            id: content

            // Right-to-left languages read the sheet mirrored.
            LayoutMirroring.enabled: Commons.I18n.rightToLeft
            LayoutMirroring.childrenInherit: true

            x: root.pad
            width: sheet.width - root.pad * 2
            topPadding: root.pad
            spacing: Style.spacing.lg

            Item {
              width: parent.width
              height: Math.max(clockColumn.implicitHeight, buttons.implicitHeight)

              Column {
                id: clockColumn
                anchors.verticalCenter: parent.verticalCenter
                Text {
                  text: clock.date.toLocaleString(Qt.locale(Commons.I18n.formatLocale), "HH:mm")
                  color: root.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.displayLarge
                }
                Text {
                  text: clock.date.toLocaleString(Qt.locale(Commons.I18n.formatLocale), Commons.I18n.t("quickSettings.dateFormat"))
                  color: root.text
                  opacity: 0.7
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }
              }

              Row {
                id: buttons
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.gap

                RoundButton {
                  glyph: "󰒓"
                  label: Commons.I18n.t("quickSettings.settings")
                  onClicked: root.openMenu("setup")
                }
                RoundButton {
                  glyph: "󰐥"
                  label: Commons.I18n.t("quickSettings.power")
                  onClicked: root.openMenu("system")
                }
              }
            }

            Grid {
              id: switches
              width: parent.width
              columns: 2
              rowSpacing: root.gap
              columnSpacing: root.gap

              SwitchTile {
                visible: !!root.networkWidget && root.networkWidget.canToggleWifi === true
                glyph: Networking.wifiEnabled ? "󰤨" : "󰤭"
                label: Commons.I18n.t("quickSettings.wifi")
                on: Networking.wifiEnabled
                onToggled: root.networkWidget.toggleNetwork()
                onHeld: { root.finishClose(); root.networkWidget.open() }
              }
              SwitchTile {
                visible: !!root.cellularWidget && root.cellularWidget.hasModem === true
                glyph: root.cellularWidget && root.cellularWidget.glyph ? root.cellularWidget.glyph : "󰢾"
                label: root.cellularWidget && root.cellularWidget.operatorName ? root.cellularWidget.operatorName : Commons.I18n.t("quickSettings.mobileData")
                on: !!root.cellularWidget && root.cellularWidget.dataEnabled === true
                onToggled: if (typeof root.cellularWidget.toggleData === "function") root.cellularWidget.toggleData()
                onHeld: { root.finishClose(); if (typeof root.cellularWidget.open === "function") root.cellularWidget.open() }
              }
              SwitchTile {
                readonly property var adapter: root.bluetoothWidget ? root.bluetoothWidget.adapter : null
                visible: !!adapter
                glyph: on ? "󰂯" : "󰂲"
                label: Commons.I18n.t("bluetooth.title")
                on: !!adapter && adapter.enabled
                onToggled: root.bluetoothWidget.toggleBluetooth()
                onHeld: { root.finishClose(); root.bluetoothWidget.open() }
              }
              SwitchTile {
                visible: !!root.notificationService
                glyph: "󰂛"
                label: Commons.I18n.t("quickSettings.doNotDisturb")
                on: !!root.notificationService && root.notificationService.doNotDisturb
                onToggled: root.notificationService.setDoNotDisturb(!on)
              }
              SwitchTile {
                visible: !!root.nightlightService
                glyph: "󰔎"
                label: Commons.I18n.t("bar.nightLight")
                on: !!root.nightlightService && root.nightlightService.enabled
                onToggled: root.nightlightService.setNightlight(!on)
              }
              SwitchTile {
                visible: !!root.idleService
                glyph: ""
                label: Commons.I18n.t("bar.stayAwake")
                on: !!root.idleService && root.idleService.stayAwake
                onToggled: root.idleService.setIdleEnabled(on)
              }
              SwitchTile {
                visible: !!root.oskService && (root.oskService.touchAvailable === true || root.oskService.mode !== "auto")
                glyph: "󰌌"
                label: root.oskService && root.oskService.mode === "auto"
                  ? Commons.I18n.t("quickSettings.keyboardAuto")
                  : Commons.I18n.t("quickSettings.keyboard")
                on: !!root.oskService && root.oskService.enabled === true
                onToggled: root.oskService.toggle()
                onHeld: root.oskService.resetAuto()
              }
              SwitchTile {
                visible: root.layoutNames[root.layoutMode] !== undefined
                glyph: root.layoutGlyphs[root.layoutMode] || ""
                label: visible ? Commons.I18n.t(root.layoutNames[root.layoutMode]) : ""
                onToggled: if (!layoutCycle.running) layoutCycle.running = true
                onHeld: root.openMenu("appearance.workspace-layout")
              }
            }

            SliderRow {
              visible: !!root.monitorWidget && root.monitorWidget.brightnessAvailable === true
              glyph: "󰃠"
              value: root.monitorWidget ? root.monitorWidget.brightnessPercent / 100 : 0
              onMoved: function(value) { root.monitorWidget.setBrightness(Math.round(value * 100)) }
            }

            SliderRow {
              visible: !!root.audioWidget && root.audioWidget.hasOutput === true
              glyph: root.audioWidget && root.audioWidget.outputMuted ? "󰝟" : "󰕾"
              value: root.audioWidget ? root.audioWidget.outputVolume : 0
              onMoved: function(value) { root.audioWidget.setOutputVolume(value) }
            }

            Item {
              id: widgetHolder
              width: parent.width
              height: childrenRect.height
            }

            // The handle, showing the sheet pushes back up.
            Item {
              width: parent.width
              height: Style.space(20)

              Rectangle {
                anchors.centerIn: parent
                width: Style.space(36)
                height: Math.max(3, Style.space(4))
                radius: height / 2
                color: root.text
                opacity: 0.35
              }
            }
          }
        }

        // Follows a finger up the sheet, from anywhere on it, or from its
        // handle while its content scrolls. It only watches (a passive
        // grab), so under it the switches, sliders and widgets still take
        // taps; a push that goes sideways first is a slider's.
        Item {
          width: parent.width
          height: flick.interactive ? Style.space(28) : parent.height
          anchors.bottom: parent.bottom
          z: 20

          PointHandler {
            property real lastY: 0
            property real lastMoveTime: 0
            readonly property real slop: Style.space(8)

            enabled: root.opened && !root.pulledFromBar
            onActiveChanged: {
              if (active) {
                lastY = point.scenePressPosition.y
              } else if (root.sheetHeld) {
                // Qt's speed of the point, from the events' own timestamps;
                // it keeps the speed a finger last moved at, so one that
                // rested before lifting counts as still.
                root.release(Date.now() - lastMoveTime > 100 ? 0 : point.velocity.y)
              }
            }
            onTranslationChanged: {
              if (!active) return
              var y = point.scenePosition.y
              // A release repeats the last position; it is no move.
              if (y === lastY) return
              lastY = y
              lastMoveTime = Date.now()
              var up = point.scenePressPosition.y - y - slop
              if (!root.sheetHeld && (up <= 0 || up < Math.abs(point.scenePosition.x - point.scenePressPosition.x))) return
              root.pull(root.sheetHeight - Math.max(0, up))
            }
          }
        }
      }
    }
  }

  // The kit's button, round where the theme rounds corners, its name a
  // tooltip.
  component RoundButton: Button {
    property string glyph: ""
    property string label: ""

    width: Style.space(40)
    height: width
    radius: Style.cornerRadius > 0 ? width / 2 : 0
    horizontalPadding: 0
    verticalPadding: 0
    iconText: glyph
    iconSize: Style.font.iconLarge
    tooltipText: label
    foreground: root.text
    background: root.tileFill
  }

  // A switch, the kit's button lit while it is on: a tap turns it on or off,
  // and a long press opens its panel where it has one. The long press is
  // timed alongside the button, which only watches the press (a passive
  // grab), and the tap it ends is not taken for a switch.
  component SwitchTile: Button {
    id: tile

    property string glyph: ""
    property string label: ""
    property bool on: false
    property bool heldDown: false
    signal toggled()
    signal held()

    width: parent ? Math.floor((parent.width - parent.columnSpacing) / 2) : 0
    height: Style.space(52)
    leftAlign: true
    iconText: glyph
    iconSize: Style.font.iconLarge
    text: label
    active: on
    foreground: root.text
    background: root.tileFill
    onClicked: if (!heldDown) toggled()

    Timer {
      id: holdTimer
      interval: Qt.styleHints.mousePressAndHoldInterval
      onTriggered: {
        tile.heldDown = true
        tile.held()
      }
    }

    // Over the button's own area, which would otherwise take the press
    // before a handler on the button heard of it.
    Item {
      anchors.fill: parent
      z: 1

      PointHandler {
        onActiveChanged: {
          if (active) tile.heldDown = false
          if (active) holdTimer.restart()
          else holdTimer.stop()
        }
        // A finger that moves off is scrolling or pushing the sheet.
        onTranslationChanged: if (Math.abs(translation.x) + Math.abs(translation.y) > Style.space(8)) holdTimer.stop()
      }
    }
  }

  component SliderRow: Row {
    id: row

    property string glyph: ""
    property real value: 0
    signal moved(real value)

    width: parent ? parent.width : 0
    spacing: Style.spacing.md

    Text {
      id: rowIcon
      width: Style.space(24)
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignHCenter
      text: row.glyph
      color: root.text
      font.family: Style.font.family
      font.pixelSize: Style.font.iconLarge
    }

    PanelSlider {
      bar: root.bar
      width: row.width - rowIcon.width - row.spacing
      anchors.verticalCenter: parent.verticalCenter
      value: row.value
      onMoved: function(value) { row.moved(value) }
    }
  }
}
