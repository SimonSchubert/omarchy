#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

ROOT="$ROOT" run_node_test <<'JS'
const gesture = requireFromRoot('shell/plugins/gesture-bar/GestureModel.js')

// A phone's width shows the pill; a laptop at 2x (960x540) or a missing screen does not.
assertEqual(gesture.isNarrow(360), true, 'a phone-wide screen is narrow')
assertEqual(gesture.isNarrow(960), false, 'a laptop at a high scale is not narrow')
assertEqual(gesture.isNarrow(0), false, 'a screen with no width yet is not narrow')

// A swipe goes the way it points, as the touchpad swipe does.
assertEqual(gesture.swipeStep(-80, 5, 40), -1, 'a swipe to the left goes to the workspace on the left')
assertEqual(gesture.swipeStep(80, -5, 40), 1, 'a swipe to the right goes to the workspace on the right')
assertEqual(gesture.swipeStep(30, 0, 40), 0, 'a short swipe does nothing')
assertEqual(gesture.swipeStep(-50, -90, 40), 0, 'a swipe mostly upward does not switch')
JS
