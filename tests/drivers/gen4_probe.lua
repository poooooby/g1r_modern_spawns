-- Driver: HeartGold's wild Pokemon in the running game. Opens an adventure on Route 29, walks to
-- and fro in the tall grass until Pokemon the route never had appear, and shoots two battles;
-- saves nothing. Run it on a sandbox: opening an adventure writes the SEED row's option.
--   SHOT_DIR=<dir> POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/gen4_probe.lua love .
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
  local function shot(name)
    game:draw()
    local f = assert(io.open(dir .. "/" .. name .. ".png", "wb"))
    f:write(game.canvas:newImageData():encode("png"):getString())
    f:close()
  end
  local ok, err = xpcall(function()
    U.wait(20)
    local loader = game.mods
    local api = loader and loader.exports and loader.exports.modern_spawns
    if not api then return log("FAIL WoobleSpawns is not loaded") end
    local Ids = require("src.mods.gen4.Ids")
    local Wild = require("src.core.game4.battle.Wild")
    local route = Ids.mapNumber("ROUTE_29")
    -- two tall grass tiles side by side
    local x0, z0, x1, z1 = game.world:bounds(route)
    local gx, gz
    for z = z0, z1 - 1 do
      for x = x0, x1 - 2 do
        local cell = game.world:cell(route, x, z)
        if not gx and cell and cell.map == route and Wild.eligible(game.world:tile(route, x, z))
          and Wild.eligible(game.world:tile(route, x + 1, z))
          and game.world:canStand(route, x, z) and game.world:canStand(route, x + 1, z) then gx, gz = x, z end
      end
    end
    local p = require("src.core.game4.Profile").new(0, "Ethan")
    p.map, p.x, p.z, p.dir = route, gx, gz, "right"
    p.starter, p.level, p.delivered, p.eggReturned = 155, 50, true, true
    p.party = { { species = 155, level = 50, moves = { 33 }, pp = { ["33"] = 35 } } }
    require("src.core.game4.battle.Roster").prepare(game.cart, p)
    game.title, game.player = nil, p
    game:place()
    U.wait(10)
    log("adopted", game.adopted ~= nil, "seed", api.seed and api.seed(), "active", api.isActive and api.isActive())
    log("SEED row", loader.modOptions.modern_spawns and loader.modOptions.modern_spawns.seed)
    local want = {}
    for _, s in ipairs(api.encounters("ROUTE_29").sections) do
      local names = {}
      for _, m in ipairs(s.mons) do want[m.id] = true names[#names + 1] = m.id .. " " .. math.floor(m.chance) .. "%" end
      log(s.method, s.time or "", table.concat(names, ", "))
    end
    shot("field")
    -- the route's own, met in passing; the first two of the mod's are shot
    local own, shots = { PIDGEY = true, RATTATA = true, SENTRET = true, HOOTHOOT = true }, 0
    for _ = 1, 15 do
      local side = "right"
      for _ = 1, 1500 do
        if game.battle then break end
        if not game.motion then
          game:walk(side)
          side = side == "right" and "left" or "right"
        end
        U.wait(4)
      end
      if not game.battle then return log("FAIL no battle came") end
      local id = Ids.of(game.cart):name("species", game.battle.foe.species)
      log(want[id] and "ok" or "FAIL", "met", id, "level", game.battle.foe.level)
      if not own[id] then
        shots = shots + 1
        U.wait(420)
        shot("battle" .. shots)
        if shots == 2 then break end
      end
      game.battle = nil
      game.player.party[1].hp = nil
      require("src.core.game4.battle.Roster").prepare(game.cart, p)
      game:place()
      U.wait(5)
    end
    -- MODERN TRAINERS (in memory): Falkner, Lance and Silver, their teams, and Falkner's battle
    local opts = loader.modOptions.modern_spawns or {}
    loader.modOptions.modern_spawns = opts
    local function teams(label)
      for _, n in ipairs({ 20, 244, 264 }) do
        local t = require("src.core.game4.battle.Trainer").load(game.cart, p, n)
        local names = {}
        for _, m in ipairs(t.party) do
          names[#names + 1] = m.name .. " L" .. m.level .. (m.item and m.item ~= 0 and " @" .. Ids.of(game.cart):name("item", m.item) or "")
        end
        log(label, t.name, table.concat(names, ", "))
      end
    end
    teams("own")
    local kept = opts.trainer_teams
    opts.trainer_teams = "items"
    require("src.mods.Runtime").emit("save.loaded", { game = game })
    teams("modern")
    game.battle = nil
    game:place()
    U.wait(10)
    game.battle = require("src.core.game4.battle.Encounter").trainer(game.cart, p, 20, function() end)
    game.mode = "battle"
    for i = 1, 6 do U.wait(150) shot("trainer" .. i) end
    log("trainer battle", game.battle and game.battle.trainer and game.battle.trainer.name,
      game.battle and game.battle.foe and game.battle.foe.name)
    opts.trainer_teams = kept
    log("done")
  end, debug.traceback)
  if not ok then log("FAIL", err) end
  out:close()
  love.event.quit()
end
