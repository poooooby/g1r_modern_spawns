-- Standalone: luajit mods/modern_spawns/tests/woobpad_test.lua (from the gen1recomp root; a game that
-- isn't imported is skipped). The WoobNav as a WoobOS app (src/woobnav/pad.lua), on a game of each
-- generation: registered through WoobOS's app API, away where Kanto Gear shows the WoobNav, its list and
-- every page of every row built and drawn on a stand-in kit, buttons, taps and scrolling, read only.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")

-- a stand-in for WoobOS's kit: every call answered, the texts and hits kept
local function kit()
  local K = { texts = {}, hits = {}, sc = 2, UI = {} }
  K.TYPE = setmetatable({}, { __index = function() return { 100, 120, 140 } end })
  local font = { getWrap = function(_, s, w) return w, { s } end, getHeight = function() return 8 end }
  local function put(s) assert(type(s) == "string", "a text is a string") K.texts[#K.texts + 1] = s end
  function K.R(x, y, w, h) return { x, y, w, h } end
  function K.text(s) put(s) end
  function K.bold(s) put(s) end
  function K.width(s, size) return #s * size * 0.5 end
  function K.fit(_, size, w) assert(w > 0, "room for the text") return size end
  function K.font() return font end
  function K.tap(h) return h end
  function K.lineH(size) return size end
  function K.tabH(h) return h end
  function K.approach(_, target) return target end
  function K.typeBadge(name) put(name) return 12 end
  function K.addHit(b, kind, arg) K.hits[#K.hits + 1] = { b, kind, arg } end
  function K.segmented(_, _, _, _, sel, _, a1, l1, a2, l2, a3, l3)
    K.sel = sel
    put(l1) put(l2) put(l3)
    K.hits[#K.hits + 1] = { nil, "win", a1 } K.hits[#K.hits + 1] = { nil, "win", a2 } K.hits[#K.hits + 1] = { nil, "win", a3 }
  end
  return setmetatable(K, { __index = function(_, k)
    if k == "textScale" then return function() return 1 end end
    return function() end
  end })
end

local GAMES = {
  { gen = 1, name = "red", map = "ROUTE_1", load = function()
    local D = require("src.core.Data")
    D:load()
    return D
  end },
  { gen = 2, name = "crystal", map = "ROUTE_32", load = function()
    local d = H.gen2Data("crystal")
    if d then d.gen2Pokedex = dofile("crystal/data/generated/pokedex.lua") end
    return d
  end },
  { gen = 3, name = "emerald", map = "EM_ROUTE102", load = function() return H.gen3Data("emerald") end },
  { gen = 4, name = "heartgold", map = "ROUTE_30", load = function() return H.gen4Data("heartgold") end },
  { gen = 4, name = "soulsilver", map = "ROUTE_30", load = function() return H.gen4Data("soulsilver") end },
  { gen = 5, name = "black", map = "ZONE_155", load = function() return H.gen5Data("black") end },
  { gen = 5, name = "white", map = "ZONE_155", load = function() return H.gen5Data("white") end },
}
local only = os.getenv("MS_ONLY")

for _, G in ipairs(GAMES) do
  local ok, data, game = pcall(G.load)
  if only and only ~= G.name then -- (one game alone)
  elseif not ok or not data then print("[skip] " .. G.name .. " is not imported")
  else
    local tag = G.name .. ": "
    local run = T.sdk.loadMods({ "mods/modern_spawns" }, { data = data, generation = G.gen, version = G.name })
    T.eq(#run.errors, 0, tag .. "loads clean (" .. tostring(run.errors[1]) .. ")")
    local loader = run.loader
    if G.gen > 3 then
      loader.game, game.mods, game.data = game, loader, data
      if G.gen == 4 then
        game.dialogue = require("src.core.game4.Dialogue").new(game.cart)
        game.player.caught = {}
      else game.player = require("src.core.game5.Profile").new("boy", "Hilbert") end
    else
      local _, g = H.manager(loader)
      g.data = data
    end
    loader.modSave.modern_spawns = { seed = "WOOBPAD" }
    loader.modOptions.modern_spawns = { time_of_day = "prefer", spawn_mode = "complete" }
    local ex = loader.exports.modern_spawns
    local P = ex._woobpad
    T.check(P ~= nil and not P.registered, tag .. "without WoobOS nothing registers")

    local got
    T.eq(P.register({ register = function(app) got = app return true end }), true, tag .. "registers with WoobOS")
    T.eq(got.id, "woobnav", tag .. "as woobnav")
    T.eq(got.available({}), true, tag .. "there while Kanto Gear isn't")
    if G.gen < 4 and ex._woobnav then
      ex._woobnav.registered = true
      T.eq(got.available({}), false, tag .. "away where Kanto Gear shows it")
      ex._woobnav.registered = false
    end

    loader.events:emit("map.entered", { mapId = G.map })
    local here = ex.encounters()
    local mons = 0
    for _, s in ipairs(here.sections) do mons = mons + #s.mons end
    T.check(mons > 0, tag .. "wild Pokemon on " .. tostring(here.mapId))

    local K, clock = kit(), 0
    local pics, numbers = 0, true
    local function pic(sp)
      pics = pics + 1
      if G.gen > 2 and type(sp) ~= "number" then numbers = false end
      return true
    end
    local win = got.window({}, { K = K, now = function() return clock end, se = function() end, monIcon = pic, monPic = pic })
    local st = win.state
    local shown = 0
    for _, r in ipairs(st.rows) do if not r.head then shown = shown + 1 end end
    T.eq(shown, mons, tag .. "every one of them in the list")
    T.check(st.rows[1].head and st.cursor == 2, tag .. "the first Pokemon chosen, under its method")

    local function draw(portrait)
      K.texts, K.hits = {}, {}
      clock = clock + 0.02
      win.draw(portrait and { 0, 12, 146, 236 } or { 0, 12, 240, 120 }, clock, portrait)
      return table.concat(K.texts, "|")
    end
    local bad, seenText, seenStats, lines = nil, 0, 0, 0
    local steps = 0
    repeat
      local row = st.rows[st.cursor]
      for tab = 1, 3 do
        for _, upright in ipairs({ false, true }) do
          local okD, text = pcall(draw, upright)
          if not okD then bad = row.name .. ": " .. tostring(text) end
          if okD and not text:find(row.name, 1, true) then bad = row.name .. ": not on its page" end
        end
        win.input(nil, { right = true })
      end
      local pg = st.pages[row.id]
      if #pg.text > 24 then seenText = seenText + 1 end
      if #pg.stats >= 5 and pg.stats[1].value > 0 then seenStats = seenStats + 1 end
      if #pg.here == 0 then bad = row.name .. ": met nowhere" end
      if #pg.types == 0 then bad = row.name .. ": no type" end
      if #pg.line > 1 then lines = lines + 1 end
      local at = st.cursor
      win.input(nil, { down = true })
      steps = steps + 1
    until st.cursor == at or steps > 200
    T.eq(bad, nil, tag .. "every row's three pages, wide and upright")
    T.eq(steps, mons, tag .. "Down walks every row, over the methods' names")
    T.eq(seenStats, mons, tag .. "with their stats")
    T.check(lines > 0, tag .. "evolution lines")
    T.check(pics > 0 and numbers, tag .. "pictures asked for as WoobOS knows them")
    if G.gen >= 4 or G.gen == 2 then T.eq(seenText, mons, tag .. "with their Pokedex words") end
    if os.getenv("MS_SHOW") then
      st.tab = 1
      print(draw(false))
    end

    T.eq(win.input(nil, {}), false, tag .. "B is WoobOS's: it closes the window")
    draw()
    local hit
    for _, h in ipairs(K.hits) do if type(h[3]) == "number" and h[3] < 9000 and h[3] ~= st.cursor then hit = h[3] end end
    if hit then
      win.tap(hit)
      T.eq(st.cursor, hit, tag .. "a tap chooses a row")
    end
    win.tap(9002)
    T.eq(st.tab, 2, tag .. "a tap turns the page")
    win.scroll(9999)
    T.eq(st.top, 0, tag .. "scrolling stops at the top")
    win.scroll(-9999)
    draw()
    T.eq(st.top, math.max(0, #st.rows - st.visible), tag .. "...and at the foot, where the hand left it")
    -- the time of day may turn while it is open: read again, the same row chosen
    local key = st.key
    clock = clock + 5
    draw()
    T.eq(st.key, key, tag .. "read again, the same one stays chosen")

    local after = ex.encounters()
    local same = #after.sections == #here.sections
    for i, s in ipairs(after.sections) do
      for j, m in ipairs(s.mons) do
        local o = here.sections[i] and here.sections[i].mons[j]
        same = same and o ~= nil and o.id == m.id and o.chance == m.chance
      end
    end
    T.check(same, tag .. "read only: the map's Pokemon are the same after")
    run.release()
  end
end

T.finish("modern_spawns WoobNav on WoobPad")
