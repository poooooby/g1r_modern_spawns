-- (WoobOS's src/battle_shaders.lua, by the same author, unchanged: copy it again to bring it up to date.)
-- The touch battle panel's shaders (src/apps/battlepad_view.lua): a glass button, a retro one on a grid of texels, the
-- retro ground. Each button is one quad. `sweep` is one light crossing the whole panel: every button is handed the same
-- line, so it runs on from one to the next, turned where a button's edge turns away and running down the lip under it.
--
-- Places are the drawing's own units (window units, as love.graphics takes them), handed on from the vertex stage:
-- love's screen_coords are the device's pixels, two or three to a unit on a phone. OpenGL ES (Android): the pixel
-- stage is mediump unless told, too coarse for a place on a tall screen; WHP marks what needs more. Never a `precision`
-- statement (LÖVE declares effect() before our code), no uniform in both stages.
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
]]
local S = {}

-- `res`: device pixels a unit (the edges' softness)
S.GLASS = HEAD .. [[
uniform WHP vec4 rect; uniform vec3 tone; uniform WHP float rad; uniform WHP float lip; uniform float press;
uniform WHP float sweep; uniform WHP float wide; uniform WHP float unit; uniform float focus; uniform float alpha;
uniform float res;
uniform Image art; uniform WHP vec4 artBox; uniform float artA;
WHP float box(WHP vec2 p, WHP vec2 o) {
  WHP vec2 h = rect.zw * 0.5; WHP vec2 q = abs(p - rect.xy - o - h) - h + rad;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rad;
}
float band(WHP float u) {
  WHP float a = clamp(u / wide, -4.0, 4.0);
  WHP float w = clamp((u - wide * 1.75) / (wide * 0.26), -4.0, 4.0);
  return exp(-a * a * 3.0) + exp(-w * w * 3.0) * 0.7;
}
vec4 effect(vec4 c, Image t, vec2 tc, vec2 sc) {
  WHP vec2 p = vPos;
  WHP vec2 o = vec2(0.0, lip * press);
  WHP float d = box(p, o);
  WHP float dl = box(p, vec2(0.0, lip));
  WHP float u = p.x + p.y * 0.55 - sweep;
  // the lip under it: darker, the light on it lagging (it faces down)
  vec4 r = vec4(tone * 0.46 + vec3(0.18) * band(u - lip * 2.2), clamp(0.5 - dl * res, 0.0, 1.0));
  float cf = clamp(0.5 - d * res, 0.0, 1.0);
  if (cf > 0.0) {
    WHP float bw = unit * 1.9;
    WHP vec2 e = vec2(1.0, 0.0);
    vec2 n = vec2(box(p + e.xy, o) - box(p - e.xy, o), box(p + e.yx, o) - box(p - e.yx, o)) * 0.5;
    float k = 1.0 - clamp(-d / bw, 0.0, 1.0);
    float edge = k * k * (3.0 - 2.0 * k);
    float v = (p.y - rect.y - o.y) / rect.w;
    vec3 f = tone * mix(1.10, 0.86, v) + vec3(0.05) * (1.0 - v);
    // the picture set into it, in the corner
    WHP vec2 q = (p - artBox.xy - o) / artBox.zw;
    if (artA > 0.0 && q.x > 0.0 && q.y > 0.0 && q.x < 1.0 && q.y < 1.0) f += (vec3(1.0) - f) * Texel(art, q).a * artA;
    // the bevel, lit from the top left; pressed, the light goes and the top falls into shade
    float l = dot(n, vec2(-0.42, -0.91));
    f += (l > 0.0 ? vec3(0.52) * l : tone * 0.55 * l) * edge * (1.0 - press * 0.75);
    // the sweep: bent where the edge turns away, brighter on the edge facing the light
    WHP float bend = dot(n, vec2(1.0, 0.55)) * edge * bw * 2.6;
    f += vec3(0.34 + 0.45 * edge * max(l, 0.0)) * band(u + bend) * (1.0 - press * 0.5);
    f *= 1.0 - press * (0.14 + 0.22 * exp(-(p.y - rect.y - o.y) / (unit * 3.0)));
    r = vec4(mix(r.rgb, f, cf), max(r.a, cf));
  }
  if (focus > 0.0) {
    WHP float w = unit * 1.15;
    float ring = clamp(0.5 - (abs(d - w * 0.5) - w * 0.5) * res, 0.0, 1.0);
    r = vec4(mix(r.rgb, vec3(1.0), ring * focus), max(r.a, ring * focus));
  }
  return vec4(r.rgb, r.a * alpha);
}
#endif
]]

local BAYER = [[
float bayer2(vec2 a) { return mod(a.x * 2.0 + a.y * 3.0 - 2.0 * a.x * a.y, 4.0); }
float bayer(WHP vec2 q) {
  vec2 a = mod(q, 4.0);
  return (bayer2(mod(a, 2.0)) * 4.0 + bayer2(floor(a * 0.5)) + 0.5) / 16.0;
}
]]

-- everything on a grid of texels `px` wide: stepped corners, a dark outline, a light and a dark inside line, tones
-- dithered into each other, the sweep a hard, stepped glint
S.PIXEL = HEAD .. [[
uniform WHP vec4 rect; uniform vec3 tone; uniform WHP float px; uniform float lip; uniform float press;
uniform WHP float sweep; uniform WHP float wide; uniform float focus; uniform float alpha;
uniform Image art; uniform WHP vec4 artBox; uniform float artA;
]] .. BAYER .. [[
WHP float inset(WHP vec2 q, WHP vec2 s) {
  WHP vec2 e = min(q, s - 1.0 - q);
  if (e.x < 0.0 || e.y < 0.0) return -1.0;
  return min(min(e.x, e.y), e.x + e.y - 3.0);
}
vec4 effect(vec4 c, Image t, vec2 tc, vec2 sc) {
  WHP vec2 p = vPos;
  WHP vec2 s = floor(rect.zw / px + 0.5);
  WHP vec2 g = floor((p - rect.xy) / px + 0.001);
  float down = floor(lip * press + 0.5);
  WHP vec2 q = g - vec2(0.0, down);
  WHP float i = inset(q, s);
  WHP float j = inset(g - vec2(0.0, lip), s);
  if (focus > 0.0 && i < 0.0) {
    WHP float w = inset(q + 2.0, s + 4.0);
    if (w >= 0.0 && w < 2.0) return vec4(1.0, 1.0, 1.0, alpha);
  }
  if (i < 0.0) {
    if (j < 0.0) return vec4(0.0);
    if (j < 1.0) return vec4(tone * 0.13, alpha);
    return vec4(tone * (mod(g.x, 2.0) < 1.0 ? 0.40 : 0.46), alpha);
  }
  if (i < 1.0) return vec4(tone * 0.13, alpha);
  float b = bayer(q);
  // four tones down the face, dithered where they meet
  float st = floor((1.0 - q.y / s.y) * 3.0 + b);
  vec3 f = tone * (0.74 + 0.13 * st) + vec3(0.035) * st;
  WHP vec2 a = (q * px + px * 0.5 - artBox.xy + rect.xy) / artBox.zw;
  if (artA > 0.0 && a.x > 0.0 && a.y > 0.0 && a.x < 1.0 && a.y < 1.0 && Texel(art, a).a > 0.45) f = mix(f, vec3(1.0), artA);
  WHP float u = (g.x + floor(g.y * 0.5)) * px + rect.x + rect.y * 0.5 - sweep;
  float k = max(1.0 - abs(u) / wide, 0.0);
  bool thin = abs(u - wide * 1.7) < wide * 0.2;
  if ((k > 0.45 || (k > 0.0 && k * 2.0 > b) || thin) && press < 0.5) f = mix(f, vec3(1.0), 0.42);
  if (i < 2.0) {
    bool lit = q.x < 3.0 || (q.y < 4.0 && q.x < s.x - 3.0);
    if (press > 0.5) lit = !lit;
    f = lit ? mix(tone, vec3(1.0), 0.62) : tone * 0.52;
  }
  if (press > 0.5) f *= 0.84;
  return vec4(f, alpha);
}
#endif
]]

-- the ground under them: a dark strip for the party's balls, then the two colours dithered down, big diamonds drifting
S.GROUND = HEAD .. [[
uniform WHP float px; uniform WHP vec4 rect; uniform vec3 c1; uniform vec3 c2; uniform float shift; uniform float dark; uniform float headH;
]] .. BAYER .. [[
vec4 effect(vec4 c, Image tx, vec2 tc, vec2 sc) {
  WHP vec2 g = floor((vPos - rect.xy) / px + 0.001);
  WHP vec2 s = rect.zw / px;
  float v = clamp((g.y - headH) / (s.y - headH), 0.0, 1.0);
  if (g.y < headH) {
    if (g.y >= headH - 1.0) return vec4(0.05, 0.05, 0.09, 1.0);
    if (g.y >= headH - 3.0) return vec4(mix(c1, vec3(1.0), 0.15), 1.0);
    float sl = mod(g.x + g.y, 8.0) < 4.0 ? 0.0 : 0.018;
    return vec4(vec3(0.10, 0.11, 0.17) + sl, 1.0);
  }
  vec3 a = mix(c1, c2, floor(v * 5.0 + bayer(g)) / 5.0);
  WHP vec2 m = g + vec2(shift, 28.0 - shift);
  WHP vec2 d = abs(mod(m, 28.0) - 14.0);
  WHP float r = d.x + d.y;
  vec3 k = dark > 0.5 ? a * 0.26 : mix(a, vec3(1.0), 0.46);
  if (r < 9.0) k = dark > 0.5 ? a * 0.36 : mix(a, vec3(1.0), 0.58);
  if (r < 9.0 && r >= 7.0) k = dark > 0.5 ? a * 0.52 : mix(a, vec3(1.0), 0.74);
  return vec4(k, 1.0);
}
#endif
]]

-- a word's fill: white at its capitals' top to a tint of its button at the foot (texture coordinates: a word is painted
-- into a canvas of its own); `hard`: one step (the pixel faces)
S.FILL = HEAD .. [[
uniform vec3 foot; uniform WHP float y0; uniform WHP float y1; uniform float hard;
vec4 effect(vec4 c, Image t, vec2 tc, vec2 sc) {
  float v = clamp((vPos.y - y0) / (y1 - y0), 0.0, 1.0);
  v = hard > 0.5 ? step(0.56, v) : smoothstep(0.30, 1.0, v);
  return vec4(mix(vec3(1.0), foot, v), Texel(t, tc).a);
}
#endif
]]
return S
