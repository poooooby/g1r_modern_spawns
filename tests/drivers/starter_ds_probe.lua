-- Driver: STARTER CHOICE on HeartGold / SoulSilver in the running game: Elm's machine, each ball,
-- cycling, the question, the gift. Saves nothing; run it on a sandbox.
--   SHOT_DIR=<dir> POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/starter_ds_probe.lua love .
-- GENS=4, GENX=1: the regions offered ; DS_DUAL=1: both screens; DS_SIZE=720x1280: that window; STEPS=2: how many regions down to take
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
    -- (in memory only) every generation, unless GENS says how far
    local opts = game.mods.modOptions.modern_spawns or {}
    game.mods.modOptions.modern_spawns = opts
    opts.max_generation, opts.starter_choice, opts.starter_rival = os.getenv("GENS") or "9", "on", "same"
    opts.trainer_teams, opts.gen_x = "off", os.getenv("GENX") == "1"
    game.options.dualScreen, game.options.screensPicked = os.getenv("DS_DUAL") == "1", true
    game:applyOptions()
    local Ids = require("src.mods.gen4.Ids")
    local p = require("src.core.game4.Profile").new(0, "Ethan")
    p.map, p.dir = Ids.mapNumber("NEW_BARK_ELMS_LAB_1F") or p.map, "up"
    game.title, game.player = nil, p
    pcall(function() game:place() end)
    rt(0.5)
    local view = game.starterView
    view:open(game)
    local function ready() U.wait(6) for _ = 1, 900 do if view.state == "ready" and not view.path then return true end U.wait(1) end end
    check(ready(), "the machine is ready")
    shot("machine")
    check(S.active == nil, "no box before a ball is looked at")
    for ball = 1, 3 do
      if ball == 1 then U.tap(game, "a") else U.tap(game, "left") end
      rt(0.3) ready() rt(0.5)
      local pick = S.active
      check(pick ~= nil and pick.ball == ({ "grass", "fire", "water" })[game.choice], "ball", game.choice, pick and pick.ball, pick and pick:count())
      shot("ball" .. ball)
      if not pick then return end
      if ball < 3 then
        U.tap(game, "down") rt(0.07) shot("slide" .. ball) rt(0.6)
        shot("next" .. ball)
      else
        for _ = 1, tonumber(os.getenv("STEPS") or 2) do U.tap(game, "down") rt(0.35) end
        shot("last")
      end
      log("shown", pick:entry().id, pick:entry().name)
    end
    local pick, ball = S.active, game.choice
    U.tap(game, "a") ready() rt(0.4)
    check(view.phase == "confirm", "the question", view.messages[view.message])
    shot("question")
    local before = pick.idx
    U.tap(game, "down") rt(0.3)
    check(pick.idx == before, "the question holds the pick")
    U.tap(game, "b") ready() rt(0.3)
    U.tap(game, "a") rt(0.3) ready() rt(0.3)
    check(S.active and S.active:entry().id == pick:entry().id, "backed out: the same one again", S.active and S.active:entry().id)
    local want = S.active:entry()
    U.tap(game, "a") rt(0.2) ready() rt(0.3)
    U.tap(game, "a")
    U.wait(4) shot("opening")
    for _ = 1, 400 do if view.state == "leave" then break end U.wait(1) end
    U.wait(2) shot("leaving") log("left with", view.state)
    for _ = 1, 1200 do if not game.choice then break end U.wait(1) end
    rt(0.3)
    local mon = p.party[1]
    check(mon and mon.species == want.species, "the gift", mon and Ids.of(game.cart):name("species", mon.species), "level", mon and mon.level)
    check(p.starter == ({ 152, 155, 158 })[ball], "the story keeps the ball", p.starter)
    local pick2 = api.starter()
    check(pick2 and pick2.species == want.id, "exports.starter", pick2 and pick2.species)
    check(S.active == nil, "the box is gone")
    -- Silver, by his three parties
    local T4 = require("src.core.game4.battle.Trainer")
    for id in pairs({ [1] = 1, [2] = 1, [3] = 1 }) do
      local okT, t = pcall(T4.load, game.cart, p, 494 + id)
      if okT and t then log("trainer", 494 + id, t.name, t.party[1].name) end
    end
    U.wait(30)
    shot("after")
    log("done")
  end, debug.traceback)
  if not ok then log("FAIL", err) end
  out:close()
  love.event.quit()
end
