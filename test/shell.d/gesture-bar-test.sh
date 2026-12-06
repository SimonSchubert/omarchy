#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

ROOT="$ROOT" run_node_test <<'JS'
const gesture = requireFromRoot('shell/plugins/gesture-bar/GestureModel.js')

// A swipe across the pill steps the way it points.
assertEqual(gesture.swipeStep(-80, 5, 40), -1, 'a swipe to the left steps -1')
assertEqual(gesture.swipeStep(80, -5, 40), 1, 'a swipe to the right steps +1')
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

ROOT="$ROOT" run_node_test <<'JS'
const gesture = requireFromRoot('shell/plugins/gesture-bar/GestureModel.js')

// The quick switch goes through every window by recency, windows sharing a
// workspace (opened while the screen was wide) included; dialogs floating
// over an app, the home screen (an empty workspace) and special workspaces
// are not among them.
const apps = gesture.switchList([
  { address: 'a', workspaceId: 1 },
  { address: 'b', workspaceId: 2 },
  { address: 'dialog', workspaceId: 2, floating: true },
  { address: 'c', workspaceId: 3 },
  { address: 'scratch', workspaceId: -98 }
], ['c', 'dialog', 'a', 'b'])
assertEqual(apps.map(w => w.address).join(','), 'c,a,b', 'apps are newest first, dialogs left out')
const shared = gesture.switchList([
  { address: 'foot', workspaceId: 1 },
  { address: 'calc', workspaceId: 1 },
  { address: 'picker', workspaceId: 4, floating: true }
], ['calc', 'foot'])
assertEqual(shared.map(w => w.address).join(','), 'calc,foot,picker', 'windows sharing a workspace are apps of their own, and a lone floating window is one')

// Right goes to the app used before, left back again, and past either end
// round to the other, so every app can be reached either way.
assertEqual(gesture.switchTarget(apps, 0, 1), 1, 'a swipe right goes to the previous app')
assertEqual(gesture.switchTarget(apps, 1, 1), 2, 'another swipe right goes further back')
assertEqual(gesture.switchTarget(apps, 2, 1), 0, 'past the oldest app a swipe right comes round to the newest')
assertEqual(gesture.switchTarget(apps, 1, -1), 0, 'a swipe left goes forward again')
assertEqual(gesture.switchTarget(apps, 0, -1), 2, 'past the newest app a swipe left comes round to the oldest, never a blank workspace')
const two = apps.slice(0, 2)
assertEqual(gesture.switchTarget(two, 0, 1), 1, 'with two apps a swipe right goes to the other')
assertEqual(gesture.switchTarget(two, 0, -1), 1, 'with two apps a swipe left goes to the other too')
assertEqual(gesture.switchTarget(two, 1, 1), 0, 'and back from the other either way')
assertEqual(gesture.switchTarget(two, 1, -1), 0, 'and back from the other the other way')
assertEqual(gesture.switchTarget(apps.slice(0, 1), 0, 1), -1, 'with one app a swipe does nothing')
assertEqual(gesture.switchTarget(apps.slice(0, 1), 0, -1), -1, 'with one app a swipe left does nothing either')
assertEqual(gesture.switchTarget(apps, -1, 1), 0, 'from the home screen a swipe right opens the last app')
assertEqual(gesture.switchTarget(apps, -1, -1), 2, 'from the home screen a swipe left opens the oldest app')
assertEqual(gesture.switchTarget([], -1, 1), -1, 'with no apps nothing happens')
assertEqual(gesture.switchTarget(apps, 0, 0), -1, 'no step, no switch')
assertEqual(gesture.switchTarget(apps, 0, 1, w => w.address !== 'a'), 2, 'an app that has gone is passed over')
assertEqual(gesture.switchTarget(apps, 0, 1, () => false), -1, 'with every other app gone nothing happens')

assertEqual(gesture.sameAddress('0x55AA', '55aa'), true, 'an address matches with or without its 0x')
assertEqual(gesture.sameAddress('', ''), false, 'no address matches nothing')
JS
