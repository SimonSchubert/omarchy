// An OWL Shader, drawn on the GPU: its AGSL translated to GLSL (OwlShader.js),
// compiled by the host's OwlShaderCompiler, and run by a ShaderEffect made
// for its uniforms. Until that is ready, or when the code can't be drawn
// here, the node shows its `fallback`, as a phone without AGSL does, and the
// widget's errors say why.
//
// `p` is in device pixels and `size` the node's size in them, as on Android,
// so a shader that works in dp (p / size.x * its width in dp) draws as sharp
// on a 2.75x phone as on the launcher.

import QtQuick
import QtQuick.Window
import "OwlShader.js" as Shader

Item {
  id: root

  property var node: null
  property var widget: null

  readonly property var p: root.node && root.node.p ? root.node.p : ({})
  readonly property string code: root.p.code ? String(root.p.code) : ""
  readonly property var translated: root.code ? Shader.translate(root.code) : null
  readonly property var compiler: root.widget && root.widget.host ? root.widget.host.shaders : null

  // The ShaderEffect for the current code, once compiled.
  property var effect: null
  property string effectCode: ""
  // Drawn once the effect is up, unless Qt couldn't run its shader. Not
  // "Compiled": an effect whose shader another one already loaded stays
  // Uncompiled while it draws, and its fallback would show through wherever
  // the shader leaves the node clear.
  readonly property bool drawn: !!root.effect && root.effect.status !== ShaderEffect.Error

  // Fills the space unless sized; OwlLayout.place() gives it that space.
  implicitWidth: 0
  implicitHeight: 0

  Rectangle {
    anchors.fill: parent
    visible: !root.drawn
    color: root.p.fallback || (root.widget ? root.widget.ink("surface") : "transparent")
  }

  onTranslatedChanged: root.build()
  onCompilerChanged: root.build()
  Component.onCompleted: root.build()
  Component.onDestruction: {
    root.setReadsTime(false)
    root.drop()
  }

  function drop(): void {
    if (root.effect) root.effect.destroy()
    root.effect = null
    root.effectCode = ""
  }

  function build(): void {
    var t = root.translated
    if (!t || !root.compiler) {
      root.drop()
      return
    }
    if (root.effectCode === root.code && root.effect) return
    root.drop()
    root.setReadsTime(!t.error && t.readsTime)
    if (t.error) {
      if (root.widget) root.widget.report("Shader: " + t.error)
      return
    }
    var code = root.code
    root.compiler.compile(t.glsl, function(url, error) {
      // The node may have moved on to other code, or gone, while it compiled.
      if (code !== root.code || root.effect) return
      if (!url) {
        if (root.widget) root.widget.report("Shader: " + error)
        return
      }
      var effect = Qt.createQmlObject(Shader.effectQml(t, url), root, "OwlShaderEffect")
      effect.anchors.fill = root
      root.effect = effect
      root.effectCode = code
      root.feed()
      root.tick()
    })
  }

  // The uniforms the widget gave, each in the form its property takes. What a
  // widget leaves out stays at zero, as the launcher leaves it.
  readonly property var uniforms: root.p.uniforms || ({})
  readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
  onUniformsChanged: root.feed()
  onWidthChanged: root.feed()
  onHeightChanged: root.feed()
  onDprChanged: root.feed()

  function feed(): void {
    var e = root.effect
    var t = root.translated
    if (!e || !t || t.error) return
    e.owl_u_size = Qt.point(root.width * root.dpr, root.height * root.dpr)
    for (var i = 0; i < t.uniforms.length; i++) {
      var u = t.uniforms[i]
      if (root.uniforms[u.name] === undefined) continue
      var v = Shader.value(u, root.uniforms[u.name])
      if (v !== null) e[u.property] = v
    }
  }

  // `time` is the widget's clock, which runs while something reads it: a
  // shader whose code reads it counts as a canvas that does.
  property bool readsTime: false
  function setReadsTime(reads): void {
    if (reads === root.readsTime) return
    root.readsTime = reads
    if (root.widget) root.widget.timeCanvases += reads ? 1 : -1
  }
  readonly property int frame: root.widget && root.readsTime ? root.widget.frame : 0
  onFrameChanged: root.tick()
  function tick(): void {
    if (root.effect && root.readsTime && root.widget) root.effect.owl_u_time = (Date.now() - root.widget.clockStart) / 1000
  }
}
