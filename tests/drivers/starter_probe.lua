-- Driver: STARTER CHOICE on the game's own starter screen, in the running game. Walks to the
-- starter balls (flags set in memory), opens one, shoots the screen as it opens, mid-slide and
-- settled on a few regions, then takes the pick and checks the gift. GENERATIONS is set to
-- GEN 1-9 in memory only (the options file is never written).
--   SHOT_DIR=<dir> POKEPORT_GAME=red POKEPORT_VERSION=red STARTER_BALL=grass \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/starter_probe.lua love .
-- STARTER_EVERY=1: one settled shot per region (every_NN.png) instead, for a contact sheet.

local S_active
local function plain(text)
  if type(text) == "string" then return text end
  local out = {}
  for _, tok in ipairs(type(text) == "table" and text or {}) do
    if type(tok) == "table" then
      if tok.s then out[#out + 1] = tok.s
      elseif tok.t == "nl" or tok.t == "para" then out[#out + 1] = " / "
      elseif tok.t then out[#out + 1] = "{" .. tok.t .. (tok.n and tostring(tok.n) or "") .. "}" end
    end
  end
  return table.concat(out)
end

-- Gen 3: a new game, then Oak's Lab (FireRed / LeafGreen) with the ball script started directly
local function gen3Setup(game, log, ball)
  local U = require("tests.drivers.util")
  for _ = 1, 900 do
    if game.phase == "boot" and game.boot then break end
    U.wait(1)
  end
  game:_handleBootAction({ action = "new_game", name = "RED" })
  U.wait(180)
  local Map = require("src.core.game3.map")
  local Space = require("src.core.game3.scripting.space")
  local Flags = require("src.core.game3.scripting.flags")
  local Message = require("src.ui.game3.message")
  local version = require("src.core.GameVersion").get()
  local F = Flags.forVersion(version)
  local realShow = Message.show
  Message.show = function(text, ...)
    log("text:", plain(text))
    return realShow(text, ...)
  end
  Map.load(nil, game, "FR_OAKS_LAB", { x = 8, y = 5, facing = "up" })
  U.wait(30)
  Flags.setFlag(Space.store, Space.vm.ctx, F.IDS.FLAG_HIDE_OAK_IN_HIS_LAB, false)
  Flags.setVar(Space.store, Space.vm.ctx, F.VAR_IDS.VAR_MAP_SCENE_PALLET_TOWN_PROFESSOR_OAKS_LAB, 2)
  U.wait(10)
  -- the ball's script: an object in Oak's lab whose script opens with setvar 0x4001 = ball
  -- (0 grass, 1 water, 2 fire); addresses differ between FireRed and LeafGreen
  local want = ({ grass = 0, water = 1, fire = 2 })[ball]
  local v = os.getenv("POKEPORT_VERSION") or "firered"
  local events = dofile(v .. "/data/generated/gba/scripts/events.lua")
  local scripts = dofile(v .. "/data/generated/gba/scripts/scripts.lua")
  scripts = scripts.scripts or scripts
  local key
  local function scan(t, depth)
    if key or type(t) ~= "table" or depth > 6 then return end
    for k, val in pairs(t) do
      if type(val) == "string" and (k == "scriptKey" or k == "script") and val:match("^g3:") then
        local rows = scripts[val] and (scripts[val].rows or scripts[val].commands or scripts[val])
        for i = 1, math.min(6, type(rows) == "table" and #rows or 0) do
          local r = rows[i]
          if r.op == "setvar" and tonumber(r.var or r[1]) == 0x4001 and tonumber(r.value or r[2]) == want then
            key = val
          end
        end
      elseif type(val) == "table" then
        scan(val, depth + 1)
      end
    end
  end
  scan(events.FR_OAKS_LAB or events.maps and events.maps.FR_OAKS_LAB or events, 0)
  log("ball script", key)
  Space.vm:start(key, "up")
  return Space
end

-- Gen 3: Ruby / Sapphire / Emerald, Birch's bag opened directly (as ChooseStarter opens it).
-- The gift is the game's own: Emerald's FieldRse.giveStarter, Ruby/Sapphire's named species.
local function rseSetup(game, log, ball, version)
  local U = require("tests.drivers.util")
  for _ = 1, 900 do
    if game.phase == "boot" and game.boot then break end
    U.wait(1)
  end
  game:_handleBootAction({ action = "new_game", name = "RED" })
  U.wait(240)
  local Choose = require("src.ui.game3.rse.starter_choose")
  local Runtime = require("src.core.game3.runtime")
  Choose.open({ onDone = function(selection)
    local sess = Runtime.getSession()
    if version == "emerald" then
      require("src.core.game3.scripting.natives_field_rse").giveStarter(nil, selection, sess)
    else
      local names = { [0] = "SPECIES_TREECKO", "SPECIES_TORCHIC", "SPECIES_MUDKIP" }
      local C = require("src.core.game3.constants")
      local okC, num = pcall(function() return C.forSession and C.forSession(sess):require("species", names[selection]) end)
      if not (okC and num) then num = ({ [0] = 277, 280, 283 })[selection] end
      require("src.core.game3.party").giveMonToPlayer(sess, num, 5)
    end
    log("onDone selection", selection, "party", #(Runtime.getSession().party or {}))
  end })
  for _ = 1, 120 do
    U.wait(1)
    if S_active and S_active() then break end
  end
  U.wait(40)
  if ball == "grass" then U.tap(game, "left") U.wait(10)
  elseif ball == "water" then U.tap(game, "right") U.wait(10) end
end

local function body(game, log, dir)
  local U = require("tests.drivers.util")
  local loader = game.mods
  local ex = loader and loader.exports and loader.exports.modern_spawns
  local S = ex and ex._starter
  -- the probe's fresh save would open the first-run setup over the starter screen
  local Setup = ex and ex._setup
  if Setup then
    Setup.pending = function() return false end
    if Setup.session then Setup.close() end
    Setup.syncTrigger()
  end
  -- STARTER_THEME=dark: that look, whatever the player's
  local theme = os.getenv("STARTER_THEME")
  if theme and Setup and Setup.View then Setup.View.look.theme = function() return theme end end
  local states = {}
  for id, m in pairs(loader and loader.mods or {}) do
    if m.state == "loaded" or m.state == "active" then states[#states + 1] = id end
  end
  table.sort(states)
  log("mods loaded:", table.concat(states, " "))
  if not S then log("FAIL no STARTER CHOICE") return end
  -- STARTER_DPI=3: a canvas STARTER CHOICE makes without saying its DPI gets this scale, as on
  -- a phone's high-DPI screen (only ours: the engine's own canvases keep theirs)
  local dpi = tonumber(os.getenv("STARTER_DPI") or "")
  local dpiOn = dpi ~= nil
  if dpi then
    local newCanvas = love.graphics.newCanvas
    love.graphics.newCanvas = function(w, h, settings, ...)
      local info = debug.getinfo(2, "S")
      if dpiOn and info and tostring(info.source):find("starter_choice", 1, true) then
        local st = {}
        for k, v in pairs(type(settings) == "table" and settings or {}) do st[k] = v end
        if st.dpiscale == nil then st.dpiscale = dpi end
        return newCanvas(w, h, st, ...)
      end
      return newCanvas(w, h, settings, ...)
    end
    log("high DPI: STARTER CHOICE's canvases default to", dpi)
  end
  -- the performance monitor's overlay (a dev mod) off: it polls F3 being held
  if loader.mods and loader.mods.performance_monitor then
    local isDown = love.keyboard.isDown
    love.keyboard.isDown = function(k, ...) if k == "f3" then return true end return isDown(k, ...) end
    U.wait(3)
    love.keyboard.isDown = isDown
    U.wait(2)
  end
  -- GEN 1-9 (+ GENERATION X when STARTER_GENX=1), in memory
  local opts = loader.modOptions or {}
  loader.modOptions = opts
  opts.modern_spawns = opts.modern_spawns or {}
  opts.modern_spawns.max_generation = os.getenv("STARTER_GENS") or "9"
  -- STARTER_ONLY=3: CUSTOM with that one generation on
  local only = tonumber(os.getenv("STARTER_ONLY") or "")
  if only then
    opts.modern_spawns.max_generation = "custom"
    for g = 1, 9 do opts.modern_spawns["gen_" .. g] = g == only end
  end
  -- STARTER_NOPACK=1: Gen 3 pictures from the engine's own frontPic (a fresh copy of the
  -- module, which no sprite pack has wrapped), standing in for a player without the pack
  if os.getenv("STARTER_NOPACK") == "1" and S.generation == 3 then
    local name = "src.core.game3.pokemon"
    local live = package.loaded[name]
    package.loaded[name] = nil
    local okF, fresh = pcall(require, name)
    package.loaded[name] = live
    if okF and type(fresh) == "table" then
      for k, v in pairs(live) do if fresh[k] == nil then fresh[k] = v end end
      live.frontPic = function(species, form, shiny, personality)
        return fresh.frontPic(species, form, shiny, personality)
      end
      log("no sprite pack: frontPic is the engine's own")
    else
      log("STARTER_NOPACK failed", tostring(fresh))
    end
  end
  opts.modern_spawns.gen_x = os.getenv("STARTER_GENX") == "1"
  opts.modern_spawns.starter_choice = "on"
  -- STARTER_NOOMNI=1: OmniUI's overlay off (in memory)
  if os.getenv("STARTER_NOOMNI") == "1" then
    opts.omni_ui = opts.omni_ui or {}
    opts.omni_ui.overlay = false
  end
  if game.save and game.save.options and game.save.options.modOptions then
    game.save.options.modOptions.modern_spawns = opts.modern_spawns
  end
  ex.invalidate()
  local ball = os.getenv("STARTER_BALL") or "grass"
  local list = S.list(ball)
  local names = {}
  for i, e in ipairs(list or {}) do names[i] = e.gen .. ":" .. tostring(e.name) end
  log("version", tostring(S.version()), "cart region", S.cartRegion(), "list", table.concat(names, " "))
  -- STARTER_MEASURE=1 (Gen 3, with STARTER_DPI): every starter's centring offset measured by the
  -- real View.measure at DPI 1 and at STARTER_DPI; they must match. Ends the run.
  if os.getenv("STARTER_MEASURE") == "1" then
    local okP, Pokemon = pcall(require, "src.core.game3.pokemon")
    local bad, n = 0, 0
    S.View.useRestBox = false
    for _, b in ipairs({ "grass", "fire", "water" }) do
      for _, e in ipairs(S.list(b) or {}) do
        local okF, pic = pcall(Pokemon.frontPic, e.species, nil, false, 0x8000, "overworld")
        local img = okP and okF and type(pic) == "table" and pic.image
        if img then
          dpiOn = false
          S.View.measure(img, "dpi1:" .. e.species)
          dpiOn = dpi ~= nil
          S.View.measure(img, "dpiN:" .. e.species)
          local a = S.View.offsetOf(nil, "dpi1:" .. e.species)
          local z = S.View.offsetOf(nil, "dpiN:" .. e.species)
          n = n + 1
          if a ~= z then bad = bad + 1 end
          log(string.format("measure %-6s gen %-2s %-12s dpi1 %3s dpi%s %3s %s", b, tostring(e.gen),
            tostring(e.name), tostring(a), tostring(dpi), tostring(z), a == z and "ok" or "MISMATCH"))
        else
          log("measure", b, tostring(e.name), "no picture")
        end
      end
    end
    log("measure done:", n, "pictures,", bad, "mismatches")
    log("DONE")
    return
  end

  local gen = S.generation
  local SPECIES = { red = { grass = "BULBASAUR", fire = "CHARMANDER", water = "SQUIRTLE" } }
  if gen == 1 then
    local save = game.save
    save.player.name = (save.player.name and save.player.name ~= "") and save.player.name or "RED"
    save.party = {}
    save.flags.EVENT_FOLLOWED_OAK_INTO_LAB = true
    save.flags.EVENT_FOLLOWED_OAK_INTO_LAB_2 = true
    save.flags.EVENT_GOT_STARTER = nil
    save.objectToggles = save.objectToggles or {}
    save.objectToggles.OAKS_LAB = save.objectToggles.OAKS_LAB or {}
    local tog = save.objectToggles.OAKS_LAB
    tog.OAKSLAB_OAK1, tog.OAKSLAB_OAK2, tog.OAKSLAB_RIVAL = true, false, true
    tog.OAKSLAB_CHARMANDER_POKE_BALL, tog.OAKSLAB_SQUIRTLE_POKE_BALL, tog.OAKSLAB_BULBASAUR_POKE_BALL = true, true, true
    -- the balls: CHARMANDER (6,3), SQUIRTLE (7,3), BULBASAUR (8,3); stand below, face up
    local col = ({ fire = 6, water = 7, grass = 8 })[ball]
    U.teleport(game, "OAKS_LAB", col, 4, "up")
    U.wait(30)
    U.tap(game, "a")
  elseif gen == 2 then
    local w = game.world
    U.wait(45)
    w.mapScenes.ELMS_LAB = 1
    local col = ({ fire = 6, water = 7, grass = 8 })[ball]
    w:setMap("ELMS_LAB", col, 4, "up")
    U.wait(20)
    local realShow = w.showText
    w.showText = function(self, body, ...)
      log("text:", (tostring(body):gsub("\n", " / ")))
      return realShow(self, body, ...)
    end
    U.tap(game, "a")
  elseif S.cartRegion() == 3 then
    S_active = function() return S.active end
    rseSetup(game, log, ball, S.version())
  else
    gen3Setup(game, log, ball)
  end

  -- the picker opens with the page
  for _ = 1, 600 do
    if S.active then break end
    U.wait(1)
  end
  if not S.active then log("FAIL the picker never opened") return end
  log("opened on", S.active:entry().name)
  if os.getenv("STARTER_EVERY") == "1" then
    -- one settled shot per entry, in list order (a contact sheet's frames), then stop
    local n = S.active:count()
    -- each species' offset from the sprite pack's restBox beside the sampled one (a pixel or two apart)
    local V, measure = S.View, S.View.measure
    V.measure = function(img, key)
      measure(img, key)
      if img and key ~= nil then
        V.useRestBox = false
        measure(img, "sampled:" .. tostring(key))
        V.useRestBox = true
      end
    end
    local function offsets(key)
      local own = V.offsetOf(nil, key)
      V.useRestBox = false
      local sampled = V.offsetOf(nil, "sampled:" .. tostring(key))
      V.useRestBox = true
      return ("offset %s sampled %s"):format(tostring(own), tostring(sampled))
    end
    -- frames step faster than the clock here, and the page masks HT / WT and its text while
    -- the cry plays (real time): wait for the clock, then for the cry to end
    local function settle()
      local t0 = love.timer.getTime()
      repeat U.wait(1) until love.timer.getTime() - t0 > 1.2
      for _ = 1, 600 do
        local top = game.stack and game.stack.states and game.stack.states[#game.stack.states]
        local crying = top and top.crying and top:crying()
        if not crying and (top == nil or (top.picDelay or 0) <= 0) then break end
        U.wait(1)
      end
      U.wait(2)
    end
    settle()
    for i = 1, n do
      local e = S.active:entry()
      log(("every %02d %s %s"):format(i, e.name, offsets(S.generation == 2 and e.id or e.species)))
      U.shot(game, dir .. ("/every_%02d.png"):format(i))
      if i < n then U.tap(game, "down") settle() end
    end
    return
  end
  -- STARTER_LANG=ja: the words in that language (in memory)
  if os.getenv("STARTER_LANG") then S.T.set(os.getenv("STARTER_LANG")) end
  U.wait(4)
  U.shot(game, dir .. "/01_opening.png")
  U.wait(80)
  U.shot(game, dir .. "/02_own.png")
  -- the keys by touch, and what a frame of the look costs
  if S.View.keysLive then
    local function tapOn(r)
      return loader.hooks:call("input.pointer", function() return false end, game,
        { phase = "pressed", x = r[1] + r[3] / 2, y = r[2] + r[4] / 2 })
    end
    local before = S.active.idx
    local okD, d = pcall(tapOn, S.View.hits.down)
    local mid = S.active.idx
    U.wait(20)
    local okU, u = pcall(tapOn, S.View.hits.up)
    log("tap down", tostring(okD and d), before, "->", mid, "tap up", tostring(okU and u), "->", S.active.idx)
    U.wait(60)
    local draw, t, n = S.View.draw, 0, 0
    collectgarbage() collectgarbage("stop")
    local kb = 0
    S.View.draw = function(...)
      local k0, t0 = collectgarbage("count"), love.timer.getTime()
      draw(...)
      t, n, kb = t + love.timer.getTime() - t0, n + 1, kb + collectgarbage("count") - k0
    end
    U.wait(60)
    S.View.draw = draw
    collectgarbage("restart")
    log(string.format("the look: %.2f ms, %.2f KB a frame", t / math.max(1, n) * 1000, kb / math.max(1, n)))
  end
  U.tap(game, "down")
  U.wait(1)
  -- the slide, frozen part way (a screenshot frame outlasts it)
  local p0 = S.active
  if p0 then
    S.setClock(function() return p0.changedAt + 0.06 end)
    local top = game.stack and game.stack.states[#game.stack.states]
    log("slide", p0:slide(), "prevImg", tostring(p0.prevImg), "own draw", tostring(rawget(top or {}, "draw")),
      "top", tostring(top and top.species))
    U.shot(game, dir .. "/03_mid_slide.png")
    S.setClock(function() return love.timer.getTime() end)
  end
  U.wait(30)
  log("after down:", S.active and S.active:entry().name)
  U.shot(game, dir .. "/04_next.png")
  for i = 1, 3 do U.tap(game, "down") U.wait(20) end
  U.wait(30)
  log("after 3 more:", S.active and S.active:entry().name)
  U.shot(game, dir .. "/05_further.png")
  U.tap(game, "up")
  U.wait(40)
  local pick = S.active and S.active:entry()
  log("picking", pick and pick.name)
  U.shot(game, dir .. "/06_pick.png")
  if gen == 3 and S.version() ~= "emerald" and S.version() ~= "ruby" and S.version() ~= "sapphire" then
    -- the animation: how many different frames the window shows over 1.5 s
    local MonPic = require("src.ui.game3.mon_pic")
    local seen, n = {}, 0
    for _ = 1, 90 do
      U.wait(1)
      local img = MonPic._img
      if img and not seen[img] then seen[img] = true n = n + 1 end
    end
    log("frames shown in 1.5 s:", n)
    U.shot(game, dir .. "/06b_pick_later.png")
  end
  -- close the page / the picture (A), then YES
  local shotConfirm = false
  for _ = 1, 6 do
    if not S.active then break end
    U.tap(game, "a")
    U.wait(20)
    if S.cartRegion() == 3 and S.generation == 3 and not shotConfirm then
      local Choose = require("src.ui.game3.rse.starter_choose")
      for _ = 1, 90 do
        local sc = Choose.active()
        if sc and sc.state == "confirm" then break end
        U.wait(1)
      end
      local sc = Choose.active()
      if sc and sc.state == "confirm" then
        shotConfirm = true
        U.wait(20)
        U.shot(game, dir .. "/06c_confirm.png")
      end
    end
  end
  U.wait(30)
  U.shot(game, dir .. "/07_question.png")
  local seen = {}
  local function texts()
    for _, st in ipairs(game.stack and game.stack.states or {}) do
      if type(st) == "table" and type(st.pages) == "table" then
        local out = {}
        for _, page in ipairs(st.pages) do
          for _, line in ipairs(type(page) == "table" and page or { page }) do out[#out + 1] = tostring(line) end
        end
        local t = table.concat(out, " / ")
        if t ~= "" and not seen[t] then seen[t] = true log("text:", t) end
      end
    end
  end
  local function party()
    if gen == 3 then
      local s = require("src.core.game3.runtime").getSession()
      return s and s.party or {}
    end
    return game.save.party or {}
  end
  for _ = 1, 40 do
    texts()
    U.tap(game, "a")
    U.wait(15)
    if #party() > 0 then break end
  end
  if gen >= 2 then
    -- NO to a nickname (B) and on
    for _ = 1, 30 do U.tap(game, "b") U.wait(10) end
  end
  local mon = party()[1]
  log("party[1]", mon and (mon.species or mon.speciesId), "saved pick", tostring(ex.starter() and ex.starter().species))
  -- NO to a nickname, then on through the rival's pick
  if gen == 3 then
    for _ = 1, 60 do U.tap(game, "b") U.wait(12) end
    U.shot(game, dir .. "/08_after.png")
    log("DONE")
    return
  end
  for _ = 1, 20 do texts() U.tap(game, "a") U.wait(10) if game.stack:top() and game.stack:top().choice then break end end
  U.tap(game, "down") U.wait(4) U.tap(game, "a") U.wait(10)
  for _ = 1, 40 do texts() U.tap(game, "a") U.wait(12) end
  U.shot(game, dir .. "/08_after.png")
  log("DONE")
end

-- Gold/Silver/Crystal's Game2 has no visible / focus handlers (see the engine's
-- tests/drivers/gold_starter_pic.lua): a window event would end the run
if os.getenv("POKEPORT_GAME") and os.getenv("POKEPORT_GAME"):match("^[gsc]") then
  function love.visible() end
  function love.focus() end
end

return function(game)
  local dir = os.getenv("SHOT_DIR") or "/tmp/starter"
  os.execute('mkdir -p "' .. dir .. '" 2>/dev/null')
  local logFile = io.open(dir .. "/driver.log", "w")
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local line = table.concat(parts, " ")
    print("[driver]", line)
    if logFile then logFile:write(line, "\n"); logFile:flush() end
  end
  local ok, err = xpcall(function() body(game, log, dir) end, debug.traceback)
  if not ok then log("DRIVER ERROR:", tostring(err)) end
  if logFile then logFile:close() end
  love.event.quit()
end
