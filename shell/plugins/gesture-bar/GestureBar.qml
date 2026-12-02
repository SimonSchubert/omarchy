import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import "GestureModel.js" as GestureModel

// A phone's gesture bar on a narrow screen: a pill along the bottom edge, and
// a swipe across it switches workspaces, the step the three-finger touchpad
// swipe takes (default/hypr/gestures.lua), for a touch screen that has no
// touchpad and no keyboard to hand. A strip the pill's height is kept clear
// of windows, so the pill never covers an app.
Item {
  id: root

  Variants {
    model: Quickshell.screens

    delegate: Component {
      PanelWindow {
        id: strip

        required property var modelData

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

          onPressed: function(event) {
            startX = event.x
            startY = event.y
            dx = 0
            dy = 0
          }
          onPositionChanged: function(event) {
            dx = event.x - startX
            dy = event.y - startY
          }
          onReleased: {
            strip.step(GestureModel.swipeStep(dx, dy, strip.threshold))
            dx = 0
            dy = 0
          }
          onCanceled: {
            dx = 0
            dy = 0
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
          x: (strip.width - width) / 2 + Math.max(-Style.space(24), Math.min(Style.space(24), area.dx * 0.3))

          Behavior on x {
            enabled: !area.pressed
            NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
          }
        }
      }
    }
  }
}
