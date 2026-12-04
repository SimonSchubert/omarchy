import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Every app on one grid. Type to narrow it, arrows to move, Enter to launch.
Item {
  id: root

  property var appLibrary: null
  property var dock: null

  property bool opened: false
  // While an app is dragged out toward the dock, the grid steps aside so the
  // dock shows through, and the app's icon follows the pointer. The grid keeps
  // the pointer for as long as the button is held, and tells the dock where it
  // is.
  property bool dragging: false
  property var dragEntry: null
  property point dragPoint
  // The app waiting on the user to confirm uninstalling it.
  property var uninstallEntry: null
  // The app whose menu is open, and where it opened.
  property var menuEntry: null
  property point menuPoint
  property string filterText: ""
  property int selectedIndex: 0
  property var apps: []

  // On a phone-sized screen (Util.isNarrowWidth) the grid is a phone's app
  // drawer: a sheet without a frame from the status bar down to the screen's
  // bottom edge, over the gesture bar, four apps to a row. A press that moves scrolls it, since there is no
  // dock there to drag an app to. It moves with the finger, as a phone's
  // does: up from the bottom with a swipe up on the home screen (pull and
  // release, from the background), and down with a swipe down on its header
  // or on the list while that is at its top, its handle showing it pulls. Let
  // go, it settles open or closed by how far it went and how fast. A tap on
  // the status bar, which the sheet leaves uncovered, closes it too.
  // A hidden window has no size. The grid keeps the last one, so its cells
  // and their icons outlive a close instead of being made again, icon by
  // icon, on the next open.
  property real panelWidth: 0
  property real panelHeight: 0
  Connections {
    target: panel
    function onWidthChanged() { if (panel.width > 0) root.panelWidth = panel.width }
    function onHeightChanged() { if (panel.height > 0) root.panelHeight = panel.height }
  }

  readonly property bool narrow: Util.isNarrowWidth(root.panelWidth)
  readonly property int narrowColumns: 4
  // What the bars reserve on the grid's screen, [left, top, right, bottom]:
  // the window itself covers the whole screen. The narrow sheet keeps clear
  // of the top only: the gesture bar at the bottom goes under it. Hyprland's monitor record is
  // read again as the grid opens (open), since a bar mapped after the last
  // read would be missing from it.
  readonly property var reserved: {
    var monitor = panel.screen ? Hyprland.monitorFor(panel.screen) : null
    var area = monitor && monitor.lastIpcObject ? monitor.lastIpcObject.reserved : null
    if (!area || area.length !== 4) return [0, 0, 0, 0]
    return [Number(area[0]) || 0, Number(area[1]) || 0, Number(area[2]) || 0, Number(area[3]) || 0]
  }

  readonly property int iconSize: Math.round((narrow ? 44 : 56) * Style.fontScale)
  readonly property int labelHeight: Math.ceil(labelMetrics.height) * 2
  readonly property int versionHeight: narrow ? 0 : Math.ceil(versionMetrics.height)
  readonly property int cellGutter: narrow ? Style.spacing.xs : Style.spacing.sm
  readonly property int cellPadding: narrow ? Style.spacing.md : Style.spacing.lg
  // From the screen rather than the card, whose desktop width is counted in
  // cells.
  readonly property int cellWidth: narrow
    ? Math.floor((root.panelWidth - inset * 2) / narrowColumns)
    : Math.round(iconSize * 2.2)
  readonly property int cellHeight: cellPadding * 2 + iconSize + Style.spacing.md + labelHeight + Style.spacing.xs + versionHeight
  readonly property int maxColumns: 7
  readonly property int visibleRows: 4
  readonly property int borderWidth: narrow ? 0 : Math.max(1, Style.space(2))
  readonly property int contentMargin: Style.spacing.panelPadding
  readonly property int inset: contentMargin + borderWidth
  readonly property int headerHeight: Math.max(Style.space(36), Style.font.heading + Style.spacing.controlPaddingY * 2)
  // The narrow sheet's handle, above the search row: centered between the
  // sheet's top edge and the search row, the card's top padding included.
  readonly property int handleHeight: narrow ? Style.space(6) : 0

  // How far the narrow sheet sits below its place: 0 open, cardHeight gone.
  property real sheetOffset: 0
  // Whether a finger is moving it, rather than it settling.
  property bool sheetHeld: false
  // Whether that finger is on the home screen, swiping the sheet up from the
  // background. Until it lifts the window takes neither the pointer nor the
  // keyboard: either would take the press from the background (Qt cancels
  // the presses of a window that loses focus), and the sheet would stop
  // following.
  property bool pulledFromHome: false
  readonly property real sheetShown: !narrow || cardHeight <= 0 ? 1 : Math.max(0, Math.min(1, 1 - sheetOffset / cardHeight))
  // A release this fast, in pixels a second, settles the sheet the way it
  // was going however far it went.
  readonly property real flingVelocity: Style.space(600)

  readonly property int headerSpacing: Style.spacing.xl
  readonly property int screenMargin: Style.space(40)

  // The card fits whole columns, and the grid sits centered in it so any
  // leftover width splits evenly on both sides.
  readonly property int cardWidth: narrow
    ? root.panelWidth
    : Math.min(root.panelWidth - screenMargin * 2, maxColumns * cellWidth + inset * 2)
  readonly property int columns: narrow ? narrowColumns : Math.max(1, Math.floor((cardWidth - inset * 2) / cellWidth))
  readonly property int gridWidth: columns * cellWidth
  readonly property int cardHeight: narrow
    ? root.panelHeight - reserved[1]
    : Math.min(root.panelHeight - screenMargin * 2, inset * 2 + headerHeight + headerSpacing + visibleRows * cellHeight)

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
    sheetSettle.to = open ? 0 : Math.max(root.cardHeight, 1)
    sheetSettle.start()
  }

  // The sheet follows a finger: distance is how far up from closed it is.
  // Until the window has its screen's size the sheet waits out of sight,
  // then takes its place under the finger as the size arrives.
  property real pullDistance: 0
  function pull(distance) {
    root.sheetHeld = true
    root.pullDistance = distance
    if (!root.opened) {
      root.pulledFromHome = true
      root.open()
    }
    sheetSettle.stop()
    root.placeHeldSheet()
  }
  function placeHeldSheet() {
    root.sheetOffset = root.narrow && root.cardHeight > 0
      ? Math.max(0, Math.min(root.cardHeight, root.cardHeight - root.pullDistance))
      : Math.max(root.panelHeight, root.cardHeight, 1) * 2
  }
  onCardHeightChanged: if (root.sheetHeld && !sheetSettle.running) root.placeHeldSheet()

  // The finger lets go, moving velocity pixels a second upward (negative is
  // down). The sheet goes the way it was pulled once that is a third of its
  // height (up from home, or down from open), or flung either way.
  function release(velocity) {
    var opening = root.pulledFromHome
    root.pulledFromHome = false
    if (!root.sheetHeld) return
    root.sheetHeld = false
    var shown = root.cardHeight - root.sheetOffset
    var openPast = opening ? root.cardHeight / 3 : root.cardHeight * 2 / 3
    root.settleSheet(velocity > root.flingVelocity || (velocity > -root.flingVelocity && shown > openPast))
  }
  function open() {
    if (root.narrow) Hyprland.refreshMonitors()
    root.selectedIndex = 0
    if (root.appLibrary) {
      root.appLibrary.refreshIcons()
      root.appLibrary.refreshVersions()
    }
    // The cells from last time are reused when nothing changed, so the grid
    // opens with its icons already drawn.
    if (root.appsStale || root.filterText !== "" || root.apps.length === 0) {
      root.filterText = ""
      root.rebuild()
    } else {
      grid.positionViewAtBeginning()
    }
    root.opened = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    // Opened by a key or a command, the narrow sheet rises by itself.
    if (!root.sheetHeld) {
      root.sheetOffset = root.narrow ? root.cardHeight : 0
      if (root.narrow) root.settleSheet(true)
    }
  }

  // A narrow sheet goes down first, then closes.
  function close() {
    if (root.narrow && root.opened && !root.dragging) {
      if (!(sheetSettle.running && sheetSettle.closing)) {
        root.sheetHeld = false
        root.settleSheet(false)
      }
      return
    }
    root.finishClose()
  }

  function finishClose() {
    sheetSettle.stop()
    root.sheetHeld = false
    root.pulledFromHome = false
    root.sheetOffset = 0
    if (root.dragging && root.dock) root.dock.endExternalDrag()
    root.opened = false
    root.uninstallEntry = null
    root.dragging = false
    root.dragEntry = null
    root.menuEntry = null
  }

  function dragTo(entry, point) {
    if (!root.dragging) {
      root.menuEntry = null
      root.dragEntry = entry
      root.dragging = true
    }
    root.dragPoint = point
    if (root.dock) root.dock.moveExternalDrag(panel.screen, point.x, point.y)
  }

  function dropDrag() {
    var entry = root.dragEntry
    if (entry && root.dock) root.dock.dropExternalDrag(panel.screen, root.dragPoint.x, root.dragPoint.y, String(entry.id || ""))
    root.close()
  }

  function requestUninstall(entry) {
    if (!entry) return
    root.menuEntry = null
    uninstallConfirm.selectedIndex = 1
    root.uninstallEntry = entry
  }

  function cancelUninstall() {
    root.uninstallEntry = null
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function confirmUninstall() {
    var entry = root.uninstallEntry
    root.uninstallEntry = null
    // The grid stays open: the app drops out of it once it is gone, and only
    // an uninstall that needs a terminal closes it.
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    if (entry && root.appLibrary) root.appLibrary.remove(entry.id, root.appLibrary.entryName(entry))
  }

  function openMenu(entry, point) {
    root.menuEntry = entry
    root.menuPoint = point
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function rebuild() {
    root.appsStale = false
    var rows = root.appLibrary ? root.appLibrary.sortedEntries(root.filterText) : []
    root.apps = rows.map(function(row) { return row.entry })
    root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, root.apps.length - 1))
    grid.positionViewAtBeginning()
  }

  // Apps came or went while the grid is open: keep the user where they were.
  function refresh() {
    var position = grid.contentY
    root.rebuild()
    grid.forceLayout()
    grid.contentY = Math.max(0, Math.min(position, grid.contentHeight - grid.height))
  }

  function setFilter(text) {
    root.filterText = text
    root.selectedIndex = 0
    root.rebuild()
  }

  function select(delta) {
    if (root.apps.length === 0) return
    root.selectedIndex = Math.max(0, Math.min(root.apps.length - 1, root.selectedIndex + delta))
    grid.positionViewAtIndex(root.selectedIndex, GridView.Contain)
  }

  function launch(index) {
    var entry = root.apps[index]
    if (!entry || !root.appLibrary) return
    root.close()
    if (root.dock) root.dock.launchEntry(entry)
    else root.appLibrary.launch(entry.id, root.appLibrary.entryName(entry))
  }

  FontMetrics {
    id: labelMetrics
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
  }

  FontMetrics {
    id: versionMetrics
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.caption
  }

  // Apps installed or removed while the grid is closed are picked up when it
  // next opens.
  property bool appsStale: false

  Connections {
    target: root.appLibrary
    function onAppsChanged() {
      if (root.opened) root.refresh()
      else root.appsStale = true
    }
    function onRemovalNeedsTerminal() {
      if (root.opened) root.close()
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "omarchy-dock-apps"
    mask: root.pulledFromHome ? noInput : allInput
    shownKeyboardFocus: root.pulledFromHome ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive

    Region { id: noInput }
    Region { id: allInput; item: panel.contentItem }
    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.dragging ? 0 : root.sheetShown

      Behavior on opacity {
        id: scrimFade
        enabled: !root.narrow
        NumberAnimation { duration: Style.duration(scrimFade.targetValue > 0 ? 150 : 100); easing.type: Easing.OutCubic }
      }
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: {
        if (root.menuEntry) root.menuEntry = null
        else root.close()
      }
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      x: Math.round((parent.width - width) / 2)
      y: root.narrow ? root.reserved[1] + Math.round(root.sheetOffset) : Math.round((parent.height - height) / 2)
      radius: root.narrow ? 0 : Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, root.borderWidth)
      padding: root.contentMargin
      opacity: root.dragging ? 0 : 1

      Behavior on opacity {
        id: cardFade
        NumberAnimation { duration: Style.duration(cardFade.targetValue > 0 ? 150 : 100); easing.type: Easing.OutCubic }
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.menuEntry = null
      }

      // Follows a finger down the narrow sheet, from anywhere above the list
      // or from the list while that is at its top. It only watches (a passive
      // grab), so under it the list still scrolls and the apps still take
      // taps. Measured on the screen, since the sheet moves under the finger.
      Item {
        anchors.fill: parent
        z: 20
        visible: root.narrow

        PointHandler {
          id: sheetPull

          property real startY: 0
          property real lastY: 0
          property real lastMoveTime: 0
          property bool fromHeader: false
          readonly property real slop: Style.space(8)

          enabled: root.narrow && !root.uninstallEntry && !root.menuEntry
          onActiveChanged: {
            if (active) {
              startY = point.scenePressPosition.y
              lastY = startY
              fromHeader = point.scenePressPosition.y < grid.mapToItem(null, 0, 0).y
            } else if (root.sheetHeld) {
              // Qt's speed of the point, from the events' own timestamps,
              // so a busy shell reading them late does not make a slow
              // release look like a fling. Qt keeps the speed a finger last
              // moved at, so one that rested before lifting counts as still.
              root.release(Date.now() - lastMoveTime > 100 ? 0 : -point.velocity.y)
            }
          }
          onTranslationChanged: {
            if (!active) return
            var y = point.scenePosition.y
            // A release repeats the last position; it is no move.
            if (y === lastY) return
            lastY = y
            lastMoveTime = Date.now()
            var down = y - startY - slop
            if (!root.sheetHeld && (down <= 0 || !(fromHeader || grid.atYBeginning))) return
            root.pull(root.cardHeight - Math.max(0, down))
          }
        }
      }

      ConfirmDialog {
        id: uninstallConfirm

        anchors.fill: parent
        opened: !!root.uninstallEntry
        z: 10
        message: Commons.I18n.t("common.uninstallConfirm").arg(root.uninstallEntry && root.appLibrary ? root.appLibrary.entryName(root.uninstallEntry) : "")
        confirmText: Commons.I18n.t("common.uninstall")
        background: Commons.Color.menu.background
        foreground: Commons.Color.menu.text
        scrim: Commons.Color.menu.scrim
        selectedBackground: Commons.Color.menu.selectedBackground
        selectedText: Commons.Color.menu.selectedText
        fontFamily: Style.font.menuFamily
        cornerRadius: Style.cornerRadius
        onCanceled: root.cancelUninstall()
        onConfirmed: root.confirmUninstall()
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (root.uninstallEntry) {
            if (uninstallConfirm.handleKey(event)) event.accepted = true
            return
          }
          if (event.key === Qt.Key_Delete) {
            root.requestUninstall(root.apps[root.selectedIndex])
          } else if (event.key === Qt.Key_Escape) {
            if (root.menuEntry) root.menuEntry = null
            else if (root.filterText) root.setFilter("")
            else root.close()
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
          } else if (Util.readingKey(event) === Qt.Key_Left) {
            root.select(-1)
          } else if (Util.readingKey(event) === Qt.Key_Right) {
            root.select(1)
          } else if (event.key === Qt.Key_Up) {
            root.select(-root.columns)
          } else if (event.key === Qt.Key_Down) {
            root.select(root.columns)
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.launch(root.selectedIndex)
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
            root.setFilter(root.filterText + event.text)
          } else {
            return
          }
          event.accepted = true
        }
      }

      Column {
        width: root.gridWidth
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: card.contentTopInset
        anchors.bottomMargin: card.contentBottomInset
        spacing: root.headerSpacing

        Item {
          id: header
          width: parent.width
          height: root.handleHeight + root.headerHeight

          Rectangle {
            visible: root.narrow
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round((root.handleHeight - card.contentTopInset - height) / 2)
            width: Style.space(36)
            height: Math.max(3, Style.space(4))
            radius: height / 2
            color: Commons.Color.menu.text
            opacity: 0.35
          }

          Rectangle {
            x: root.cellGutter
            y: root.handleHeight
            width: parent.width - root.cellGutter * 2
            height: root.headerHeight
            radius: Style.cornerRadius
            color: Util.alpha(Commons.Color.menu.text, 0.06)

            Text {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: Style.spacing.controlPaddingX
              anchors.rightMargin: Style.spacing.controlPaddingX
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.filterText || Commons.I18n.t("dock.searchApps")
              color: Commons.Color.menu.text
              opacity: root.filterText ? 1 : 0.58
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.heading
              elide: Text.ElideRight
            }
          }
        }

        Item {
          width: parent.width
          height: parent.height - header.height - parent.spacing

          GridView {
            id: grid
            objectName: "appGrid"
            anchors.fill: parent
            model: root.apps
            clip: true
            cellWidth: root.cellWidth
            cellHeight: root.cellHeight
            boundsBehavior: Flickable.StopAtBounds

            // Mouse wheels keep the grid's own scrolling.
            WheelHandler {
              acceptedDevices: PointerDevice.TouchPad
              target: null
              onWheel: function(event) {
                var bottom = grid.originY + Math.max(0, grid.contentHeight - grid.height)
                grid.contentY = Math.max(grid.originY, Math.min(bottom, grid.contentY - event.pixelDelta.y * Style.touchpadScrollFactor))
              }
            }

            delegate: Item {
              id: cell

              required property int index
              required property var modelData
              readonly property bool selected: index === root.selectedIndex
              property point pressPoint
              // A press that wanders is a drag in the making, not a click.
              property bool moved: false

              width: root.cellWidth
              height: root.cellHeight

              Image {
                id: icon
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.cellPadding
                width: root.iconSize
                height: root.iconSize
                sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
                source: root.appLibrary ? root.appLibrary.iconSource(cell.modelData.icon) : ""
                fillMode: Image.PreserveAspectFit
                // The first load comes with the cell, so icons do not pop in
                // after the grid has appeared. A new window passes through
                // scale 1 before its screen's scale, and each change loads
                // every icon again: those loads run off the shell's thread,
                // the icon on show staying until its sharper one is ready.
                property bool loadedOnce: false
                asynchronous: loadedOnce
                retainWhileLoading: true
                onStatusChanged: if (status === Image.Ready) loadedOnce = true
                smooth: true
                mipmap: true
              }

              // The selection marks the app's name, not the whole cell.
              Rectangle {
                anchors.centerIn: label
                width: Math.min(cell.width - root.cellGutter * 2, label.contentWidth + Style.spacing.md * 2)
                height: label.contentHeight + Style.spacing.xs * 2
                radius: Style.cornerRadius
                color: cell.selected ? Commons.Color.menu.selectedBackground : "transparent"
              }

              Text {
                id: label
                anchors.top: icon.bottom
                anchors.topMargin: Style.spacing.md
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - (root.cellGutter + Style.spacing.md) * 2
                textFormat: Text.PlainText
                text: root.appLibrary ? root.appLibrary.entryName(cell.modelData) : ""
                color: cell.selected ? Commons.Color.menu.selectedText : Commons.Color.menu.text
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignTop
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }

              // The focused app reveals its version beneath its name.
              Text {
                anchors.top: label.bottom
                anchors.topMargin: Style.spacing.xs * 2
                anchors.horizontalCenter: parent.horizontalCenter
                width: label.width
                visible: cell.selected && !root.narrow
                textFormat: Text.PlainText
                text: root.appLibrary ? root.appLibrary.version(cell.modelData) : ""
                color: Commons.Color.menu.text
                opacity: 0.58
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                // The grid would otherwise take a dragging press for a scroll.
                // On a narrow screen that scroll is what a moving press is.
                preventStealing: !root.narrow
                onContainsMouseChanged: if (containsMouse && !root.dragging && !root.menuEntry) root.selectedIndex = cell.index
                onPressed: function(event) {
                  cell.moved = false
                  cell.pressPoint = Qt.point(event.x, event.y)
                }
                onPositionChanged: function(event) {
                  if (!(pressedButtons & Qt.LeftButton)) return
                  if (!cell.moved && Math.hypot(event.x - cell.pressPoint.x, event.y - cell.pressPoint.y) > Style.space(4)) cell.moved = true
                  if (cell.moved && !root.narrow) root.dragTo(cell.modelData, cell.mapToItem(panel.contentItem, event.x, event.y))
                }
                onReleased: function(event) {
                  if (root.dragging && event.button === Qt.LeftButton) root.dropDrag()
                }
                onCanceled: if (root.dragging) root.close()
                onClicked: function(event) {
                  if (cell.moved) return
                  root.selectedIndex = cell.index
                  if (event.button === Qt.RightButton) {
                    root.openMenu(cell.modelData, cell.mapToItem(panel.contentItem, event.x, event.y))
                    return
                  }
                  if (root.menuEntry) {
                    root.menuEntry = null
                    return
                  }
                  root.launch(cell.index)
                }
              }
            }
          }

          Text {
            anchors.centerIn: parent
            visible: root.apps.length === 0
            textFormat: Text.PlainText
            text: Commons.I18n.t("dock.noAppsMatch").arg(root.filterText)
            color: Commons.Color.menu.text
            opacity: 0.7
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.title
          }
        }
      }
    }
    // The dragged app's icon, under the pointer.
    Image {
      visible: root.dragging && !!root.dragEntry
      x: root.dragPoint.x - width / 2
      y: root.dragPoint.y - height / 2
      width: root.iconSize
      height: root.iconSize
      sourceSize: Qt.size(root.iconSize * 2, root.iconSize * 2)
      source: root.dragEntry && root.appLibrary ? root.appLibrary.iconSource(root.dragEntry.icon) : ""
      fillMode: Image.PreserveAspectFit
      smooth: true
      mipmap: true
    }

    // Right-click on an app: open it, or keep it in the dock or take it out.
    BorderSurface {
      id: menu
      objectName: "appGridMenu"

      readonly property var entry: root.menuEntry
      readonly property bool pinned: !!entry && !!root.dock && root.dock.isPinned(String(entry.id || ""))

      visible: !!entry && !root.dragging
      width: Math.max(Style.space(160), menuColumn.implicitWidth) + padding * 2
      height: menuColumn.implicitHeight + padding * 2
      // Opens along the reading direction from the pointer.
      x: LayoutMirroring.enabled
        ? Math.max(Style.gapsOut, root.menuPoint.x - width)
        : Math.min(root.menuPoint.x, panel.width - width - Style.gapsOut)
      y: Math.min(root.menuPoint.y, panel.height - height - Style.gapsOut)
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.normalBorderWidth)
      padding: Style.spacing.sm

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
      }

      Column {
        id: menuColumn
        x: menu.contentLeftInset
        y: menu.contentTopInset
        width: menu.width - menu.contentLeftInset - menu.contentRightInset

        MenuRow {
          text: Commons.I18n.t("dock.open")
          onTriggered: {
            var entry = menu.entry
            root.close()
            if (entry && root.dock) root.dock.launchEntry(entry)
            else if (entry && root.appLibrary) root.appLibrary.launch(entry.id, root.appLibrary.entryName(entry))
          }
        }

        MenuRow {
          visible: !!root.dock
          text: menu.pinned ? Commons.I18n.t("dock.removeFromDock") : Commons.I18n.t("dock.keepInDock")
          onTriggered: {
            if (root.dock && menu.entry) root.dock.setPinned(String(menu.entry.id || ""), !menu.pinned)
            root.menuEntry = null
          }
        }

        MenuRow {
          text: Commons.I18n.t("dock.uninstall")
          onTriggered: root.requestUninstall(menu.entry)
        }
      }
    }
  }

  component MenuRow: Rectangle {
    id: row

    property string text: ""
    signal triggered()

    width: parent ? parent.width : 0
    height: visible ? Style.spacing.popupRowHeight : 0
    radius: Style.cornerRadius
    color: rowMouse.containsMouse ? Style.hoverFill : "transparent"

    Text {
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.controlPaddingX
      textFormat: Text.PlainText
      text: row.text
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.triggered()
    }
  }
}
