-- WoobOS's look for a mod of its own: the bevelled box on its lip with a live scene in it, the slanted
-- name plate, the glass keys with their white ring, the leaning lettering, in WoobOS's five themes
-- (Light, Dark, OLED, Retro, Retro Dark). Works with or without WoobOS; with it, the player's theme
-- there is the theme here. Nothing in this folder knows what it is drawing for, so another mod can
-- take src/look/ and its fonts as they are.
--
--   K = make({ read = fn(rel) -> bytes, load = fn(rel) -> module, log = fn(fmt, ...), theme = fn() -> name | nil })
--   K.frame(sc, ox, oy, now)         a frame starts: units to window pixels
--   K.box(x, y, w, h, rad, edge, opt) opt { bw, skew, scene, c1, c2, strong, reach, top, foot }
--   K.plate(name, x, y, edge, maxW, a) -> its width     the slanted name plate and its two slashes
--   K.plateBox(x, y, w, edge, a)     the plate and slashes alone (its words are the caller's)
--   K.key(x, y, w, h, c, opt)        opt { ring, press 0..1, ball, a, rad } -> how far its words go down
--   K.word(s, x, cy, size, shade, align, box, max, big, a)   the display lettering (shade nil: plain ink)
--   K.text(s, x, y, size, c, align, w, a) ; K.width ; K.wrap(s, size, w) -> lines ; K.bold
--   K.arrow(cx, cy, s, dir, shade, a, upright)   dir -1 left (upright: up), 1 right (down)
--   K.cap(letter, cx, cy, r, a)      a controller button's round cap
--   K.ticks(x, y, n, at, c, a, w)    slanted progress ticks, right-aligned on x
--   K.clip(x, y, w, h) / K.clip()    units ; K.sweep = window x of the crossing light, or nil
--   K.ink / K.soft                   the theme's words and quieter words
-- Units: about a Game Boy Advance pixel. Colours { r, g, b } 0..255.

local floor, max, min, sin, pi, abs = math.floor, math.max, math.min, math.sin, math.pi, math.abs
local WHITE, DARK = { 255, 255, 255 }, { 34, 38, 52 }
local LIP = 2.4
local HELD = 11.3
local PAPER = {
  light = { { 255, 255, 255 }, { 226, 233, 245 } }, dark = { { 52, 55, 68 }, { 30, 32, 42 } },
  oled = { { 22, 23, 30 }, { 4, 4, 7 } }, retro = { { 255, 253, 244 }, { 236, 232, 214 } },
  retroDark = { { 48, 56, 98 }, { 30, 36, 66 } },
}
local PLAIN = "assets/fonts/plainpixel/PlainPixel-Regular.ttf" -- (the engine's: kana and the rest)

return function(deps)
  local G = love.graphics
  local K = { WHITE = WHITE, DARK = DARK, LIP = LIP, sc = 1, ox = 0, oy = 0, theme = "light", ink = DARK, soft = DARK }
  local log = deps.log or function() end
  local clock = 0

  function K.X(u) return K.ox + u * K.sc end
  function K.Y(u) return K.oy + u * K.sc end
  function K.retro() return K.theme == "retro" or K.theme == "retroDark" end
  function K.isDark() return K.theme == "dark" or K.theme == "oled" or K.theme == "retroDark" end
  local function col(c, a) G.setColor(c[1] / 255, c[2] / 255, c[3] / 255, a or 1) end
  K.col = col

  -- ------------------------------------------------------------- clipping (window pixels, kept: a
  -- word painted into its canvas puts the scissor away and asks for it back)

  local sx, sy, sw, sh
  function K.rescissor() if sx then G.setScissor(sx, sy, sw, sh) else G.setScissor() end end
  function K.clip(x, y, w, h)
    if x then
      -- (a scissor is in the window's pixels: whatever the caller has moved the drawing by)
      local x0, y0 = G.transformPoint(K.X(x), K.Y(y))
      local x1, y1 = G.transformPoint(K.X(x + w), K.Y(y + h))
      sx, sy = floor(x0), floor(y0)
      sw, sh = max(0, math.ceil(x1 - x0)), max(0, math.ceil(y1 - y0))
    else
      sx = nil
    end
    K.rescissor()
  end

  -- ------------------------------------------------------------- the reading type

  local FILES = { false, false }
  local function files()
    if K.retro() then return "assets/fonts/pixelify/PixelifySans-Regular.ttf", "assets/fonts/pixelify/PixelifySans-SemiBold.ttf" end
    return "assets/fonts/rubik/Rubik-Regular.ttf", "assets/fonts/rubik/Rubik-SemiBold.ttf"
  end
  local data, fonts = {}, {}
  local function bytes(rel)
    if data[rel] == nil then
      local ok, d = pcall(function() return love.filesystem.newFileData(deps.read(rel), rel:match("[^/]+$")) end)
      data[rel] = ok and d or false
      if not data[rel] then log("the look: %s can't be read", rel) end
    end
    return data[rel]
  end
  K.fontData = bytes
  local function fallback(f, px)
    local ok, more = pcall(G.newFont, PLAIN, px, "normal", 1)
    if ok and more then pcall(f.setFallbacks, f, more) end
  end
  local Wd
  local function dpi() return Wd and Wd.dpi() or 1 end
  local function font(size, heavy)
    local px = max(6, floor(size * K.sc * dpi() + 0.5))
    FILES[1], FILES[2] = files()
    local rel = FILES[heavy and 2 or 1]
    local of = fonts[rel]
    if not of then of = {} fonts[rel] = of end
    local f = of[px]
    if not f then
      local d = bytes(rel)
      f = d and G.newFont(d, px, "normal", 1) or G.newFont(px, "normal", 1)
      fallback(f, px)
      of[px] = f
    end
    return f
  end
  local function widthOf(s, size, heavy) return font(size, heavy):getWidth(s) / (K.sc * dpi()) end
  function K.width(s, size) return widthOf(s, size, false) end
  local function write(s, x, y, size, c, align, w, a, heavy)
    local f, d = font(size, heavy), dpi()
    if align then
      local tw = f:getWidth(s) / (K.sc * d)
      x = align == "center" and x + (w - tw) / 2 or x + w - tw
    end
    G.setFont(f)
    col(c, a)
    G.print(s, floor(K.X(x) * d + 0.5) / d, floor(K.Y(y) * d + 0.5) / d, 0, 1 / d, 1 / d)
  end
  function K.text(s, x, y, size, c, align, w, a) write(s, x, y, size, c, align, w, a, false) end
  function K.bold(s, x, y, size, c, align, w, a) write(s, x, y, size, c, align, w, a, true) end
  local wraps, nWraps = {}, 0
  function K.wrap(s, size, w)
    local f = font(size, false)
    local key = s .. "\0" .. floor(w * 10)
    local of = wraps[f]
    if not of then of = {} wraps[f] = of end
    local lines = of[key]
    if not lines then
      if nWraps > 200 then wraps, nWraps, of = {}, 0, {} wraps[f] = of end
      local _, l = f:getWrap(s, w * K.sc * dpi())
      -- (a lone last word takes the one before it down)
      local n = #l
      if n > 1 and not l[n]:find("%S%s+%S") then
        local head, last = l[n - 1]:match("^(.*%S)%s+(%S+)%s*$")
        if head and f:getWidth(last .. " " .. l[n]) <= w * K.sc * dpi() then l[n - 1], l[n] = head, last .. " " .. l[n] end
      end
      lines, nWraps = l, nWraps + 1
      of[key] = lines
    end
    return lines
  end

  Wd = deps.load("src/look/words.lua")(K, { shaders = deps.load("src/look/key_shaders.lua"), log = log,
    font = bytes, fallback = fallback })
  K.words = Wd
  function K.word(s, x, cy, size, shade, align, box, w, big, a)
    Wd.draw(s, x, cy, size, shade, align, box, w, big, a, K.ink)
  end

  -- ------------------------------------------------------------- the shaders

  local keySh, boxSh = deps.load("src/look/key_shaders.lua"), deps.load("src/look/box_shaders.lua")
  local made = {}
  local function shader(name, source)
    local s = made[name]
    if s == nil then
      local ok, got = pcall(function() return G.newShader(source()) end)
      s = ok and got or false
      if not s then log("the look: the %s shader (%s); drawn plain", name, tostring(got)) end
      made[name] = s
    end
    return s
  end
  local function boxShader(scene)
    scene = boxSh.SCENES[scene] and scene or nil
    return shader("box:" .. (scene or ""), function() return boxSh.box(scene) end)
  end
  --- a scene made ahead of the page that shows it (the first use of one takes a moment)
  function K.warm(scene) boxShader(scene) end
  local function send(s, name, v) if s:hasUniform(name) then s:send(name, v) end end

  local RECT, A, B, C, D, E = { 0, 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 }
  local function tone(to, c) to[1], to[2], to[3] = c[1] / 255, c[2] / 255, c[3] / 255 return to end
  local function rrect(x, y, w, h, r) G.rectangle("fill", K.X(x), K.Y(y), w * K.sc, h * K.sc, r * K.sc, r * K.sc, 24) end

  -- ------------------------------------------------------------- the box

  local NONE = {}
  function K.box(x, y, w, h, rad, edge, a, o)
    o = o or NONE
    local paper = PAPER[K.theme] or PAPER.light
    local top, foot, bw = o.top or paper[1], o.foot or paper[2], o.bw or 2.4
    local sc, retro = K.sc, K.retro()
    local s = boxShader(o.scene) or boxShader(nil)
    if not s then
      col(edge, a) rrect(x, y, w, h + LIP, rad)
      col(top, a) rrect(x + bw, y + bw, w - bw * 2, h - bw * 2, max(0, rad - bw))
      return
    end
    local px = Wd.texel()
    local X, Y, W, H = K.X(x), K.Y(y), w * sc, h * sc
    if retro then X, Y, W, H = floor(X / px) * px, floor(Y / px) * px, floor(W / px) * px, floor(H / px) * px end
    RECT[1], RECT[2], RECT[3], RECT[4] = X, Y, W, H
    s:send("rect", RECT)
    s:send("rad", retro and min(3 * px, H / 2) or min(rad * sc, H / 2))
    s:send("lip", retro and 4 * px or LIP * sc)
    s:send("unit", sc)
    s:send("res", Wd.dpi())
    s:send("px", retro and px or 0)
    s:send("skew", o.skew or 0)
    s:send("bw", retro and (bw > 0 and 2 * px or 0) or bw * sc)
    s:send("top", tone(A, top))
    s:send("foot", tone(B, foot))
    s:send("edge", tone(C, edge))
    s:send("alpha", a or 1)
    s:send("sweep", K.sweep or -1e6)
    if o.scene then
      send(s, "c1", tone(D, o.c1 or edge))
      send(s, "c2", tone(E, o.c2 or edge))
      send(s, "t", (retro and floor(clock * 10) / 10 or clock) % 3600 + HELD)
      send(s, "strong", o.strong or 0.6)
      send(s, "reach", o.reach or min(w * 0.56, 122))
    end
    G.setShader(s)
    G.setColor(1, 1, 1, 1)
    local out = abs(o.skew or 0) * H / 2 + 2 * sc
    G.rectangle("fill", X - out, Y - 2 * sc, W + out * 2, H + (LIP + 4) * sc)
    G.setShader()
  end

  local PLATE = { bw = 0 }
  K.PLATE_H = 13
  function K.plateBox(x, y, w, edge, a)
    local h, retro = K.PLATE_H, K.retro()
    local lean = retro and 0 or 0.34
    if not retro then
      for i = 1, 2 do
        col(edge, a * (i == 1 and 0.75 or 0.4))
        local x0, y0, y1 = x + w + 0.6 + (i - 1) * 5.2, y + 1.2, y + 0.2 + h
        G.polygon("fill", K.X(x0 + h * lean), K.Y(y0), K.X(x0 + 3 + h * lean), K.Y(y0), K.X(x0 + 3), K.Y(y1), K.X(x0), K.Y(y1))
      end
    end
    PLATE.top, PLATE.foot, PLATE.skew = edge, edge, lean
    K.box(x, y, w, h, 3, edge, a, PLATE)
  end
  function K.plate(name, x, y, edge, maxW, a)
    local size = 7.6
    local w = min(Wd.width(name, size), maxW - 34) + 28
    K.plateBox(x, y, w, edge, a)
    Wd.draw(name, x + 12, y + K.PLATE_H / 2, size, edge, nil, nil, maxW - 34, false, a)
    return w
  end

  -- ------------------------------------------------------------- the keys

  -- the Poke Ball set into a key's corner, white, painted once
  local balls, blank = {}, nil
  local function canvas(n, draw)
    local c, old = G.newCanvas(n, n, { dpiscale = 1 }), G.getCanvas()
    G.push("all")
    G.origin()
    G.setScissor()
    G.setShader()
    G.setCanvas(c)
    G.clear(0, 0, 0, 0)
    if draw then draw() end
    G.setCanvas(old)
    G.pop()
    K.rescissor()
    return c
  end
  local function ball(n)
    if not balls[n] then
      balls[n] = canvas(n, function()
        local r = n * 0.47
        G.setColor(1, 1, 1, 1)
        G.circle("fill", n / 2, n / 2, r)
        G.setBlendMode("replace")
        G.setColor(0, 0, 0, 0)
        G.rectangle("fill", 0, n * 0.46, n, n * 0.08)
        G.circle("fill", n / 2, n / 2, r * 0.38)
        G.setColor(1, 1, 1, 1)
        G.circle("fill", n / 2, n / 2, r * 0.22)
        G.setBlendMode("alpha")
      end)
      local f = n < 80 and "nearest" or "linear"
      balls[n]:setFilter(f, f)
    end
    return balls[n]
  end

  local ART = { 0, 0, 0, 0 }
  function K.key(x, y, w, h, c, o)
    o = o or NONE
    local sc, retro, a, press = K.sc, K.retro(), o.a or 1, o.press or 0
    local rad = min(o.rad or 7, h / 2)
    local s = shader(retro and "PIXEL" or "GLASS", function() return keySh[retro and "PIXEL" or "GLASS"] end)
    local px = Wd.texel()
    local drop = press * (retro and 5 * px / sc or LIP)
    if not s then
      col(DARK, a) rrect(x, y + LIP, w, h, rad)
      col(c, a) rrect(x, y + drop, w, h, rad)
      return drop
    end
    local X, Y, W, H = K.X(x), K.Y(y), w * sc, h * sc
    if retro then
      X, Y, W, H = floor(X / px) * px, floor(Y / px) * px, floor(W / px) * px, floor(H / px) * px
    else
      for i = 1, 3 do -- (a soft shadow under it)
        G.setColor(0, 0, 0, 0.07 * a)
        rrect(x - i * 0.5, y + LIP + 0.6 - i * 0.2, w + i, h + i * 0.8, rad + i * 0.5)
      end
    end
    blank = blank or canvas(2)
    local pic, as = blank, h * 1.35 * sc
    if o.ball then
      pic = ball(retro and max(8, floor(as / px)) or 256)
      if retro then as = pic:getWidth() * px end
    end
    ART[1], ART[2], ART[3], ART[4] = X + W * 0.86 - as / 2, Y + H * 0.55 - as / 2, as, as
    if retro then ART[1], ART[2] = floor(ART[1] / px) * px, floor(ART[2] / px) * px end
    RECT[1], RECT[2], RECT[3], RECT[4] = X, Y, W, H
    s:send("rect", RECT)
    s:send("tone", tone(A, c))
    s:send("press", press)
    s:send("sweep", K.sweep or -1e5)
    s:send("wide", 13 * sc)
    s:send("focus", o.ring or 0)
    s:send("alpha", a)
    s:send("art", pic)
    s:send("artBox", ART)
    s:send("artA", o.ball and (retro and 0.2 or 0.15) or 0)
    if retro then
      s:send("px", px)
      s:send("lip", 5)
    else
      s:send("rad", rad * sc)
      s:send("lip", LIP * sc)
      s:send("unit", sc)
      s:send("res", Wd.dpi())
    end
    G.setShader(s)
    G.setColor(1, 1, 1, 1)
    local out = 3 * sc
    G.rectangle("fill", X - out, Y - out, W + out * 2, H + out * 2 + LIP * sc)
    G.setShader()
    return drop
  end

  -- ------------------------------------------------------------- small parts

  -- an arrow, outlined as the lettering is: dir -1 left, 1 right; upright: -1 up, 1 down
  local tri = {}
  function K.arrow(cx, cy, s, dir, shade, a, upright)
    for i = 1, 2 do
      local k = i == 1 and s + 1.7 or s
      local tip, back, half = k * 0.62 * dir + (i == 1 and 0.5 * dir or 0), -k * 0.52 * dir, k * 0.92
      if upright then
        tri[1], tri[2] = K.X(cx), K.Y(cy + tip)
        tri[3], tri[4] = K.X(cx - half), K.Y(cy + back)
        tri[5], tri[6] = K.X(cx + half), K.Y(cy + back)
      else
        tri[1], tri[2] = K.X(cx + tip), K.Y(cy)
        tri[3], tri[4] = K.X(cx + back), K.Y(cy - half)
        tri[5], tri[6] = K.X(cx + back), K.Y(cy + half)
      end
      if i == 1 then G.setColor(shade[1] / 255 * 0.24, shade[2] / 255 * 0.24, shade[3] / 255 * 0.24, a or 1)
      else G.setColor(1, 1, 1, a or 1) end
      G.polygon("fill", tri)
    end
  end

  function K.cap(letter, cx, cy, r, a)
    G.setColor(1, 1, 1, 0.94 * (a or 1))
    if K.retro() then
      local px = Wd.texel()
      local d = floor(r * 2 * K.sc / px) * px
      G.rectangle("fill", floor(K.X(cx - r) / px) * px, floor(K.Y(cy - r) / px) * px, d, d)
    else
      G.circle("fill", K.X(cx), K.Y(cy), r * K.sc, 32)
    end
    local size = r * 1.5
    local h = font(size, true):getHeight() / (K.sc * dpi())
    K.bold(letter, cx - r, cy - h / 2, size, DARK, "center", r * 2, a)
  end

  function K.ticks(right, y, n, at, c, a, w)
    local gap, h, lean = 1.6, 2.6, K.retro() and 0 or 0.9
    for i = 1, n do
      local x = right - (n - i + 1) * (w + gap) + gap
      local k = max(0, 1 - abs(i - at)) -- (the light slides on as `at` does)
      if i <= at then col(c, a * (0.42 + 0.58 * k)) else col(K.ink, a * 0.16) end
      G.polygon("fill", K.X(x + lean), K.Y(y), K.X(x + w + lean), K.Y(y), K.X(x + w), K.Y(y + h), K.X(x), K.Y(y + h))
    end
  end

  -- ------------------------------------------------------------- the frame

  local lastSc, lastTheme, lastDpi
  function K.frame(sc, ox, oy, now)
    K.sc, K.ox, K.oy, clock = sc, ox, oy, now
    local ok, name = pcall(deps.theme or error)
    K.theme = ok and PAPER[name] and name or "light"
    K.ink = K.isDark() and WHITE or DARK
    K.soft = K.isDark() and K.SOFT_DARK or K.SOFT
    -- (a resized window: the kept words may be blank, and are the wrong size)
    local d = dpi()
    if sc ~= lastSc or K.theme ~= lastTheme or d ~= lastDpi then
      if lastSc then Wd.flush() end
      lastSc, lastTheme, lastDpi = sc, K.theme, d
      fonts, wraps, nWraps = {}, {}, 0
    end
    sx = nil
  end
  K.SOFT, K.SOFT_DARK = { 104, 114, 138 }, { 168, 176, 198 }
  K.sin, K.pi = sin, pi
  return K
end
