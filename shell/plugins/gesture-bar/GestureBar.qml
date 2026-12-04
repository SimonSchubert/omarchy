import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import "GestureModel.js" as GestureModel

// A phone's gesture bar on a narrow screen: a pill along the bottom edge, and
// a swipe across it switches workspaces, the step the three-finger touchpad
// swipe takes (default/hypr/gestures.lua), for a touch screen that has no
// touchpad and no keyboard to hand. A swipe up from it brings up recent apps
// (Recents.qml). A strip the pill's height is kept clear of windows, so the
// pill never covers an app.
Item {
  id: root

  // Window addresses, most recently used first, for recent apps' order.
  property var order: []

  function noteActive() {
    var toplevel = Hyprland.activeToplevel
    if (toplevel && toplevel.address) root.order = GestureModel.touch(root.order, String(toplevel.address))
  }

  Connections {
    target: Hyprland
    function onActiveToplevelChanged() { root.noteActive() }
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
        }

        PanelWindow {
          id: strip

          readonly property var modelData: screenScope.modelData

          screen: modelData

          readonly property var monitor: Hyprland.monitorFor(screen)
          readonly property int workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1

          // Out of the way of a fullscreen window, as the dock is.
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
          visible: Util.isNarrowWidth(modelData ? modelData.width : 0) && !fullscreen
          color: Color.background

          WlrLayershell.namespace: "omarchy-gesture-bar"
          WlrLayershell.layer: WlrLayer.Top
          WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
          exclusionMode: ExclusionMode.Normal
          exclusiveZone: implicitHeight

          anchors {
            bottom: true
            left: true
            right: true
          }

          implicitHeight: Style.space(18)

          readonly property real threshold: Style.space(40)

          function step(direction) {
            if (direction === 0) return
            // The relative workspace on this monitor, as the touchpad swipe.
            Hyprland.dispatch("hl.dsp.focus({ workspace = \"r" + (direction > 0 ? "+1" : "-1") + "\" })")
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
            property real velocityUp: 0
            property real lastMoveTime: 0
            readonly property real slop: Style.space(10)

            onPressed: function(event) {
              startX = event.x
              startY = event.y
              dx = 0
              dy = 0
              mode = ""
              velocityUp = 0
            }
            onPositionChanged: function(event) {
              // A release repeats the last position; it is no move.
              if (event.x !== startX + dx || event.y !== startY + dy) lastMoveTime = Date.now()
              dx = event.x - startX
              dy = event.y - startY
              if (mode === "" && GestureModel.isSwipeUp(dx, dy, slop))
                mode = recents.beginPull() ? "up" : "none"
              if (mode === "up") recents.pull(-dy - slop, dx)
            }
            onReleased: {
              if (mode === "up") recents.release(velocityUp)
              else if (mode === "") strip.step(GestureModel.swipeStep(dx, dy, strip.threshold))
              dx = 0
              dy = 0
              mode = ""
            }
            onCanceled: {
              if (mode === "up") recents.cancelPull()
              dx = 0
              dy = 0
              mode = ""
            }

            // The finger's upward speed as it lifted, from the events' own
            // times (a handler hears the release before its item does). Qt
            // keeps the speed a finger last moved at, so one that rested
            // before lifting counts as still.
            PointHandler {
              onActiveChanged: if (!active) area.velocityUp = Date.now() - area.lastMoveTime > 100 ? 0 : -point.velocity.y
            }
          }

          // The pill follows the finger a little, so a swipe feels held.
          Rectangle {
            width: Math.round(Math.min(strip.width * 0.3, Style.space(120)))
            height: Math.max(3, Style.space(4))
            radius: height / 2
            color: Color.foreground
            opacity: area.pressed ? 0.9 : 0.6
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
