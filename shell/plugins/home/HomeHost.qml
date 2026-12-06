import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "owl" as Owl

// What the home screen's faces get from Omarchy: its fonts, its
// notifications as android.notifications, and its own commands for what a
// face starts (the browser, a terminal, a notification).
Owl.OwlHost {
  id: host

  // The notification daemon (omarchy.notifications), when it runs.
  property var notificationService: null

  monoFamily: Style.resolvedFontFamily
  iconFamily: Style.resolvedFontFamily

  // What a phone's shade would still hold, newest first: the cards on screen,
  // and the ones that timed out unread (history's "expired"). Ones the user
  // closed or clicked are gone, as a phone's are once swiped away or opened,
  // and so is an expired one opened from a face.
  property var cleared: ({})
  notifications: {
    var service = host.notificationService
    if (!service) return { available: false, count: 0, items: [] }
    var rows = (service.liveEntries || []).map(function(row) { return { row: row, live: true } })
    var history = service.historyEntries || []
    for (var i = 0; i < history.length; i++) {
      if (history[i].closed_reason === "expired" && !host.cleared[history[i].key]) rows.push({ row: history[i], live: false })
    }
    rows.sort(function(a, b) { return (Number(b.row.ts) || 0) - (Number(a.row.ts) || 0) })
    var items = rows.map(function(r) {
      var row = r.row
      return {
        key: String(row.key || ""),
        app: row.app ? String(row.app) : null,
        package: row.app ? String(row.app) : null,
        profile: null,
        icon: null,
        title: row.summary ? String(row.summary) : null,
        text: String(row.plainBody || row.body || "") || null,
        time: Math.floor(Number(row.ts) || 0),
        clearable: !row.sticky,
        live: r.live
      }
    })
    return { available: true, count: items.length, items: items }
  }

  // An expired notification has no card left to click: its app comes to the
  // front, and it leaves the list.
  function openExpired(key, dismiss) {
    var item = (host.notifications.items || []).filter(function(i) { return i.key === key })[0]
    if (!item || item.live) return false
    var next = Object.assign({}, host.cleared)
    next[key] = true
    host.cleared = next
    if (!dismiss && item.app) Util.execArgv(["omarchy-hyprland-focus-app", item.app])
    return true
  }

  // Canned answers, for showing the faces on a phone with no network:
  // ~/.config/omarchy/home/canned.json maps a URL up to its query to the JSON
  // its server would answer, and a face's GET for it gets that instead.
  property var canned: ({})
  property FileView cannedFile: FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/home/canned.json"
    // Read before the faces send their first requests.
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { host.canned = JSON.parse(text()) || {} } catch (e) { host.canned = {} }
    }
    onLoadFailed: host.canned = {}
  }

  function cannedAnswer(method, url) {
    if (method !== "GET") return null
    var key = String(url).split("?")[0]
    return Object.prototype.hasOwnProperty.call(host.canned, key) ? JSON.stringify(host.canned[key]) : null
  }

  // The fonts the faces load from Google Fonts, shipped with them in
  // faces/fonts/, so a phone with no network still draws its clock and signs.
  readonly property var bundledFonts: ({
    "https://raw.githubusercontent.com/google/fonts/main/ofl/archivoblack/ArchivoBlack-Regular.ttf": "ArchivoBlack-Regular.ttf",
    "https://raw.githubusercontent.com/google/fonts/main/apache/yellowtail/Yellowtail-Regular.ttf": "Yellowtail-Regular.ttf"
  })

  function localFile(url) {
    var name = host.bundledFonts[String(url)]
    return name ? Qt.resolvedUrl("faces/fonts/" + name) : null
  }

  function act(widget, name, args) {
    var a = args || []
    var first = a[0] === undefined || a[0] === null ? "" : String(a[0])
    switch (name) {
    case "url":
      if (/^https?:\/\//i.test(first)) return Util.execArgv(["omarchy-launch-browser", first])
      return host.defaultAct(widget, name, args)
    case "terminal":
      return Util.execArgv(["omarchy-launch-terminal", "-e", "bash", "-c", first + "; exec bash"])
    case "notify":
      return Util.execArgv(["omarchy-notification-send", "--", first, a[1] === undefined || a[1] === null ? "" : String(a[1])])
    // Tapping a notification as its card's click does: its action, else its app.
    case "notification":
      if (!host.notificationService || !first) return
      if (a.length > 1 && String(a[1] || "")) {
        var key = String(a[1])
        if (host.openExpired(key, first === "dismiss")) return
        if (first === "open") return host.notificationService.activate(key)
        if (first === "dismiss") return host.notificationService.closeToast(key, "dismissed")
      }
      return
    case "media":
      if (first === "open") {
        var player = host.mprisPlayer()
        if (player && player.canRaise) player.raise()
        return
      }
      return host.defaultAct(widget, name, args)
    }
    return host.defaultAct(widget, name, args)
  }
}
