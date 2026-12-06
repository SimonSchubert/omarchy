import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "GestureModel.js" as GestureModel

// A phone's gesture bar on a narrow screen: a pill along the bottom edge. A
// swipe across it switches apps as a phone's quick switch does, by when they
// were last used: to the right goes to the app used before this one, again to
// the one before that, and to the left back again; past either end it comes
// round to the other, so every app can be reached either way. The order holds
// still while the swipes follow one another; once an app stays on screen for
// a moment it becomes the most recent. From the home screen a swipe to the
// right opens the last app, one to the left the oldest. It steps only between
// apps, so it never lands on a blank workspace: the home screen comes only
// from recent apps (Recents.qml), which a swipe up from the pill brings up.
// A strip the pill's height is kept clear of windows, so the pill never
// covers an app.
Item {
  id: root

  // Injected by the host shell; recent apps reach the desktop background
  // through it.
  property var shell: null

  // Window addresses, most recently used first, for recent apps' order.
  property var order: []

  function noteActive() {
    var toplevel = Hyprland.activeToplevel
    var address = toplevel && toplevel.address ? String(toplevel.address) : ""
    if (root.switching) {
      // An app the swipes went to (a quick second swipe can be heard after
      // the first one's app takes the focus): the order holds still until
      // the switching settles. No window at all is a step between them.
      if (!address) return
      for (var i = 0; i < root.switchApps.length; i++) {
        if (GestureModel.sameAddress(address, root.switchApps[i].address)) return
      }
      // Anything else that takes the focus (an app opening, recent apps)
      // ends the switching there.
      root.endSwitch()
      return
    }
    if (address) root.order = GestureModel.touch(root.order, address)
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() { root.noteActive() }
  }

  // ------------------------------------------------------- the quick switch

  // While swipes across the pill follow one another: the apps as they stood
  // at the first, by recency (GestureModel.switchList), and where in them the
  // screen is (-1: the home screen).
  property bool switching: false
  property var switchApps: []
  property int switchCursor: -1

  // An app left on screen this long becomes the most recent, as on a phone.
  Timer {
    id: switchSettle
    interval: 1000
    onTriggered: root.endSwitch()
  }

  function liveWindows() {
    var list = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var t = toplevels[i]
      if (!t.workspace || t.workspace.id <= 0) continue
      var ipc = t.lastIpcObject || ({})
      list.push({ address: String(t.address), workspaceId: t.workspace.id, floating: !!ipc.floating, focusHistoryID: ipc.focusHistoryID })
    }
    return list
  }

  // A swipe across the pill on a screen showing workspace `workspaceId`:
  // +1 to the right, -1 to the left.
  function quickSwitch(direction, workspaceId) {
    if (direction === 0) return
    var live = liveWindows()
    if (!switching) {
      switchApps = GestureModel.switchList(live, order)
      // The app on screen: the focused window when it is on this screen's
      // workspace, else that workspace's most recent one (-1: the home screen).
      switchCursor = -1
      var active = Hyprland.activeToplevel
      var activeAddress = active && active.workspace && active.workspace.id === workspaceId ? String(active.address) : ""
      for (var i = 0; i < switchApps.length; i++) {
        if (activeAddress && GestureModel.sameAddress(switchApps[i].address, activeAddress)) { switchCursor = i; break }
        if (switchCursor < 0 && switchApps[i].workspaceId === workspaceId) switchCursor = i
      }
    }
    var target = GestureModel.switchTarget(switchApps, switchCursor, direction, function(app) {
      for (var j = 0; j < live.length; j++) {
        if (live[j].address === app.address) return true
      }
      return false
    })
    if (target < 0) {
      // No other app: nothing happens; the pill springs back.
      if (switching) switchSettle.restart()
      return
    }
    switching = true
    switchCursor = target
    switchSettle.restart()
    Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + GestureModel.hyprAddress(switchApps[target].address) + "\" })")
  }

  // The app on screen becomes the most recent, and the next swipe starts
  // from a fresh order.
  function endSwitch() {
    switchSettle.stop()
    if (!switching) return
    switching = false
    switchApps = []
    switchCursor = -1
    noteActive()
  }

  Component.onCompleted: root.noteActive()

  Variants {
    model: Quickshell.screens

    delegate: Component {
      Scope {
        id: screenScope

        required property var modelData

        Recents {
          id: recents
          modelData: screenScope.modelData
          order: root.order
          shell: root.shell
        }

        PanelWindow {
          id: strip

          readonly property var modelData: screenScope.modelData

          screen: modelData

          readonly property var monitor: Hyprland.monitorFor(screen)
          readonly property int workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1

          // Over a fullscreen window the strip stays, so a swipe up always
          // reaches recent apps and home: a phone has no other way out of a
          // fullscreen app. It always sits on the Overlay layer, above any
          // window (a layer set while the bar is mapped does not move it), and
          // over a fullscreen window it keeps no strip clear (the app keeps the
          // whole screen) and draws only a faint pill.
          readonly property bool fullscreen: {
            var toplevels = Hyprland.toplevels.values
            for (var i = 0; i < toplevels.length; i++) {
              var toplevel = toplevels[i]
              if (!toplevel.workspace || toplevel.workspace.id !== workspaceId) continue
              var ipc = toplevel.lastIpcObject
              if (ipc && ipc.fullscreen >= 2) return true
            }
            return false
          }

          // The screen it was made for: the window's own screen follows whether
          // it is shown, so reading that here would loop.
          visible: Util.isNarrowWidth(modelData ? modelData.width : 0)
          color: fullscreen ? "transparent" : Commons.Color.background

          WlrLayershell.namespace: "omarchy-gesture-bar"
          WlrLayershell.layer: WlrLayer.Overlay
          WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
          exclusionMode: fullscreen ? ExclusionMode.Ignore : ExclusionMode.Normal
          exclusiveZone: fullscreen ? 0 : implicitHeight

          anchors {
            bottom: true
            left: true
            right: true
          }

          implicitHeight: Style.space(18)

          readonly property real threshold: Style.space(40)

          function step(direction) {
            root.quickSwitch(direction, workspaceId)
          }

          MouseArea {
            id: area
            anchors.fill: parent

            property real startX: 0
            property real startY: 0
            property real dx: 0
            property real dy: 0
            // "": not decided yet; "up": recent apps follow the finger;
            // "none": a swipe up with no app to show.
            property string mode: ""
            readonly property real slop: Style.space(10)

            onPressed: function(event) {
              startX = event.x
              startY = event.y
              dx = 0
              dy = 0
              mode = ""
              // Ready recent apps unseen, in case the finger swipes up.
              recents.prime()
            }
            onPositionChanged: function(event) {
              dx = event.x - startX
              dy = event.y - startY
              if (mode === "" && GestureModel.isSwipeUp(dx, dy, slop)) {
                // Recent apps show the app on screen as the newest.
                root.endSwitch()
                mode = recents.beginPull() ? "up" : "none"
              }
              if (mode === "up") recents.pull(-dy - slop, dx)
            }
            onReleased: {
              if (mode === "up") recents.release(-swipe.releaseVelocity.y)
              else {
                recents.unprime()
                if (mode === "") strip.step(GestureModel.swipeStep(dx, dy, strip.threshold))
              }
              dx = 0
              dy = 0
              mode = ""
            }
            onCanceled: {
              if (mode === "up") recents.cancelPull()
              else recents.unprime()
              dx = 0
              dy = 0
              mode = ""
            }

            // The finger's speed as it lifted, heard before the area's
            // release.
            SwipeTracker { id: swipe }
          }

          // The pill follows the finger a little, so a swipe feels held.
          Rectangle {
            width: Math.round(Math.min(strip.width * 0.3, Style.space(120)))
            height: Math.max(3, Style.space(4))
            radius: height / 2
            color: Commons.Color.foreground
            opacity: area.pressed ? 0.9 : (strip.fullscreen ? 0.3 : 0.6)
            anchors.verticalCenter: parent.verticalCenter
            x: (strip.width - width) / 2 + (area.mode === "up" ? 0 : Math.max(-Style.space(24), Math.min(Style.space(24), area.dx * 0.3)))

            Behavior on x {
              enabled: !area.pressed
              NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
            }
          }
        }
      }
    }
  }
}
