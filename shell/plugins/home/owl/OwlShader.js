// A Shader's AGSL as the GLSL 440 fragment shader Qt's qsb compiles, so
// Quickshell draws it on the GPU instead of the node's `fallback`.
//
// AGSL is SkSL: GLSL with HLSL's type names (half4, float2, float3x3), a
// `half4 main(float2 p)` that returns the colour of the point p, in pixels
// from the node's top left, and `size` and `time` declared for the widget.
// The translation keeps the code as written and changes only what GLSL
// spells differently:
//
// - the type names, by #define;
// - every uniform, `size` and `time` included, moves into the std140 block a
//   ShaderEffect fills by property name, renamed owl_u_<name> so that a
//   uniform called `color` or `open` cannot clash with an Item's own property;
// - names GLSL reserves and SkSL doesn't (`input`, `sample`, `filter`...) are
//   renamed too;
// - main becomes owl_main, called from a GLSL main at the fragment's pixel.
//
// What can't be translated is refused with a reason, and the node keeps its
// fallback: an image to sample (`uniform shader`) and array uniforms (owl 22).

var TYPES = {
  half: "float", half2: "vec2", half3: "vec3", half4: "vec4",
  float2: "vec2", float3: "vec3", float4: "vec4",
  int2: "ivec2", int3: "ivec3", int4: "ivec4",
  short: "int", short2: "ivec2", short3: "ivec3", short4: "ivec4",
  bool2: "bvec2", bool3: "bvec3", bool4: "bvec4",
  half2x2: "mat2", half3x3: "mat3", half4x4: "mat4",
  float2x2: "mat2", float3x3: "mat3", float4x4: "mat4"
}

// A uniform's GLSL type, and the QML property type a ShaderEffect maps onto it.
var UNIFORM = {
  float: ["float", "real"], half: ["float", "real"], int: ["int", "int"], short: ["int", "int"], bool: ["bool", "bool"],
  float2: ["vec2", "point"], half2: ["vec2", "point"],
  float3: ["vec3", "vector3d"], half3: ["vec3", "vector3d"],
  float4: ["vec4", "vector4d"], half4: ["vec4", "vector4d"],
  float4x4: ["mat4", "matrix4x4"], half4x4: ["mat4", "matrix4x4"]
}

// Words GLSL 4.40 keeps for itself that SkSL leaves free for names.
var RESERVED = ("active asm atomic_uint attribute buffer cast centroid class coherent common extern external filter fixed " +
  "flat goto image1D image2D image3D input interface invariant layout long namespace noinline noperspective output " +
  "partition patch precise public readonly resource restrict sample sampler1D sampler2D sampler3D samplerCube shared " +
  "short sizeof smooth static subroutine superp template texture this typedef union unsigned using varying volatile " +
  "writeonly").split(" ")

function stripComments(code) {
  return String(code).replace(/\/\*[\s\S]*?\*\//g, " ").replace(/\/\/[^\n]*/g, "")
}

// Renames whole identifiers by the table, but never one after a dot: a
// swizzle or a field keeps its name.
function rename(code, names) {
  return code.replace(/(\.\s*)?\b([A-Za-z_][A-Za-z0-9_]*)\b/g, function(all, dot, word) {
    if (dot || !Object.prototype.hasOwnProperty.call(names, word)) return all
    return names[word]
  })
}

// {glsl, uniforms: [{name, property, glsl, qml}], readsTime} or {error}.
// `property` is the ShaderEffect property that feeds the uniform `name`.
function translate(agsl) {
  var code = stripComments(agsl)
  var uniforms = []
  var error = ""
  code = code.replace(/(?:\blayout\s*\([^)]*\)\s*)?\buniform\s+([A-Za-z_][A-Za-z0-9_]*)\s+([A-Za-z_][A-Za-z0-9_]*)\s*(\[[^\]]*\])?\s*;/g,
    function(all, type, name, array) {
      if (type === "shader") error = error || "uniform shader " + name + ": images to sample aren't drawn by this shell"
      else if (array) error = error || "uniform " + type + " " + name + array + ": array uniforms aren't drawn by this shell"
      else if (!UNIFORM[type]) error = error || "uniform " + type + " " + name + ": this shell can't pass a " + type
      else uniforms.push({ name: name, glsl: UNIFORM[type][0], qml: UNIFORM[type][1] })
      return ""
    })
  if (error) return { error: error }
  if (!/\bmain\s*\(/.test(code)) return { error: "a shader needs half4 main(float2 p)" }

  var names = { main: "owl_main" }
  for (var i = 0; i < RESERVED.length; i++) names[RESERVED[i]] = "owl_r_" + RESERVED[i]
  var all = [{ name: "size", glsl: "vec2", qml: "point" }, { name: "time", glsl: "float", qml: "real" }].concat(uniforms)
  var seen = {}
  var block = []
  for (var j = 0; j < all.length; j++) {
    var u = all[j]
    if (seen[u.name]) return { error: "uniform " + u.name + " is declared twice" }
    seen[u.name] = true
    u.property = "owl_u_" + u.name
    names[u.name] = u.property
    block.push("  " + u.glsl + " " + u.property + ";")
  }
  var readsTime = /\btime\b/.test(code)
  code = rename(code, names)

  var defines = []
  for (var t in TYPES) defines.push("#define " + t + " " + TYPES[t])
  var glsl = [
    "#version 440",
    defines.join("\n"),
    "#define saturate(x) clamp((x), 0.0, 1.0)",
    "layout(location = 0) in vec2 qt_TexCoord0;",
    "layout(location = 0) out vec4 fragColor;",
    "layout(std140, binding = 0) uniform buf {",
    "  mat4 qt_Matrix;",
    "  float qt_Opacity;",
    block.join("\n"),
    "};",
    code,
    // AGSL's colour is premultiplied, as Qt's is.
    "void main() { fragColor = vec4(owl_main(qt_TexCoord0 * owl_u_size)) * qt_Opacity; }",
    ""
  ].join("\n")
  return { glsl: glsl, uniforms: all.slice(2), readsTime: readsTime }
}

// A uniform's value from the widget (a number, or a list: colours come as
// [r, g, b, a]) in the form its QML property takes.
function value(u, v) {
  if (u.qml === "real" || u.qml === "int") {
    var n = Number(Array.isArray(v) ? v[0] : v)
    return isFinite(n) ? n : 0
  }
  if (u.qml === "bool") return !!v
  var a = Array.isArray(v) ? v.map(Number) : [Number(v)]
  function at(i) { return isFinite(a[i]) ? a[i] : (a.length === 1 && isFinite(a[0]) ? a[0] : 0) }
  if (u.qml === "point") return Qt.point(at(0), at(1))
  if (u.qml === "vector3d") return Qt.vector3d(at(0), at(1), at(2))
  if (u.qml === "vector4d") return Qt.vector4d(at(0), at(1), at(2), a.length > 3 ? at(3) : 1)
  return null
}

// The QML of a ShaderEffect with one property for each uniform, running the
// compiled shader at url from its first frame (Qt's default shader would
// otherwise run first, and look for an image it hasn't got).
function effectQml(t, url) {
  var lines = ["import QtQuick", "ShaderEffect {", "  fragmentShader: " + JSON.stringify(String(url)),
    "  property point owl_u_size", "  property real owl_u_time"]
  for (var i = 0; i < t.uniforms.length; i++) lines.push("  property " + t.uniforms[i].qml + " " + t.uniforms[i].property)
  lines.push("}")
  return lines.join("\n")
}

if (typeof module !== "undefined") {
  module.exports = { translate: translate }
}
