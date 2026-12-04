import QtQuick
import qs.Commons

// The motion of a sheet a finger pulls open and pushes closed, as a phone's
// app drawer and quick settings are: it follows the finger, and once let go it
// settles open or closed by how far it went and how fast. Drawing it, and
// which way is open, is the sheet's own: this keeps how far from open it is.
QtObject {
  id: motion

  // How far the sheet travels from open to closed, in pixels.
  property real size: 0
  // How far the sheet sits from open: 0 open, size closed.
  property real offset: 0
  // Whether a finger is moving it, rather than it settling.
  property bool held: false
  // Whether that finger started it from closed (a swipe on a status bar or a
  // home screen), until it lifts.
  property bool fromClosed: false
  // A release this fast, in pixels a second, settles the sheet the way it was
  // going however far it went.
  property real flingVelocity: Style.space(600)

  // How much of the sheet shows, 0 to 1.
  readonly property real shown: size <= 0 ? 0 : Math.max(0, Math.min(1, 1 - offset / size))
  readonly property bool settling: settle.running
  readonly property bool closing: settle.running && settlingClosed
  // Which way it is settling.
  property bool settlingClosed: false

  // The sheet has settled closed.
  signal settledClosed()

  readonly property NumberAnimation settle: NumberAnimation {
    target: motion
    property: "offset"
    duration: Style.duration(220)
    easing.type: Easing.OutCubic
    onFinished: if (motion.settlingClosed) motion.settledClosed()
  }

  // A finger takes the sheet, wherever it is.
  function grab() {
    settle.stop()
    motion.held = true
  }

  // The held sheet follows the finger: distance is how far toward open from
  // closed it has come.
  function follow(distance) {
    motion.grab()
    motion.offset = Math.max(0, Math.min(motion.size, motion.size - distance))
  }

  function settleTo(open) {
    settle.stop()
    motion.settlingClosed = !open
    settle.to = open ? 0 : Math.max(motion.size, 1)
    settle.start()
  }

  // The finger lets go, moving velocity pixels a second toward open (negative
  // is toward closed). The sheet goes the way it was pulled once that is a
  // third of its size (open from closed, or closed from open), or flung
  // either way.
  function release(velocity) {
    var opening = motion.fromClosed
    motion.fromClosed = false
    if (!motion.held) return
    motion.held = false
    var travelled = motion.size - motion.offset
    var openPast = opening ? motion.size / 3 : motion.size * 2 / 3
    motion.settleTo(velocity > motion.flingVelocity || (velocity > -motion.flingVelocity && travelled > openPast))
  }

  // Closes it the way it goes, unless it already is.
  function close() {
    if (motion.closing) return
    motion.held = false
    motion.fromClosed = false
    motion.settleTo(false)
  }

  // Stops it where it is, with no finger on it.
  function reset() {
    settle.stop()
    motion.held = false
    motion.fromClosed = false
  }
}
