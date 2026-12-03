#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

ROOT="$ROOT" run_node_test <<'JS'
const fs = require('fs')
const osk = requireFromRoot('shell/plugins/services/osk/OskPolicy.js')

// Fairphone 5 / Qualcomm phone with touch + power/volume/virtual keys only.
const phoneDevices = osk.parseDevicesJson(JSON.stringify({
  keyboards: [
    { name: 'pm8941-pwrkey' },
    { name: 'pm8941_resin' },
    { name: 'gpio-keys' },
    { name: 'qcm6490-headset-jack' },
    { name: 'hl-virtual-keyboard' },
    { name: 'omarchy-mobile-keyboard' },
    { name: 'ydotool-virtual-device' }
  ],
  touch: [{ name: 'focaltech-ts' }],
  tablets: []
}))

assertEqual(phoneDevices.valid, true, 'valid phone devices JSON parses')
assertEqual(osk.hasTouchInput(phoneDevices), true, 'phone reports touch input')
assertEqual(osk.hasPhysicalKeyboard(phoneDevices), false, 'power/volume/virtual keys do not count as a physical keyboard')
assertEqual(osk.shouldEnableOsk(phoneDevices, 'auto'), true, 'auto mode enables OSK on a phone without a physical keyboard')
assertEqual(osk.shouldEnableOsk(phoneDevices, 'off'), false, 'explicit off overrides auto on a phone')
assertEqual(osk.shouldEnableOsk(phoneDevices, 'on'), true, 'explicit on enables OSK on a phone')

// Phone docked with a USB or Bluetooth physical keyboard.
const dockedPhone = osk.parseDevicesJson(JSON.stringify({
  keyboards: [
    { name: 'pm8941-pwrkey' },
    { name: 'gpio-keys' },
    { name: 'keychron-k3-keyboard' },
    { name: 'sony-wh-1000xm5-(avrcp)' }
  ],
  touch: [{ name: 'focaltech-ts' }],
  tablets: []
}))

assertEqual(osk.hasPhysicalKeyboard(dockedPhone), true, 'docked phone detects real physical keyboard')
assertEqual(osk.physicalKeyboards(dockedPhone).map(k => k.name).join(','), 'keychron-k3-keyboard', 'only real typing keyboards are kept')
assertEqual(osk.shouldEnableOsk(dockedPhone, 'auto'), false, 'auto mode disables OSK when a real physical keyboard is connected')
assertEqual(osk.shouldEnableOsk(dockedPhone, 'on'), true, 'explicit on enables OSK even when docked')

// Desktop without touchscreen.
const desktop = osk.parseDevicesJson(JSON.stringify({
  keyboards: [
    { name: 'at-translated-set-2-keyboard' },
    { name: 'power-button' },
    { name: 'dell-wmi-hotkeys' },
    { name: 'logitech-mx-keys-consumer-control' }
  ],
  touch: [],
  tablets: []
}))

assertEqual(osk.hasTouchInput(desktop), false, 'desktop has no touch input')
assertEqual(osk.hasPhysicalKeyboard(desktop), true, 'desktop detects internal/USB keyboard')
assertEqual(osk.shouldEnableOsk(desktop, 'auto'), false, 'auto mode stays off on desktop')

// 2-in-1 laptop with touchscreen and built-in keyboard.
const laptopTouch = osk.parseDevicesJson(JSON.stringify({
  keyboards: [
    { name: 'at-translated-set-2-keyboard' },
    { name: 'intel-hid-events' }
  ],
  touch: [{ name: 'elan-touchscreen' }],
  tablets: []
}))

assertEqual(osk.hasTouchInput(laptopTouch), true, '2-in-1 reports touch input')
assertEqual(osk.hasPhysicalKeyboard(laptopTouch), true, '2-in-1 built-in keyboard counts as physical')
assertEqual(osk.shouldEnableOsk(laptopTouch, 'auto'), false, 'auto mode stays off while built-in keyboard is active')

// Explicitly marked virtual keyboard object is filtered even with an unknown name.
assertEqual(osk.isPhysicalKeyboard({ name: 'custom-ime', virtual: true }), false, 'virtual flag excludes device')

// Malformed or empty JSON fails conservatively closed in auto mode.
const bad = osk.parseDevicesJson('not json')
assertEqual(bad.valid, false, 'malformed JSON marked invalid')
assertEqual(osk.shouldEnableOsk(bad, 'auto'), false, 'invalid device snapshot never auto-enables OSK')
assertEqual(osk.shouldEnableOsk(bad, 'on'), true, 'explicit on still works before first probe')

// Mode parsing & toggle transitions.
assertEqual(osk.parseModeFile('{"mode":"on"}\n'), 'on', 'JSON mode file parses')
assertEqual(osk.parseModeFile('off\n'), 'off', 'plain mode file parses')
assertEqual(osk.parseModeFile('bogus'), 'auto', 'unknown mode falls back to auto')
assertEqual(osk.nextToggledMode(true), 'off', 'toggling while active switches to off')
assertEqual(osk.nextToggledMode(false), 'on', 'toggling while inactive switches to on')

// Input hotplug udevadm filter.
assertEqual(osk.isInputHotplugLine('UDEV  [123.45] add      /devices/pci0000:00/input/input12 (input)'), true, 'udev add triggers refresh')
assertEqual(osk.isInputHotplugLine('UDEV  [123.90] remove   /devices/pci0000:00/input/input12 (input)'), true, 'udev remove triggers refresh')
assertEqual(osk.isInputHotplugLine('KERNEL[123.45] add      /devices/pci0000:00/input/input12 (input)'), false, 'kernel line ignored in favor of settled udev event')

// Manifest, QuickSettings, and i18n wiring checks.
const rootDir = process.env.ROOT
const manifest = JSON.parse(fs.readFileSync(path.join(rootDir, 'shell/plugins/services/osk/manifest.json'), 'utf8'))
assertEqual(manifest.id, 'omarchy.osk', 'manifest declares omarchy.osk id')
assertEqual(manifest.keepLoaded, true, 'osk service stays loaded')
assertEqual(manifest.entryPoints.service, 'Service.qml', 'manifest points to Service.qml')

const qs = fs.readFileSync(path.join(rootDir, 'shell/plugins/bar/QuickSettings.qml'), 'utf8')
assert(qs.includes('firstPartyServiceFor("omarchy.osk")'), 'QuickSettings binds omarchy.osk service')
assert(qs.includes('quickSettings.keyboardAuto'), 'QuickSettings uses i18n auto keyboard label')

const shellEn = JSON.parse(fs.readFileSync(path.join(rootDir, 'default/i18n/en/shell.json'), 'utf8'))
assert(typeof shellEn['quickSettings.keyboard'] === 'string', 'en/shell.json defines quickSettings.keyboard')
assert(typeof shellEn['quickSettings.keyboardAuto'] === 'string', 'en/shell.json defines quickSettings.keyboardAuto')
JS
