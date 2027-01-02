-- FIRST-RUN SETUP, the look: a box over the dimmed field in WoobOS's look (src/look/kit.lua), in the
-- game's theme (src/look/init.lua: Retro on Red to Crystal, modern on Gen 3). Drawn at window resolution, sized to the window: big and
-- under the picture's middle on an upright phone.
--   plate, ticks  WOOBLESPAWNS on the frame, a slanted tick per page at the right
--   welcome       a greeting and where to change things later
--   an option     its name; up to five choices each on a key of its own, more behind two arrow keys;
--                 what the shown choice does
--   summary       every option and its choice (up/down picks a row to edit)
--   foot          BACK and NEXT / START / DONE, with their buttons' caps while a controller or
--                 keyboard is in use
-- Tall grass sways behind every page; only the words and keys slide as a page turns.

return function(Setup, deps)
  local mod = deps.mod
  local T = Setup.T
  local V = {}
  local G = love and love.graphics

  local function clamp01(t) if t < 0 then return 0 elseif t > 1 then return 1 end return t end
  local function outCubic(t) t = clamp01(t) - 1 return t * t * t + 1 end
  local function outBack(t)
    t = clamp01(t) - 1
    return t * t * (2.70158 * t + 1.70158) + 1
  end

  -- WoobleSpawns' own look, the same on every page: tall grass in the wind, and its green
  local GRASS = deps.Look and deps.Look.ELEMENT.grass or {}
  local GREY, GREEN = deps.Look and deps.Look.GREY, GRASS.edge
  local BOX = { bw = 2.6, scene = GRASS.scene, c1 = GRASS.c1, c2 = GRASS.c2 }

  -- ------------------------------------------------------------- the kit

  local Look, K = deps.Look, nil
  V.look = Look
  local function kit()
    K = Look and Look.kit()
    V.kit = K
    return K
  end

  -- ------------------------------------------------------------- words

  -- (the DS games have words of their own where the Mod Manager or the starter come up)
  local function word(key, ...)
    if not T then return key end
    if Setup.generation >= 4 then
      local own = T(key .. ".ds")
      if own ~= key .. ".ds" then return own end
    end
    if select("#", ...) > 0 then return T.f(key, ...) end
    return T(key)
  end

  local function regionName(g)
    local key = "starter.region." .. tostring(g)
    local w = word(key)
    return w ~= key and w or ("GEN " .. tostring(g))
  end

  -- one line on what a choice does
  function V.describe(key, value)
    if key == "max_generation" then
      if value == "1" or value == "custom" then return word("setup.max_generation." .. value) end
      return word("setup.max_generation.n", tonumber(value) or 9)
    end
    if key == "starter_rival" and tonumber(value) then
      return word("setup.starter_rival.region", regionName(value))
    end
    return word("setup." .. key .. "." .. tostring(value))
  end

  -- ------------------------------------------------------------- taps

  -- units, rebuilt every frame: { x, y, w, h, action, arg }
  local hits, nHits = {}, 0
  local function hit(x, y, w, h, action, arg)
    nHits = nHits + 1
    local r = hits[nHits]
    if not r then r = {} hits[nHits] = r end
    r[1], r[2], r[3], r[4], r[5], r[6] = x, y, w, h, action, arg
  end

  -- a key goes down as it's pressed and comes back
  local function pressed(s, id)
    local since = Setup.now() - (s.press[id] or -10)
    if since < 0 or since > 0.2 then return 0 end
    return since < 0.07 and 1 or 1 - (since - 0.07) / 0.13
  end

  -- ------------------------------------------------------------- the pages (units)

  local MARGIN, FOOT, EACH = 12, 27, 5 -- (the most choices with a key each)
  local BODY, STEP = 8, 11
  local KEY, WIDE = {}, {}
  local function key(x, y, w, h, c, a, press, ring, ball)
    KEY.a, KEY.press, KEY.ring, KEY.ball = a, press, ring, ball
    return K.key(x, y, w, h, c, KEY)
  end

  local function body(str, x, y, w, size, step, c, a, most)
    local lines = K.wrap(str, size, w)
    -- (a long one is written smaller, never over the keys)
    while #lines > most and size > 5 do
      size, step = size * 0.93, step * 0.93
      lines = K.wrap(str, size, w)
    end
    for i = 1, #lines do K.text(lines[i], x, y + (i - 1) * step, size, c, nil, nil, a) end
    return y + #lines * step
  end

  local function drawOption(s, name, x, w, top, bottom, a, live)
    local c = GREEN
    local row, list = Setup.rows[name], s.choices[name] or {}
    local n, at = #list, s:choiceIndex(name)
    local e = live and s:swipeT() or 1
    K.word(row and row.label or name, x + MARGIN, top + 6, 10.5, nil, nil, nil, w - MARGIN * 2, true, a)
    local y, h = top + 16, 20
    local inner = w - MARGIN * 2
    if n <= EACH then
      -- a key each, as wide as its words want; two by two when that's too much for a row, and
      -- five as three over two
      local gap, size, label = 5, 9, function(i) return s:labelOf(name, list[i].value) end
      local cols, most, wide = n, 0, 0
      for i = 1, n do
        WIDE[i] = K.words.width(label(i), size) + 14
        wide, most = wide + WIDE[i], math.max(most, WIDE[i])
      end
      if n == 4 and wide > inner - gap * 3 then cols, h = 2, 16 end
      if n == 5 then cols, h = 3, 16 end
      if live then s.cols = cols end
      local kw = (inner - gap * (cols - 1)) / cols
      local even = cols < n or most <= kw
      if cols < n then size = K.words.fit(size, kw - 10, label, n) end
      local kx, ky = x + MARGIN, y
      for i = 1, n do
        local on, one = i == at, even and kw or WIDE[i] * (inner - gap * (n - 1)) / wide
        local drop = key(kx, ky, one, h, on and c or GREY, a, on and e < 1 and 1 - outCubic(e) or 0, on and 1 or 0)
        K.word(label(i), kx, ky + h / 2 + drop, size, on and c or GREY, "center", one, one - 7, false, a)
        if live then hit(kx - gap / 2, ky - 2, one + gap, h + 5, "choose", list[i].value) end
        kx = kx + one + gap
        if i % cols == 0 and i < n then
          -- (a short last row stands in the middle)
          local rest = math.min(cols, n - i)
          kx, ky = x + MARGIN + (inner - rest * kw - (rest - 1) * gap) / 2, ky + h + 5
        end
      end
      y = ky
    else
      local aw = 26
      local vx, vw = x + MARGIN + aw + 5, inner - (aw + 5) * 2
      for i = -1, 1, 2 do
        local kx = i < 0 and x + MARGIN or x + w - MARGIN - aw
        local drop = key(kx, y, aw, h, GREY, a, pressed(s, i < 0 and "left" or "right"))
        K.arrow(kx + aw / 2, y + h / 2 + drop, 4.6, i, GREY, a)
        if live then hit(kx - 4, y - 4, aw + 8, h + 10, "change", i) end
      end
      key(vx, y, vw, h, c, a, 0, 1, true)
      -- the choice, swiping the way it changed
      local mid, now = y + h / 2, s:labelOf(name)
      local size = K.words.fit(11, vw - 14, function(i) return s:labelOf(name, list[i].value) end, n)
      if e < 1 and s.prevValue then
        local k, off = outCubic(e), 22 * s.dir
        K.word(s:labelOf(name, s.prevValue), vx - off * k, mid, size, c, "center", vw, nil, false, a * (1 - k) ^ 2)
        K.word(now, vx + off * (1 - k), mid, size, c, "center", vw, nil, false, a * k)
      else
        K.word(now, vx, mid, size, c, "center", vw, nil, false, a)
      end
      local pos = at
      if e < 1 and s.prevValue then
        for i = 1, n do
          if list[i].value == s.prevValue and math.abs(i - at) == 1 then pos = i + (at - i) * outCubic(e) end
        end
      end
      local tw = math.min(9, (vw - 10) / n - 1.6)
      K.ticks(vx + vw / 2 + (n * (tw + 1.6) - 1.6) / 2, y + h + 6, n, pos, c, a, tw)
      y = y + 7
    end
    y = y + h + 8
    body(V.describe(name, s.values[name]), x + MARGIN, y, inner, BODY, STEP, K.ink,
      a * (0.3 + 0.7 * outCubic(e)), math.floor((bottom - y + 2) / STEP))
  end

  local function drawWelcome(s, x, w, top, a)
    K.word(word("setup.welcome"), x + MARGIN, top + 11, 18, GREEN, nil, nil, w - MARGIN * 2, true, a)
    local y = body(word("setup.welcome.body"), x + MARGIN, top + 27, w - MARGIN * 2, BODY, STEP, K.ink, a, 4)
    body(word("setup.later"), x + MARGIN, y + 3, w - MARGIN * 2, 6.8, 9, K.ink, a * 0.72, 2)
  end

  local function drawSummary(s, x, w, top, bottom, a, live)
    local pages = s:pages()
    local n = #pages - 2
    local rh = math.min(11, (bottom - top + 3) / math.max(1, n))
    local cur, y = s.cursor or n + 1, top - 3
    for i = 1, n do
      local name = pages[i + 1]
      local ry, row, c = y + (i - 1) * rh, Setup.rows[name], GREEN
      local on = cur == i
      if on then
        K.col(c, a * 0.18)
        if K.retro() then G.rectangle("fill", K.X(x + 6), K.Y(ry), (w - 12) * K.sc, rh * K.sc)
        else G.rectangle("fill", K.X(x + 6), K.Y(ry), (w - 12) * K.sc, rh * K.sc, 3 * K.sc, 3 * K.sc) end
      end
      -- (a slanted mark; the choice, green once it's changed)
      K.ticks(x + MARGIN + 3, ry + rh / 2 - 1.3, 1, 1, c, a, 3)
      local value, changed = s:labelOf(name), s.values[name] ~= s.initial[name]
      local vw = math.min(K.words.width(value, 6.8), w * 0.45)
      K.text(row and row.label or name, x + MARGIN + 7, ry + rh / 2 - 4.1, 6.8, (on or changed) and K.ink or K.soft, nil, nil, a)
      K.word(value, x, ry + rh / 2, 6.8, changed and c or nil, "right", w - MARGIN, vw + 1, false, a * ((on or changed) and 1 or 0.7))
      if live then hit(x + 4, ry, w - 8, rh, "row", i) end
    end
  end

  local function drawPage(s, page, x, w, top, bottom, a, live)
    if page == "welcome" then return drawWelcome(s, x, w, top, a) end
    if page == "summary" then return drawSummary(s, x, w, top, bottom, a, live) end
    return drawOption(s, page, x, w, top, bottom, a, live)
  end

  -- ------------------------------------------------------------- the foot

  -- the buttons' caps: while buttons are in use (on a phone, once one has been pressed)
  local mobile
  local function caps()
    if mobile == nil then
      local ok, os = pcall(function() return love.system.getOS() end)
      mobile = ok and (os == "Android" or os == "iOS")
    end
    return Setup.buttonsUsed or not mobile
  end
  V.caps = caps

  local function footKey(s, id, label, cap, x, y, w, h, c, a, ring, ball)
    local drop = key(x, y, w, h, c, a, pressed(s, id), ring, ball)
    local room = 0
    if cap and caps() then
      K.cap(cap, x + 9.5, y + h / 2 + drop, 4.3, a)
      room = 11
    end
    K.word(label, x + room, y + h / 2 + drop, 9.4, c, "center", w - room, w - room - 9, false, a)
  end

  local function drawFoot(s, x, y, w, a, live)
    local page, n = s:page(), #s:pages()
    local h, c = 18, GREEN
    local summary, first = page == "summary", page == "welcome"
    local cur = summary and (s.cursor or n - 1)
    local inner = w - MARGIN * 2
    local bw = first and 0 or inner * 0.36
    if not first then
      footKey(s, "back", word("setup.back"), "B", x + MARGIN, y, bw, h, GREY, a, 0)
      if live then hit(x + MARGIN - 4, y - 4, bw + 6, h + 10, "back") end
      bw = bw + 6
    end
    local label = first and "setup.start" or summary and "setup.done" or s.back2summary and "setup.ok" or "setup.next"
    local done = summary and cur >= n - 1
    -- (on a summary's row A edits it: DONE waits, without its cap or its ring)
    footKey(s, "next", word(label), (not summary or done) and "A" or nil, x + MARGIN + bw, y, inner - bw, h, c, a,
      (first or done) and 1 or 0, true)
    if live then
      if summary then hit(x + MARGIN + bw - 2, y - 4, inner - bw + 6, h + 10, "row", n - 1)
      else hit(x + MARGIN + bw - 2, y - 4, inner - bw + 6, h + 10, "next") end
    end
  end

  -- ------------------------------------------------------------- where it goes

  -- scale, the box in units, for a window; upright: as wide as the screen, about the picture's middle
  function V.place(ww, wh, safe, gx, gy, gw, gh)
    local ax, ay, aw, ah = 0, 0, ww, wh
    if safe then ax, ay, aw, ah = safe[1], safe[2], safe[3], safe[4] end
    local upright = wh > ww * 1.2
    local w, h, sc = 214, 132, nil
    if upright then
      w = 190
      sc = aw / 200
    else
      sc = math.min(ah / 154, aw / 232)
    end
    local x = ax + (aw - w * sc) / 2
    -- (the plate stands 7 units over the box, the lip under it)
    local y = ay + (ah - (h - 5) * sc) / 2
    if upright and gh and gh > 0 then
      y = math.max(ay + 12 * sc, math.min(ay + ah - (h + 6) * sc, gy + gh / 2 - (h - 5) * sc / 2))
    end
    return sc, x, y, w, h
  end

  local SAFE = { 0, 0, 0, 0 }
  local function placed(vp)
    local ww, wh = tonumber(vp.width), tonumber(vp.height)
    if not (ww and wh) then ww, wh = G.getDimensions() end
    local ok, a, b, c, d = pcall(function() return love.window.getSafeArea() end)
    local safe = nil
    if ok and c and c > 0 and d and d > 0 and a + c <= ww + 1 and b + d <= wh + 1 then
      SAFE[1], SAFE[2], SAFE[3], SAFE[4] = a, b, c, d
      safe = SAFE
    end
    local gx, gy, gw, gh = tonumber(vp.gameX) or 0, tonumber(vp.gameY) or 0, tonumber(vp.gameWidth), tonumber(vp.gameHeight)
    local okF, hd = pcall(function() return mod:find("gen3-hd-sprites") end)
    local ex = okF and hd and hd.exports
    if type(ex) == "table" and type(ex.uiMap) == "function" then
      local okM, map = pcall(ex.uiMap)
      if okM and type(map) == "table" and tonumber(map.y) and tonumber(map.sx) then
        gy, gh = map.y, Setup.Host.UI.h * map.sx
      end
    end
    local sc, x, y, w, h = V.place(ww, wh, safe, gx, gy, gw, gh)
    return ww, wh, sc, x, y, w, h
  end

  -- ------------------------------------------------------------- the frame

  local SWEEP = 0.9
  function V.draw(game, vp)
    nHits = 0
    local s = Setup.session
    if not (G and s and Setup.Host) or type(vp) ~= "table" or not kit() then return end
    local now = Setup.now()
    local appear = outCubic((now - s.openedAt) / 0.3)
    if s.closing then appear = appear * (1 - outCubic((now - s.closing) / 0.2)) end
    if appear <= 0.01 then return end
    local live = not s.closing and Setup.Host.isTop and Setup.Host.isTop()

    local ww, wh, sc, px, py, w, h = placed(vp)
    G.push("all")
    G.origin()
    G.setScissor()
    G.setColor(0, 0, 0, 0.52 * appear)
    G.rectangle("fill", 0, 0, ww, wh)
    K.frame(sc, px, py + (1 - appear) * 12 * sc, now)

    -- the light crossing as it opens and as a page turns
    local since = math.min(now - s.openedAt - 0.15, now - s.pageAt)
    K.sweep = since >= 0 and since < SWEEP and K.X(-20) + (w + 110) * sc * (since / SWEEP) or nil

    local page, turn = s:page(), s:turnT()
    local e = outCubic(turn)
    BOX.strong = K.isDark() and 0.42 or 0.36
    K.box(0, 0, w, h, 8, GREEN, appear, BOX)
    local pw = K.plate("WOOBLESPAWNS", 9, -7, GREEN, w * 0.62, appear)
    local n = #s:pages()
    K.ticks(w - 11, 5.6, n, s.at - (1 - outBack(turn)) * (s.prevPage and s.pageDir or 0), GREEN, appear,
      math.min(6.4, (w - 11 - pw - 30) / n - 1.6))

    -- the page, sliding the way you went (inside the frame)
    local top, bottom = 19, h - FOOT - 3
    K.clip(BOX.bw, 0, w - BOX.bw * 2, h)
    if turn < 1 and s.prevPage then
      local off = w * 0.5 * s.pageDir
      drawPage(s, s.prevPage, -off * e, w, top, bottom, appear * (1 - e) ^ 3, false)
      drawPage(s, page, off * (1 - e), w, top, bottom, appear * e, false)
    else
      drawPage(s, page, 0, w, top, bottom, appear, live)
    end
    K.clip()
    drawFoot(s, 0, h - FOOT, w, appear, live)
    G.pop()
  end

  -- a tap or click (window pixels): the key or row under it
  function V.tap(wx, wy)
    local s = Setup.session
    if not s or s.closing or not K or K.sc <= 0 then return false end
    local ux, uy = (wx - K.ox) / K.sc, (wy - K.oy) / K.sc
    for i = nHits, 1, -1 do
      local r = hits[i]
      if ux >= r[1] and uy >= r[2] and ux < r[1] + r[3] and uy < r[2] + r[4] then
        local snd = Setup.Host and Setup.Host.sound
        if r[5] == "change" then
          if s:change(r[6]) and snd then pcall(snd, "move") end
        elseif r[5] == "choose" then
          if s:choose(r[6]) and snd then pcall(snd, "move") end
        elseif r[5] == "next" then
          if s:next() and snd then pcall(snd, s.closing and "done" or "next") end
        elseif r[5] == "back" then
          if s:back() and snd then pcall(snd, "back") end
        elseif r[5] == "row" then
          s.cursor = r[6]
          if s:next() and snd then pcall(snd, s.closing and "done" or "next") end
        end
        return true
      end
    end
    return false
  end

  -- ------------------------------------------------------------- the hooks

  -- wrapped only while the setup is open
  local unwraps
  function V.attach()
    if unwraps or not G then return end
    unwraps = {}
    unwraps[#unwraps + 1] = mod.hooks:wrap("render.hud", function(nextFn, game, vp)
      local r = nextFn(game, vp)
      if Setup.session then
        local depth = G.getStackDepth and G.getStackDepth()
        local ok, err = pcall(V.draw, game, vp)
        if not ok then
          -- (what a failed draw left pushed)
          while depth and G.getStackDepth() > depth do G.pop() end
          if not V.warned then
            V.warned = true
            mod.log:warn("setup: the card failed to draw (%s)", tostring(err))
          end
        end
      end
      return r
    end, 120)
    unwraps[#unwraps + 1] = mod.hooks:wrap("input.pointer", function(nextFn, game, ev)
      if Setup.session and type(ev) == "table" then
        if ev.phase == "pressed" and Setup.Host and Setup.Host.isTop and Setup.Host.isTop() then
          local ok, used = pcall(V.tap, ev.x or -1, ev.y or -1)
          if ok and used then return true end
        end
        return true -- the field under the card takes no taps
      end
      return nextFn(game, ev)
    end, 120)
  end
  function V.detach()
    if not unwraps then return end
    for i = 1, #unwraps do pcall(unwraps[i]) end
    unwraps = nil
    nHits = 0
  end

  return V
end
