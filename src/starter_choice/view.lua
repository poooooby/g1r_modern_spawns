-- STARTER CHOICE, the look: WoobOS's box, lettering and keys (src/look/), in the ball's element --
-- tall grass, flames or water moving behind the Pokemon. Drawn over the game at window resolution
-- but placed in the game's own pixels, so it sits on the screen like part of it.
--   stage   the picture's window: the region on a plate across its top, the Pokemon in the scene, its
--           name, a tick per region, and an up and a down key beside it
--   label   Birch's bag: the same box in place of the hovered ball's label (kind, name, ticks)
-- The game keeps drawing its own window underneath (withSlide centres and slides the picture there),
-- so a look that can't be drawn leaves the game's screen as it was.
-- Nothing is allocated while drawing (no table literals or closures per frame).

return function(S, deps)
  local mod = deps.mod
  local T, Look = S.T, deps.Look
  local V = {}

  local G = love and love.graphics
  local K

  -- ------------------------------------------------------------- easing

  local function clamp01(t) if t < 0 then return 0 elseif t > 1 then return 1 end return t end
  local function outCubic(t) t = clamp01(t) - 1 return t * t * t + 1 end
  local function outBack(t)
    t = clamp01(t) - 1
    local c = 1.70158
    return t * t * ((c + 1) * t + c) + 1
  end
  V.outCubic, V.outBack = outCubic, outBack

  -- ------------------------------------------------------------- words

  function V.regionName(gen)
    local key = S.Starters.REGION_KEYS[gen]
    local w = key and T and T(key) or nil
    if not w or w == key then w = "GEN " .. tostring(gen) end
    return w
  end

  -- ------------------------------------------------------------- the slide

  -- The picture's slide, inside the game's own draw: while `fn` runs, the game's one draw of
  -- `newImg` becomes two cropped draws, the old picture leaving and the new one arriving the way
  -- the list moved (down: the next region comes up from below), each cut to the picture's box
  -- rows [box.top, box.bottom) by a quad. A quad, not a canvas or a scissor: WoobleView records
  -- a Pokemon picture's draw (its quad and transform, not the scissor) and redraws it at window
  -- resolution, so the slide stays sharp with it and plain without it.
  --   place(img) -> x, y, sx, sy: where the game draws that picture (the same call's arguments)
  local quads = {}
  local function quadFor(i, img)
    local iw, ih = img:getDimensions()
    local q = quads[i]
    if not q then
      q = G.newQuad(0, 0, iw, ih, iw, ih)
      quads[i] = q
    end
    return q, iw, ih
  end

  local function cropped(draw, i, img, x, y, sx, sy, top, bottom)
    local q, iw, ih = quadFor(i, img)
    local ay = math.abs(sy)
    local r0 = math.max(0, math.min(ih, (top - y) / ay))
    local r1 = math.max(0, math.min(ih, (bottom - y) / ay))
    if r1 <= r0 then return end
    q:setViewport(0, r0, iw, r1 - r0, iw, ih)
    draw(img, q, x, y + r0 * ay, 0, sx, sy)
  end

  -- Where a picture's Pokemon sits in its frame, from its opaque pixels: how far its middle is off
  -- the frame's (the carts seat every front picture on the frame's floor) and how tall it is, in
  -- image pixels. A still picture is read once. An animated one, whose every frame is another image,
  -- is read by species over its first seconds and the middle reading kept: its resting pose, not the
  -- hop it happened to be in.
  -- Best called in an update (it draws to a canvas of its own).
  --   key: the species of an animated picture ; nil: the image is the picture
  local SAMPLES, EVERY = 24, 0.09
  local byImage, byKey = setmetatable({}, { __mode = "k" }), {}

  -- -> dx, dy, height ; nil while nothing is drawn in it yet
  local function read(img)
    local iw, ih = img:getDimensions()
    -- DPI 1, said outright: a canvas left to its default takes the screen's DPI scale (about 3
    -- on a phone), and its pixels would no longer be the picture's rows
    local c = G.newCanvas(iw, ih, { dpiscale = 1 })
    G.push("all")
    G.setCanvas(c)
    G.clear(0, 0, 0, 0)
    G.origin()
    G.setScissor()
    G.setShader()
    G.setBlendMode("alpha")
    G.setColor(1, 1, 1, 1)
    G.draw(img, 0, 0)
    G.pop()
    local data = c:newImageData()
    c:release()
    -- (read back in the data's own pixels, counted in the picture's)
    local dw, dh = data:getDimensions()
    local top, bottom, left, right
    for y = 0, dh - 1 do
      for x = 0, dw - 1 do
        local _, _, _, a = data:getPixel(x, y)
        if a > 0.1 then
          top, bottom = top or y, y
          left, right = math.min(left or x, x), math.max(right or x, x)
        end
      end
    end
    if not top then return nil end
    local sx, sy = iw / dw, ih / dh
    return math.floor(iw / 2 - (left + right + 1) * sx / 2), math.floor(ih / 2 - (top + bottom + 1) * sy / 2),
      (bottom + 1 - top) * sy
  end

  local function middle(list)
    local t = {}
    for i = 1, #list do t[i] = list[i] end
    table.sort(t)
    return t[math.floor((#t + 1) / 2)]
  end

  -- WoobleSpritePack says where its Pokemon stand (Compat.restBox): right from the first frame, and
  -- no pixels read. Kept by species, or by image; `asked` holds the images that aren't the pack's.
  local exactKey, exactImg, asked = {}, setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
  V.useRestBox = true -- (the probe turns it off to check the sampling)
  local function exact(img, key)
    if not V.useRestBox then return nil end
    local r
    if key ~= nil then r = exactKey[key] else r = img and exactImg[img] end
    if r or not img or asked[img] or not (S.Compat and S.Compat.restBox) then return r end
    local left, top, right, bottom = S.Compat.restBox(img)
    if not left then
      asked[img] = true
      return nil
    end
    local iw, ih = img:getDimensions()
    r = { sx = math.floor(iw / 2 - (left + right) / 2), sy = math.floor(ih / 2 - (top + bottom) / 2), sh = bottom - top }
    if key ~= nil then exactKey[key] = r else exactImg[img] = r end
    return r
  end

  function V.measure(img, key)
    if not (G and img) or exact(img, key) then return end
    local r = key ~= nil and byKey[key] or key == nil and byImage[img] or nil
    local now = S.now()
    if r and (key == nil or #r.xs >= SAMPLES or math.abs(now - r.at) < EVERY) then return end
    if not r then
      r = { xs = {}, ys = {}, hs = {}, at = now, seen = now }
      if key ~= nil then byKey[key] = r else byImage[img] = r end
    end
    r.at = now
    local ok, dx, dy, h = pcall(read, img)
    if not ok then dx, dy, h = 0, 0, img:getHeight() end
    if not dx then -- not drawn yet: read again next time
      if key == nil then byImage[img] = nil end
      return
    end
    local n = #r.xs + 1
    r.xs[n], r.ys[n], r.hs[n] = dx, dy, h
    r.x, r.y, r.h = middle(r.xs), middle(r.ys), middle(r.hs)
    if n == 1 then r.sx, r.sy, r.sh = r.x, r.y, r.h end
  end
  local function placed(img, key)
    local known = exact(img, key)
    if known then return known end
    local r = key ~= nil and byKey[key] or key == nil and img and byImage[img] or nil
    if not (r and r.x) then return nil end
    -- (a better reading is eased to, never jumped to)
    local now = S.now()
    local k = math.max(0, math.min(1, (now - r.seen) * 8))
    r.seen = now
    r.sx, r.sy, r.sh = r.sx + (r.x - r.sx) * k, r.sy + (r.y - r.sy) * k, r.sh + (r.h - r.sh) * k
    return r
  end
  function V.offsetOf(img, key)
    local r = placed(img, key)
    return r and r.sy or 0
  end

  function V.sliding(p)
    return p ~= nil and p.prevImg ~= nil and p:slide() < 1
  end

  -- `newImg` is the picture the game draws, or a function(img) -> true for it (a sprite pack
  -- may swap its own frame in during the draw); `p.lastImg` is what was matched last.
  local matchImg
  local function isNew(img)
    if type(matchImg) == "function" then return matchImg(img) == true end
    return img == matchImg
  end

  function V.withSlide(p, newImg, box, place, fn, ...)
    if not (G and newImg) then return fn(...) end
    matchImg = newImg
    if not V.sliding(p) then
      if p and p:slide() >= 1 then p.prevImg = nil end
      if not box.centre then return fn(...) end
      -- settled: the one draw of the picture, centred in its box
      local realDraw = G.draw
      G.draw = function(img, ...)
        if not isNew(img) then return realDraw(img, ...) end
        G.draw = realDraw
        if p then p.lastImg = img end
        local x, y, sx, sy = place(img)
        cropped(realDraw, 2, img, x, y, sx or 1, sy or 1, box.top, box.bottom)
      end
      local ok, a, b = pcall(fn, ...)
      G.draw = realDraw
      if not ok then error(a, 0) end
      return a, b
    end
    local e = outCubic(p:slide())
    local dir = p.dir >= 0 and 1 or -1
    local h = box.bottom - box.top
    local outOff, inOff = -dir * h * e, dir * h * (1 - e)
    local realDraw = G.draw
    local oldImg = p.prevImg
    G.draw = function(img, ...)
      if not isNew(img) then return realDraw(img, ...) end
      G.draw = realDraw
      p.lastImg = img
      local x, y, sx, sy = place(oldImg)
      cropped(realDraw, 1, oldImg, x, y + outOff, sx or 1, sy or 1, box.top, box.bottom)
      x, y, sx, sy = place(img)
      cropped(realDraw, 2, img, x, y + inOff, sx or 1, sy or 1, box.top, box.bottom)
    end
    local ok, a, b = pcall(fn, ...)
    G.draw = realDraw
    if not ok then error(a, 0) end
    return a, b
  end

  -- ------------------------------------------------------------- the parts (units: src/look/kit.lua)

  function V.kit()
    K = Look and Look.kit()
    return K
  end
  function V.element(ball) return Look.ELEMENT[ball] or Look.ELEMENT.grass end

  -- the shown entry's place in the list, on its way from the last one
  local function placeOf(p, slide)
    if slide < 1 and p.prev then
      for i = 1, #p.list do
        if p.list[i] == p.prev then return i + (p.idx - i) * outBack(slide) end
      end
    end
    return p.idx
  end

  -- a word and the one before it, swiping the way the list moved inside its own row
  --   how(word, y, a): draws it with its middle on y
  local function swipe(now, was, x, y, w, h, dir, e, a, how, c)
    if was and e < 1 and was ~= now then
      K.clip(x, y - h / 2, w, h)
      how(was, x, y - dir * h * e, w, c, a * (1 - e) ^ 2)
      how(now, x, y + dir * h * (1 - e), w, c, a * e)
      K.clip()
    else
      how(now, x, y, w, c, a)
    end
  end
  local PLATE_SIZE = 7.6
  local function plateWord(s, x, cy, w, c, a) K.word(s, x, cy, PLATE_SIZE, c, "center", w, w - 8, false, a) end
  local function nameWord(s, x, cy, w, c, a) K.word(s, x, cy, 10, c, "center", w, w - 6, false, a) end
  local function kindWord(s, x, cy, w, c, a)
    local size = 7
    while size > 5 and K.width(s, size) > w do size = size - 0.5 end
    K.text(s, x, cy - size * 0.62, size, K.ink, "center", w, a)
  end
  V.nameWord = nameWord

  -- the region's plate, across the top edge of a box: its middle on cx, no wider than maxW
  function V.plate(region, was, cx, y, maxW, c, dir, e, a)
    local w = math.min(K.words.width(region, PLATE_SIZE) + 24, maxW)
    if was and e < 1 then
      local w0 = math.min(K.words.width(was, PLATE_SIZE) + 24, maxW)
      w = w0 + (w - w0) * e
    end
    local x = cx - w / 2 - (K.retro() and 0 or 3)
    K.plateBox(x, y, w, c, a)
    swipe(region, was, x + 2, y + K.PLATE_H / 2, w - 4, K.PLATE_H - 1, dir, e, a, plateWord, c)
  end

  -- a picture centred on (cx, cy), cut to the rows [top, bottom): window pixels a picture pixel `s`
  --   paint(fn): draws through the game's palette, where the picture is only its shades
  --   room: rows it has (picture pixels); a taller Pokemon is drawn smaller
  local P = {}
  local function put()
    G.setColor(1, 1, 1, P.a)
    cropped(G.draw, 3, P.img, P.x, P.y, P.sx, P.s, P.top, P.bottom)
  end
  function V.picture(img, key, cx, cy, s, flip, top, bottom, a, paint, arg, room)
    local iw, ih = img:getDimensions()
    local r = placed(img, key)
    local dx, dy = r and r.sx or 0, r and r.sy or 0
    if room and r and r.sh > room then s = s * room / r.sh end
    P.img, P.s, P.sx, P.a, P.top, P.bottom = img, s, flip and -s or s, a, top, bottom
    P.x = math.floor(cx + (flip and iw or -iw) * s / 2 + dx * P.sx + 0.5)
    P.y = math.floor(cy - ih * s / 2 + dy * s + 0.5)
    if paint then paint(put, arg) else put() end
  end

  local BOX, KEY = { bw = 2.4 }, { rad = 6 }
  function V.box(x, y, w, h, el, a, strong)
    BOX.scene, BOX.c1, BOX.c2 = el.scene, el.c1, el.c2
    BOX.reach, BOX.strong = w * 1.8, strong or (K.isDark() and 0.62 or 0.5) -- (the scene right across it)
    K.box(x, y, w, h, 7, el.edge, a, BOX)
  end

  -- the up and the down key, one over the other: { x, y, w, h } of the pair kept for taps
  V.pair = { 0, 0, 0, 0 }
  function V.keys(p, x, cy, size, c, a, now, gap)
    gap = gap or 4
    local y = cy - size - gap / 2
    for i = -1, 1, 2 do
      local since = now - p.press[i < 0 and "up" or "down"]
      KEY.a = a
      KEY.press = since >= 0 and since < 0.2 and (since < 0.07 and 1 or 1 - (since - 0.07) / 0.13) or 0
      local ky = i < 0 and y or y + size + gap
      local drop = K.key(x, ky, size, size, c, KEY)
      K.arrow(x + size / 2, ky + size / 2 + drop, size * 0.27, i, c, a, true)
    end
    local r = V.pair
    r[1], r[2], r[3], r[4] = x, y, size, size * 2 + gap
  end

  -- ------------------------------------------------------------- drawing

  local SWEEP = 0.7
  -- the light crossing, as it opens and as a region comes up (window x)
  function V.light(p, now, x, w)
    local since = now - math.max(p.openedAt + 0.1, p.changedAt)
    K.sweep = since >= 0 and since < SWEEP and x + (w + 80 * K.sc) * (since / SWEEP) - 20 * K.sc or nil
  end

  -- The picker over the host's layout (game pixels), mapped to the window by `m` ({ x, y, k }):
  --   { ui = { w, h }, unit (game pixels a unit of the kit), box = { x, y, w, h },
  --     textW (the words' part of the box, from its left; all of it), keys = { x, cy, size, gap } | nil,
  --     pic = { cx, cy, img, key, prevImg, prevKey, scale, flip, paint, arg, prevArg, room } | nil,
  --     nameY, ticksY, kind + kindY (rows) | nil, since + fade (when it comes up, over how long) | nil,
  --     alpha (as its screen leaves) | nil }
  V.keysLive = false
  function V.draw(p, lay, m)
    V.keysLive = false
    if not (G and p and lay and V.kit()) then return end
    local now = S.now()
    local a = outCubic((now - (lay.since or p.openedAt)) / (lay.fade or 0.2)) * (lay.alpha or 1)
    if a <= 0.01 then return end
    local u = lay.unit or 1
    local slide = p:slide()
    local e, dir = outCubic(slide), p.dir >= 0 and 1 or -1
    local el = V.element(p.ball)
    local c = el.edge
    local b = lay.box
    local x, y, w, h = b.x / u, b.y / u, b.w / u, b.h / u

    G.push("all")
    G.origin()
    K.frame(m.k * u, m.x, m.y, now)
    V.light(p, now, K.X(x), w * K.sc)
    V.box(x, y, w, h, el, a)

    -- the Pokemon: the last one leaving, the next arriving, inside the frame
    local pic = lay.pic
    if pic and pic.img then
      local s, cx, cy = pic.scale * m.k, m.x + pic.cx * m.k, m.y + pic.cy * m.k
      local top, bottom = K.Y(y + 3), K.Y(y + h - 2.6)
      local go = (bottom - top) * 0.55 * dir -- (fading as they go: neither crosses the name plainly)
      if slide < 1 and pic.prevImg then
        V.picture(pic.prevImg, pic.prevKey, cx, cy - go * e, s, pic.flip, top, bottom, a * (1 - e) ^ 2, pic.paint, pic.prevArg, pic.room)
        V.picture(pic.img, pic.key, cx, cy + go * (1 - e), s, pic.flip, top, bottom, a * e * e, pic.paint, pic.arg, pic.room)
      else
        V.picture(pic.img, pic.key, cx, cy, s, pic.flip, top, bottom, a, pic.paint, pic.arg, pic.room)
      end
    end

    local entry, prev = p:entry(), slide < 1 and p.prev or nil
    w = lay.textW and lay.textW / u or w
    if lay.kind then swipe(lay.kind, nil, x + 5, lay.kindY / u, w - 10, 10, dir, e, a, kindWord) end
    if lay.nameY then swipe(entry.name, prev and prev.name, x + 4, lay.nameY / u, w - 8, 13, dir, e, a, nameWord, c) end
    if lay.ticksY then
      local n = p:count()
      local tw = math.min(5.4, (w - 22) / n - 1.6)
      K.ticks(x + (w + n * (tw + 1.6) - 1.6) / 2, lay.ticksY / u, n, placeOf(p, slide), c, a, tw)
    end
    V.plate(V.regionName(entry.gen), prev and V.regionName(prev.gen), x + w / 2, y - 7, w - 6, c, dir, e, a)

    if lay.keys and not p.locked then
      V.keys(p, lay.keys.x / u, lay.keys.cy / u, lay.keys.size, c, a, now, lay.keys.gap)
      V.keysLive = true
    end
    G.pop()
  end

  -- ------------------------------------------------------------- the frame

  -- the window's rectangles for the keys (touch), and whether they are up
  V.hits = { up = { 0, 0, 0, 0 }, down = { 0, 0, 0, 0 } }
  local hitsLive = false

  local function frame(game, vp)
    hitsLive = false
    local p = S.active
    if not (p and not p.closed and S.Host and S.Host.layout) then return end
    -- a WoobleOS layer on top owns the screen: nothing of ours over it
    if S.Compat and S.Compat.woobBusy(game) then return end
    local ok, lay = pcall(S.Host.layout, p, game)
    if not ok or not lay then return end
    local m = S.Compat and S.Compat.mapper(game, vp, lay.ui.w, lay.ui.h)
    if not m then return end
    local depth = G.getStackDepth and G.getStackDepth()
    local okD, err = pcall(V.draw, p, lay, m)
    if not okD then
      while depth and G.getStackDepth() > depth do G.pop() end
      error(err, 0)
    end
    if V.keysLive then
      -- each key, padded: a generous touch target
      local r, pad = V.pair, 5
      local x, y = K.X(r[1] - pad), K.Y(r[2] - pad)
      local w, h = (r[3] + pad * 2) * K.sc, (r[4] / 2 + pad) * K.sc
      local up, dn = V.hits.up, V.hits.down
      up[1], up[2], up[3], up[4] = x, y, w, h
      dn[1], dn[2], dn[3], dn[4] = x, y + h, w, h
      hitsLive = true
    end
  end

  local function inside(r, x, y)
    return x >= r[1] and y >= r[2] and x < r[1] + r[3] and y < r[2] + r[4]
  end

  -- The hooks are wrapped only while a picker is open (`attach` from `S.open`, `detach` once
  -- the last one closes): outside the starter screen no frame or tap goes through this mod.
  local unwraps

  function V.install() end

  function V.detach()
    if not unwraps then return end
    for i = 1, #unwraps do pcall(unwraps[i]) end
    unwraps = nil
    hitsLive = false
  end

  function V.attach()
    if unwraps or not G then return end
    unwraps = {}
    -- above OmniUI's overlay (100): the card is drawn after it
    unwraps[#unwraps + 1] = mod.hooks:wrap("render.hud", function(nextFn, game, vp)
      local r = nextFn(game, vp)
      if S.active then
        local ok, err = pcall(frame, game, vp)
        if not ok and not V.warned then
          V.warned = true
          mod.log:warn("starter choice: the card failed to draw (%s)", tostring(err))
        end
      end
      return r
    end, 110)
    -- a tap or click on an arrow steps the list (touch-first, as WoobleOS)
    unwraps[#unwraps + 1] = mod.hooks:wrap("input.pointer", function(nextFn, game, ev)
      local p = S.active
      if hitsLive and p and not p.closed and type(ev) == "table" and ev.phase == "pressed"
         and S.Host and S.Host.canStep and S.Host.canStep(p) then
        if inside(V.hits.up, ev.x or -1, ev.y or -1) then
          p:step(-1)
          return true
        elseif inside(V.hits.down, ev.x or -1, ev.y or -1) then
          p:step(1)
          return true
        end
      end
      return nextFn(game, ev)
    end, 110)
  end

  return V
end
