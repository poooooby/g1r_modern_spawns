-- (WoobOS's src/dialogue_shaders.lua, by the same author, unchanged: copy it again to bring it up to date.)
-- The dialogue boxes' shader (src/apps/dialogue_view.lua): a box -- its lip, its paper, its bevelled frame -- with a
-- scene painted into its right side: water, fire, grass, rocks, ... Each scene is a function of its own put into the
-- same shader, made the first time it's needed. One quad a box: nothing is built while drawing, and what moves is `t`.
--
--   S.box(scene) -> the source   scene: a name in S.SCENES | nil (a plain box, a name's plate)
--
-- A scene: vec4 scene(vec2 q, float h, float t) -- q in the game's own pixels, x from the box's right edge going left, y
-- up from its foot; h the box's height; its colour and how strong (straight alpha). c1, c2 the theme's two colours.
-- Retro: q comes on the texel grid already, so the same scenes come out as pixel art.
--
-- OpenGL ES (Android): as in src/battle_shaders.lua -- WHP for what needs more than mediump, never a `precision`
-- statement, no uniform in both stages.
local HEAD = [[
#ifdef GL_ES
#if defined(VERTEX) || defined(GL_FRAGMENT_PRECISION_HIGH)
#define WHP highp
#else
#define WHP mediump
#endif
#else
#define WHP
#endif
varying WHP vec2 vPos;
#ifdef VERTEX
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  vPos = vertex_position.xy;
  return transform_projection * vertex_position;
}
#endif
#ifdef PIXEL
uniform WHP vec4 rect; uniform WHP float rad; uniform WHP float lip; uniform WHP float unit; uniform float res;
uniform WHP float px; uniform WHP float skew; uniform WHP float bw;
uniform vec3 top; uniform vec3 foot; uniform vec3 edge; uniform vec3 c1; uniform vec3 c2;
uniform WHP float t; uniform float strong; uniform float alpha; uniform WHP float sweep; uniform WHP float reach;
WHP float hash(WHP vec2 p) {
  WHP vec3 a = fract(vec3(p.xyx) * 0.1031);
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
WHP float h1(WHP float n) { return hash(vec2(n, n * 1.7 + 3.1)); }
WHP float noise(WHP vec2 p) {
  WHP vec2 i = floor(p); WHP vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
WHP float fbm(WHP vec2 p) {
  return noise(p) * 0.55 + noise(p * 2.03 + 7.1) * 0.28 + noise(p * 4.1 + 3.7) * 0.17;
}
// `b` laid over `a` (straight alpha)
vec4 over(vec4 a, vec3 c, float k) {
  k = clamp(k, 0.0, 1.0);
  float o = k + a.a * (1.0 - k);
  return vec4(o > 0.0 ? (c * k + a.rgb * a.a * (1.0 - k)) / o : c, o);
}
float ink(WHP float d) { return clamp(0.5 - d * 1.6, 0.0, 1.0); }
]]

local BOX = [[
WHP float box(WHP vec2 p, WHP float o) {
  WHP vec2 h = rect.zw * 0.5;
  WHP vec2 r = p - rect.xy - vec2(0.0, o) - h;
  r.x += r.y * skew;
  WHP vec2 q = abs(r) - h + rad;
  return (length(max(q, 0.0)) + min(max(q.x, q.y), 0.0)) / sqrt(1.0 + skew * skew) - rad;
}
float bayer2(vec2 a) { return mod(a.x * 2.0 + a.y * 3.0 - 2.0 * a.x * a.y, 4.0); }
float cover(WHP float d) { return px > 0.0 ? step(d, 0.0) : clamp(0.5 - d * res, 0.0, 1.0); }
vec4 effect(vec4 c, Image tx, vec2 tc, vec2 sc) {
  WHP vec2 p = vPos;
  float b = 0.5;
  if (px > 0.0) {
    WHP vec2 g = floor((p - rect.xy) / px + 0.001);
    p = rect.xy + (g + 0.5) * px;
    vec2 a = mod(g, 4.0);
    b = (bayer2(mod(a, 2.0)) * 4.0 + bayer2(floor(a * 0.5)) + 0.5) / 16.0;
  }
  WHP float d = box(p, 0.0);
  float cl = cover(box(p, lip));
  float cf = cover(d);
  if (max(cl, cf) <= 0.0) return vec4(0.0);
  vec4 r = vec4(edge * 0.42, cl);
  if (cf > 0.0) {
    float v = clamp((p.y - rect.y) / rect.w, 0.0, 1.0);
    if (px > 0.0) v = floor(v * 5.0 + b) / 5.0;
    vec3 f = mix(top, foot, v);
#ifdef SCENE
    WHP vec2 q = vec2(rect.x + rect.z - p.x, rect.y + rect.w - p.y) / unit;
    if (q.x < reach) {
      vec4 s = scene(q, rect.w / unit, t);
      // (clear of the words: gone by the end of its reach)
      float k = s.a * strong * smoothstep(reach, reach * 0.58, q.x);
      if (px > 0.0) k = floor(k * 4.0 + b) / 4.0;
      f = mix(f, s.rgb, k);
    }
#endif
    // the frame: a band of its colour, lit from above, a fine dark line inside it
    WHP float in1 = -d;
    vec2 n = px > 0.0 ? vec2(0.0, (p.y - rect.y < rect.w * 0.5) ? -1.0 : 1.0)
      : vec2(box(p + vec2(1.0, 0.0), 0.0) - box(p - vec2(1.0, 0.0), 0.0), box(p + vec2(0.0, 1.0), 0.0) - box(p - vec2(0.0, 1.0), 0.0)) * 0.5;
    float l = dot(n, vec2(-0.42, -0.91));
    if (bw > 0.0) {
      vec3 e = edge * (1.0 + 0.10 * l) + vec3(0.42) * max(l, 0.0) * (px > 0.0 ? step(in1, px) : clamp(1.0 - in1 / bw, 0.0, 1.0));
      f = mix(f, f * 0.80 + edge * 0.10, cover(in1 - bw - unit * 0.9) * (px > 0.0 ? 0.0 : 0.55));
      f = mix(f, e, cover(in1 - bw));
    } else {
      // (a plate: bevelled all through, as the menus' keys are)
      float k = px > 0.0 ? step(in1, px * 1.01) : 1.0 - smoothstep(0.0, unit * 1.5, in1);
      f += (l > 0.0 ? vec3(0.50) * l : edge * 0.55 * l) * k;
    }
    WHP float u = (p.x + p.y * 0.55 - sweep) / unit;
    if (abs(u) < 30.0) {
      float w = px > 0.0 ? step(abs(u), 5.0) + step(abs(u - 9.0), 1.0) : exp(-u * u * 0.03) + exp(-(u - 14.0) * (u - 14.0) * 0.4) * 0.6;
      f += (vec3(1.0) - f) * w * 0.34;
    }
    r = vec4(mix(r.rgb, f, cf), max(r.a, cf));
  }
  return vec4(r.rgb, r.a * alpha);
}
#endif
]]

local SCENES = {}

-- three swells one behind another, their crests lit, light rippling through the nearest, bubbles rising
SCENES.water = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(150.0, 6.0, q.x);
  for (int k = 0; k < 3; k++) {
    WHP float i = float(k);
    WHP float lv = h * (0.80 - 0.20 * i) * env + sin(q.x * 0.075 + t * (0.9 + 0.25 * i) + i * 2.1) * (2.3 - 0.4 * i)
      + sin(q.x * 0.17 - t * 1.3 + i * 1.3) * 0.8 - 1.2;
    WHP float d = lv - q.y;
    float a = ink(-d);
    vec3 c = mix(mix(c2, vec3(1.0), 0.22), c1, i * 0.5) * (1.06 - 0.30 * clamp(d / h, 0.0, 1.0));
    if (k == 2) {
      WHP float r = noise(vec2(q.x * 0.16 + t * 0.5, q.y * 0.42 - t * 0.35)) - noise(vec2(q.x * 0.16 - t * 0.4, q.y * 0.42 + 9.0));
      c += vec3(0.20) * smoothstep(0.09, 0.0, abs(r)) * smoothstep(0.0, 6.0, d);
    }
    o = over(o, c, a);
    // the crest: a bright rim, foam broken along it
    float foam = smoothstep(0.25, 0.75, noise(vec2(q.x * 0.30 + t * 0.8 + i * 9.0, i)));
    o = over(o, mix(c, vec3(1.0), 0.85), a * (1.0 - smoothstep(0.5, 1.2 + foam, d)) * (0.55 + 0.4 * foam));
  }
  for (int k = 0; k < 7; k++) {
    WHP float i = float(k);
    WHP float life = fract(t * (0.10 + 0.05 * h1(i)) + h1(i + 4.0));
    WHP vec2 c = vec2(6.0 + 78.0 * h1(i + 1.0) + sin(t * 1.4 + i) * 1.5, life * h * 0.55 * smoothstep(150.0, 6.0, 78.0 * h1(i + 1.0)));
    WHP float r = 0.9 + 1.1 * h1(i + 2.0);
    WHP float d = length(q - c);
    o = over(o, vec3(1.0), (ink(abs(d - r) - 0.22) * 0.75 + ink(d - r) * 0.12) * (1.0 - life) * 1.3);
  }
  return o;
}
]]

-- a bed of flames: tongues that lick up and part, a red body, an orange heart, a yellow core; embers off them
SCENES.flame = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(140.0, 0.0, q.x);
  WHP float y = q.y / h;
  for (int k = 0; k < 2; k++) {
    WHP float i = float(k);
    WHP vec2 p = q;
    p.x += (sin(q.y * 0.17 - t * 3.1 + i * 2.0) * 1.8 + sin(q.y * 0.31 - t * 4.7) * 0.9) * y * 1.6;
    // tongues: rounded lobes along the bed, each rising and sinking in its own time
    WHP float w = 15.0 - 3.5 * i;
    WHP float a = -1.0;
    for (int j = -1; j <= 1; j++) {
      WHP float id = floor(p.x / w) + float(j);
      WHP float cx = (id + 0.5 + (h1(id + i * 31.0) - 0.5) * 0.5) * w;
      WHP float tall = (0.70 + 0.34 * h1(id * 1.3 + 7.0 + i * 5.0)) * (0.84 + 0.16 * sin(t * (2.2 + h1(id)) + id * 2.4));
      tall *= (1.12 - 0.34 * i) * (0.22 + 0.78 * env);
      WHP float u = y / tall;
      // (a teardrop: full below, drawn up into a soft tip)
      WHP float half_ = w * 0.80 * pow(max(1.0 - u, 0.0), 0.72) * (0.72 + 0.55 * u);
      // (nothing above its tip: a tongue ends)
      a = max(a, (half_ - abs(p.x - cx)) / (w * 0.8) - max(u - 0.92, 0.0) * 2.4);
    }
    WHP float n = fbm(vec2(p.x * 0.10, q.y * 0.075 - t * 1.15 + i * 5.0));
    WHP float f = a + (n - 0.5) * 0.34 * smoothstep(0.0, 0.3, y);
    WHP float e = 0.075;
    vec3 red = c1; vec3 mid = mix(c1, c2, 0.62); vec3 core = mix(c2, vec3(1.0, 0.97, 0.72), 0.66);
    if (k == 0) {
      o = over(o, mix(red, vec3(0.45, 0.02, 0.05), 0.20), smoothstep(0.0, e, f) * 0.62);
    } else {
      o = over(o, red, smoothstep(0.0, e, f));
      o = over(o, mid, smoothstep(0.20, 0.20 + e * 1.4, f - y * 0.10));
      o = over(o, core, smoothstep(0.50, 0.50 + e * 1.8, f - y * 0.25));
    }
  }
  for (int k = 0; k < 9; k++) {
    WHP float i = float(k);
    WHP float life = fract(t * (0.22 + 0.16 * h1(i)) + h1(i + 3.0));
    WHP vec2 c = vec2(4.0 + 96.0 * h1(i + 5.0) + sin(t * 2.0 + i * 1.9) * 3.0 * life, h * (0.25 + 0.85 * life));
    WHP float r = (0.5 + 0.7 * h1(i + 8.0)) * (1.0 - life * 0.6);
    WHP float d = length(q - c);
    o = over(o, mix(c2, vec3(1.0, 0.95, 0.6), 0.5), (ink(d - r) + 0.25 * smoothstep(r * 3.6, r, d)) * (1.0 - life));
  }
  return o;
}
]]

-- grass: rows of curved blades leaning in one wind, a lit side and a shaded one each, leaves carried over them
SCENES.grass = [[
vec4 leaf(vec4 o, WHP vec2 p, WHP float a, WHP float r, vec3 c) {
  WHP float s = sin(a); WHP float k = cos(a);
  p = vec2(p.x * k + p.y * s, p.y * k - p.x * s) / r;
  WHP float u = clamp(p.x * 0.5 + 0.5, 0.0, 1.0);
  WHP float w = 0.62 * sqrt(u) * (1.0 - u) * 1.9;
  WHP float d = (abs(p.y) - w) * r;
  float in_ = ink(d) * step(abs(p.x), 1.0);
  o = over(o, c * (p.y > 0.0 ? 1.12 : 0.84), in_);
  return over(o, mix(c, vec3(1.0), 0.5), in_ * ink(abs(p.y) * r - 0.28) * 0.7);
}
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(150.0, 10.0, q.x);
  for (int k = 0; k < 3; k++) {
    WHP float i = float(k);
    WHP float w = 5.6 - 0.7 * i;
    vec3 c = mix(mix(c2, vec3(1.0), 0.18), c1, i * 0.5);
    for (int j = -3; j <= 3; j++) {
      WHP float id = floor(q.x / w) + float(j);
      WHP float r1 = h1(id + i * 57.0); WHP float r2 = h1(id * 1.9 + i * 13.0 + 5.0);
      WHP float x0 = (id + 0.5 + (r1 - 0.5) * 0.8) * w;
      WHP float tall = h * (0.46 + 0.42 * r2) * (1.0 - 0.21 * i) * (0.18 + 0.82 * env);
      WHP float u = q.y / tall;
      if (u < 1.0) {
        WHP float gust = sin(t * 1.15 + x0 * 0.045 + i * 0.7) * 0.62 + sin(t * 2.3 + x0 * 0.12) * 0.22;
        WHP float x = x0 + ((r1 - 0.5) * 1.3 + gust * 0.75 + 0.35) * u * u * tall * 0.42;
        WHP float half_ = w * 0.62 * sqrt(max(1.0 - u * u * u, 0.0)) * (0.92 - 0.30 * u);
        WHP float d = q.x - x;
        float a = ink(abs(d) - half_);
        vec3 b = c * (0.66 + 0.42 * u) * (d > 0.0 ? 1.13 : 0.90);
        o = over(o, b, a);
        o = over(o, mix(b, vec3(1.0), 0.45), a * ink(abs(d) - 0.12) * 0.5 * u);
      }
    }
  }
  for (int k = 0; k < 4; k++) {
    WHP float i = float(k);
    WHP float life = fract(t * (0.055 + 0.02 * i) + h1(i + 2.0));
    WHP vec2 c = vec2(120.0 * life - 8.0, h * (0.55 + 0.34 * h1(i + 6.0)) + sin(t * 1.2 + i * 2.0) * 4.0);
    o = leaf(o, q - c, t * (0.7 + 0.2 * i) + i * 2.0, 3.3 + h1(i) * 1.4, mix(c1, c2, h1(i + 9.0)));
  }
  return o;
}
]]

-- boulders heaped up, rounded and lit from above, seams through them; smaller ones hang over them, turning slowly
SCENES.rock = [[
vec4 stone(vec4 o, WHP vec2 p, WHP float r, WHP float seed, vec3 c) {
  WHP float a = atan(p.y, p.x);
  // (a rounded boulder with a few flats knocked off it)
  WHP float rr = r * (0.93 + 0.07 * sin(a * 3.0 + seed * 6.0) + 0.045 * sin(a * 5.0 + seed * 17.0));
  WHP float d = length(p) - rr;
  float in_ = ink(d);
  if (in_ <= 0.0) return o;
  WHP vec2 n = p / rr;
  float l = clamp(0.62 + n.y * 0.42 + n.x * 0.20, 0.0, 1.0);
  // (four flat tones, their edges bent by the stone's own grain)
  l = floor((l + (noise(p * 0.32 + seed * 40.0) - 0.5) * 0.34) * 4.0 + 0.5) * 0.25;
  vec3 f = mix(c * 0.52, mix(c, vec3(1.0), 0.42), clamp(l, 0.0, 1.0));
  WHP float crack = abs(noise(p * 0.21 + seed * 71.0) - 0.5);
  f = mix(f, c * 0.40, smoothstep(0.030, 0.012, crack) * 0.55);
  f = mix(f, c * 0.32, ink(-d - 0.85) * 0.75);
  return over(o, f, in_);
}
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  for (int k = 0; k < 3; k++) {
    WHP float i = float(k);
    WHP float w = 25.0 - 4.5 * i;
    vec3 c = mix(mix(c2, vec3(1.0), 0.16), c1, i * 0.5);
    for (int j = -1; j <= 1; j++) {
      WHP float id = floor(q.x / w) + float(j);
      WHP float s = h1(id + i * 23.0 + 1.0);
      WHP float x = (id + 0.5 + (s - 0.5) * 0.3) * w;
      WHP float env = smoothstep(138.0, 0.0, x);
      WHP float r = w * (0.56 + 0.20 * s);
      WHP float y = h * (0.62 - 0.27 * i) * env - r * (0.42 + 0.9 * (1.0 - env));
      o = stone(o, q - vec2(x, y), r, s, c);
    }
  }
  for (int k = 0; k < 4; k++) {
    WHP float i = float(k);
    WHP float s = h1(i + 41.0);
    WHP vec2 c = vec2(14.0 + 9.0 * i + 3.0 * s, h * (0.80 + 0.10 * s) + sin(t * (0.7 + 0.2 * s) + i * 2.0) * 1.8);
    WHP float a = t * (0.25 + 0.2 * s) * (s > 0.5 ? 1.0 : -1.0);
    WHP vec2 p = q - c;
    p = vec2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a));
    o = stone(o, p, 1.8 + 2.0 * s, s, mix(c1, c2, s));
  }
  for (int k = 0; k < 6; k++) {
    WHP float i = float(k);
    WHP float life = fract(t * 0.09 + h1(i + 60.0));
    WHP vec2 c = vec2(105.0 * h1(i + 61.0) + life * 14.0, h * (0.35 + 0.5 * h1(i + 62.0)) + life * 3.0);
    o = over(o, mix(c1, vec3(1.0), 0.6), ink(length(q - c) - 0.35 - 0.5 * h1(i)) * sin(life * 3.14) * 0.6);
  }
  return o;
}
]]

-- lightning: bolts that strike, hold and go, their branches, a glow round them, sparks let off
SCENES.bolt = [[
WHP float arc(WHP float y, WHP float seed, WHP float w) {
  return (noise(vec2(y * 0.16, seed)) - 0.5) * w + (noise(vec2(y * 0.55, seed + 9.0)) - 0.5) * w * 0.34;
}
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(130.0, 0.0, q.x);
  WHP float n = fbm(vec2(q.x * 0.035 + t * 0.10, q.y * 0.07 - t * 0.04));
  o = over(o, mix(c1, c2, n), smoothstep(0.20, 0.70, n + env * 0.30) * 0.85 * env);
  for (int k = 0; k < 4; k++) {
    WHP float i = float(k);
    WHP float beat = t * (0.85 + 0.13 * i) + i * 0.37;
    WHP float strike = floor(beat); WHP float f = fract(beat);
    WHP float seed = strike * 3.7 + i * 11.0;
    WHP float x = 12.0 + 26.0 * i + (h1(seed) - 0.5) * 16.0;
    // (it jumps twice while it lasts)
    WHP float d = abs(q.x - x - arc(q.y, seed + floor(f * 7.0) * 0.31, 20.0));
    WHP float on = smoothstep(0.0, 0.04, f) * smoothstep(0.62, 0.30, f) * (0.72 + 0.28 * sin(f * 60.0));
    o = over(o, c2, clamp(exp(-d * 0.42) * on * 0.85, 0.0, 1.0));
    o = over(o, mix(c2, vec3(1.0), 0.85), ink(d - 0.75) * on);
    WHP float by = h * (0.35 + 0.35 * h1(seed + 2.0));
    WHP float dir = h1(seed + 3.0) > 0.5 ? 1.0 : -1.0;
    WHP float u = by - q.y;
    WHP float bd = abs(q.x - x - arc(by, seed + floor(f * 7.0) * 0.31, 20.0) - dir * u * 0.75 - arc(q.y, seed + 5.0, 9.0) + arc(by, seed + 5.0, 9.0));
    if (u > 0.0 && u < h * 0.36) o = over(o, mix(c2, vec3(1.0), 0.7), (ink(bd - 0.4) + 0.4 * exp(-bd * 0.7)) * on * (1.0 - u / (h * 0.36)));
  }
  for (int k = 0; k < 8; k++) {
    WHP float i = float(k);
    WHP float life = fract(t * (0.5 + 0.3 * h1(i)) + h1(i + 3.0));
    WHP vec2 c = vec2(100.0 * h1(i + 5.0), h * (0.15 + 0.7 * h1(i + 6.0)) + life * 5.0);
    WHP vec2 p = abs(q - c);
    WHP float s = 2.4 * (1.0 - life);
    o = over(o, mix(c2, vec3(1.0), 0.6), ink(p.x + p.y * 0.35 - s * 0.35) * step(p.y, s) + ink(p.y + p.x * 0.35 - s * 0.35) * step(p.x, s));
  }
  return o;
}
]]

-- rings going out from an eye, bent as they go; motes circling it
SCENES.ripple = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP vec2 p = q - vec2(27.0, h * 0.5);
  WHP float a = atan(p.y, p.x);
  WHP float r = length(p) + sin(a * 3.0 + t * 0.7) * 1.7 + sin(a * 5.0 - t * 0.9) * 0.9;
  WHP float w = r * 0.42 - t * 1.5;
  float band = 0.5 + 0.5 * sin(w);
  vec3 c = mix(c1, c2, 0.5 + 0.5 * sin(a * 1.0 + t * 0.4 + r * 0.05));
  float fall = smoothstep(105.0, 8.0, r);
  o = over(o, c, fall * 0.34);
  o = over(o, c, smoothstep(0.42, 0.72, band) * fall * 0.85);
  o = over(o, mix(c, vec3(1.0), 0.75), smoothstep(0.93, 0.99, band) * fall);
  for (int k = 0; k < 9; k++) {
    WHP float i = float(k);
    WHP float b = t * (0.35 + 0.25 * h1(i)) + i * 0.7;
    WHP float d = length(p - vec2(cos(b) * (16.0 + 9.0 * i), sin(b) * (8.0 + 2.0 * i)));
    o = over(o, mix(c2, vec3(1.0), 0.6), ink(d - 0.7 - 0.7 * h1(i + 2.0)) + 0.35 * exp(-d * 0.6));
  }
  return o;
}
]]

-- mist coiling along the foot, thicker to the right, pale lights adrift in it
SCENES.mist = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(145.0, 0.0, q.x);
  WHP vec2 p = vec2(q.x * 0.034, q.y * 0.060);
  WHP float w = fbm(p + vec2(t * 0.10, -t * 0.06));
  WHP float n = fbm(p * 1.3 + vec2(w * 2.2 - t * 0.07, w * 1.7 + t * 0.05));
  float y = clamp(q.y / h, 0.0, 1.0);
  float k = n + env * 0.42 - y * 0.34;
  o = over(o, c1 * 0.80, smoothstep(0.34, 0.60, k));
  o = over(o, mix(c1, c2, 0.55), smoothstep(0.58, 0.76, k) * 0.9);
  o = over(o, mix(c2, vec3(1.0), 0.35), smoothstep(0.78, 0.94, k) * 0.85);
  for (int j = 0; j < 6; j++) {
    WHP float i = float(j);
    WHP vec2 c = vec2(12.0 + 17.0 * i + sin(t * 0.5 + i * 2.0) * 6.0, h * (0.32 + 0.45 * h1(i + 3.0)) + sin(t * 0.8 + i) * 3.0);
    WHP float d = length(q - c);
    float g = 0.55 + 0.45 * sin(t * 1.6 + i * 1.7);
    o = over(o, mix(c2, vec3(1.0), 0.7), (ink(d - 0.9) + 0.45 * exp(-d * 0.42)) * g);
  }
  return o;
}
]]

-- drifts of snow, soft and rounded, under six-armed flakes turning as they fall
SCENES.snow = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(145.0, 0.0, q.x);
  o = over(o, mix(c1, c2, q.y / h), env * 0.55);
  for (int k = 0; k < 8; k++) {
    WHP float i = float(k);
    WHP float life = fract(t * (0.055 + 0.04 * h1(i)) + h1(i + 1.0));
    WHP vec2 p = q - vec2(104.0 * h1(i + 2.0) + sin(t * 0.7 + i) * 4.0, h * (1.12 - 1.25 * life));
    WHP float r = 2.0 + 2.6 * h1(i + 3.0);
    WHP float a = t * 0.4 * (h1(i + 4.0) - 0.5) * 2.0;
    WHP float an = atan(p.y, p.x) + a; WHP float l = length(p);
    an = abs(mod(an, 1.0472) - 0.5236);
    WHP vec2 u = vec2(cos(an), sin(an)) * l;
    WHP float d = max(u.y - 0.28, u.x - r);
    WHP float b = abs(u.x - r * 0.62 - u.y * 0.9) * 0.74 - 0.24;
    d = min(d, max(b, u.y - r * 0.34));
    o = over(o, vec3(1.0), ink(d) * 0.95 + 0.15 * exp(-l * 0.5));
  }
  for (int k = 0; k < 3; k++) {
    WHP float i = float(k);
    WHP float lv = h * (0.46 - 0.13 * i) * env + sin(q.x * (0.055 + 0.018 * i) + i * 2.2) * 2.4 - 1.5;
    WHP float d = lv - q.y;
    vec3 c = mix(mix(c1, vec3(1.0), 0.34), vec3(0.97, 0.99, 1.0), i * 0.5);
    c = mix(c, c1, clamp(d / h, 0.0, 1.0) * 0.55);
    o = over(o, c, ink(-d));
    o = over(o, vec3(1.0), ink(-d) * (1.0 - smoothstep(0.4, 1.4, d)));
  }
  return o;
}
]]

-- the open sky: clouds rolling along the foot, long gusts of wind over them that curl at their end
SCENES.wind = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(145.0, 0.0, q.x);
  o = over(o, mix(c2, c1, q.y / h), env * 0.90);
  for (int k = 0; k < 4; k++) {
    WHP float i = float(k);
    WHP float life = fract(t * (0.16 + 0.05 * h1(i)) + i * 0.27);
    WHP float head = 160.0 - life * 210.0;
    WHP float y0 = h * (0.42 + 0.15 * i);
    WHP float y = y0 + sin(q.x * 0.060 + i * 2.0 + t * 0.5) * 3.2;
    WHP float u = q.x - head;
    float a = smoothstep(0.0, 6.0, u) * smoothstep(78.0, 30.0, u);
    o = over(o, mix(c2, vec3(1.0), 0.75), ink(abs(q.y - y) - 0.95 * smoothstep(80.0, 0.0, u)) * a);
  }
  for (int k = 0; k < 3; k++) {
    WHP float i = float(k);
    WHP float w = 17.0 - 2.0 * i;
    WHP float x = q.x + t * (1.6 + 1.3 * i);
    float a = 0.0; WHP float s = -9.0;
    for (int j = -1; j <= 1; j++) {
      WHP float id = floor(x / w) + float(j);
      WHP float r = w * (0.52 + 0.24 * h1(id + i * 19.0));
      WHP vec2 p = vec2(x - (id + 0.5) * w, q.y - h * (0.30 - 0.15 * i) * env + r * 0.55 + (1.0 - env) * 8.0);
      WHP float d = length(p) - r;
      a = max(a, ink(d)); s = max(s, -d + p.y * 0.35);
    }
    vec3 c = mix(mix(c1, vec3(1.0), 0.42), vec3(1.0), i * 0.5);
    o = over(o, mix(c * vec3(0.86, 0.91, 0.98), vec3(1.0), clamp(s / 9.0, 0.0, 1.0)), a);
  }
  return o;
}
]]

-- broad brush strokes thrown across, their bristles showing, a light running along them
SCENES.brush = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float x = q.x - (q.y - h * 0.5) * 0.62;
  for (int k = 0; k < 5; k++) {
    WHP float i = float(k);
    WHP float c0 = 9.0 + 22.0 * i;
    WHP float w = 8.6 - 0.9 * i;
    WHP float d = abs(x - c0 - sin(q.y * 0.09 + i * 2.0) * 1.2) - w;
    WHP float grain = noise(vec2(x * 1.15 + i * 7.0, q.y * 0.055 + i * 3.0 + t * 0.12));
    float a = ink(d + grain * 2.6) * smoothstep(0.16, 0.36, grain + 0.16 - 0.028 * i);
    vec3 c = mod(i, 2.0) < 1.0 ? c1 : c2;
    c = mix(c, c * 0.62, smoothstep(0.55, 0.85, noise(vec2(x * 0.9 + 4.0, i))) * 0.7);
    WHP float gl = q.y + q.x * 0.25 - mod(t * 26.0 + i * 13.0, 130.0) + 26.0;
    c = mix(c, vec3(1.0), exp(-gl * gl * 0.012) * 0.48);
    o = over(o, c, a);
  }
  for (int k = 0; k < 6; k++) {
    WHP float i = float(k);
    WHP vec2 c = vec2(8.0 + 100.0 * h1(i + 2.0), h * h1(i + 3.0));
    o = over(o, c2, ink(length(q - c) - 0.5 - 1.1 * h1(i)) * 0.8);
  }
  return o;
}
]]

-- something thick and slow: a level that swells, blisters that rise through it and burst
SCENES.ooze = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(145.0, 4.0, q.x);
  for (int k = 0; k < 2; k++) {
    WHP float i = float(k);
    WHP float lv = h * (0.66 - 0.24 * i) * env + sin(q.x * 0.07 + t * 0.5 + i * 2.0) * 2.6 + sin(q.x * 0.13 - t * 0.35) * 1.1 - 1.5;
    WHP float d = lv - q.y;
    // (blisters lift the skin of it)
    WHP float m = 0.0;
    for (int j = 0; j < 5; j++) {
      WHP float n = float(j) + i * 9.0;
      WHP float life = fract(t * (0.13 + 0.07 * h1(n)) + h1(n + 1.0));
      WHP vec2 c = vec2(8.0 + 84.0 * h1(n + 2.0), lv - 3.0 + 6.0 * life);
      WHP float r = 2.0 + 3.6 * h1(n + 3.0) * smoothstep(0.0, 0.5, life);
      m = max(m, (r - length(q - c)) * smoothstep(1.0, 0.94, life));
    }
    WHP float e = max(d, m);
    vec3 c = mix(mix(c2, c1, 0.35), c1, i);
    c = mix(c, c * 0.55, clamp(d / h, 0.0, 1.0));
    float a = ink(-e);
    o = over(o, c, a);
    o = over(o, mix(c2, vec3(1.0), 0.55), a * (1.0 - smoothstep(0.4, 1.3, e)));
    o = over(o, vec3(1.0), smoothstep(1.4, 2.6, m) * smoothstep(3.6, 2.6, m) * 0.35);
  }
  for (int k = 0; k < 6; k++) {
    WHP float i = float(k);
    WHP float life = fract(t * (0.08 + 0.05 * h1(i)) + h1(i + 30.0));
    WHP vec2 c = vec2(8.0 + 90.0 * h1(i + 31.0) + sin(t + i) * 2.0, h * (0.3 + 0.75 * life));
    WHP float r = 1.0 + 1.6 * h1(i + 32.0);
    WHP float d = length(q - c);
    o = over(o, c2, (ink(d - r) * 0.45 + ink(abs(d - r) - 0.25)) * (1.0 - life));
    o = over(o, vec3(1.0), ink(length(q - c - vec2(r * 0.35, r * 0.4)) - r * 0.18) * (1.0 - life));
  }
  return o;
}
]]

-- overlapping scales, each lit along its rim, a gleam travelling over them
SCENES.scales = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(135.0, 10.0, q.x);
  WHP vec2 s = vec2(13.0, 6.6);
  WHP float row = floor(q.y / s.y);
  o = over(o, c1 * 0.42, 1.0);
  // (each hangs from its row's top, over the row below)
  for (int k = 0; k <= 1; k++) {
    WHP float r = row + float(k);
    WHP float x = q.x / s.x + mod(r, 2.0) * 0.5;
    WHP float id = floor(x);
    WHP vec2 p = vec2((fract(x) - 0.5) * s.x, q.y - (r + 1.0) * s.y);
    WHP float d = length(p * vec2(1.0, 0.86)) - s.x * 0.60;
    WHP float gx = id * s.x + r * 9.0 - mod(t * 30.0, 210.0) + 40.0;
    float g = exp(-gx * gx * 0.0016);
    vec3 c = mix(c1, c2, h1(id + r * 17.0) * 0.6);
    c *= 0.66 + 0.46 * clamp(-p.y / s.x * 1.5, 0.0, 1.0) - 0.10 * p.x / s.x;
    c = mix(c, vec3(1.0), g * 0.40);
    o = over(o, c1 * 0.30, ink(d - 0.8) * 0.8);
    o = over(o, c, ink(d));
    o = over(o, mix(c, vec3(1.0), 0.50), ink(abs(d + 1.1) - 0.35) * (0.45 + 0.5 * g));
  }
  o.a *= env;
  return o;
}
]]

-- light fanning out of the corner, turning slowly, and gold dust that glints
SCENES.rays = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP vec2 p = q - vec2(24.0, h * 0.52);
  WHP float a = atan(p.y, p.x); WHP float r = length(p);
  float fall = smoothstep(125.0, 4.0, r);
  float ray = smoothstep(0.25, 0.62, 0.5 + 0.5 * sin(a * 9.0 + t * 0.35));
  float ray2 = smoothstep(0.45, 0.80, 0.5 + 0.5 * sin(a * 14.0 - t * 0.22));
  o = over(o, c1, fall * 0.55);
  o = over(o, mix(c1, c2, 0.55), ray * fall * 0.75);
  o = over(o, c2, ray2 * fall * 0.45);
  o = over(o, mix(c2, vec3(1.0), 0.6), exp(-r * 0.085) * 0.8);
  for (int k = 0; k < 13; k++) {
    WHP float i = float(k);
    WHP vec2 c = vec2(4.0 + 112.0 * h1(i + 2.0), mod(h * h1(i + 3.0) + t * (0.8 + 1.4 * h1(i)), h));
    WHP vec2 d = abs(q - c);
    float g = pow(0.5 + 0.5 * sin(t * (1.4 + h1(i + 5.0)) + i * 2.3), 3.0);
    WHP float s = (1.6 + 2.6 * h1(i + 4.0)) * (0.35 + 0.65 * g);
    // (four soft points: a curve in, not a spike)
    WHP float k2 = sqrt(d.x / s) + sqrt(d.y / s) - 1.0;
    o = over(o, mix(c2, vec3(1.0), 0.72), clamp(0.5 - k2 * s * 0.9, 0.0, 1.0) * (0.35 + 0.65 * g) + 0.2 * g * exp(-length(q - c) * 0.6));
  }
  return o;
}
]]

-- a drawing board: fine lines, tracks with their pads, lights running along them
SCENES.circuit = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(130.0, 10.0, q.x);
  WHP vec2 g = abs(fract(q / 6.0) - 0.5) * 6.0;
  o = over(o, c1, (ink(3.0 - g.x - 0.16) + ink(3.0 - g.y - 0.16)) * 0.30 * env);
  for (int k = 0; k < 5; k++) {
    WHP float i = float(k);
    WHP float y0 = h * (0.14 + 0.18 * i); WHP float xb = 26.0 + 50.0 * h1(i + 2.0); WHP float s = h1(i + 5.0) > 0.5 ? 1.0 : -1.0;
    WHP float st = clamp(q.x - xb, 0.0, 6.0);
    WHP float d = abs(q.y - y0 - s * st) * (st > 0.0 && st < 6.0 ? 0.707 : 1.0) - 0.55;
    WHP float end = xb + 18.0 + 26.0 * h1(i + 7.0);
    d = max(d, q.x - end);
    o = over(o, c1, ink(d) * 0.95);
    WHP float e = length(q - vec2(end, y0 + s * 6.0));
    o = over(o, c1, ink(abs(e - 1.9) - 0.55));
    WHP float run = mod(t * 24.0 + i * 31.0, 150.0);
    o = over(o, c2, ink(d - 0.35) * exp(-abs(end - q.x - run) * 0.22));
  }
  return o;
}
]]

-- diamonds crossed by a fine double line, as on a good jumper
SCENES.argyle = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(120.0, 10.0, q.x);
  WHP vec2 s = vec2(17.0, 21.0);
  WHP vec2 p = vec2(q.x, q.y - h * 0.5) / s;
  WHP vec2 f = abs(fract(p) - 0.5);
  WHP vec2 id = floor(p);
  WHP float d = (f.x + f.y - 0.5) * 12.0;
  vec3 c = mod(id.x + id.y, 2.0) < 1.0 ? c1 : c2;
  o = over(o, c, ink(d + 0.4) * 0.85);
  o = over(o, mix(c, vec3(1.0), 0.35), ink(d + 0.4) * step(fract(p.y), 0.5) * 0.35);
  WHP vec2 g = abs(fract(p + 0.5) - 0.5);
  o = over(o, mix(c1, vec3(1.0), 0.65), ink(abs((g.x + g.y - 0.5) * 12.0) - 0.22));
  o.a *= env;
  return o;
}
]]

-- a page of an exercise book: ruled lines, a margin, and a doodled star or two
SCENES.notebook = [[
vec4 scene(WHP vec2 q, WHP float h, WHP float t) {
  vec4 o = vec4(0.0);
  WHP float env = smoothstep(125.0, 30.0, q.x);
  o = over(o, mix(c1, vec3(1.0), 0.72), 0.75 * env);
  WHP float y = abs(fract(q.y / 7.0) - 0.5) * 7.0;
  o = over(o, c1, ink(y - 0.30) * 0.75 * env);
  o = over(o, c2, ink(abs(q.x - 20.0) - 0.40) * 0.9);
  for (int k = 0; k < 4; k++) {
    WHP float i = float(k);
    WHP vec2 p = q - vec2(40.0 + 19.0 * i, h * (0.30 + 0.42 * h1(i + 3.0)));
    WHP float a = atan(p.y, p.x) + i; WHP float r = 3.4 + 1.6 * h1(i);
    WHP float d = length(p) - r * (0.78 + 0.22 * cos(a * 5.0));
    o = over(o, mod(i, 2.0) < 1.0 ? c2 : c1, ink(abs(d) - 0.45) * 0.9);
  }
  return o;
}
]]

return {
  SCENES = SCENES,
  box = function(scene)
    local s = scene and SCENES[scene]
    return s and HEAD .. "#define SCENE 1\n" .. s .. BOX or HEAD .. BOX
  end,
}
