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
