import QtQuick
import qs.Commons

// The home screen's pages side by side, one at a time: a swipe sideways
// moves to the next, and settles on whichever it was flung or pulled more
// than half way to. A swipe up anywhere a page doesn't scroll brings up the
// app drawer (the dock's app grid), following the finger, as the bare
// desktop's swipe does.
Item {
  id: root

  property var pages: []
  property var host: null
  property var palette: ({})
  property bool active: false
  property alias currentIndex: list.currentIndex

  function closeScreens() {
    for (var i = 0; i < list.count; i++) {
      var page = list.itemAtIndex(i)
      if (page) page.closeScreen()
    }
  }

  ListView {
    id: list
    anchors.fill: parent
    orientation: ListView.Horizontal
    snapMode: ListView.SnapOneItem
    highlightRangeMode: ListView.StrictlyEnforceRange
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.HorizontalFlick
    // Every page is built once and kept: a face compiles, fetches and
    // compiles its shaders when it is made, which a swipe should not repeat.
    cacheBuffer: Math.max(1, root.pages.length) * Math.max(1, width)
    // A face's screen holds the page still: a swipe to the right closes it.
    interactive: !(currentItem && currentItem.owl.screenOpen)
    // A page made before its host would start its sources and fetches with none.
    model: root.host ? root.pages : []

    delegate: HomePage {
      required property string modelData
      width: list.width
      height: list.height
      path: modelData
      host: root.host
      palette: root.palette
      active: root.active
    }
  }

  // The drawer's pull. Only moves up and down start it, so a sideways swipe
  // stays the pages'; it takes over from a face's taps but not from what
  // scrolls, so Hacker News' list still scrolls under a finger.
  DragHandler {
    id: pull
    target: null
    xAxis.enabled: false
    grabPermissions: PointerHandler.CanTakeOverFromHandlersOfDifferentType | PointerHandler.ApprovesTakeOverByAnything
    enabled: !(list.currentItem && list.currentItem.owl.screenOpen)

    property bool pulling: false

    onTranslationChanged: {
      if (!active) return
      var up = -translation.y
      if (!pull.pulling) {
        if (up <= 0) return
        pull.pulling = true
      }
      IpcRegistry.call("omarchy.dock", "appsPull", [Math.max(0, up)])
    }
    onActiveChanged: {
      if (active || !pull.pulling) return
      pull.pulling = false
      IpcRegistry.call("omarchy.dock", "appsRelease", [-centroid.velocity.y])
    }
  }
}
