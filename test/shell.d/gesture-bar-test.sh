#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

ROOT="$ROOT" run_node_test <<'JS'
const gesture = requireFromRoot('shell/plugins/gesture-bar/GestureModel.js')

// A swipe goes the way it points, as the touchpad swipe does.
assertEqual(gesture.swipeStep(-80, 5, 40), -1, 'a swipe to the left goes to the workspace on the left')
assertEqual(gesture.swipeStep(80, -5, 40), 1, 'a swipe to the right goes to the workspace on the right')
assertEqual(gesture.swipeStep(30, 0, 40), 0, 'a short swipe does nothing')
assertEqual(gesture.swipeStep(-50, -90, 40), 0, 'a swipe mostly upward does not switch')
JS

ROOT="$ROOT" run_node_test <<'JS'
const gesture = requireFromRoot('shell/plugins/gesture-bar/GestureModel.js')
const options = { fling: 900, minProgress: 0.15 }

// A swipe up from the pill ends as on a phone.
assertEqual(gesture.releaseAction(0.5, 2000, options), 'home', 'a quick flick up goes home')
assertEqual(gesture.releaseAction(0.5, 0, options), 'recents', 'a swipe that rested opens recent apps')
assertEqual(gesture.releaseAction(0.05, 0, options), 'back', 'a short swipe goes back to the app')
assertEqual(gesture.releaseAction(0.8, -2000, options), 'back', 'a swipe flicked back down goes back to the app')
assertEqual(gesture.releaseAction(0.5, 2000, Object.assign({ fromApp: false }, options)), 'recents', 'from the home screen a flick opens recent apps')
assertEqual(gesture.releaseAction(1.4, 0, Object.assign({ stretch: 2, homeStretch: 1.8 }, options)), 'home', 'a slow swipe carried on up past the cards goes home')
assertEqual(gesture.releaseAction(1.4, 0, Object.assign({ stretch: 2, homeStretch: 1.8, fromApp: false }, options)), 'recents', 'from the home screen a long swipe opens recent apps')

// A swipe through the cards rests on one of them.
assertEqual(gesture.snapIndex(-0.4, -5, 3), 0, 'a swipe past the first card rests on it')
assertEqual(gesture.snapIndex(1.2, 4, 3), 2, 'a fling rests on the next cards, not past the last')

// Recent apps are in the order they were used; ones the shell has not seen
// yet follow Hyprland's focus history.
const order = gesture.byRecent([
  { address: 'a', focusHistoryID: 0 },
  { address: 'b', focusHistoryID: 2 },
  { address: 'c', focusHistoryID: 1 }
], ['b'])
assertEqual(order.map(w => w.address).join(','), 'b,a,c', 'windows are ordered newest first')
assertEqual(gesture.touch(['a', 'b'], 'b').join(','), 'b,a', 'a focused window moves to the front')

// A window that closes is found among the cards however Hyprland writes it.
const cards = [{ address: '0x55aa' }, { address: '0x66BB' }]
assertEqual(gesture.cardIndex(cards, '66bb'), 1, 'closewindow names a card without its 0x')
assertEqual(gesture.cardIndex(cards, '0x55aa'), 0, 'an address with 0x finds its card')
assertEqual(gesture.cardIndex(cards, '77cc'), -1, 'a window without a card is not found')
assertEqual(gesture.cardIndex(cards, ''), -1, 'an empty address is not found')
JS
