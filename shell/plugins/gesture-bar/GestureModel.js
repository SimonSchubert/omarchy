// The workspace step a swipe on the pill asks for: -1 for the workspace to the
// left, +1 for the one to the right, 0 for none. A swipe goes the way it
// points, as the three-finger touchpad swipe does. It must go further than
// the threshold, and more across than up or down.
function swipeStep(dx, dy, threshold) {
  var x = Number(dx) || 0
  var y = Number(dy) || 0
  if (Math.abs(x) <= threshold || Math.abs(x) <= Math.abs(y)) return 0
  return x < 0 ? -1 : 1
}

// Whether a press on the pill that has moved by (dx, dy) is the start of a
// swipe up into recent apps: past the slop, and more up than across.
function isSwipeUp(dx, dy, slop) {
  var x = Number(dx) || 0
  var y = Number(dy) || 0
  return -y > slop && -y > Math.abs(x)
}

// Where a swipe up from the pill ends, as on a phone: a quick flick up goes
// home, a swipe that rested before lifting opens recent apps, and one too
// short, or flicked back down, goes back to the app. A swipe carried on up
// past the cards (options.stretch at options.homeStretch or more, in pulls to
// the cards) goes home however slowly it lifts. From the home screen there is
// no app to leave, so a flick or a long swipe opens recent apps too.
//   progress  how far the app has shrunk toward a card, 0 to 1 (and past)
//   velocity  upward speed as the finger lifted, pixels a second
function releaseAction(progress, velocity, options) {
  var p = Number(progress) || 0
  var v = Number(velocity) || 0
  var fling = options && options.fling > 0 ? options.fling : 1000
  var minProgress = options && options.minProgress >= 0 ? options.minProgress : 0.15
  var fromApp = !(options && options.fromApp === false)
  if (v < -fling) return "back"
  if (fromApp && v > fling) return "home"
  var homeStretch = options && options.homeStretch > 0 ? options.homeStretch : Infinity
  if (fromApp && (Number(options && options.stretch) || 0) >= homeStretch) return "home"
  if (p < minProgress) return "back"
  return "recents"
}

// The card a sideways swipe through recent apps rests on: where it was let go,
// carried on a little by its speed (cards a second), and kept to the cards.
function snapIndex(position, velocity, count) {
  var n = Math.max(0, Math.floor(Number(count) || 0))
  if (n === 0) return 0
  var target = Math.round((Number(position) || 0) + (Number(velocity) || 0) * 0.15)
  return Math.max(0, Math.min(n - 1, target))
}

// Windows, most recently used first. `order` is the shell's own list of
// window addresses, newest first, kept as focus moves; windows it has not
// seen since it started fall back to Hyprland's focus history.
function byRecent(windows, order) {
  var known = order || []
  function rank(w) {
    var i = known.indexOf(String(w.address))
    if (i >= 0) return i
    var history = Number(w.focusHistoryID)
    return 100000 + (isFinite(history) && history >= 0 ? history : 50000)
  }
  return (windows || []).slice().sort(function(a, b) { return rank(a) - rank(b) })
}

// The shell's recent-window list after `address` takes the focus.
function touch(order, address) {
  var a = String(address || "")
  if (!a) return (order || []).slice()
  return [a].concat((order || []).filter(function(x) { return x !== a }))
}

// The card in `cards` for a window Hyprland names, with or without its 0x
// (closewindow events leave it off), or -1.
function cardIndex(cards, address) {
  function plain(a) { return String(a || "").trim().replace(/^0x/, "").toLowerCase() }
  var wanted = plain(address)
  if (!wanted) return -1
  for (var i = 0; i < (cards || []).length; i++) {
    if (plain(cards[i].address) === wanted) return i
  }
  return -1
}

if (typeof module !== "undefined") {
  module.exports = {
    swipeStep: swipeStep,
    isSwipeUp: isSwipeUp,
    releaseAction: releaseAction,
    snapIndex: snapIndex,
    byRecent: byRecent,
    touch: touch,
    cardIndex: cardIndex
  }
}
