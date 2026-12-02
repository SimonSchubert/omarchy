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

if (typeof module !== "undefined") {
  module.exports = {
    swipeStep: swipeStep
  }
}
