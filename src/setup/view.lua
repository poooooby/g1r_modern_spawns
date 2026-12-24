-- FIRST-RUN SETUP, the look: a card over the dimmed field, drawn at window resolution in game
-- pixels (crisp at any size, sitting on the game's own screen like part of it) in the game's
-- own frame colours (a Game Boy text box, or the Game Boy Advance one) with WoobleSpawns' teal.
--   header      WOOBLESPAWNS, the step, a dot per page (the current one a pill)
--   welcome     a greeting and where to change things later
--   an option   its name, the choice in a pill between two arrows, a dot per choice, one line
--               on what that choice does
--   summary     every option and its choice (up/down picks a row to edit), DONE
--   footer      the buttons this page takes, as tappable chips
-- Motion as STARTER CHOICE's card (after WoobleOS's ui_kit, same author): the card rises and
-- fades in, pages slide the way you went, a changed choice swipes the way you pressed.

return function(Setup, deps)
  local mod = deps.mod
  local T = Setup.T
  local V = {}
  local G = love and love.graphics

  -- ------------------------------------------------------------- easing, colours

  local function clamp01(t) if t < 0 then return 0 elseif t > 1 then return 1 end return t end
  local function outCubic(t) t = clamp01(t) - 1 return t * t * t + 1 end
  local function outBack(t)
    t = clamp01(t) - 1
    local c = 1.70158
    return t * t * ((c + 1) * t + c) + 1
  end

  local function hex(h)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
  end
  V.ACCENT = hex("23A08C")
  V.STYLES = {
    gb = { bg = hex("F8F8F8"), border = hex("202020"), ink = hex("202020"), soft = hex("8C8C8C"),
           faint = hex("D4D4D4"), tint = hex("DDF1EC") },
    gba = { bg = hex("F8F8F8"), border = hex("5A6273"), ink = hex("383838"), soft = hex("868B96"),
            faint = hex("D6D9DE"), tint = hex("DDF1EC") },
  }
  local BLACK = { 0, 0, 0 }
  local function setc(c, a) G.setColor(c[1], c[2], c[3], a or 1) end
  local function mix(a, b, t, alpha)
    G.setColor(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, alpha or 1)
  end

  -- ------------------------------------------------------------- the font

  -- WoobNav's HGSS small face (assets/fonts, 5 px a character), kana from Fusion Pixel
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
  local CAP_TOP, CAP_H, LINE = 2, 7, 10

  local function width(s)
    local f = getFont()
    if f then return f:getWidth(s) end
    return #s * 5
  end

  local function text(s, x, y, c, alpha)
    local f = getFont()
    if not f then return end
    setc(c, alpha)
    G.setFont(f)
    G.print(s, math.floor(x + 0.5), math.floor(y + 0.5))
  end
  local function centred(s, cx, y, c, alpha) text(s, cx - width(s) / 2, y, c, alpha) end

  -- word-wrapped lines, kept per (text, width)
  local wraps = {}
  local function wrapped(s, w)
    local key = s .. "\0" .. w
    local lines = wraps[key]
    if lines then return lines end
    local f = getFont()
    if f then
      local _, l = f:getWrap(s, w)
      lines = l
    else
      lines = { s }
    end
    wraps[key] = lines
    return lines
  end

  -- ------------------------------------------------------------- words

  local function word(key, ...)
    if not T then return key end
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

  -- ------------------------------------------------------------- shapes

  -- (drawn scaled up from game pixels: enough segments for a round corner at any size)
  local function rrect(mode, x, y, w, h, r) G.rectangle(mode, x, y, w, h, r, r, 16) end

  local function card(x, y, w, h, style, alpha)
    setc(BLACK, 0.12 * alpha)
    rrect("fill", x - 1, y + 1.5, w + 2, h + 1.5, 4)
    setc(BLACK, 0.22 * alpha)
    rrect("fill", x, y + 1, w, h, 3)
    setc(style.border, alpha)
    rrect("fill", x, y, w, h, 3)
    setc(style.bg, alpha)
    rrect("fill", x + 1, y + 1, w - 2, h - 2, 2)
  end

  local tri = {}
  local function triangle(cx, cy, size, dir)
    local hw, hh = size * 0.62, size
    if dir == "left" then
      tri[1], tri[2], tri[3], tri[4], tri[5], tri[6] = cx - hw, cy, cx + hw, cy - hh, cx + hw, cy + hh
    elseif dir == "right" then
      tri[1], tri[2], tri[3], tri[4], tri[5], tri[6] = cx + hw, cy, cx - hw, cy - hh, cx - hw, cy + hh
    elseif dir == "up" then
      tri[1], tri[2], tri[3], tri[4], tri[5], tri[6] = cx, cy - hw, cx + hh, cy + hw, cx - hh, cy + hw
    else
      tri[1], tri[2], tri[3], tri[4], tri[5], tri[6] = cx, cy + hw, cx - hh, cy - hw, cx + hh, cy - hw
    end
    G.polygon("fill", tri)
  end

  -- ------------------------------------------------------------- layout

  -- the card in game pixels for a screen of the host's size
  local function cardRect(ui)
    if ui.style == "gba" then return 20, 6, 200, 148 end
    return 5, 5, 150, 134
  end

  -- tap targets in game pixels, rebuilt every frame: { x, y, w, h, action, arg }
  local hits, nHits = {}, 0
  local function hit(x, y, w, h, action, arg)
    nHits = nHits + 1
    local r = hits[nHits]
    if not r then
      r = {}
      hits[nHits] = r
    end
    r[1], r[2], r[3], r[4], r[5], r[6] = x, y, w, h, action, arg
  end

  -- ------------------------------------------------------------- the pages

  local PAD = 6

  local function drawOption(s, key, x, w, top, style, alpha, live)
    local cx = x + w / 2
    local row = Setup.rows[key]
    centred(row and row.label or key, cx, top + 3, style.ink, alpha)
    -- the pill: as wide as this option's widest choice, so it never jumps
    local list = s.choices[key] or {}
    local widest = 0
    for _, c in ipairs(list) do widest = math.max(widest, width(s:labelOf(key, c.value))) end
    local pw = math.min(w - 8, widest + 30)
    local px, py, ph = cx - pw / 2, top + 16, 15
    setc(style.tint, alpha)
    rrect("fill", px, py, pw, ph, 7)
    setc(V.ACCENT, alpha)
    rrect("line", px + 0.5, py + 0.5, pw - 1, ph - 1, 7)
    -- the arrows nudge the way they were pressed
    local now = Setup.now()
    for i = 1, 2 do
      local side = i == 1 and "left" or "right"
      local since = now - s.press[side]
      local push = since < 0.22 and (1 - outCubic(since / 0.22)) or 0
      local bob = (math.sin(now * math.pi * 2 / 1.4) * 0.5 + 0.5) * 0.6
      local ax = side == "left" and (px + 7 - bob - push * 1.5) or (px + pw - 7 + bob + push * 1.5)
      if push > 0 then mix(style.ink, V.ACCENT, push, alpha) else setc(V.ACCENT, alpha) end
      triangle(ax, py + ph / 2, 3, side)
      if live then hit(side == "left" and px - 4 or px + pw / 2, py - 4, pw / 2 + 4, ph + 8, "change",
        side == "left" and -1 or 1) end
    end
    -- the choice, swiping the way it changed
    local label = s:labelOf(key)
    local e = outCubic(s:swipeT())
    local ty = py + (ph - CAP_H) / 2 - CAP_TOP
    local sx0, sx1 = px + 12, px + pw - 12
    local sc = G.getScissor and { G.getScissor() } or nil
    V.clip(sx0, py + 1, sx1 - sx0, ph - 2)
    if e < 1 and s.prevValue then
      local off = 18 * s.dir
      centred(s:labelOf(key, s.prevValue), cx - off * e, ty, style.ink, alpha * (1 - e))
      centred(label, cx + off * (1 - e), ty, style.ink, alpha * e)
    else
      centred(label, cx, ty, style.ink, alpha)
    end
    V.unclip(sc)
    -- a dot per choice
    local n = #list
    if n > 1 and n <= 16 then
      local gap = n > 10 and 4 or 5
      local x0 = cx - (n - 1) * gap / 2
      local idx = s:choiceIndex(key)
      local pos = idx
      if e < 1 and s.prevValue then
        for i, c in ipairs(list) do
          if c.value == s.prevValue then pos = i + (idx - i) * outBack(s:swipeT()) break end
        end
      end
      for i = 1, n do
        setc(style.faint, alpha)
        G.circle("fill", x0 + (i - 1) * gap, top + 36, 1, 8)
      end
      setc(V.ACCENT, alpha)
      G.circle("fill", x0 + (pos - 1) * gap, top + 36, 1.6, 10)
    end
    -- what it does
    local desc = V.describe(key, s.values[key])
    local lines = wrapped(desc, w - 8)
    local fade = e < 1 and (0.35 + 0.65 * e) or 1
    for i, l in ipairs(lines) do
      centred(l, cx, top + 42 + (i - 1) * LINE, style.ink, alpha * fade)
    end
  end

  local function drawWelcome(s, x, w, top, style, alpha)
    local cx = x + w / 2
    centred(word("setup.welcome"), cx, top + 6, V.ACCENT, alpha)
    local y = top + 22
    for _, l in ipairs(wrapped(word("setup.welcome.body"), w - 8)) do
      centred(l, cx, y, style.ink, alpha)
      y = y + LINE
    end
    y = y + 6
    for _, l in ipairs(wrapped(word("setup.later"), w - 8)) do
      centred(l, cx, y, style.soft, alpha)
      y = y + LINE
    end
  end

  local function drawSummary(s, x, w, top, bottom, style, alpha, live)
    local pages = s:pages()
    local n = #pages - 2 -- the option rows
    local rowH = math.min(11, math.floor((bottom - top - 18) / math.max(1, n)))
    local y = top + 2
    local cur = s.cursor or (n + 1)
    for i = 1, n do
      local key = pages[i + 1]
      local ry = y + (i - 1) * rowH
      if cur == i then
        setc(style.tint, alpha)
        rrect("fill", x + 3, ry - 1, w - 6, rowH, 3)
        setc(V.ACCENT, alpha)
        G.rectangle("fill", x + 3, ry + 1, 1.5, rowH - 4)
      end
      local row = Setup.rows[key]
      local ty = ry + (rowH - 1 - CAP_H) / 2 - CAP_TOP
      text(row and row.label or key, x + PAD, ty, cur == i and style.ink or style.soft, alpha)
      local v = s:labelOf(key)
      text(v, x + w - PAD - width(v), ty, s.values[key] ~= s.initial[key] and V.ACCENT or style.ink, alpha)
      if live then hit(x + 3, ry - 1, w - 6, rowH, "row", i) end
    end
    -- DONE
    local label = word("setup.done")
    local bw, bh = math.max(44, width(label) + 16), 13
    local bx, by = x + (w - bw) / 2, bottom - bh - 2
    local on = cur == n + 1
    local pulse = on and (math.sin(Setup.now() * math.pi * 2 / 1.6) * 0.5 + 0.5) or 0
    setc(on and V.ACCENT or style.faint, alpha)
    rrect("fill", bx, by, bw, bh, 6)
    if on then
      setc(V.ACCENT, alpha * 0.35 * pulse)
      rrect("line", bx - 1.5, by - 1.5, bw + 3, bh + 3, 7)
    end
    centred(label, x + w / 2, by + (bh - CAP_H) / 2 - CAP_TOP, on and style.bg or style.ink, alpha)
    if live then hit(bx, by, bw, bh, "row", n + 1) end
  end

  local function drawPage(s, page, x, w, top, bottom, style, alpha, live)
    if page == "welcome" then return drawWelcome(s, x, w, top, style, alpha) end
    if page == "summary" then return drawSummary(s, x, w, top, bottom, style, alpha, live) end
    return drawOption(s, page, x, w, top, style, alpha, live)
  end

  -- the footer's chips: the buttons this page takes
  local chips = {}
  local function footerChips(s)
    local page = s:page()
    local n = 0
    local function add(cap, label, action)
      n = n + 1
      local c = chips[n] or {}
      chips[n] = c
      c.cap, c.label, c.action = cap, label, action
    end
    if page == "welcome" then
      add("A", word("setup.start"), "next")
    elseif page == "summary" then
      local cur = s.cursor or (#s:pages() - 1)
      add("B", word("setup.back"), "back")
      add("A", cur >= #s:pages() - 1 and word("setup.done") or word("setup.edit"), "next")
    else
      add("<>", word("setup.change"), nil)
      add("B", word("setup.back"), "back")
      add("A", s.back2summary and word("setup.ok") or word("setup.next"), "next")
    end
    for i = n + 1, #chips do chips[i] = nil end
    return chips
  end

  local function drawFooter(s, x, w, y, style, alpha, live)
    local list = footerChips(s)
    local gap = 6
    -- on a narrow screen the arrows' chip loses its word, then itself
    local total
    for pass = 1, 3 do
      total = -gap
      for _, c in ipairs(list) do
        if c.cap == "<>" and pass >= 2 then c.label = "" end
        c.w = (c.cap == "<>" and 13 or 9) + (c.label ~= "" and 3 + width(c.label) or 0)
        if not (c.cap == "<>" and pass == 3) then total = total + c.w + gap end
      end
      if total <= w - 2 * PAD then break end
    end
    if total > w - 2 * PAD and list[1] and list[1].cap == "<>" then table.remove(list, 1) end
    local cx = x + w - PAD - total
    for _, c in ipairs(list) do
      local capW = c.cap == "<>" and 13 or 9
      setc(style.ink, alpha)
      rrect("fill", cx, y, capW, 9, 4.5)
      setc(style.bg, alpha)
      if c.cap == "<>" then
        triangle(cx + 3.6, y + 4.5, 2.2, "left")
        triangle(cx + capW - 3.6, y + 4.5, 2.2, "right")
      else
        centred(c.cap, cx + capW / 2 + 0.5, y + 1 - CAP_TOP + 1, style.bg, alpha)
      end
      text(c.label, cx + capW + 3, y + 1 - CAP_TOP + 1, style.ink, alpha)
      if live and c.action then hit(cx - 2, y - 3, c.w + 4, 15, c.action) end
      cx = cx + c.w + gap
    end
  end

  -- ------------------------------------------------------------- clipping

  -- the window rectangle of a game-pixel one (m: game -> window), intersected with the current
  local m = { x = 0, y = 0, k = 1 }
  function V.clip(x, y, w, h)
    G.intersectScissor(math.floor(m.x + x * m.k), math.floor(m.y + y * m.k),
      math.max(0, math.ceil(w * m.k)), math.max(0, math.ceil(h * m.k)))
  end
  function V.unclip(sc)
    if sc and sc[1] then G.setScissor(sc[1], sc[2], sc[3], sc[4]) else G.setScissor() end
  end

  -- ------------------------------------------------------------- the frame

  local function mapper(game, vp, uiW, uiH)
    local okF, hd = pcall(function() return mod:find("gen3-hd-sprites") end)
    local ex = okF and hd and hd.exports
    if type(ex) == "table" and type(ex.uiMap) == "function" then
      local ok, map = pcall(ex.uiMap)
      if ok and type(map) == "table" and tonumber(map.x) and tonumber(map.sx) then
        m.x, m.y, m.k = map.x, map.y, map.sx
        return m
      end
    end
    if type(vp) ~= "table" then return nil end
    local gw, gh = tonumber(vp.gameWidth), tonumber(vp.gameHeight)
    if not (gw and gh and gw > 0 and gh > 0) then return nil end
    local k = math.min(gw / uiW, gh / uiH)
    m.k = k
    m.x = (tonumber(vp.gameX) or 0) + (gw - uiW * k) / 2
    m.y = (tonumber(vp.gameY) or 0) + (gh - uiH * k) / 2
    return m
  end

  function V.draw(game, vp)
    nHits = 0
    local s = Setup.session
    local Host = Setup.Host
    if not (G and s and Host) then return end
    local ui = Host.UI
    if not mapper(game, vp, ui.w, ui.h) then return end
    local style = V.STYLES[ui.style] or V.STYLES.gb
    local now = Setup.now()
    local appear = outCubic((now - s.openedAt) / 0.28)
    if s.closing then appear = appear * (1 - outCubic((now - s.closing) / 0.2)) end
    if appear <= 0.01 then return end
    local live = not s.closing and Host.isTop and Host.isTop()

    G.push("all")
    G.origin()
    -- the field, dimmed
    setc(BLACK, 0.5 * appear)
    G.rectangle("fill", m.x, m.y, ui.w * m.k, ui.h * m.k)
    G.translate(m.x, m.y)
    G.scale(m.k, m.k)
    local x, y, w, h = cardRect(ui)
    y = y + (1 - appear) * 8
    card(x, y, w, h, style, appear)
    -- the header
    local A = V.ACCENT
    setc(A, appear)
    G.rectangle("fill", x + 3, y + 1, w - 6, 1.5)
    text("WOOBLESPAWNS", x + PAD, y + 5 - CAP_TOP, A, appear)
    local pages = s:pages()
    local stepLabel = word("setup.step", s.at, #pages)
    text(stepLabel, x + w - PAD - width(stepLabel), y + 5 - CAP_TOP, style.soft, appear)
    -- a dot per page, the current one a pill that slides
    local n = #pages
    local gap = 6
    local x0 = x + w / 2 - (n - 1) * gap / 2
    local dy = y + 17
    for i = 1, n do
      if i < s.at then setc(A, appear * 0.45) else setc(style.faint, appear) end
      G.circle("fill", x0 + (i - 1) * gap, dy, 1.2, 8)
    end
    local tt = s:turnT()
    local pos = s.at - (1 - outBack(tt)) * s.pageDir
    setc(A, appear)
    rrect("fill", x0 + (pos - 1) * gap - 3, dy - 1.6, 6, 3.2, 1.6)
    setc(style.faint, appear)
    G.rectangle("fill", x + PAD, y + 22, w - 2 * PAD, 1)
    -- the page, sliding the way you went
    local top, bottom = y + 25, y + h - 17
    local sc = { G.getScissor() }
    V.clip(x + 1, top - 2, w - 2, bottom - top + 2)
    local e = outCubic(tt)
    if tt < 1 and s.prevPage then
      local off = w * 0.6 * s.pageDir
      local gone = (1 - e) * (1 - e) * (1 - e)
      drawPage(s, s.prevPage, x - off * e, w, top, bottom, style, appear * gone, false)
      drawPage(s, s:page(), x + off * (1 - e), w, top, bottom, style, appear * e, live)
    else
      drawPage(s, s:page(), x, w, top, bottom, style, appear, live)
    end
    V.unclip(sc)
    -- the footer
    setc(style.faint, appear)
    G.rectangle("fill", x + PAD, bottom, w - 2 * PAD, 1)
    drawFooter(s, x, w, bottom + 3, style, appear, live)
    G.pop()
  end

  -- a tap or click (window pixels): the chip, arrow or row under it
  function V.tap(wx, wy)
    local s = Setup.session
    if not s or s.closing or m.k <= 0 then return false end
    local gx, gy = (wx - m.x) / m.k, (wy - m.y) / m.k
    for i = nHits, 1, -1 do
      local r = hits[i]
      if gx >= r[1] and gy >= r[2] and gx < r[1] + r[3] and gy < r[2] + r[4] then
        local snd = Setup.Host and Setup.Host.sound
        if r[5] == "change" then
          if s:change(r[6]) and snd then pcall(snd, "move") end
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
        local ok, err = pcall(V.draw, game, vp)
        if not ok and not V.warned then
          V.warned = true
          mod.log:warn("setup: the card failed to draw (%s)", tostring(err))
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
