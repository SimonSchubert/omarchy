// Compiles Shader nodes' GLSL (OwlShader.js) with Qt's qsb, once per text:
// the result is kept under ~/.cache/owl/shaders/ by the text's hash, so a
// shader is compiled the first time any widget shows it and loaded from the
// cache after that, across restarts. One compile runs at a time; widgets
// asking for the same text while it compiles wait for that one.

import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
  id: root

  // Qt's shader baker, from qt6-shadertools. Arch installs it outside PATH.
  property string qsb: "/usr/lib/qt6/bin/qsb"
  readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/owl/shaders"

  // hash -> {url, error} once known; hash -> [callbacks] while compiling.
  property var done: ({})
  property var waiting: ({})
  property var queue: []

  // done(url, error): url is the compiled shader's file URL, or "" with the
  // reason it couldn't be compiled.
  function compile(glsl, callback) {
    var hash = Qt.md5("qsb-6\n" + glsl)
    var known = root.done[hash]
    if (known) {
      callback(known.url, known.error)
      return
    }
    if (root.waiting[hash]) {
      root.waiting[hash].push(callback)
      return
    }
    root.waiting[hash] = [callback]
    root.queue.push({ hash: hash, glsl: glsl })
    root.next()
  }

  function finish(hash, url, error) {
    root.done[hash] = { url: url, error: error }
    var callbacks = root.waiting[hash] || []
    delete root.waiting[hash]
    for (var i = 0; i < callbacks.length; i++) callbacks[i](url, error)
  }

  function next() {
    if (baker.running || root.queue.length === 0) return
    var job = root.queue.shift()
    baker.hash = job.hash
    baker.command = ["bash", "-c", root.script, "owl-qsb", root.cacheDir, job.hash, job.glsl, root.qsb]
    baker.running = true
  }

  // A cached file is used as it is; otherwise the text is compiled beside it
  // and moved into place, so a compile cut short never leaves half a file.
  readonly property string script: [
    'dir=$1 hash=$2 glsl=$3 qsb=$4',
    'out="$dir/$hash.qsb"',
    '[[ -s $out ]] && { echo "$out"; exit 0; }',
    'if [[ ! -x $qsb ]]; then echo "Shader needs qt6-shadertools (qsb) to draw" >&2; exit 3; fi',
    'mkdir -p "$dir" || exit 1',
    'tmp=$(mktemp -d "$dir/.bake.XXXXXX") || exit 1',
    'trap \'rm -rf "$tmp"\' EXIT',
    'printf "%s" "$glsl" > "$tmp/shader.frag"',
    '"$qsb" --glsl "100es,120,150" --hlsl 50 --msl 12 -o "$tmp/shader.qsb" "$tmp/shader.frag" >&2 || exit 2',
    'mv -f "$tmp/shader.qsb" "$out" && echo "$out"'
  ].join("\n")

  property Process baker: Process {
    property string hash: ""
    stdout: StdioCollector { id: bakedOut }
    stderr: StdioCollector { id: bakedErr }
    onExited: function(code) {
      var path = String(bakedOut.text || "").trim()
      if (code === 0 && path) {
        root.finish(hash, "file://" + path, "")
      } else {
        // glslang's own lines name what it refused, the first few are enough.
        var lines = String(bakedErr.text || "").split("\n").filter(function(l) { return /ERROR|qt6-shadertools/.test(l) })
        root.finish(hash, "", lines.slice(0, 3).join("\n") || "the shader didn't compile (qsb exited " + code + ")")
      }
      root.next()
    }
  }
}
