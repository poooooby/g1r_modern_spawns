-- Driver: the WoobNav in Kanto Gear in the running game on HeartGold / SoulSilver / Black / White:
-- opened from the Gear's Store on a route, its list, a summary and its pages by real touches, light and
-- dark, in COMBINED (side, stacked, overlay) and FULLSCREEN; walking on with it open; a battle hands the
-- screen to the Gear and it comes back after; closed, the Gear resumes. Saves nothing: a sandbox only.
--   SHOT_DIR=<dir> POKEPORT_GAME=black POKEPORT_VERSION=black \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/woobnav_ds_probe.lua love .
-- NAV_MAP: another map (Gen 4: its id)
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
  local function check(ok, ...) log(ok and "ok  " or "FAIL", ...) return ok end
  local function rt(sec)
    local t0 = love.timer.getTime()
    repeat U.wait(1) until love.timer.getTime() - t0 >= sec
  end
  local n = 0
  local function shot(name)
    n = n + 1
    U.shot(game, ("%s/%02d_%s.png"):format(dir, n, name))
  end
  local ok, err = xpcall(function()
    U.wait(20)
    local ex = game.mods.exports
    local api, gear = ex.modern_spawns, ex.kanto_gear
    if not (api and gear) then return log("FAIL WoobleSpawns or Kanto Gear is not loaded") end
    local N = api._woobnav
    if not check(N and N.registered, "in Kanto Gear's Store") then return end
    check(not api._woobpad.registered or not api._woobpad.app.available({}), "no second one on the WoobPad")
    local opts = game.mods.modOptions
    opts.modern_spawns = { enabled = "on", max_generation = ex.national_dex_gen3 and "9" or "5",
                           spawn_mode = "complete", time_of_day = "prefer" }
    opts.kanto_gear = opts.kanto_gear or {}
    opts.kanto_gear.display_mode, opts.kanto_gear.combined_layout = "combined", "side"
    game.writeOptions = function() return true end
    local four = api.generation() == 4
    local p
    if four then
      local Ids = require("src.mods.gen4.Ids")
      local Roster = require("src.core.game4.battle.Roster")
      p = require("src.core.game4.Profile").new(0, "Ethan")
      p.starter, p.level, p.delivered, p.eggReturned, p.dex, p.gear = 155, 50, true, true, true, true
      p.party = { { species = 155, level = 50, moves = { 33 }, pp = { ["33"] = 35 } } }
      p.map, p.dir = Ids.mapNumber(os.getenv("NAV_MAP") or "ROUTE_32"), "down"
      local x0, z0, x1, z1 = game.world:bounds(p.map)
      p.x, p.z = math.floor((x0 + x1) / 2), math.floor((z0 + z1) / 2)
      Roster.prepare(game.cart, p)
      game.battle, game.title, game.player = nil, nil, p
      game:place()
    else
      local Identity = require("src.core.game5.Identity")
      p = require("src.core.game5.Profile").new("boy", "Hilbert")
      p.stage, p.starter, p.balls = 5, 495, 5
      p.party[1] = Identity.gift(game.battle, p, 495, 40)
      Identity.met(game, p, p.party[1])
      game.player, game.script = p, nil
      game:place({ map = "route", x = 788, y = 732, dir = "right" })
    end
    require("src.mods.Runtime").emit("save.loaded", { game = game })
    rt(1.5)
    if api._setup then
      api._setup.pending = function() return false end
      if api._setup.session then api._setup.close() rt(0.4) end
    end
    -- (the Gear's own modules, as its Store reaches them)
    local up = {}
    for i = 1, 60 do
      local name, v = debug.getupvalue(gear.modules.register, i)
      if not name then break end
      up[name] = v
    end
    local M, RT = up.M, up.displayRuntime
    -- (its first-run screen, answered)
    if RT.displaySetupModal then
      log("the Gear's display setup was open")
      RT.displaySetupModal = nil
    end
    rt(0.5)
    shot("gear")
    log("the Gear is active:", tostring(RT.session.active), "in the Store:", tostring(RT.storeById.woobnav and not RT.storeById.woobnav.hidden))
    local function walks()
      local x, y, z = p.x, p.y, p.z
      for _, key in ipairs({ "right", "left", "up", "down" }) do
        game:keypressed(key, false, key) rt(0.6) game:keyreleased(key, key) rt(0.3)
        if p.x ~= x or p.y ~= y or p.z ~= z then return true end
      end
      return false
    end
    log("walks before it opens:", tostring(walks()))
    check(RT.storeById.woobnav and RT.storeById.woobnav.hidden == false, "offered for this game")
    local okI, errI = pcall(RT.setPackageInstalled, "woobnav", true)
    log("installed", tostring(okI), tostring(errI))
    check(M.open("woobnav") == true, "opened from the Gear")
    rt(0.8)
    local D = N.Display
    log("display", D.state.mode, D.state.style, "rows", #N.state.rows, "at", tostring(N.state.model and N.state.model.title))
    check(D.state.mode == "split" and D.state.rect ~= nil, "on the window, beside the game")
    check(M.anyShown(), "the Gear stands down")
    check(#N.state.rows > 0, "the map's Pokemon")
    shot("side_area")
    -- a real touch in the WoobNav, where its view has `target` (a held mouse is read from the hardware)
    local function click(target)
      local r = D.state.rect
      for y = 2, 214, 3 do
        for x = 2, 238, 3 do
          if N.View.hit(N.state.screen, x, y, N.state.model) == target then
            local wx, wy = r.x + (x + 3) * r.scale, r.y + (y + 3) * r.scale
            game:touchpressed("nav", wx, wy, 0, 0, 1) U.wait(2) game:touchreleased("nav", wx, wy, 0, 0, 1)
            rt(0.4)
            return true
          end
        end
      end
      return false
    end
    check(click("card:1") and N.state.screen == "summary", "a touch opens a summary:", N.state.selected)
    log("here", #(N.state.here or {}), "no.", N.state.summary.dex, "types", table.concat(N.state.summary.types, "/"),
      "abilities", table.concat(N.state.summary.abilities, "/"), "total", N.state.summary.total)
    shot("side_summary")
    check(click("tab:stats") and N.state.tab == "stats", "STATS")
    shot("side_stats")
    N.Art.setDark(true) D.dirty = true rt(0.2)
    shot("side_dark")
    N.Art.setDark(false) D.dirty = true
    check(click("back") and N.state.screen == "area", "back to the list")
    if #N.state.rows > 6 then
      check(click("next") and N.state.page == 2, "the next page")
      shot("side_page2")
      click("prev")
    end
    -- the buttons are still the game's
    check(walks(), "the player walks with it open")
    for _, o in ipairs({ { "combined", "stacked" }, { "combined", "overlay" }, { "fullscreen" } }) do
      opts.kanto_gear.display_mode, opts.kanto_gear.combined_layout = o[1], o[2]
      rt(0.5)
      shot(o[2] or o[1])
    end
    opts.kanto_gear.display_mode, opts.kanto_gear.combined_layout = "combined", "side"
    rt(0.3)
    -- a battle: the Gear's, then the list again
    if four then
      game.battle = require("src.core.game4.battle.Encounter").new(game.cart, p, 19, 5, function() game.battle = nil end)
    else
      game.script = coroutine.create(function()
        game:fight("wild", { mon = require("src.core.game5.Identity").wild(game.battle, p, 504, 5, nil, { lead = {} }) })
      end)
      assert(coroutine.resume(game.script))
    end
    for _ = 1, 600 do if N.inBattle() then break end U.wait(1) end
    rt(1.5)
    check(N.inBattle() and N.isOpen() and not N.shown() and D.state.mode == "off", "a battle: the Gear has the screen")
    shot("battle")
    if four then game.battle = nil else game.battle.message, game.battle.mode, game.battle.result = "", "done", "win" end
    for _ = 1, 900 do if N.shown() then break end U.wait(1) end
    rt(1)
    check(N.shown() and D.state.mode == "split", "after it: the WoobNav is back")
    shot("after")
    N.act("back")
    rt(0.8)
    check(not N.isOpen() and D.state.mode == "off" and not M.anyShown(), "closed: the Gear resumes")
    shot("closed")
    log("done")
  end, debug.traceback)
  if not ok then log("FAIL", err) end
  out:close()
  love.event.quit()
end
