import QtQuick

// Follows a finger for a swipe, alongside whatever is under it: a passive
// grab, so the items there still take its taps and presses. It hears the
// release before its item does, so a MouseArea's onReleased can read
// releaseVelocity.
//
// The speed is Qt's, from the events' own timestamps, so a busy shell reading
// them late does not make a slow release look like a fling. Qt keeps the speed
// a finger last moved at, so one that rested before lifting counts as still.
//
// Listen to moved and released rather than to the handler's own
// activeChanged and translationChanged, which this file handles.
PointHandler {
  id: tracker

  // Pixels a second, as the finger lifted; zero when it rested first.
  property vector2d releaseVelocity: Qt.vector2d(0, 0)
  // A finger that has not moved for this long, in ms, has rested.
  property int restInterval: 100

  property point lastPosition
  property real lastMoveTime: 0

  // The finger touched down.
  signal began()
  // The finger moved, in scene coordinates as point.scenePosition gives them.
  // A release repeats the last position; it is no move.
  signal moved()
  // The finger lifted, or the press was taken away.
  signal released(vector2d velocity)

  onActiveChanged: {
    if (active) {
      tracker.lastPosition = tracker.point.scenePosition
      tracker.lastMoveTime = Date.now()
      tracker.releaseVelocity = Qt.vector2d(0, 0)
      tracker.began()
    } else {
      tracker.releaseVelocity = Date.now() - tracker.lastMoveTime > tracker.restInterval
        ? Qt.vector2d(0, 0)
        : tracker.point.velocity
      tracker.released(tracker.releaseVelocity)
    }
  }

  onTranslationChanged: {
    if (!tracker.active) return
    var at = tracker.point.scenePosition
    if (at.x === tracker.lastPosition.x && at.y === tracker.lastPosition.y) return
    tracker.lastPosition = at
    tracker.lastMoveTime = Date.now()
    tracker.moved()
  }
}
