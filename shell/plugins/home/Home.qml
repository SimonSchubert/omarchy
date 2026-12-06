import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "owl/Owl.js" as OwlJs

// The home screen of a phone-sized screen (Util.isNarrowWidth): pages of
// OWL faces, swiped through sideways, over the wallpaper and under every
// window, so an empty workspace shows them as a phone's home screen. A swipe
// up brings up the app drawer, as the bare desktop's does. Wider screens keep
// the desktop.
//
// The pages are faces from the widget store, drawn by its Quickshell runtime
// (owl/), in the theme's colors; faces/README.md says where they came from.
Item {
  id: root

  property var shell: null
  // Read through shell.services, so this looks again once the daemon registers.
  readonly property var notificationService: root.shell && root.shell.services ? root.shell.firstPartyServiceFor("omarchy.notifications") : null

  function facePath(rel) {
    var u = String(Qt.resolvedUrl(rel))
    return u.indexOf("file://") === 0 ? decodeURIComponent(u.slice(7)) : u
  }
  readonly property var pages: [
    root.facePath("faces/manga/face.owl"),
    root.facePath("faces/manga/page-2.owl")
  ]

  // OWL's theme names (accent, red, color4...) from the current theme's colors.toml.
  property var palette: OwlJs.themeFromToml("")
  FileView {
    id: colorsFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"
    printErrors: false
    onLoaded: root.palette = OwlJs.themeFromToml(text())
  }
  // A theme switch swaps the theme folder and then pushes its colors to the
  // shell, so the file is read again as those arrive.
  Connections {
    target: Commons.Color
    function onBackgroundChanged() { colorsFile.reload() }
    function onForegroundChanged() { colorsFile.reload() }
    function onAccentChanged() { colorsFile.reload() }
  }

  HomeHost {
    id: owlHost
    notificationService: root.notificationService
  }

  // Which page each screen's home screen shows, counted from 1, as a swipe
  // would move it: `omarchy-shell omarchy.home page 2`.
  ShellIpc {
    target: "omarchy.home"

    function page(number: int): string {
      if (number < 1 || number > root.pages.length) return "no page " + number + " (1-" + root.pages.length + ")"
      for (var i = 0; i < screens.instances.length; i++) {
        if (screens.instances[i].pager) screens.instances[i].pager.currentIndex = number - 1
      }
      return "ok"
    }
  }

  Variants {
    id: screens
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData

      screen: modelData
      readonly property bool narrow: Util.isNarrowWidth(modelData ? modelData.width : 0)
      readonly property var pager: pagerLoader.item
      visible: narrow
      color: Commons.Color.background
      anchors { top: true; bottom: true; left: true; right: true }
      // Between the status bar and the gesture bar, as an app is.
      exclusionMode: ExclusionMode.Normal
      WlrLayershell.namespace: "omarchy-home"
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      // The home screen shows while this screen's workspace has no windows.
      readonly property var workspace: {
        var monitor = panel.screen ? Hyprland.monitorFor(panel.screen) : null
        return monitor ? monitor.activeWorkspace : null
      }
      readonly property bool shown: panel.narrow && !!panel.workspace && panel.workspace.toplevels.values.length === 0
      // Back home, a phone shows its home screen as it was left, without a
      // screen a face had opened.
      onShownChanged: if (!shown && panel.pager) panel.pager.closeScreens()

      // Built only on a narrow screen: a face compiles, fetches its fonts and
      // compiles its shaders as it is made, which a desktop has no use for.
      Loader {
        id: pagerLoader
        anchors.fill: parent
        active: panel.narrow
        sourceComponent: HomePager {
          pages: root.pages
          host: owlHost
          palette: root.palette
          active: panel.shown
        }
      }
    }
  }
}
