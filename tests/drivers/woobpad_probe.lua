-- Driver: the WoobNav on WoobPad (src/woobnav/pad.lua) in the running game, with WoobOS installed: the
-- home screen with its icon, the app on a route, its three pages, scrolled, in each of WoobOS's themes;
-- real key presses and a real click. Run it on a sandbox (it never saves).
--   SHOT_DIR=<dir> POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/woobpad_probe.lua love .
-- DS_SIZE=540x1100: that window ; PAD_MAP: another map
return function(game)
  local dir = assert(os.getenv("SHOT_DIR"), "SHOT_DIR")
  local U = dofile("tests/drivers/util.lua")
  local out = assert(io.open(dir .. "/driver.log", "w"))
  local function log(...)
    local t = { ... }
    for i = 1, select("#", ...) do t[i] = tostring(t[i]) end
    out:write(table.concat(t, " "), "\n")
    out:flush()
  end
  local function rt(sec)
    local t0 = love.timer.getTime()
    repeat U.wait(1) until love.timer.getTime() - t0 >= sec
  end
  local n = 0
  local function shot(name)
    n = n + 1
    U.shot(game, ("%s/%02d_%s.png"):format(dir, n, name))
  end
  local function check(ok, what) log(ok and "ok  " or "FAIL", what) end
  local ok, err = xpcall(function()
    local w, h = (os.getenv("DS_SIZE") or ""):match("^(%d+)x(%d+)$")
    if w then
      love.window.setMode(tonumber(w), tonumber(h), { resizable = true })
      if love.resize then love.resize(tonumber(w), tonumber(h)) end
    end
    U.wait(20)
    local ex = game.mods.exports
    local api, wos = ex.modern_spawns, ex.woob_os
    if not (api and wos) then return log("FAIL WoobleSpawns or WoobOS is not loaded") end
    local gen = api.generation()
    local ds = gen > 3
    game.mods.modOptions.modern_spawns = { enabled = "on", max_generation = ds and not ex.national_dex_gen3 and tostring(gen) or "9",
                                           spawn_mode = "complete", time_of_day = "prefer" }
    local want = os.getenv("PAD_MAP") or (gen == 4 and "ROUTE_32" or nil)
    local p
    if gen == 5 then
      local Identity = require("src.core.game5.Identity")
      game.writeOptions = function() return true end
      p = require("src.core.game5.Profile").new("boy", "Hilbert")
      p.stage, p.starter, p.balls = 5, 495, 5
      p.party[1] = Identity.gift(game.battle, p, 495, 40)
      Identity.met(game, p, p.party[1])
      game.player, game.script = p, nil
      game:place({ map = "route", x = 788, y = 732, dir = "right" })
      require("src.mods.Runtime").emit("save.loaded", { game = game })
      rt(1.5)
    elseif ds then
      local Ids = require("src.mods.gen4.Ids")
      local Roster = require("src.core.game4.battle.Roster")
      p = require("src.core.game4.Profile").new(0, "Ethan")
      p.starter, p.level, p.delivered, p.eggReturned, p.dex, p.gear = 155, 50, true, true, true, true
      p.party = { { species = 155, level = 50, moves = { 33 }, pp = { ["33"] = 35 } } }
      p.map, p.x, p.z, p.dir = Ids.mapNumber(want), 0, 0, "down"
      local x0, z0, x1, z1 = game.world:bounds(p.map)
      p.x, p.z = math.floor((x0 + x1) / 2), math.floor((z0 + z1) / 2)
      Roster.prepare(game.cart, p)
      game.battle, game.title, game.player = nil, nil, p
      game:place()
      rt(1)
    else
      for _ = 1, 900 do
        if (game.phase == "boot" and game.boot) or game.phase == "play" then break end
        U.wait(1)
      end
      if game.phase == "boot" and game._handleBootAction then
        game:_handleBootAction({ action = "new_game", name = "DEX", gender = 0 })
      end
      rt(2)
      game.mods.events:emit("map.entered", { mapId = want })
    end
    -- (every other Pokemon of the first list caught)
    local here = api.encounters()
    for i, s in ipairs(ds and here.sections or {}) do
      if i == 1 then for j, m in ipairs(s.mons) do
        if j % 2 == 1 then
          local rec = api.profileOf(m.id)
          p.caught = p.caught or {}
          p.caught[tostring(rec.dex)] = true
        end
      end end
    end
    local pad, Sh, K = wos._test.watch, wos._test.shell, wos._test.kit
    check(api._woobpad.registered, "registered with WoobOS")
    -- (a new save's first-run setup: put away, as a player would have before opening WoobPad)
    local Setup = api._setup
    if Setup then
      log("the setup was open first:", Setup.session ~= nil)
      Setup.pending = function() return false end
      if Setup.session then Setup.close() rt(0.4) end
    end
    Sh.openWatch(p, {})
    rt(1)
    check(pad.isOpen(), "WoobPad open")
    shot("home")
    pad.launchApp("woobnav")
    rt(1)
    shot("app")
    local function state() return api._woobpad.last and api._woobpad.last.state end
    local st = state()
    check(st ~= nil and st.enc.mapId == here.mapId, "the app shows " .. tostring(st and st.place))
    if not st.cursor then
      shot("nobody")
      check(#here.sections == 0, "nobody lives here")
      return log("done")
    end
    local at = st.cursor
    U.tap(game, "down") rt(0.4)
    check(st.cursor == at + 1, "Down: the next one")
    U.tap(game, "right") rt(0.6)
    check(st.tab == 2, "Right: STATS")
    shot("stats")
    U.tap(game, "right") rt(0.6)
    shot("evolves")
    U.tap(game, "right") rt(0.3)
    -- a click on the last row in view
    local hit
    for _, h in ipairs(K.hits) do if h.kind == "win" and type(h.arg) == "number" and h.arg < 9000 then hit = h end end
    local row, x, y = hit.arg, hit[1] + hit[3] / 2, hit[2] + hit[4] / 2
    game:mousepressed(x, y, 1) U.wait(2) game:mousereleased(x, y, 1)
    rt(0.6)
    check(st.cursor == row, "a click chooses a row")
    shot("clicked")
    for _ = 1, #st.rows do U.tap(game, "down") U.wait(2) end
    rt(0.8)
    check(st.cursor == #st.rows, "Down to the last one")
    shot("foot")
    -- (WoobOS sets its theme each frame: held here)
    local set = K.setTheme
    for _, theme in ipairs({ "light", "dark", "retro" }) do
      K.setTheme = function() set(theme) end
      rt(0.6)
      shot(theme)
    end
    K.setTheme = set
    -- (twice: the kit's pools grow the first time)
    for pass = 1, 2 do
      rt(0.2)
      collectgarbage() collectgarbage("stop")
      local before = collectgarbage("count")
      for _ = 1, 50 do api._woobpad.last.draw(st.body, love.timer.getTime(), false) end
      local kb = (collectgarbage("count") - before) / 50
      collectgarbage("restart")
      if pass == 2 then log("garbage a draw", ("%.2f KB"):format(kb)) end
    end
    U.tap(game, "b") rt(0.8)
    check(pad.isOpen(), "B: back on the home screen")
    log("done")
  end, debug.traceback)
  if not ok then log("FAIL", err) end
  out:close()
  love.event.quit()
end
