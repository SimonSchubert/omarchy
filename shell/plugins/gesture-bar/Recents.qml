import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "GestureModel.js" as GestureModel

// Recent apps on a phone-sized screen, as a phone shows them: a swipe up from
// the gesture bar shrinks the app under the finger into a card, with the apps
// used before it lined up to its left. Let go after a pause and the cards
// stay; flick up, or carry on up past the cards, and the app goes away to the
// home screen (an empty workspace); let go early and the app comes back.
// Behind the cards is the home screen: the app fades away to the wallpaper as
// it shrinks, and back as a card grows into its app.
//
// With the cards up, swipe sideways through them, tap one to go to its app,
// push one up to close the app, tap between them to go home.
//
// Each card is a live copy of its window (hyprland-toplevel-export, through
// Quickshell's ScreencopyView). The copy stops before a window is asked to
// close: a copy the compositor ends under it is a protocol error that takes
// the shell down.
PanelWindow {
  id: recents

  required property var modelData
  // Window addresses, most recently used first (GestureBar keeps it).
  property var order: []
  // The host shell (GestureBar passes it on), for the desktop background.
  property var shell: null

  readonly property var backgroundService: {
    var _ = shell ? shell.services : null
    return shell ? shell.serviceFor("omarchy.background") : null
  }
  // The desktop's wallpaper panel on this screen: drawn at its decode size and
  // version, the wallpaper here is the image the desktop already holds.
  readonly property var backgroundPanel: backgroundService && typeof backgroundService.panelForScreen === "function"
    ? backgroundService.panelForScreen(modelData) : null

  screen: modelData

  readonly property var monitor: Hyprland.monitorFor(modelData)

  // closed: hidden. prime: a finger is down on the gesture bar, and the cards
  // are made and their windows' copies started, drawing nothing yet, so a
  // swipe up finds them ready. pull: following a finger on the gesture bar,
  // and taking no input so the finger stays the bar's. open: the cards,
  // taking input. settle: animating to where a gesture ended.
  property string phase: "closed"
  // A window's first copy takes a while (some 400 ms on a Pixel 3a), and
  // until the app's own card has it the card would be blank. Until then the
  // pull holds still over the app itself, and then catches up with the finger.
  property bool firstReady: false
  property real catchUp: 1
  // How far the finger has pulled, before the hold.
  property real pullTarget: 0
  onCatchUpChanged: if (phase === "pull") progress = pullTarget * catchUp

  NumberAnimation {
    id: catchUpAnimation
    target: recents; property: "catchUp"; to: 1
    duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut
  }

  // A copy that never comes holds the pull no longer than this.
  Timer {
    id: catchUpFallback
    interval: 600
    onTriggered: if (recents.phase === "pull" && recents.catchUp < 1 && !catchUpAnimation.running) catchUpAnimation.start()
  }

  // A card's window has its first copy: once it is the app's own, a pull
  // held for it catches up (beginPull reads firstReady for a later one).
  function copyReady(address) {
    if (firstReady || cards.length === 0 || cards[0].address !== address) return
    firstReady = true
    if (phase === "pull" && catchUp < 1) catchUpAnimation.start()
  }
  // 0 is the app at full size, 1 the cards; past 1 when pulled on.
  property real progress: 0
  // The card in the middle, as an index into `cards` (fractional mid-swipe).
  property real position: 0
  // How far a pulling finger has gone sideways.
  property real fingerX: 0
  // How far the finger has gone up, in pulls to the cards (no give).
  property real stretch: 0
  // Pulled on this far, the app goes home on release however slowly the
  // finger lifts, as on a phone; the other cards slide away to show it.
  readonly property real homeStretch: 1.8
  readonly property bool homeArmed: phase === "pull" && fromApp && stretch >= homeStretch
  // On the way home the other cards stay away.
  property bool goingHome: false
  // Whether the swipe started on an app rather than the home screen.
  property bool fromApp: false
  // One entry per window: { address, toplevel, appId, title }. Kept as it
  // was taken while the cards are up, so no card (and no copy of its window)
  // is made again; a card closed meanwhile is only left out of `live`.
  property var cards: []
  property var gone: []
  readonly property var live: cards.filter(function(card) { return gone.indexOf(card.address) < 0 })
  // A delegate's modelData is a copy of its entry, so cards find their
  // place by address.
  readonly property var liveAddresses: live.map(function(card) { return card.address })
  // The rectangle the app fills at full size, in this window's coordinates.
  property rect appRect: Qt.rect(0, 0, width, height)

  // The card being pushed up, by its window's address, and how far. Held by
  // address so an app quitting meanwhile, which moves the cards after it,
  // can't make the push close another.
  property string liftAddress: ""
  property real lift: 0
  // Addresses whose copy has stopped because the window is being closed.
  property var closing: []
  // Hyprland can fail the other windows' copies as a window closes, and a
  // failed copy is not tried again: the cards that are left start theirs
  // over once it has gone.
  property bool recapturing: false

  // A tick as a resting finger arms the cards, as a phone's taptic tick: let
  // go now and they stay. Once a swipe; feedbackd plays it where the phone has
  // one and a motor the kernel drives, and nothing happens without.
  property bool ticked: false

  Timer {
    id: rest
    interval: 120
    onTriggered: {
      if (recents.phase !== "pull" || recents.ticked || recents.homeArmed || recents.progress < 0.15) return
      recents.ticked = true
      Quickshell.execDetached(["sh", "-c", "command -v fbcli >/dev/null && exec fbcli -E button-pressed"])
    }
  }

  // An app that quits on its own while the cards are up loses its card, as
  // one closed here does.
  Connections {
    target: Hyprland
    enabled: recents.phase !== "closed"
    function onRawEvent(event) {
      if (event.name === "closewindow") recents.windowGone(String(event.data || ""))
    }
  }

  function windowGone(address) {
    var i = GestureModel.cardIndex(cards, address)
    if (i < 0) return
    var card = cards[i]
    if (gone.indexOf(card.address) >= 0) return
    if (card.address === liftAddress) {
      closeOut.stop()
      liftBack.stop()
      liftAddress = ""
      lift = 0
    }
    gone = gone.concat([card.address])
    recapturing = true
    recapture.restart()
    if (live.length === 0) {
      goHome()
      return
    }
    if (phase === "open")
      settle(1, Math.min(position, live.length - 1), function() { recents.phase = "open" }, Style.duration(200))
  }

  Timer {
    id: recapture
    interval: 300
    onTriggered: recents.recapturing = false
  }

  readonly property real cardScale: 0.62
  readonly property real gap: Style.space(16)
  readonly property real pullDistance: Math.max(1, height * 0.3)
  readonly property real eased: Math.min(1, Math.max(0, progress))
  readonly property real scaleNow: progress <= 1 ? 1 - (1 - cardScale) * progress : Math.max(0.45, cardScale - (progress - 1) * 0.15)
  readonly property real pitchNow: appRect.width * scaleNow + gap * eased
  readonly property real cardPitch: appRect.width * cardScale + gap
  readonly property real cardCenterY: height * 0.46

  visible: phase !== "closed"
  color: "transparent"
  anchors { top: true; bottom: true; left: true; right: true }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "omarchy-recents"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: phase === "open" ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
  // A surface mapped under a finger must not take its press from the bar.
  mask: phase === "open" ? allInput : noInput

  Region { id: noInput }
  Region { id: allInput; item: recents.contentItem }

  // A card's window at full size: its own, as its copy has that shape (the
  // on-screen keyboard makes one app shorter than another).
  function fullSize(card) {
    if (card && card.size && card.size[0] > 0 && card.size[1] > 0) return Qt.size(card.size[0], card.size[1])
    return Qt.size(appRect.width, appRect.height)
  }

  // The windows to show, newest first, and the app the swipe starts on.
  function snapshot() {
    var workspaceId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    var list = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var t = toplevels[i]
      if (!t.workspace || t.workspace.id <= 0) continue
      var ipc = t.lastIpcObject || ({})
      list.push({
        address: String(t.address),
        toplevel: t,
        workspaceId: t.workspace.id,
        focusHistoryID: ipc.focusHistoryID,
        appId: String(ipc["class"] || (t.wayland ? t.wayland.appId : "") || ""),
        title: String(t.title || ""),
        at: ipc.at,
        size: ipc.size
      })
    }
    list = GestureModel.byRecent(list, order)

    var current = -1
    for (var j = 0; j < list.length; j++) {
      if (list[j].workspaceId === workspaceId) { current = j; break }
    }
    if (current > 0) list.unshift(list.splice(current, 1)[0])
    fromApp = current >= 0

    // Full size is the app's own place on screen, so the card starts exactly
    // over it; from the home screen, the room an app would have.
    var mx = monitor ? monitor.x : 0
    var my = monitor ? monitor.y : 0
    var first = list.length > 0 ? list[0] : null
    if (first && first.at && first.size && first.size[0] > 0)
      appRect = Qt.rect(first.at[0] - mx, first.at[1] - my, first.size[0], first.size[1])
    else
      appRect = Qt.rect(0, 0, width, height)
    cards = list
  }

  // ---------------------------------------------------------------- the pull

  // The cards as a gesture starts: the windows newest first, their copies
  // started once the window shows.
  function prepare() {
    settleAnimation.stop()
    homeFade.stop()
    catchUpAnimation.stop()
    catchUpFallback.stop()
    Hyprland.refreshToplevels()
    snapshot()
    gone = []
    closing = []
    firstReady = false
    position = 0
    fingerX = 0
    progress = 0
    pullTarget = 0
    stretch = 0
    ticked = false
    liftAddress = ""
    lift = 0
    goingHome = false
    content.opacity = 1
    content.scale = 1
    return cards.length > 0
  }

  // A finger is down on the gesture bar: ready the cards unseen, in case it
  // swipes up.
  function prime() {
    if (phase !== "closed") return
    if (prepare()) phase = "prime"
  }

  // The finger went another way: put the cards away again.
  function unprime() {
    if (phase === "prime") close()
  }

  function beginPull() {
    // prepare() stops a gesture still settling, whose end would have closed
    // the cards: with no app to show they close here instead.
    if (phase !== "prime" && !prepare()) {
      close()
      return false
    }
    // From the home screen the cards rise from below, with no app to cover.
    catchUp = !fromApp || firstReady ? 1 : 0
    phase = "pull"
    if (catchUp < 1) catchUpFallback.restart()
    return true
  }

  function pull(up, dx) {
    if (phase !== "pull") return
    var p = Math.max(0, up) / pullDistance
    stretch = p
    // Past the cards the pull gives less and less, as a phone's does.
    pullTarget = p <= 1 ? p : 1 + (1 - 1 / (1 + (p - 1)))
    progress = pullTarget * catchUp
    fingerX = dx
    rest.restart()
  }

  function release(velocity) {
    if (phase !== "pull") return
    // Let go during the hold, the gesture counts as far as the finger went,
    // and the cards settle from where they are drawn.
    catchUpAnimation.stop()
    catchUpFallback.stop()
    var action = GestureModel.releaseAction(pullTarget, velocity, {
      fling: Style.space(900),
      minProgress: 0.15,
      fromApp: fromApp,
      stretch: stretch,
      homeStretch: homeStretch
    })
    if (action === "home") goHome()
    else if (action === "back") back()
    else showCards()
  }

  function cancelPull() {
    if (phase === "pull") back()
  }

  // ---------------------------------------------------------------- endings

  function settle(toProgress, toPosition, done, duration) {
    settleAnimation.stop()
    phase = "settle"
    progressAnimation.to = toProgress
    positionAnimation.to = toPosition
    progressAnimation.duration = duration
    positionAnimation.duration = duration
    fingerAnimation.duration = duration
    settleAnimation.done = done
    settleAnimation.start()
  }

  function showCards() {
    // The sideways travel becomes the cards' place, on a whole card.
    var at = position + fingerX / pitchNow
    position = at
    fingerX = 0
    settle(1, GestureModel.snapIndex(at, 0, live.length), function() { recents.phase = "open" }, Style.duration(250))
  }

  // Back to the app the swipe started on.
  function back() {
    var done = function() { recents.close() }
    if (!fromApp) {
      settle(0, position, done, Style.duration(160))
      return
    }
    settle(0, 0, done, Style.duration(200))
  }

  function goHome() {
    Hyprland.dispatch("hl.dsp.focus({ workspace = \"emptym\" })")
    goingHome = homeArmed
    // The cards shrink toward the middle as they fade.
    homeFade.start()
  }

  function switchTo(index) {
    var card = live[index]
    if (!card) return
    var address = GestureModel.hyprAddress(card.address)
    // The card grows back into its app; the app is focused underneath first,
    // so it is already there when the card goes.
    Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + address + "\" })")
    fromApp = true
    settle(0, index, function() { recents.close() }, Style.duration(220))
  }

  function closeCard(address) {
    if (liveAddresses.indexOf(address) < 0) return
    closing = closing.concat([address])
    closeOut.address = address
    closeOut.start()
  }

  function finishClose(address) {
    var card = live[liveAddresses.indexOf(address)]
    if (!card) {
      liftAddress = ""
      lift = 0
      return
    }
    Hyprland.dispatch("hl.dsp.window.close({ window = \"address:" + GestureModel.hyprAddress(card.address) + "\" })")
    gone = gone.concat([card.address])
    recapturing = true
    recapture.restart()
    liftAddress = ""
    lift = 0
    if (live.length === 0) {
      goHome()
      return
    }
    settle(1, Math.min(position, live.length - 1), function() { recents.phase = "open" }, Style.duration(200))
  }

  function close() {
    settleAnimation.stop()
    homeFade.stop()
    catchUpAnimation.stop()
    catchUpFallback.stop()
    catchUp = 1
    phase = "closed"
    goingHome = false
    progress = 0
    stretch = 0
    fingerX = 0
    liftAddress = ""
    lift = 0
    content.opacity = 1
    content.scale = 1
    closing = []
  }

  SequentialAnimation {
    id: settleAnimation
    property var done: null
    ParallelAnimation {
      NumberAnimation { id: progressAnimation; target: recents; property: "progress"; easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      NumberAnimation { id: positionAnimation; target: recents; property: "position"; easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      NumberAnimation { id: fingerAnimation; target: recents; property: "fingerX"; to: 0; easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }
    ScriptAction {
      script: {
        var done = settleAnimation.done
        settleAnimation.done = null
        if (done) done()
      }
    }
  }

  SequentialAnimation {
    id: homeFade
    ScriptAction { script: { settleAnimation.stop(); recents.phase = "settle" } }
    ParallelAnimation {
      NumberAnimation { target: content; property: "opacity"; to: 0; duration: Style.duration(180); easing.type: Easing.OutCubic }
      NumberAnimation { target: content; property: "scale"; to: 0.9; duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }
    ScriptAction { script: recents.close() }
  }

  SequentialAnimation {
    id: closeOut
    property string address: ""
    NumberAnimation { target: recents; property: "lift"; to: -recents.height; duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    ScriptAction { script: recents.finishClose(closeOut.address) }
  }

  NumberAnimation {
    id: liftBack
    target: recents; property: "lift"; to: 0
    duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut
  }

  // ---------------------------------------------------------------- drawing

  Item {
    id: content
    anchors.fill: parent
    transformOrigin: Item.Center

    // The home screen behind the cards, as the empty workspace shows it: the
    // app fades out to it as it shrinks into a card, and in again as a card
    // grows back into its app. A video wallpaper (not drawn by the shell)
    // leaves the theme's background.
    Rectangle {
      anchors.fill: parent
      color: Commons.Color.background
      opacity: recents.eased

      BackgroundMedia {
        anchors.fill: parent
        path: recents.backgroundService ? recents.backgroundService.displayedBackground : ""
        version: recents.backgroundService ? recents.backgroundService.reloadVersion : 0
        cached: true
        constrainDecode: true
        decodeSize: recents.backgroundPanel ? recents.backgroundPanel.decodeSize(path) : Qt.size(0, 0)
      }
    }

    // Dimmed a little, so the cards stand out.
    Rectangle {
      anchors.fill: parent
      color: Commons.Color.background
      opacity: Math.min(1, recents.eased * 2.5) * 0.4
    }

    Repeater {
      id: cardRepeater
      model: recents.cards

      delegate: Item {
        id: slot

        required property var modelData
        // Its place among the cards still open, -1 once closed.
        readonly property int slotIndex: recents.liveAddresses.indexOf(modelData.address)

        readonly property bool lifted: slotIndex >= 0 && recents.liftAddress === modelData.address
        readonly property var entry: DesktopEntries.heuristicLookup(modelData.appId)
        readonly property size full: recents.fullSize(modelData)
        // The copy's own shape once it has one: a window resized since the
        // cards were taken (the on-screen keyboard going away) stays whole.
        readonly property real aspect: copy.hasContent && copy.sourceSize.width > 0
          ? copy.sourceSize.height / copy.sourceSize.width
          : full.height / Math.max(1, full.width)
        readonly property real w: full.width * recents.scaleNow
        readonly property real h: w * aspect
        // From the app's own place to the middle of the screen; from the home
        // screen the cards rise from below instead.
        readonly property real cx: (recents.fromApp
            ? recents.appRect.x + recents.appRect.width / 2 + (recents.width / 2 - recents.appRect.x - recents.appRect.width / 2) * recents.eased
            : recents.width / 2)
          + (recents.position - slotIndex) * recents.pitchNow + recents.fingerX
        readonly property real cy: (recents.fromApp
            ? recents.appRect.y + recents.appRect.height / 2 + (recents.cardCenterY - recents.appRect.y - recents.appRect.height / 2) * recents.eased
            : recents.cardCenterY + (1 - recents.eased) * recents.height * 0.35)
          - Math.max(0, recents.progress - 1) * Style.space(60)

        x: cx - w / 2
        y: cy - h / 2 + (lifted ? recents.lift : 0)
        width: w
        height: h
        // Primed, a card only copies its window (the first copy is asked for
        // as the copy starts, drawn or not): a tap or a sideways swipe on the
        // bar changes nothing on screen, as over a see-through app.
        opacity: recents.phase === "prime" ? 0 : (recents.fromApp ? 1 : recents.eased) * (lifted ? 1 - Math.min(0.8, -recents.lift / Math.max(1, recents.height)) : 1) * (1 - away)
        // Out to the side while a release would go home (homeArmed).
        property real away: (recents.homeArmed || recents.goingHome) && slotIndex > 0 ? 1 : 0
        Behavior on away { NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
        transform: Translate { x: -slot.away * slot.width * 0.5 }
        // Only the cards on screen draw (and copy their windows).
        visible: slotIndex >= 0 && x + width > -recents.width * 0.1 && x < recents.width * 1.1

        Rectangle {
          id: frame
          anchors.fill: parent
          // Clear until its copy comes, so the app itself shows rather than
          // a blank card.
          color: copy.hasContent ? Commons.Color.background : "transparent"
          border.width: recents.eased > 0.05 ? 1 : 0
          border.color: Util.alpha(Commons.Color.foreground, 0.2)
          clip: true

          ScreencopyView {
            id: copy
            anchors.fill: parent
            anchors.margins: frame.border.width
            captureSource: recents.phase !== "closed" && !recents.recapturing && slot.visible && recents.closing.indexOf(slot.modelData.address) < 0 && slot.modelData.toplevel
              ? slot.modelData.toplevel.wayland : null
            live: true
            paintCursor: false
            onHasContentChanged: if (hasContent) recents.copyReady(slot.modelData.address)
          }
        }

        // The app's icon and name over its card.
        Row {
          anchors.left: parent.left
          anchors.bottom: parent.top
          anchors.bottomMargin: Style.space(8)
          spacing: Style.space(6)
          opacity: Math.max(0, recents.eased * 2 - 1)

          Image {
            width: Style.space(20)
            height: width
            sourceSize.width: width * 2
            sourceSize.height: height * 2
            anchors.verticalCenter: parent.verticalCenter
            source: Quickshell.iconPath(slot.entry && slot.entry.icon ? slot.entry.icon : "application-x-executable", true)
            asynchronous: true
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, slot.width - Style.space(26))
            textFormat: Text.PlainText
            text: slot.entry && slot.entry.name ? slot.entry.name : (slot.modelData.title || slot.modelData.appId)
            elide: Text.ElideRight
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }
      }
    }

    // With the cards up: sideways through them, a tap on one goes to its
    // app, a push up on one closes it, a tap between them goes home.
    MouseArea {
      id: touch
      anchors.fill: parent
      enabled: recents.phase === "open"

      property point start
      property real startPosition: 0
      property string mode: ""   // "", "scroll" or "lift"
      property int hit: -1
      readonly property real slop: Style.space(10)

      // The card under a point, as drawn.
      function cardAt(x, y) {
        for (var i = 0; i < cardRepeater.count; i++) {
          var card = cardRepeater.itemAt(i)
          if (card && card.visible && x >= card.x && x <= card.x + card.width && y >= card.y && y <= card.y + card.height)
            return card.slotIndex
        }
        return -1
      }

      onPressed: function(mouse) {
        start = Qt.point(mouse.x, mouse.y)
        startPosition = recents.position
        mode = ""
        hit = cardAt(mouse.x, mouse.y)
      }
      onPositionChanged: function(mouse) {
        var dx = mouse.x - start.x
        var dy = mouse.y - start.y
        if (mode === "") {
          if (Math.abs(dx) > slop && Math.abs(dx) >= Math.abs(dy)) mode = "scroll"
          else if (hit >= 0 && -dy > slop && -dy > Math.abs(dx)) {
            mode = "lift"
            liftBack.stop()
            recents.liftAddress = recents.live[hit].address
          } else return
        }
        if (mode === "scroll") {
          var at = startPosition + dx / recents.cardPitch
          var last = recents.live.length - 1
          // A little give past either end.
          if (at < 0) at = at / 3
          else if (at > last) at = last + (at - last) / 3
          recents.position = at
        } else if (mode === "lift") {
          recents.lift = Math.min(0, dy)
        }
      }
      onReleased: function(mouse) {
        var velocity = swipe.releaseVelocity
        if (mode === "scroll") {
          recents.settle(1, GestureModel.snapIndex(recents.position, velocity.x / recents.cardPitch, recents.live.length),
            function() { recents.phase = "open" }, Style.duration(220))
        } else if (mode === "lift") {
          var card = cardRepeater.itemAt(GestureModel.cardIndex(recents.cards, recents.liftAddress))
          if (recents.lift < -(card ? card.height : recents.height / 2) * 0.3 || -velocity.y > Style.space(700)) recents.closeCard(recents.liftAddress)
          else liftBack.start()
        } else if (hit >= 0) {
          recents.switchTo(hit)
        } else {
          recents.goHome()
        }
        mode = ""
      }
      onCanceled: {
        if (mode === "lift") liftBack.start()
        else if (mode === "scroll") recents.settle(1, GestureModel.snapIndex(recents.position, 0, recents.live.length), function() { recents.phase = "open" }, Style.duration(220))
        mode = ""
      }

      // The finger's speed as it lifted, heard before the area's release.
      SwipeTracker { id: swipe }
    }

    // Escape goes to the card in the middle, as a tap on it does.
    Keys.onEscapePressed: recents.switchTo(Math.round(recents.position))
    focus: recents.phase === "open"
  }
}
