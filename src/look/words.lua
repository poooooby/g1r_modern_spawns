-- (WoobOS's src/battle_words.lua, by the same author: kept as it is there but for the font files, so it can be
-- brought up to date by copying it again. K here is src/look/kit.lua.)
-- The touch battle panel's lettering, after the main games' battle menus: a display face leaning forward, its fill
-- shaded from white to a tint of its button, a dark outline of the button's own colour, and on a big word a light line
-- round that. Each word is painted once into a canvas and kept (by face, size, colour and word: nothing is made while
-- drawing one already painted).
--
--   Wd = Words(K, deps)   deps: font(rel) -> a font file's data (assets/fonts) ; fallback(font, px) (what the face
--                         can't draw) ; shaders (src/battle_shaders.lua) ; log(fmt, ...)
--   Wd.draw(s, x, cy, size, shade, align, box, max, big, a, ink)
--                         its capitals centred on cy, from x, or "center" / "right" in `box` units from x; no wider
--                         than `max` (smaller then); shade: the button's colour {r,g,b} (nil: plain, in `ink`)
--   Wd.width(s, size) ; Wd.fit(size, max, get, n) -> the one size every get(1..n) fits at
--   Wd.dpi() -> device pixels a unit ; Wd.texel() -> the retro grid's texel, in units of the window ; Wd.snap(v)
--   Wd.flush()            the kept words let go (a window resized: their canvases may be blank)
--
-- The faces (assets/fonts, each SIL Open Font License 1.1, credited in the README): Goldman, M PLUS 1p Black for
-- Japanese; in the Retro themes Press Start 2P, a dot to a whole number of pixels (Japanese there is
-- M PLUS 1p standing upright: WoobOS's x8y12pxDenkiChip isn't shipped here).

local floor, ceil, max, min, cos, sin, pi = math.floor, math.ceil, math.max, math.min, math.cos, math.sin, math.pi
local WHITE = { 255, 255, 255 }

-- lean: slanted so much ; k: its size against the one asked for ; cap: its capitals' height, of its size ;
-- dot: a pixel face's grid, dots to its size ; gap: a dot more between letters (the outline's room)
local FACES = {
  latin = { file = "assets/fonts/goldman/Goldman-Bold.ttf", lean = 0.18, k = 0.97, cap = 0.70 },
  kana = { file = "assets/fonts/mplus/MPLUS1p-Black-kana.ttf", lean = 0.18, k = 0.94, cap = 0.76, tall = 0.82 },
  pixel = { file = "assets/fonts/pressstart/PressStart2P-Regular.ttf", lean = 0, cap = 0.875, dot = 8 },
  pixelKana = { file = "assets/fonts/mplus/MPLUS1p-Black-kana.ttf", lean = 0, k = 0.94, cap = 0.76, tall = 0.82 },
}

-- Press Start 2P squeezes an accented capital into a capital's height: its plain capital at full height instead, the
-- accent's dots drawn over it (rows from `at` dots above the capital's top; a cedilla under it)
local MARK = {
  acute = { at = 3, "...###..", "..###..." }, grave = { at = 3, ".###....", "..###..." },
  circ = { at = 3, "..###...", ".##.##.." }, trema = { at = 3, ".##.##..", ".##.##.." },
  tilde = { at = 3, ".###.##.", "##.###.." }, ring = { at = 3, "..###...", ".##.##..", "..###..." },
  cedil = { at = -7, "...##...", "..##...." }, dot = { at = 3, "...##...", "...##..." },
  breve = { at = 3, ".##..##.", "..####.." }, caron = { at = 3, ".##.##..", "..###..." },
}
local CAPS = {}
for mark, list in pairs({ acute = "ÁA ÉE ÍI ÓO ÚU ÝY ĆC ŃN ŚS ŹZ", grave = "ÀA ÈE ÌI ÒO ÙU", circ = "ÂA ÊE ÎI ÔO ÛU",
    trema = "ÄA ËE ÏI ÖO ÜU ŸY", tilde = "ÃA ÑN ÕO", ring = "ÅA", cedil = "ÇC ŞS", dot = "ŻZ İI ĖE", breve = "ĞG ĂA",
    caron = "ČC ĎD ĚE ŇN ŘR ŠS ŤT ŽZ" }) do
  for w in list:gmatch("%S+") do CAPS[w:sub(1, -2)] = { w:sub(-1), MARK[mark] } end
end
local CHAR = "[%z\1-\127\194-\244][\128-\191]*"

return function(K, deps)
  deps = deps or {}
  local Wd = { FACES = FACES, CAPS = CAPS }
  local dead = false            -- (no canvases or no shader: plain words by the kit)
  local data, fonts, kanaOf, widths = {}, {}, {}, setmetatable({}, { __mode = "k" })
  local inks, nInk = {}, 0
  local fill
  local NONE = {}

  function Wd.dpi()
    local G = love.graphics
    local c = G.getCanvas and G.getCanvas()
    local d = c and type(c) == "userdata" and c.getDPIScale and c:getDPIScale() or G.getDPIScale and G.getDPIScale()
    return tonumber(d) or 1
  end
  -- (on the device's own pixels)
  function Wd.snap(v) local d = Wd.dpi() return floor(v * d + 0.5) / d end
  function Wd.texel() local d = Wd.dpi() return max(1, floor(K.sc * 0.5 * d + 0.5)) / d end

  -- (Japanese: a letter from E3 up -- kana, kanji, full-width; kept per word)
  local function isKana(s)
    local v = kanaOf[s]
    if v == nil then
      v = s:find("[\227-\233\239]") ~= nil
      kanaOf[s] = v
    end
    return v
  end
  local function fontOf(face, p)
    local of = fonts[face]
    if not of then of = {} fonts[face] = of end
    local f = of[p]
    if not f then
      local F = FACES[face]
      if data[face] == nil then data[face] = deps.font and deps.font(F.file) or false end
      if not data[face] then return nil end
      -- (sized in the device's pixels: the canvases are too)
      f = love.graphics.newFont(data[face], p, F.dot and "mono" or "normal", 1)
      if deps.fallback then pcall(deps.fallback, f, p) end
      of[p] = f
    end
    return f
  end
  -- (words for the kit's own type: hangul, which none of the faces has, a character the Japanese face lacks -- Chinese --
  -- and in the pixel faces any letter they lack: their dots are no size for another face's)
  local probes, plainOf, nPlain = {}, {}, 0
  local function plain(s)
    local at = K.retro() and 2 or 1
    local of = plainOf[at]
    if not of then of = {} plainOf[at] = of end
    local v = of[s]
    if v == nil then
      v = s:find("[\234-\237]") ~= nil
      if not v and (isKana(s) or at == 2 and s:find("[\128-\255]")) then
        local face = at == 1 and "kana" or isKana(s) and "pixelKana" or "pixel"
        local dot = FACES[face].dot
        if fontOf(face, dot or 12) then
          local f = probes[face]
          if not f then f = love.graphics.newFont(data[face], dot or 12, dot and "mono" or "normal", 1) probes[face] = f end
          for ch in s:gmatch(CHAR) do
            if #ch > 1 and not CAPS[ch] and f.hasGlyphs and not f:hasGlyphs(ch) then v = true break end
          end
        end
      end
      if nPlain > 400 then plainOf, nPlain = {}, 0 of = {} plainOf[at] = of end
      of[s], nPlain = v, nPlain + 1
    end
    return v
  end
  -- the face, its size in device pixels, and how many of them a pixel face's dot takes
  local function pick(s, size)
    local dev = size * K.sc * Wd.dpi()
    if K.retro() then
      if isKana(s) then return "pixelKana", max(7, floor(dev * FACES.pixelKana.k + 0.5)), 1 end
      return "pixel", 8, max(1, floor(dev * 0.1 + 0.4))
    end
    local face = isKana(s) and "kana" or "latin"
    return face, max(7, floor(dev * FACES[face].k + 0.5)), 1
  end
  local function lineW(f, s, gap)
    local of = widths[f]
    if not of then of = {} widths[f] = of end
    local w = of[s]
    if not w then
      if gap == 0 then w = f:getWidth(s) else
        w = -gap
        for ch in s:gmatch(CHAR) do w = w + f:getWidth(ch) + gap end
      end
      of[s] = w
    end
    return w
  end
  local function gapOf(face, p) return FACES[face].gap and p / 12 or 0 end

  function Wd.width(s, size)
    if not dead and plain(s) then return K.width(s, size) end
    local face, p, z = pick(s, size)
    local f = not dead and fontOf(face, p)
    if not f then return K.width(s, size) end
    return lineW(f, s, gapOf(face, p)) * z / (K.sc * Wd.dpi())
  end
  -- (a size s fits in w at)
  local function shrink(s, size, w)
    local n, tw = 0, Wd.width(s, size)
    while tw > w and n < 16 and size > 2.5 do
      size, n = size * max(0.85, min(0.97, w / tw)), n + 1
      tw = Wd.width(s, size)
    end
    return size
  end
  function Wd.fit(size, w, get, n)
    for i = 1, n do
      local s = get(i)
      if s and s ~= "" then size = shrink(s, size, w) end
    end
    return size
  end

  local function paint(s, face, p, z, shade, big)
    local G = love.graphics
    local F, f = FACES[face], fontOf(face, p)
    if not f then return nil end
    local dotted = F.dot ~= nil
    local gap = gapOf(face, p)
    local o = dotted and 1 or max(1.2, p * (big and 0.075 or 0.085))
    local o2 = big and (dotted and 1 or p * 0.035) or 0
    local drop = dotted and 1 or p * (big and 0.07 or 0.05)
    if not shade then o, o2, drop = 0, 0, 0 end
    local m = ceil(o + o2 + drop + 2)
    local accents = false
    if face == "pixel" then
      for ch in s:gmatch(CHAR) do if CAPS[ch] then accents = true break end end
      if accents then m = m + p / 2 end
    end
    local w, h = lineW(f, s, gap), f:getHeight()
    local base = f:getBaseline()
    local c = G.newCanvas(ceil(w + m * 2 + h * F.lean), ceil(h + m * 2), { dpiscale = 1 })
    if not c then return nil end
    local old = G.getCanvas()
    local dot = p / 8
    local function put(dx, dy)
      if accents then
        local x, top = 0, m + base - p * 0.875
        for ch in s:gmatch(CHAR) do
          local cap = CAPS[ch]
          G.print(cap and cap[1] or ch, m + dx + x, m + dy)
          if cap then
            for j, bits in ipairs(cap[2]) do
              for i = 1, 8 do
                if bits:sub(i, i) == "#" then
                  G.rectangle("fill", m + dx + x + (i - 1) * dot, top + dy + (j - 1 - cap[2].at) * dot, dot, dot)
                end
              end
            end
          end
          x = x + f:getWidth(ch)
        end
      elseif gap > 0 then
        local x = 0
        for ch in s:gmatch(CHAR) do
          G.print(ch, m + dx + x, m + dy)
          x = x + f:getWidth(ch) + gap
        end
      elseif F.lean ~= 0 then
        -- (leaning about its foot)
        G.print(s, m + dx + base * F.lean, m + dy, 0, 1, 1, 0, 0, -F.lean, 0)
      else
        G.print(s, m + dx, m + dy)
      end
    end
    local function ring(r, dy)
      if dotted then
        for i = -r, r do for j = -r, r do put(i, j + dy) end end
      else
        for q = 1, 2 do
          for i = 0, 23 do put(cos(i * pi / 12) * r * q / 2, sin(i * pi / 12) * r * q / 2 + dy) end
        end
      end
    end
    G.push("all")
    G.origin()
    G.setScissor()
    G.setShader()
    G.setBlendMode("alpha")
    G.setCanvas(c)
    G.clear(0, 0, 0, 0)
    G.setFont(f)
    local ok, err = pcall(function()
      if shade then
        local r, g, b = shade[1] / 255 * 0.24, shade[2] / 255 * 0.24, shade[3] / 255 * 0.24
        if big then
          G.setColor(r, g, b, 1)
          ring(o + o2, drop)
          G.setColor(1, 1, 1, 1)
          ring(o + o2, 0)
        end
        G.setColor(r, g, b, 1)
        if not big then ring(o, drop) end
        ring(o, 0)
        local cap, k = p * (F.tall or F.cap), big and 0.46 or 0.34
        fill:send("foot", { 1 - (1 - shade[1] / 255) * k, 1 - (1 - shade[2] / 255) * k, 1 - (1 - shade[3] / 255) * k })
        fill:send("y0", m + base - cap)
        fill:send("y1", m + base)
        fill:send("hard", dotted and 1 or 0)
        G.setShader(fill)
      end
      G.setColor(1, 1, 1, 1)
      put(0, 0)
    end)
    G.setShader()
    -- (the target back before the pop: it would put the scissor back for the wrong one)
    G.setCanvas(old)
    G.pop()
    K.rescissor()
    if not ok then error(err, 0) end
    if dotted then c:setFilter("nearest", "nearest") end
    return { c = c, m = m, w = w, base = base, p = p, z = z, lean = F.lean, cap = F.cap }
  end

  local function ready()
    if dead then return false end
    if fill == nil then
      local G = love.graphics
      local ok, s = pcall(function() return G.newCanvas and G.newShader(deps.shaders.FILL) end)
      if not (ok and s) then
        dead = true
        if not ok and deps.log then deps.log("the battle panel's lettering: %s", tostring(s)) end
        return false
      end
      fill = s
    end
    return true
  end
  function Wd.ready() return ready() end

  local function sub(t, k)
    local v = t[k]
    if v == nil then v = {} t[k] = v end
    return v
  end

  function Wd.draw(s, x, cy, size, shade, align, box, w, big, a, ink)
    if not s or s == "" then return end
    if w then size = shrink(s, size, w) end
    a = a or 1
    if not ready() or plain(s) then
      K.bold(s, x, cy - size * 0.62, size, ink or WHITE, align, align and box or nil, a)
      return
    end
    local face, p, z = pick(s, size)
    -- (a big pixel word painted at twice its dots, its outline half a dot)
    if big and FACES[face].dot and z >= 4 then p, z = p * 2, floor(z / 2) end
    local of = sub(sub(sub(inks, face), p * 1000 + z), shade or NONE)
    of = big and sub(of, 1) or of
    local e = of[s]
    if e == nil then
      if nInk >= 140 then Wd.flush() return Wd.draw(s, x, cy, size, shade, align, box, nil, big, a, ink) end
      local ok, got = pcall(paint, s, face, p, z, shade, big)
      if not ok and deps.log then deps.log("the battle panel's word: %s", tostring(got)) end
      e = ok and got or false
      of[s] = e
      nInk = nInk + 1
    end
    if not e then
      K.bold(s, x, cy - size * 0.62, size, ink or WHITE, align, align and box or nil, a)
      return
    end
    local G, d = love.graphics, Wd.dpi()
    local tw = e.w * e.z / d
    local X = K.X(x)
    if align == "center" then X = X + (box * K.sc - tw) / 2 elseif align == "right" then X = X + box * K.sc - tw end
    X = X - (e.m * e.z + e.cap * e.p * e.lean / 2) / d
    local Y = K.Y(cy) - ((e.m + e.base) * e.z - e.cap * e.p * e.z / 2) / d
    local c = shade and WHITE or ink or WHITE
    G.setColor(c[1] / 255 * a, c[2] / 255 * a, c[3] / 255 * a, a)
    G.setBlendMode("alpha", "premultiplied")
    G.draw(e.c, floor(X * d + 0.5) / d, floor(Y * d + 0.5) / d, 0, e.z / d, e.z / d)
    G.setBlendMode("alpha")
  end

  local function letGo(t)
    for _, v in pairs(t) do
      if type(v) == "table" then
        if v.c and v.base then v.c:release() else letGo(v) end
      end
    end
  end
  function Wd.flush()
    letGo(inks)
    inks, nInk = {}, 0
  end
  function Wd.count() return nInk end
  return Wd
end
