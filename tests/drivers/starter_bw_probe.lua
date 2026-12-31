-- Driver: STARTER CHOICE on Black / White in the running game: Juniper's gift box, each ball,
-- cycling, the question, the gift, then the WOOBLESPAWNS page and SEED's name screen, and the
-- first-run setup. Saves nothing itself (writeOptions is stubbed); run it on a sandbox.
--   SHOT_DIR=<dir> POKEPORT_GAME=black POKEPORT_VERSION=black \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/starter_bw_probe.lua love .
-- GENS=4, GENX=1: the regions offered ; DS_DUAL=1: both screens ; DS_SIZE=720x1280: that window ;
-- STEPS=2: how many regions down to take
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
  local function check(ok, ...) log(ok and "ok" or "FAIL", ...) end
  local ok, err = xpcall(function()
    local w, h = (os.getenv("DS_SIZE") or ""):match("^(%d+)x(%d+)$")
    if w then
      love.window.setMode(tonumber(w), tonumber(h), { resizable = true })
      if love.resize then love.resize(tonumber(w), tonumber(h)) end
    end
    U.wait(20)
    local api = game.mods and game.mods.exports and game.mods.exports.modern_spawns
    if not api then return log("FAIL WoobleSpawns is not loaded") end
    local S = assert(api._starter, "starter choice")
    game.writeOptions = function() return true end
    local opts = game.mods.modOptions.modern_spawns or {}
    game.mods.modOptions.modern_spawns = opts
    opts.max_generation, opts.starter_choice, opts.starter_rival = os.getenv("GENS") or "9", "on", "same"
    opts.trainer_teams, opts.gen_x = "off", os.getenv("GENX") == "1"
    if game.dualScreen ~= (os.getenv("DS_DUAL") == "1") then game:toggleScreens(true) end
    local Story = require("src.core.game5.Story")
    local Profile = require("src.core.game5.Profile")
    local DSHooks = require("src.mods.DSHooks")
    local p = Profile.new("boy", "Hilbert")
    game.player, game.script = p, nil
    local taken
    game:event(function(g)
      Story.pickStarter(g)
      p.starter = ({ 495, 498, 501 })[g.choice]
      taken = DSHooks.gift(g, { species = p.starter, level = 5 })
      g:scene("field")
      coroutine.yield()
    end)
    rt(0.6)
    check(game.mode == "starter", "the box is open", game.mode)
    check(S.active == nil, "no box before a ball is looked at")
    shot("box")
    for ball = 1, 3 do
      if ball == 1 then game:press("a") else game:press("right") end
      rt(0.6)
      local pick = S.active
      check(pick ~= nil and pick.ball == ({ "grass", "fire", "water" })[game.choice], "ball", game.choice, pick and pick.ball, pick and pick:count())
      shot("ball" .. ball)
      if not pick then return end
      if ball < 3 then
        game:press("down") rt(0.07) shot("slide" .. ball) rt(0.6)
        shot("next" .. ball)
      else
        for _ = 1, tonumber(os.getenv("STEPS") or 2) do game:press("down") rt(0.35) end
        shot("last")
      end
      log("shown", pick:entry().id, pick:entry().name)
    end
    local pick, ball = S.active, game.choice
    game:press("a") rt(0.6)
    check(game.mode == "confirm", "the question", game.mode)
    shot("question")
    local want = S.active and S.active:entry()
    check(want and want.id == pick:entry().id, "holds the pick", want and want.id)
    game:press("b") rt(0.5)
    check(S.active and S.active:entry().id == want.id, "backed out: the same one again")
    shot("back")
    game:press("a") rt(0.6) game:press("a")
    U.wait(3) shot("taking") log("taking", game.mode, game.time - game.since)
    for _ = 1, 300 do if game.mode ~= "takeball" or game.time - game.since > 66 / 60 then break end U.wait(1) end
    shot("fading") log("fading", game.mode, game.time - game.since)
    for _ = 1, 900 do if taken then break end U.wait(1) end
    check(taken and taken.species == want.species, "the gift", taken and taken.species, taken and taken.level)
    check(p.starter == ({ 495, 498, 501 })[ball], "the story keeps the ball", p.starter)
    check(api.starter() and api.starter().species == want.id, "exports.starter")
    check(S.active == nil and rawget(game, "press") == nil, "the box is gone")
    for _, kind in ipairs({ "cheren", "bianca" }) do
      local _, id, t = game.battle.data:rival(kind, p.starter)
      log(kind, game.battle.data:personal(DSHooks.trainerParty(game, t.class, id, t.party)[1].id).name)
    end
    game.mode = "dialogue"
    log("the story says", game.battle:name(495), game.battle:name(498), game.battle:name(501))

    -- the settings
    game.script = nil
    game.menu.recomp = require("src.core.game5.Recomp").new(game)
    game.background, game.mode = "field", "options"
    game.optionsPage = game.menu.recomp
    local screen = game.menu.recomp
    local root = screen:top()
    for i, row in ipairs(root.view) do if row.id == "modern_spawns:settings" then root.index = i end end
    rt(0.3) shot("options")
    game:press("a") rt(0.3) shot("page")
    local page = screen:top()
    check(page.title == "WOOBLESPAWNS", "our page")
    for i, row in ipairs(page.view) do if row.id == "seed" then page.index = i end end
    rt(0.2) shot("page_seed")
    game:press("a") rt(0.4) shot("seed_name")
    check(game.mode == "name", "the name screen")
    game:press("start") rt(0.1)
    if game.mode == "name" then game:press("a") end
    rt(1)
    check(game.mode == "options" and game.menu.recomp == screen, "and back", game.mode)
    game.menu.recomp, game.optionsPage = nil, nil

    -- the setup
    local Setup = api._setup
    Setup.write = function(values) for k, v in pairs(values) do log("would write", k, v) end end
    game.mode = "field"
    pcall(function() game:scene("field") end)
    local s = Setup.open()
    rt(0.8) shot("setup")
    for i = 1, 5 do U.tap(game, "a") rt(0.5) if i == 1 or i == 4 or i == 5 then shot("setup_" .. s:page()) end end
    U.wait(20)
    log("done")
  end, debug.traceback)
  if not ok then log("FAIL", err) end
  out:close()
  love.event.quit()
end
