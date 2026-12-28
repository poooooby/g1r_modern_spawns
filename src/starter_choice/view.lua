-- STARTER CHOICE, the look: a region card above the Pokemon and a slim column beside it with
-- the up/down arrows and one dot per region, drawn over the game at window resolution (crisp
-- at any size) but in game pixels, so they sit on the game's own screen like part of it. The
-- picture's slide is drawn inside the game's own frame (hosts call View.slide), so it keeps the
-- game's palette and the picture's window.
--
-- Motion follows WoobleOS (wooble_os src/ui_kit.lua, same author): outCubic / outBack easing,
-- a 0.2 s rise-and-fade in, the word swiping the way the list moved, the pressed arrow nudging.
-- Nothing is allocated while drawing (no table literals or closures per frame).

return function(S, deps)
  local mod = deps.mod
  local T = S.T
  local V = {}

  local G = love and love.graphics

  -- ------------------------------------------------------------- easing

  local function clamp01(t) if t < 0 then return 0 elseif t > 1 then return 1 end return t end
  local function outCubic(t) t = clamp01(t) - 1 return t * t * t + 1 end
  local function outBack(t)
    t = clamp01(t) - 1
    local c = 1.70158
    return t * t * ((c + 1) * t + c) + 1
  end
  V.outCubic, V.outBack = outCubic, outBack

  -- ------------------------------------------------------------- colours

  local function hex(h)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
  end
  -- the ball's type, Pokemon-style
  V.ACCENT = { grass = hex("4FAE4A"), fire = hex("EE6C2E"), water = hex("3B8EE3") }
  -- the frames: a Game Boy text box (Red/Blue, Gold/Silver/Crystal) or a Game Boy Advance one
  V.STYLES = {
    gb = { bg = hex("F8F8F8"), border = hex("202020"), ink = hex("202020"), soft = hex("A8A8A8") },
    gba = { bg = hex("F8F8F8"), border = hex("5A6273"), ink = hex("383838"), soft = hex("B8BCC4") },
  }

  local BLACK = { 0, 0, 0 }
  local function setc(c, a)
    G.setColor(c[1], c[2], c[3], a or 1)
  end

  -- ------------------------------------------------------------- the font

  -- WoobNav's HGSS pixel faces (assets/fonts), drawn at whole game pixels
  local font, fontTried
  local function getFont()
    if fontTried then return font end
    fontTried = true
    pcall(function()
      local glyphs = load(mod:read("assets/fonts/glyphs.lua"))()
      local bytes = mod:read("assets/fonts/hgss_small_font.png")
      local data = love.image.newImageData(love.filesystem.newFileData(bytes, "hgss_small_font.png"))
      font = G.newImageFont(data, glyphs)
      font:setFilter("nearest", "nearest")
      local okJ, ja = pcall(function() return load(mod:read("assets/fonts/ja_glyphs.lua"))() end)
      if okJ and type(ja) == "string" then
        local jb = mod:read("assets/fonts/ja_small.png")
        local jd = love.image.newImageData(love.filesystem.newFileData(jb, "ja_small.png"))
        local jf = G.newImageFont(jd, ja)
        jf:setFilter("nearest", "nearest")
        font:setFallbacks(jf)
      end
    end)
    return font
  end
  V.getFont = getFont
  V.FONT_H = 11 -- the small face's line; capitals sit on rows 2..8
  local CAP_TOP, CAP_H = 2, 7

  local function textWidth(s)
    local f = getFont()
    if f then return f:getWidth(s) end
    return #s * 5
  end
  V.textWidth = textWidth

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

  -- How far a picture's Pokemon sits below its frame's middle, in image pixels (the carts seat
  -- every front picture on the frame's floor): measured once per image from its opaque rows.
  -- Measure in an update, never mid-draw (it draws to a canvas of its own).
  --   key: what the offset is kept under (default the image; a species for an animated picture,
  --   whose every frame is another canvas)
  local centre = setmetatable({}, { __mode = "k" })
  local centreBy = {}
  function V.measure(img, key)
    if not (G and img) then return end
    if key ~= nil and centreBy[key] ~= nil then return end
    if key == nil and centre[img] ~= nil then return end
    if key ~= nil then centreBy[key] = 0 else centre[img] = 0 end
    local blank = false
    local ok, dy = pcall(function()
      local iw, ih = img:getDimensions()
      -- DPI 1, said outright: a canvas left to its default takes the screen's DPI scale (about 3
      -- on a phone), and its pixels would no longer be the picture's rows
      local c = G.newCanvas(iw, ih, { dpiscale = 1 })
      G.push("all")
      G.setCanvas(c)
      G.clear(0, 0, 0, 0)
      G.origin()
      G.setColor(1, 1, 1, 1)
      G.draw(img, 0, 0)
      G.pop()
      local data = c:newImageData()
      -- (rows read back in the data's own pixels, counted in the picture's)
      local dw, dh = data:getDimensions()
      local top, bottom
      for y = 0, dh - 1 do
        for x = 0, dw - 1 do
          local _, _, _, a = data:getPixel(x, y)
          if a > 0.1 then
            top = top or y
            bottom = y
            break
          end
        end
      end
      c:release()
      if not top then blank = true return 0 end
      local s = ih / dh
      return math.floor(ih / 2 - (top + bottom + 1) * s / 2)
    end)
    dy = ok and tonumber(dy) or 0
    if blank then dy = nil end -- not drawn yet: measured again next time
    if key ~= nil then centreBy[key] = dy else centre[img] = dy end
  end
  function V.offsetOf(img, key)
    if key ~= nil then return centreBy[key] or 0 end
    return img and centre[img] or 0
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

  -- ------------------------------------------------------------- shapes

  local function rrect(mode, x, y, w, h, r)
    G.rectangle(mode, x, y, w, h, r, r, 6)
  end

  -- a card: two soft shadow layers, a border, the face
  local function card(x, y, w, h, k, style, alpha)
    local r = 2.5 * k
    setc(BLACK, 0.10 * alpha)
    rrect("fill", x - 0.5 * k, y + 1 * k, w + 1 * k, h + 1.5 * k, r + k)
    setc(BLACK, 0.20 * alpha)
    rrect("fill", x, y + 1 * k, w, h, r)
    setc(style.border, alpha)
    rrect("fill", x, y, w, h, r)
    setc(style.bg, alpha)
    rrect("fill", x + k, y + k, w - 2 * k, h - 2 * k, math.max(0, r - k))
  end

  local tri = {}
  local function triangle(cx, cy, size, up, k)
    local hw, hh = size * k, size * 0.62 * k
    if up then
      tri[1], tri[2] = cx, cy - hh
      tri[3], tri[4] = cx + hw, cy + hh
      tri[5], tri[6] = cx - hw, cy + hh
    else
      tri[1], tri[2] = cx, cy + hh
      tri[3], tri[4] = cx - hw, cy - hh
      tri[5], tri[6] = cx + hw, cy - hh
    end
    G.polygon("fill", tri)
  end

  -- ------------------------------------------------------------- drawing

  local scissor = {}
  local function pushScissor(x, y, w, h)
    scissor[1], scissor[2], scissor[3], scissor[4] = G.getScissor()
    G.intersectScissor(math.floor(x), math.floor(y), math.max(0, math.ceil(w)), math.max(0, math.ceil(h)))
  end
  local function popScissor()
    if scissor[1] then G.setScissor(scissor[1], scissor[2], scissor[3], scissor[4])
    else G.setScissor() end
  end

  local function drawText(s, x, y, k, c, alpha)
    local f = getFont()
    if not f then return end
    setc(c, alpha)
    local prev = G.getFont()
    G.setFont(f)
    G.print(s, math.floor(x + 0.5), math.floor(y + 0.5), 0, k, k)
    if prev then G.setFont(prev) end
  end

  -- The card and the column for picker `p` and the host's layout, mapped to the window by `m`
  -- ({ x, y, k }: window = x + gamePx * k).
  V.arrowRect = { 0, 0, 0, 0 }
  function V.draw(p, lay, m)
    V.arrowsLive = false
    if not (G and p and lay) then return end
    local k = m.k
    local now = S.now()
    local style = V.STYLES[lay.style or "gb"] or V.STYLES.gb
    local accent = V.ACCENT[p.ball] or style.ink
    local appear = outCubic((now - p.openedAt) / 0.2)
    local alpha = appear * (lay.alpha or 1)
    if alpha <= 0.01 then return end
    local lift = (1 - appear) * 4 * k
    local slide = p:slide()
    local e = outCubic(slide)
    local dir = p.dir >= 0 and 1 or -1

    G.push("all")
    G.origin()

    -- the region card, centred above the picture
    if lay.card then
      local entry = p:entry()
      local name = V.regionName(entry.gen)
      local prevName = (slide < 1 and p.prev) and V.regionName(p.prev.gen) or nil
      local tw = textWidth(name)
      if prevName then tw = tw + (textWidth(prevName) - tw) * (1 - e) end
      local n = p:count()
      local tall = lay.card.tall
      local w = math.max(lay.card.minW or 40, tw + 12, tall and (n - 1) * 4 + 12 or 0)
      local h = CAP_H + 7 + (tall and 5 or 0)
      local gx = lay.card.cx - w / 2
      local gy = lay.card.bottom - h
      local x, y = m.x + gx * k, m.y + gy * k + lift
      card(x, y, w * k, h * k, k, style, alpha)
      if tall then
        -- the dots inside the card, under the name: the shown region in the type's colour
        local dy = y + (h - 4) * k
        local x0 = x + (w * k - (n - 1) * 4 * k) / 2
        local pos = p.idx
        if slide < 1 and p.prev then
          for i, it in ipairs(p.list) do
            if it == p.prev then pos = i + (p.idx - i) * outBack(slide) break end
          end
        end
        for i = 1, n do
          setc(style.soft, alpha)
          G.circle("fill", x0 + (i - 1) * 4 * k, dy, 0.9 * k, 8)
        end
        setc(accent, alpha)
        G.circle("fill", x0 + (pos - 1) * 4 * k, dy, 1.4 * k, 10)
      end
      -- arrows beside the card (in place of the column): a slim chip with up over down
      local side = lay.card.arrows
      if side then
        local cw = 9
        local cx0 = side == "left" and gx - cw - 2 or gx + w + 2
        if side ~= "left" and lay.ui and cx0 + cw > lay.ui.w then cx0 = gx - cw - 2 end
        if cx0 < 0 then cx0 = gx + w + 2 end
        local ax, ay = m.x + cx0 * k, y
        card(ax, ay, cw * k, h * k, k, style, alpha)
        local acx = ax + cw * k / 2
        local bob = (math.sin(now * math.pi * 2 / 1.2) * 0.5 + 0.5) * 0.5 * k
        for i = 1, 2 do
          local up = i == 1
          local pressed = now - p.press[up and "up" or "down"]
          local hit = pressed < 0.22 and (1 - outCubic(pressed / 0.22)) or 0
          local cy = up and (ay + h * k * 0.3 - bob - hit * k) or (ay + h * k * 0.7 + bob + hit * k)
          if hit > 0 then
            G.setColor(style.ink[1] + (accent[1] - style.ink[1]) * hit, style.ink[2] + (accent[2] - style.ink[2]) * hit,
              style.ink[3] + (accent[3] - style.ink[3]) * hit, alpha)
          else
            setc(style.ink, alpha)
          end
          triangle(acx, cy, 2.2, up, k)
        end
        local r = V.arrowRect
        r[1], r[2], r[3], r[4] = ax, ay, cw * k, h * k
        V.arrowsLive = true
      end
      -- the ball's type: a band inside the top edge
      setc(accent, alpha)
      G.rectangle("fill", x + 2 * k, y + k, (w - 4) * k, k)
      -- the name, swiping the way the list moved
      pushScissor(x + k, y + 2 * k, (w - 2) * k, (h - 3) * k)
      local ty = y + (3 - CAP_TOP + 0.5) * k
      if prevName then
        local off = (CAP_H + 4) * k
        local nw, pw = textWidth(name), textWidth(prevName)
        drawText(prevName, x + (w * k - pw * k) / 2, ty - dir * off * e, k, style.ink, alpha * (1 - e))
        drawText(name, x + (w * k - nw * k) / 2, ty + dir * off * (1 - e), k, style.ink, alpha * e)
      else
        drawText(name, x + (w * k - textWidth(name) * k) / 2, ty, k, style.ink, alpha)
      end
      popScissor()
    end

    -- the column: up arrow, a dot per region, down arrow
    if lay.column then
      local n = p:count()
      local gap = n > 7 and 3 or 4
      local dotsH = (n - 1) * gap
      local colW = 9
      local colH = dotsH + 22
      local gx = lay.column.x
      local gy = lay.column.cy - colH / 2
      local x, y = m.x + gx * k, m.y + gy * k + lift
      card(x, y, colW * k, colH * k, k, style, alpha)
      local cx = x + colW * k / 2
      -- arrows bob apart gently; the pressed one nudges its way and takes the type's colour
      local bob = (math.sin(now * math.pi * 2 / 1.2) * 0.5 + 0.5) * 0.75 * k
      for i = 1, 2 do
        local up = i == 1
        local pressed = now - p.press[up and "up" or "down"]
        local hit = pressed < 0.22 and (1 - outCubic(pressed / 0.22)) or 0
        local ay = up and (y + 5 * k - bob - hit * 1.5 * k) or (y + colH * k - 5 * k + bob + hit * 1.5 * k)
        if hit > 0 then
          G.setColor(style.ink[1] + (accent[1] - style.ink[1]) * hit, style.ink[2] + (accent[2] - style.ink[2]) * hit,
            style.ink[3] + (accent[3] - style.ink[3]) * hit, alpha)
        else
          setc(style.ink, alpha)
        end
        triangle(cx, ay, 2.5, up, k)
      end
      -- the dots: the shown region in the type's colour, sliding along
      local top = y + 11 * k
      local pos = p.idx
      if slide < 1 and p.prev then
        local from
        for i, it in ipairs(p.list) do if it == p.prev then from = i break end end
        if from then pos = from + (p.idx - from) * outBack(slide) end
      end
      for i = 1, n do
        setc(style.soft, alpha)
        G.circle("fill", cx, top + (i - 1) * gap * k, 0.9 * k, 8)
      end
      setc(accent, alpha)
      G.circle("fill", cx, top + (pos - 1) * gap * k, 1.4 * k, 10)
    end

    G.pop()
  end

  -- ------------------------------------------------------------- the frame

  -- the window's rectangle for the arrows (touch): { up = {x,y,w,h}, down = {...} } or nil
  V.hits = { up = { 0, 0, 0, 0 }, down = { 0, 0, 0, 0 } }
  local hitsLive = false

  local function frame(game, vp)
    local p = S.active
    if not (p and not p.closed and S.Host and S.Host.layout) then
      hitsLive = false
      return
    end
    -- a WoobleOS layer on top owns the screen: nothing of ours over it
    if S.Compat and S.Compat.woobBusy(game) then
      hitsLive = false
      return
    end
    local ok, lay = pcall(S.Host.layout, p, game)
    if not ok or not lay then
      hitsLive = false
      return
    end
    local m = S.Compat and S.Compat.mapper(game, vp, lay.ui.w, lay.ui.h)
    if not m then return end
    V.draw(p, lay, m)
    if lay.column then
      -- generous touch targets: the column's upper and lower halves, padded
      local n = p:count()
      local colH = (n - 1) * (n > 7 and 3 or 4) + 22
      local x = m.x + (lay.column.x - 6) * m.k
      local y = m.y + (lay.column.cy - colH / 2 - 6) * m.k
      local w, h = 21 * m.k, (colH / 2 + 6) * m.k
      local u, d = V.hits.up, V.hits.down
      u[1], u[2], u[3], u[4] = x, y, w, h
      d[1], d[2], d[3], d[4] = x, y + h, w, h
      hitsLive = true
    elseif V.arrowsLive then
      -- the chip beside the card: its upper and lower halves, padded
      local r, pad = V.arrowRect, 4 * m.k
      local u, d = V.hits.up, V.hits.down
      u[1], u[2], u[3], u[4] = r[1] - pad, r[2] - pad, r[3] + 2 * pad, r[4] / 2 + pad
      d[1], d[2], d[3], d[4] = r[1] - pad, r[2] + r[4] / 2, r[3] + 2 * pad, r[4] / 2 + pad
      hitsLive = true
    else
      hitsLive = false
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
