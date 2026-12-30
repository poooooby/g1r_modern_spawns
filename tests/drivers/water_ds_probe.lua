-- Driver: HeartGold / SoulSilver's surfing, fishing and night encounters in the running game, walked and
-- cast for real, each checked against the mod's own list for that hour. Run it on a sandbox.
--   SHOT_DIR=<dir> POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/water_ds_probe.lua love .
-- TZ shifts the clock the game and the mod read (TZ=AAA+6 on a day launch for a night one)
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
  local ok, err = xpcall(function()
    U.wait(20)
    local loader = game.mods
    local api = loader and loader.exports and loader.exports.modern_spawns
    if not api then return log("FAIL WoobleSpawns is not loaded") end
    local own = loader.modOptions.modern_spawns or {}
    loader.modOptions.modern_spawns = own
    own.enabled, own.max_generation, own.spawn_mode, own.time_of_day, own.legendaries, own.shiny_chain =
      "on", "4", "complete", "strict", "off", "off"
    log("hour", os.date("*t").hour)
    local Ids = require("src.mods.gen4.Ids")
    local Wild = require("src.core.game4.battle.Wild")
    local Fishing = require("src.core.game4.field.Fishing")
    local Roster = require("src.core.game4.battle.Roster")
    local p = require("src.core.game4.Profile").new(0, "Ethan")
    p.starter, p.level, p.delivered, p.eggReturned = 155, 50, true, true
    p.party = { { species = 155, level = 50, moves = { 33 }, pp = { ["33"] = 35 } } }
    Roster.prepare(game.cart, p)

    local function stand(map, x, z, facing, travel)
      p.map, p.x, p.z, p.dir, p.travel = Ids.mapNumber(map), x, z, facing, travel
      game.battle, game.title, game.player = nil, nil, p
      p.party[1].hp = nil
      Roster.prepare(game.cart, p)
      game:place()
      p.travel = travel
      U.wait(6)
    end
    local function find(map, test)
      local n = Ids.mapNumber(map)
      local x0, z0, x1, z1 = game.world:bounds(n)
      for z = z0 + 1, z1 - 2 do
        for x = x0 + 1, x1 - 2 do
          local cell = game.world:cell(n, x, z)
          if cell and cell.map == n and test(n, x, z) then return x, z end
        end
      end
    end
    local function list(map, method)
      local want, names = {}, {}
      for _, s in ipairs(api.encounters(map).sections) do
        if s.method == method then
          for _, m in ipairs(s.mons) do want[m.id] = true names[#names + 1] = m.id .. " " .. math.floor(m.chance) .. "%" end
        end
      end
      log(map, method, table.concat(names, ", "))
      return want, #names
    end
    local function met(kind, want)
      local id = Ids.of(game.cart):name("species", game.battle.foe.species)
      log(want[id] and "ok" or "FAIL", kind, id, "L" .. game.battle.foe.level)
    end
    local function walk(kind, map, x, z, travel, want, times)
      for n = 1, times do
        stand(map, x, z, "right", travel)
        local side = "right"
        for _ = 1, 1500 do
          if game.battle then break end
          if not game.motion then
            game:walk(side)
            side = side == "right" and "left" or "right"
          end
          U.wait(3)
        end
        if not game.battle then return log("FAIL", kind, "no battle came", p.x, p.z, p.travel) end
        met(kind, want)
        if n == 1 then U.wait(400) U.shot(game, dir .. "/" .. kind .. ".png") end
      end
    end

    -- the first adventure settles the seed
    p.map, p.x, p.z = Ids.mapNumber("ROUTE_29"), 0, 0
    local w = game.world
    local x, z = find("ROUTE_29", function(n, x, z)
      return Wild.eligible(w:tile(n, x, z)) and Wild.eligible(w:tile(n, x + 1, z)) and w:canStand(n, x, z) and w:canStand(n, x + 1, z)
    end)
    stand("ROUTE_29", x, z, "right")
    log("seed", api.seed(), "period", api.settings().timeOfDay)
    local want = list("ROUTE_29", "grass")
    if not next(want) then
      for _, s in ipairs(api.encounters("ROUTE_29").sections) do log("section", s.method, s.time) end
    end
    walk("grass", "ROUTE_29", x, z, nil, want, 6)

    for _, map in ipairs({ "ROUTE_30", "ROUTE_32", "ROUTE_34", "ROUTE_43" }) do
      local x, z = find(map, function(n, x, z) return Wild.eligible(w:tile(n, x, z), true) and Wild.eligible(w:tile(n, x + 1, z), true) end)
      if x then
        local want = list(map, "surf")
        walk("surf_" .. map, map, x, z, "surf", want, 4)
      else log("no water pair on", map) end
    end

    local map = "ROUTE_32"
    local side
    local fx, fz = find(map, function(n, x, z)
      if not w:canStand(n, x, z) or Wild.eligible(w:tile(n, x, z), true) then return false end
      for d, v in pairs({ up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }) do
        if Wild.eligible(w:tile(n, x + v[1], z + v[2]), true) then side = d return true end
      end
    end)
    for _, rod in ipairs({ { 446, "good" }, { 447, "super" } }) do
      local want = list(map, rod[2])
      local caught = 0
      for _ = 1, 25 do
        stand(map, fx, fz, side)
        Fishing.start(game, rod[1])
        for _ = 1, 700 do
          U.wait(1)
          if game.battle then break end
          if game.fishing and game.fishing.anim == "bite" then game.fishing:tap() end
          if game.dialog and math.random(8) == 1 then U.tap(game, "a") end
          if not (game.events.thread or game.dialog or game.battle) then break end
        end
        if game.battle then
          caught = caught + 1
          met("rod_" .. rod[2], want)
          if caught == 1 then U.wait(400) U.shot(game, dir .. "/rod_" .. rod[2] .. ".png") end
          if caught == 5 then break end
        end
      end
      if caught == 0 then log("FAIL nothing bit on the", rod[2]) end
    end
    log("done")
  end, debug.traceback)
  if not ok then log("FAIL", err) end
  out:close()
  love.event.quit()
end
