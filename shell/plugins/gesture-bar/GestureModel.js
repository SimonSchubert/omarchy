// The step a swipe across the pill asks for: +1 for a swipe to the right, -1
// for one to the left, 0 for none. It must go further than the threshold, and
// more across than up or down.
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

// The apps a swipe across the pill steps through, as a phone's quick switch:
// every window, most recent first, as recent apps shows them. Windows opened
// on a wide screen can share a workspace that turned compact, one at a time
// on screen, and each is still an app to switch to. A floating window on a
// workspace with a tiled one is a dialog over that app, not an app of its
// own. The home screen, an empty workspace, is not one of them.
function switchList(windows, order) {
  var tiled = {}
  for (var i = 0; i < (windows || []).length; i++) {
    if (!windows[i].floating) tiled[Number(windows[i].workspaceId)] = true
  }
  return byRecent(windows, order).filter(function(w) {
    var id = Number(w.workspaceId)
    return id > 0 && !(w.floating && tiled[id])
  })
}

// Where a swipe across the pill goes in `list` (switchList's, held still
// while the swipes follow one another) from `cursor`, the app on screen (-1
// for the home screen): a swipe to the right (+1) goes to the app used before,
// one to the left (-1) back toward the newer ones, and past either end it
// comes round to the other, so with two apps either way goes to the other.
// From the home screen a swipe to the right opens the newest app, one to the
// left the oldest. Apps that have gone since (isLive false) are passed over.
// -1 when there is no other app: nothing happens, and never a blank workspace.
function switchTarget(list, cursor, direction, isLive) {
  var n = (list || []).length
  var step = direction > 0 ? 1 : (direction < 0 ? -1 : 0)
  if (step === 0 || n === 0) return -1
  var at = Math.floor(Number(cursor))
  if (!isFinite(at) || at < 0 || at >= n) at = step > 0 ? -1 : n
  for (var k = 1; k <= n; k++) {
    var i = (((at + step * k) % n) + n) % n
    if (i === at) continue
    if (!isLive || isLive(list[i])) return i
  }
  return -1
}

// A Hyprland window address without its 0x, for comparing: closewindow
// events leave it off, and Quickshell's toplevels may too.
function plainAddress(address) {
  return String(address || "").trim().replace(/^0x/, "").toLowerCase()
}

// A window address as Hyprland's dispatchers take it, with its 0x.
function hyprAddress(address) {
  var a = String(address || "").trim()
  return a && a.indexOf("0x") !== 0 ? "0x" + a : a
}

// Whether two Hyprland window addresses name the same window, with or without
// their 0x.
function sameAddress(a, b) {
  var p = plainAddress(a)
  return p !== "" && p === plainAddress(b)
}

// The card in `cards` for a window Hyprland names, with or without its 0x, or
// -1.
function cardIndex(cards, address) {
  for (var i = 0; i < (cards || []).length; i++) {
    if (sameAddress(cards[i].address, address)) return i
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
    switchList: switchList,
    switchTarget: switchTarget,
    plainAddress: plainAddress,
    hyprAddress: hyprAddress,
    sameAddress: sameAddress,
    cardIndex: cardIndex
  }
}
