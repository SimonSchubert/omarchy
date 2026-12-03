#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

ROOT="$ROOT" run_node_test <<'JS'
const fs = require('fs')
const rootDir = process.env.ROOT
const read = rel => fs.readFileSync(path.join(rootDir, rel), 'utf8')

const kbPanel = read('shell/Ui/KeyboardPanel.qml')
assert(kbPanel.includes('readonly property bool narrowScreen: screenW > 0 && Util.isNarrowWidth(screenW)'), 'KeyboardPanel exposes narrowScreen via shared Util.isNarrowWidth')
assert(kbPanel.includes('if (root.narrowScreen && root.availableCardWidth > 0) return Math.round(maxWidth)'), 'KeyboardPanel spans availableCardWidth on narrow screens')
assert(kbPanel.includes('(centerOnBar || narrowScreen) && (barPos === "top" || barPos === "bottom")'), 'KeyboardPanel centers horizontally on narrow screens')

const qs = read('shell/plugins/bar/QuickSettings.qml')
assert(qs.includes('function onActivePopoutChanged()'), 'QuickSettings watches activePopout to dismiss the shade when a panel opens')
assert(qs.includes('"triggerMode" in popout'), 'QuickSettings leaves PopupCard xdg-popup anchors mapped')
assert(qs.includes('root.finishClose(); root.networkWidget.open()'), 'QuickSettings closes before opening network panel')
assert(qs.includes('root.finishClose(); root.bluetoothWidget.open()'), 'QuickSettings closes before opening bluetooth panel')

const net = read('shell/plugins/panels/network/Panel.qml')
assert(/Grid\s*\{\s*id:\s*dnsRow[\s\S]*?columns:\s*width < Style\.space\(340\)/.test(net), 'network DNS provider pills wrap into 2 columns on narrow cards')

const power = read('shell/plugins/panels/power/Panel.qml')
assert(/Grid\s*\{\s*id:\s*statsGrid[\s\S]*?columns:\s*width < Style\.space\(340\) \? 1 : 2/.test(power), 'power stats stack into 1 column on narrow cards')
assert(/component InfoPair:[\s\S]*?elide:\s*Text\.ElideRight/.test(power), 'power InfoPair elides labels so values never collide')

const bt = read('shell/plugins/panels/bluetooth/Panel.qml')
assert(bt.includes('panel.narrowScreen || rowMouse.containsMouse || rowSelected'), 'bluetooth forget action stays reachable without hover on narrow screens')

const ts = read('shell/plugins/panels/tailscale/Panel.qml')
assert(ts.includes('width: Math.min(Style.space(280), peerList.width)'), 'tailscale copy popup clamps to peerList width')

const mon = read('shell/plugins/panels/monitor/Panel.qml')
assert(mon.includes('width: Math.min(parent.width, Math.max(Style.space(140), rotateColumn.implicitWidth) + padding * 2)'), 'monitor rotate menu clamps to parent width')

const audio = read('shell/plugins/panels/audio/Panel.qml')
assert(audio.includes('width: Math.max(0, parent.width - streamMuteIcon.width - streamPct.width - Style.space(16))'), 'audio stream label guards against negative width')
JS
