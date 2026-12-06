#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

ROOT="$ROOT" run_node_test <<'JS'
const shader = requireFromRoot('shell/plugins/home/owl/OwlShader.js')

// A face's AGSL becomes GLSL for qsb: uniforms move into Qt's block under
// names no Item property can clash with, and only whole names are renamed.
const t = shader.translate(`
  uniform half4 ink;
  layout(color) uniform half4 open;
  uniform float x;
  // uniform shader commented out;
  half4 main(float2 p) {
    float2 q = p / size.x;
    float sample = q.x + x * open.a;
    return half4(ink.rgb * sample, 1.0);
  }
`)
assert(!t.error, 'a face shader translates', t.error)
assertDeepEqual(t.uniforms.map(u => [u.name, u.qml]), [['ink', 'vector4d'], ['open', 'vector4d'], ['x', 'real']], 'its uniforms reach QML as typed properties')
assert(t.glsl.includes('float owl_u_x;') && t.glsl.includes('vec2 owl_u_size;'), 'uniforms, size included, live in the block', t.glsl)
assert(t.glsl.includes('p / owl_u_size.x'), 'a uniform used in an expression is renamed', t.glsl)
assert(t.glsl.includes('q.x + owl_u_x * owl_u_open.a'), 'a swizzle keeps its name where a uniform shares it', t.glsl)
assert(t.glsl.includes('float owl_r_sample'), 'a name GLSL reserves is renamed', t.glsl)
assert(!/^\s*uniform\s/m.test(t.glsl.split('};')[1]), 'no AGSL uniform declaration is left in the code', t.glsl)
assertEqual(t.readsTime, false, 'a shader that never reads time draws no frames')

// What qsb can't be given stays the node's fallback, with the reason.
assert(/images to sample/.test(shader.translate('uniform shader img; half4 main(float2 p) { return img.eval(p); }').error || ''), 'an image to sample is refused')
assert(/array uniforms/.test(shader.translate('uniform float3 pts[4]; half4 main(float2 p) { return half4(1); }').error || ''), 'an array uniform is refused')
JS
