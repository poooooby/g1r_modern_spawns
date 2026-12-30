-- The WoobNav as a WoobOS app (WoobPad, and the PC): the fallback for a game where Kanto Gear can't show
-- it (HeartGold / SoulSilver for now, or no Kanto Gear at all). A window in WoobOS's own kit, through its
-- public app API (wooble_os DEVELOPMENT.md "Adding an app"); without WoobOS nothing registers. No hook is
-- installed and nothing is drawn outside WoobOS's window.
--
-- The place's wild Pokemon with their odds, method by method, and the chosen one beside them (upright:
-- above): its picture, types, where it's met here at every time of day, and INFO / STATS / EVOLVES.
-- Read only, as the Kanto Gear app is: exports.encounters, never a roll, a visit or a table.
--   buttons  Up / Down the Pokemon, Left / Right the page, B close ; touch: a row, a page, the wheel
--
--   makePad({ mod, T, Rates, Info, makeHere, recordOf, inGear = fn() -> true when Kanto Gear shows it })
--     -> { app, registered, register(stand?), window(ctx, env) }

local floor, max, min, sin = math.floor, math.max, math.min, math.sin

local ROW_H, HEAD_H, M, GAP = 11, 12, 3, 2
local TAB = 9001                       -- + 0..2: the pages
local TABS = { "info", "stats", "evolves" }
local REFRESH = 3                      -- seconds: the time of day may turn while it is open
local C = {
  ink = { 28, 28, 30 }, soft = { 92, 95, 110 }, accent = { 40, 160, 90 }, white = { 255, 255, 255 },
  rare = { 214, 150, 20 }, track = { 118, 118, 128, 0.2 }, slate = { 110, 150, 120 }, sky = { 90, 150, 190 },
}
-- WoobOS's type numbers (K.TYPE)
local TYPE_ID = { NORMAL = 0, FIGHTING = 1, FLYING = 2, POISON = 3, GROUND = 4, ROCK = 5, BUG = 6, GHOST = 7,
  STEEL = 8, FIRE = 10, WATER = 11, GRASS = 12, ELECTRIC = 13, PSYCHIC = 14, ICE = 15, DRAGON = 16, DARK = 17,
  FAIRY = 18 }

return function(deps)
  local mod, T, Rates, Info = deps.mod, deps.T, deps.Rates, deps.Info
  local ex = mod.exports
  local generation = tonumber(mod.generation) or 1
  local P = { registered = false }

  local function tod()
    local ok, s = pcall(ex.settings)
    return ok and type(s) == "table" and s.timeOfDay or "off"
  end
  local hereOf = deps.makeHere({ mod = mod, encounters = ex.encounters, tod = tod })

  -- the carts write names in capitals; WoobOS's windows don't
  local function title(s)
    s = tostring(s or "")
    if s:find("%l") then return s end
    return (s:gsub("(%a)([%w']*)", function(a, b) return a .. b:lower() end))
  end
  -- a species as WoobOS's pictures know it: Gen 3's slot, Gen 4's National number, the id on Gen 1/2
  local function native(id)
    if generation < 3 then return id end
    local ok, rec = pcall(deps.recordOf, id)
    rec = ok and type(rec) == "table" and rec or {}
    return tonumber(generation == 3 and rec.index or rec.dex)
  end
  local function levels(lo, hi)
    if not lo then return "" end
    if not hi or hi == lo then return T.f("level.one", lo) end
    return T.f("level.range", lo, hi)
  end

  -- ------- what the window shows, made when it changes (the draw makes no strings or tables)

  local function build(st)
    local ok, enc = pcall(ex.encounters)
    enc = ok and type(enc) == "table" and enc or nil
    local rows = {}
    local function mon(section, m, rare)
      local okC, caught = pcall(Info.caught, m.id)
      rows[#rows + 1] = { id = m.id, sp = native(m.id), name = title(Info.name(m.id)), caught = okC and caught,
        key = section .. ":" .. tostring(m.id), rare = rare,
        level = rare and "" or levels(m.minLevel, m.maxLevel), chance = m.chance or 0,
        odds = rare and T.f("card.odds", m.odds) or Rates.text(m.chance) }
    end
    for _, s in ipairs(enc and enc.sections or {}) do
      rows[#rows + 1] = { head = T("method." .. s.method) }
      for _, m in ipairs(s.mons or {}) do mon(s.method, m) end
    end
    if enc and #(enc.rare or {}) > 0 then
      rows[#rows + 1] = { head = T("card.rare") }
      for _, m in ipairs(enc.rare) do mon("rare", m, true) end
    end
    local note
    if enc and not enc.active then note = T("note.own")
    elseif enc and enc.random then note = T("note.random")
    elseif enc and enc.time then note = T("time." .. enc.time)
    elseif enc and enc.period then note = T(enc.period == "night" and "time.NITE" or "time.DAY") end
    st.enc, st.rows, st.note = enc, rows, note
    st.place = enc and title(enc.name) or "WoobNav"
    st.empty = enc and enc.random and T("area.random") or T(enc and "area.empty" or "area.outside")
    -- the chosen row stays the chosen one, else the first
    local at, first
    for i, r in ipairs(rows) do
      if not r.head then
        first = first or i
        if r.key == st.key then at = i end
      end
    end
    st.cursor = at or first
    st.key = st.cursor and rows[st.cursor].key
    st.pages = {}
  end

  local function pageOf(st, row)
    local pg = st.pages[row.id]
    if pg then return pg end
    local ok, info = pcall(Info.page, row.id)
    info = ok and type(info) == "table" and info or { types = {}, stats = {}, abilities = {}, line = {}, total = 0 }
    pg = { no = info.dex and T.f("sum.number", info.dex) or T("sum.noNumber"), types = {}, stats = {}, line = {},
           here = {}, text = info.text ~= "" and info.text or T("sum.noEntry"), total = T.f("sum.total", info.total or 0) }
    if info.category then
      local kind = info.category:gsub("%s*[Pp]ok[^%s]*[Mm]on$", "")
      pg.category = T.f("sum.category", kind)
    end
    for i, t in ipairs(info.types or {}) do pg.types[i] = { name = T("type." .. t), id = TYPE_ID[t] or 0 } end
    local size = {}
    if info.height then size[#size + 1] = T.f("sum.height", info.height) end
    if info.weight then size[#size + 1] = T.f("sum.weight", info.weight) end
    pg.size = table.concat(size, "   ")
    if #(info.abilities or {}) > 0 then pg.ability = T.f("sum.ability", table.concat(info.abilities, " / ")) end
    for i, s in ipairs(info.stats or {}) do
      pg.stats[i] = { word = T("stat." .. s[1]), value = s[2], text = tostring(s[2]) }
    end
    for i, e in ipairs(info.line or {}) do
      pg.line[i] = { sp = native(e.id), name = title(e.name), how = e.how or "", me = e.id == row.id }
    end
    local okH, here = pcall(hereOf, row.id, st.enc and st.enc.mapId, st.enc)
    for i, h in ipairs(okH and here or {}) do
      local times = {}
      for j, t in ipairs(h.times or {}) do times[j] = T("time." .. t) end
      pg.here[i] = { word = T("method." .. h.method), times = table.concat(times, " · "),
        level = h.rare and T("card.rare") or levels(h.minLevel, h.maxLevel),
        odds = h.rare and T.f("card.odds", h.odds) or Rates.text(h.chance) }
    end
    st.pages[row.id] = pg
    return pg
  end

  -- ------- the window

  function P.window(_, env)
    local K = env.K
    local W = { title = "WoobNav" }
    local st = { rows = {}, pages = {}, top = 0, visible = 6, tab = 1, rowH = ROW_H }
    W.state = st
    local mv = { top = 0, r = 0.4, g = 0.6, b = 0.5, r2 = 0.35, g2 = 0.55, b2 = 0.7 }
    local HINTS = { { "^ v", T("pad.hint.mon") }, { "< >", T("pad.hint.page") }, { "B", T("pad.hint.close") } }
    local WORDS = { T("tab.info"), T("tab.stats"), T("tab.evolves") }
    Info.reset()
    build(st)
    st.readAt = env.now and env.now() or 0

    local function se(name) if env.se then pcall(env.se, name) end end
    local function current() return st.cursor and st.rows[st.cursor] end
    local function select(i)
      st.cursor, st.key, st.free = i, st.rows[i].key, false
    end
    local function move(d)
      local i = (st.cursor or 0) + d
      while st.rows[i] and st.rows[i].head do i = i + d end
      if st.rows[i] then
        select(i)
        se("ui.move")
      end
    end
    local function page(i)
      i = (i - 1) % #TABS + 1
      if i ~= st.tab then
        st.tab = i
        se("ui.move")
      end
    end

    function W.input(_, nav)
      if nav.up then move(-1)
      elseif nav.down then move(1)
      elseif nav.left then page(st.tab - 1)
      elseif nav.right then page(st.tab + 1)
      else return false end
      return true
    end
    function W.tap(arg)
      if type(arg) ~= "number" then return end
      if arg >= TAB then return page(arg - TAB + 1) end
      local r = st.rows[arg]
      if r and not r.head then
        select(arg)
        se("ui.move")
      end
    end
    function W.scroll(dy)
      st.free = true
      st.top = max(0, min(max(0, #st.rows - st.visible), st.top - dy / st.rowH))
    end
    function W.hints() return HINTS end

    -- (the chosen row kept in view, its section's name too, unless the list was scrolled by hand)
    local function clamp()
      local n = #st.rows
      if st.cursor and not st.free then
        if st.cursor > st.top + st.visible then st.top = st.cursor - st.visible end
        local above = st.cursor - 1
        if st.rows[above] and st.rows[above].head then above = above - 1 end
        if above < st.top then st.top = above end
      end
      st.top = max(0, min(st.top, max(0, n - st.visible)))
    end

    -- the biggest size from `size` down whose lines fit `h` (worked out when what it's given changes)
    local fitted = {}
    local function para(s, size, w, h)
      local f = fitted
      if f.s == s and f.w == w and f.h == h and f.sc == K.sc then return f.out end
      local scale = K.textScale and K.textScale() or 1
      local out = size
      while out > 3 do
        local font = K.font(out * scale * K.sc)
        local ok, _, lines = pcall(font.getWrap, font, s, w * K.sc)
        if not ok or #lines * font:getHeight() / K.sc <= h then break end
        out = out - 0.2
      end
      f.s, f.w, f.h, f.sc, f.out = s, w, h, K.sc, out
      return out
    end

    local function drawList(x, y, w, h, clock, dt)
      K.glass(K.R(x, y, w, h), 4, 0.55)
      local noteW = st.note and K.width(st.note, 3.6) + 5 or 0
      K.bold(st.place, x + 4, y + 3, K.fit(st.place, 5.2, w - 10 - noteW), C.ink)
      if st.note then
        local pill = K.R(x + w - noteW - 3, y + 3, noteW, 6.4)
        K.col(C.accent)
        K.box("fill", pill, 3.2)
        K.text(st.note, pill[1], y + 4.1, 3.6, C.white, "center", noteW)
      end
      K.hairline(x + 3, y + HEAD_H, w - 6)
      if #st.rows == 0 then
        K.text(st.empty, x + 5, y + HEAD_H + 6, 4.4, C.soft, "center", w - 10)
        return
      end
      local rowH = K.tap(ROW_H)
      -- (the name and its levels, down the row's middle at the player's text size)
      local nameH, levelH = K.lineH(4.4) * 1.2, K.lineH(3.4) * 1.2
      local mid = (rowH - ROW_H) / 2
      local lift = K.textScale() - 1   -- (the kit raises a bigger text by 0.6 of what it grew)
      local nameY = max(0.4, (rowH - nameH - levelH) / 2) + 4.4 * lift * 0.6
      local levelY = nameY - 4.4 * lift * 0.6 + nameH + 3.4 * lift * 0.6
      y, h = y + HEAD_H + 0.5, h - HEAD_H - 1.5
      st.rowH, st.visible = rowH, max(1, floor(h / rowH))
      clamp()
      if st.free then mv.top = st.top else mv.top = K.approach(mv.top, st.top, dt, 20) end
      local top = mv.top
      local area = K.R(x, y, w, h)
      K.scissor(area)
      mv.selY = mv.selY and K.approach(mv.selY, st.cursor, dt, 24) or st.cursor
      K.selection(K.R(x + 1.2, y + (mv.selY - 1 - top) * rowH + 0.4, w - 3.6, rowH - 0.8), true, 3)
      local first = floor(top) + 1
      for i = first, min(#st.rows, first + st.visible + 1) do
        local r, ry = st.rows[i], y + (i - 1 - top) * rowH
        if r.head then
          K.bold(r.head, x + 4, ry + rowH - 6.6, K.fit(r.head, 3.8, w - 8), C.soft)
          K.hairline(x + 3, ry + rowH - 0.6, w - 6)
        else
          local on = i == st.cursor
          local ink, soft = on and C.white or C.ink, on and C.white or C.soft
          if r.sp then pcall(env.monIcon, r.sp, x + 1.5, ry - 0.5, rowH, on and floor(clock * 4) % 2 or 0) end
          local ow = K.width(r.odds, 4.6) + 2
          local nx = x + rowH + 3
          local nw = w - rowH - 9 - ow - (r.caught and 6 or 0)
          K.text(r.name, nx, r.level == "" and ry + 2.8 + mid or ry + nameY, K.fit(r.name, 4.4, nw), ink)
          K.text(r.level, nx, ry + levelY, 3.4, soft)
          if r.caught then K.haveMark(x + w - ow - 7.5, ry + rowH / 2, 2, 1) end
          K.bold(r.odds, x + w - ow - 4, ry + 2.8 + mid, 4.6, r.rare and not on and C.rare or ink, "right", ow)
          K.addHit(K.R(x, ry, w, rowH), "win", i, area)
        end
      end
      K.scissor(st.body)
      K.scrollbar(x + w, y, h, top, st.visible, #st.rows)
    end

    local function drawHero(row, pg, x, y, w, h, clock)
      K.glass(K.R(x, y, w, h), 4, 0.55)
      local size = h - 3
      local bob = sin(clock * 2) * 0.4
      local ok, drawn = pcall(env.monPic, row.sp, x + 2, y + 1.5 + bob, size)
      if not (ok and drawn) and row.sp then pcall(env.monIcon, row.sp, x + 2, y + 1.5, size) end
      local tx, tw = x + size + 5, w - size - 8
      K.text(pg.no, tx, y + 3, 3.6, C.soft)
      K.bold(row.name, tx, y + 7.4, K.fit(row.name, 6.2, tw), C.ink)
      local bx = tx
      for i = 1, #pg.types do
        local t = pg.types[i]
        local bw = K.typeBadge(t.name, K.TYPE[t.id], bx, y + 16, 6)
        if not bw then
          K.bold(t.name, bx, y + 17, 3.8, K.TYPE[t.id])
          bw = K.width(t.name, 3.8)
        end
        bx = bx + bw + 2
      end
      if pg.category then K.text(pg.category, tx, y + 24, K.fit(pg.category, 3.8, tw), C.soft) end
    end

    local function drawHere(pg, x, y, w, rowH, n)
      for i = 1, n do
        local h, ry = pg.here[i], y + (i - 1) * rowH
        local ow = max(12, K.width(h.odds, 3.8) + 1)
        local lw = K.width(h.level, 3.5) + 3
        K.text(h.word, x, ry, K.fit(h.word, 3.8, w * 0.3), C.ink)
        K.text(h.times, x + w * 0.31, ry, K.fit(h.times, 3.5, w * 0.69 - ow - lw), C.soft)
        K.text(h.level, x + w - ow - lw, ry, 3.5, C.soft, "right", lw - 2)
        K.bold(h.odds, x + w - ow, ry, 3.8, C.ink, "right", ow)
      end
    end

    local function drawInfo(pg, x, y, w, h)
      local foot = (pg.ability and 5.2 or 0) + (pg.size ~= "" and 5.2 or 0)
      K.text(pg.text, x, y, para(pg.text, 4, w, h - foot - 1), C.ink, "left", w)
      local fy = y + h - foot
      if pg.size ~= "" then
        K.text(pg.size, x, fy, K.fit(pg.size, 3.6, w), C.soft)
        fy = fy + 5.2
      end
      if pg.ability then K.text(pg.ability, x, fy, K.fit(pg.ability, 3.6, w), C.soft) end
    end

    local function drawStats(pg, x, y, w, h, colour)
      local n = #pg.stats
      if n == 0 then return K.text(T("sum.noStats"), x, y, 4, C.soft, "center", w) end
      local step = min(8, h / (n + 1))
      for i = 1, n do
        local s, ry = pg.stats[i], y + (i - 1) * step
        K.text(s.word, x, ry, K.fit(s.word, 3.6, 17), C.soft)
        K.text(s.text, x + 17, ry, 3.6, C.ink, "right", 10)
        local bw = w - 31
        K.col(C.track)
        K.box("fill", K.R(x + 30, ry + 1, bw, 2.6), 1.3)
        K.col(colour)
        K.box("fill", K.R(x + 30, ry + 1, max(2.6, bw * min(1, s.value / 180)), 2.6), 1.3)
      end
      K.bold(pg.total, x, y + n * step, 3.8, C.ink, "right", w)
    end

    local function drawLine(pg, x, y, w, h)
      local n = #pg.line
      if n < 2 then return K.text(T("sum.noEvolution"), x, y + 2, 4, C.soft, "center", w) end
      -- (Eevee's family: two columns)
      local cols = n > 4 and 2 or 1
      local per = math.ceil(n / cols)
      local step, cw = min(12, h / per), w / cols
      for i = 1, n do
        local e = pg.line[i]
        local ex0, ey = x + floor((i - 1) / per) * cw, y + (i - 1) % per * step
        if e.sp then pcall(env.monIcon, e.sp, ex0, ey - 1, min(12, step + 1)) end
        local half = (cw - 15) * 0.55
        if e.me then K.bold(e.name, ex0 + 14, ey + step / 2 - 3, K.fit(e.name, 4, half), C.ink)
        else K.text(e.name, ex0 + 14, ey + step / 2 - 3, K.fit(e.name, 4, half), C.ink) end
        K.text(e.how, ex0 + 14 + half, ey + step / 2 - 2.6, K.fit(e.how, 3.5, cw - 16 - half), C.soft, "right",
               cw - 16 - half)
      end
    end

    local function drawDetail(x, y, w, h, clock)
      local row = current()
      if not row then return end
      local pg = pageOf(st, row)
      local heroH = h >= 105 and 36 or 31
      drawHero(row, pg, x, y, w, heroH, clock)
      y, h = y + heroH + GAP, h - heroH - GAP
      K.glass(K.R(x, y, w, h), 4, 0.55)
      -- (as many of its places as leave room for the page under them)
      local n = min(#pg.here, h >= 85 and 4 or 2)
      if n > 0 then
        drawHere(pg, x + 4, y + 3, w - 8, 5.6, n)
        y, h = y + 3 + n * 5.6, h - 3 - n * 5.6
      end
      local tabH = K.tabH(8)
      K.segmented(x + 4, y + 2, w - 8, tabH, st.tab, "win", TAB, WORDS[1], TAB + 1, WORDS[2], TAB + 2, WORDS[3])
      y, h = y + tabH + 4.5, h - tabH - 7
      if st.tab == 1 then drawInfo(pg, x + 4, y, w - 8, h)
      elseif st.tab == 2 then drawStats(pg, x + 4, y, w - 8, h, st.colour or C.accent)
      else drawLine(pg, x + 4, y, w - 8, h) end
    end

    function W.draw(body, clock, portrait)
      local dt = mv.lastT and max(0, min(0.1, clock - mv.lastT)) or 0
      mv.lastT, st.body = clock, body
      local now = env.now and env.now() or clock
      if now - st.readAt >= REFRESH then
        st.readAt = now
        build(st)
      end
      local x, y, w, h = body[1], body[2], body[3], body[4]
      -- (the lights behind: the chosen Pokemon's types)
      local row = current()
      local types = row and pageOf(st, row).types or nil
      local c1 = types and types[1] and K.TYPE[types[1].id] or C.slate
      local c2 = types and types[2] and K.TYPE[types[2].id] or C.sky
      st.colour = c1
      if K.accentTo then K.accentTo(c1) end
      local rate = mv.coloured and 8 or 1000
      mv.coloured = true
      mv.r, mv.g, mv.b = K.approach(mv.r, c1[1] / 255, dt, rate), K.approach(mv.g, c1[2] / 255, dt, rate),
        K.approach(mv.b, c1[3] / 255, dt, rate)
      mv.r2, mv.g2, mv.b2 = K.approach(mv.r2, c2[1] / 255, dt, rate), K.approach(mv.g2, c2[2] / 255, dt, rate),
        K.approach(mv.b2, c2[3] / 255, dt, rate)
      K.backdrop(body, clock, mv.r, mv.g, mv.b, mv.r2, mv.g2, mv.b2)
      if not row then
        drawList(x + M, y + M, w - M * 2, h - M * 2, clock, dt)
      elseif portrait then
        local dh = min(h * 0.56, 132)
        drawDetail(x + M, y + M, w - M * 2, dh, clock)
        drawList(x + M, y + M + dh + GAP, w - M * 2, h - dh - M * 2 - GAP, clock, dt)
      else
        local lw = floor((w - M * 3) * 0.45)
        drawList(x + M, y + M, lw, h - M * 2, clock, dt)
        drawDetail(x + M * 2 + lw, y + M, w - M * 3 - lw, h - M * 2, clock)
      end
      K.scissor(body)
    end

    P.last = W   -- (the tests and the driver)
    return W
  end

  -- ------- in WoobOS

  -- its icon: a tuft of grass with the signal over it (window pixels)
  local function glyph(K, cx, cy, size, alpha)
    local G = K.graphics()
    G.setColor(1, 1, 1, alpha or 1)
    local r, foot = size / 2, cy + size * 0.36
    for i = -2, 2 do
      local bx, lean, tall = cx + i * r * 0.26, i * r * 0.24, r * (0.95 - math.abs(i) * 0.17)
      G.polygon("fill", bx - r * 0.14, foot, bx + r * 0.14, foot, bx + lean, foot - tall)
    end
    local w = G.getLineWidth()
    G.setLineWidth(max(1, size * 0.07))
    for i = 1, 2 do
      G.arc("line", "open", cx, cy + size * 0.02, r * (0.28 + i * 0.27), -math.pi * 0.76, -math.pi * 0.24)
    end
    G.setLineWidth(w)
  end

  P.app = {
    id = "woobnav", label = "WoobNav", glyph = glyph, color = { 40, 160, 90 }, order = 45,
    tagline = T("pad.tagline"), description = T("pad.description"), by = "WoobleSpawns",
    -- (the fallback: Kanto Gear's own WoobNav is the one to use where there is one)
    available = function() return not deps.inGear() end,
    window = P.window,
  }

  -- `stand` (tests): a stand-in for WoobOS's exports.apps
  function P.register(stand)
    if P.registered then return true end
    local ok, wos = pcall(function() return mod:find("woob_os") end)
    local apps = stand or (ok and wos and wos.exports and wos.exports.apps)
    if not (type(apps) == "table" and type(apps.register) == "function") then return false end
    local okR, done, why = pcall(apps.register, P.app)
    P.registered = okR and done == true
    if not P.registered then mod.log:warn("WoobNav: WoobOS refused the app (%s)", tostring(okR and why or done)) end
    return P.registered
  end

  mod.events:on("mod.options_changed", function(ev)
    if type(ev) == "table" and ev.mod == mod.id and ev.key == "language" then
      P.app.tagline, P.app.description = T("pad.tagline"), T("pad.description")
    end
  end)
  -- (WoobOS may load after this mod)
  mod.events:on("game.ready", function() P.register() end)
  return P
end
