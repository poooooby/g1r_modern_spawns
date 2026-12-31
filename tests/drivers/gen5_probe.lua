-- Driver: Black / White's wild Pokemon in the running game. Stands in Route 1's grass and walks
-- (Wild.step, the engine's own step) until Pokemon of this mod's appear, shoots two battles, then
-- a pair in dark grass and the partner of a double. Saves nothing; run it on a sandbox: opening an
-- adventure writes the SEED row's option.
--   SHOT_DIR=<dir> POKEPORT_GAME=black POKEPORT_VERSION=black \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/gen5_probe.lua love .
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
  local function check(ok, ...) log(ok and "ok" or "FAIL", ...) end
  local function rt(sec)
    local t0 = love.timer.getTime()
    repeat U.wait(1) until love.timer.getTime() - t0 >= sec
  end
  local ok, err = xpcall(function()
    U.wait(20)
    local loader = game.mods
    local api = loader and loader.exports and loader.exports.modern_spawns
    if not api then return log("FAIL WoobleSpawns is not loaded") end
    game.writeOptions = function() return true end
    -- NEW=1: GEN 1-9 whatever the options say, and only WoobleDex's species in the two battles shot
    local fresh = os.getenv("NEW") == "1"
    if fresh then
      local opts = game.mods.modOptions.modern_spawns or {}
      game.mods.modOptions.modern_spawns = opts
      opts.enabled, opts.max_generation, opts.spawn_mode = "on", "9", "complete"
    end
    local Identity = require("src.core.game5.Identity")
    local Wild = require("src.core.game5.field.Wild")
    local Records = require("src.mods.DSRecords")
    local p = require("src.core.game5.Profile").new("boy", "Hilbert")
    p.stage, p.starter, p.balls = 5, 495, 5
    for i, id in ipairs({ 495, 498 }) do
      p.party[i] = Identity.gift(game.battle, p, id, 40)
      Identity.met(game, p, p.party[i])
    end
    game.player, game.script = p, nil
    game:place({ map = "route", x = 788, y = 732, dir = "right" })
    rt(1)
    local z = game.field:zone(p.map)
    log("zone", z.id, "seed", api.seed(), "active", api.isActive(), "season", game.season or p.season)
    local own, dark = {}, {}
    for _, s in ipairs(api.encounters("ZONE_" .. z.id).sections) do
      local names = {}
      for _, m in ipairs(s.mons) do
        names[#names + 1] = m.id .. " " .. math.floor(m.chance) .. "%"
        if s.method == "grass" then own[m.id] = true elseif s.method == "dark" then dark[m.id] = true end
      end
      log(s.method, s.time or "", table.concat(names, ", "))
    end
    -- a species with looks (Oricorio's styles) is listed once, and any of them may be met
    for _, c in ipairs(api.candidates({})) do
      for _, v in ipairs(c.variants or {}) do own[v], dark[v] = own[c.id], dark[c.id] end
    end
    local x0, y0 = p.x, p.y
    local gx, gy
    for r = 1, 60 do
      for dx = -r, r do
        for _, dy in ipairs({ -r, r }) do
          p.x, p.y = x0 + dx, y0 + dy
          if not gx and game.field:encounterMethod(p) == 1 then gx, gy = p.x, p.y end
        end
      end
    end
    p.x, p.y = gx or x0, gy or y0
    check(gx ~= nil, "grass at", gx, gy)
    rt(0.3) U.shot(game, dir .. "/01_field.png")
    local function name(n) return Records.id(n, "species", 5, game.data) end
    local met, bad = {}, nil
    for _ = 1, 3000 do
      local o = Wild.step(game)
      if o then met[name(o.species)] = true if not own[name(o.species)] then bad = name(o.species) end end
    end
    local list = {}
    for id in pairs(met) do list[#list + 1] = id end
    check(#list > 0 and not bad, "met walking", table.concat(list, " "), bad)

    local function fight(options, shotName)
      game.script = nil
      game:event(function(g) g:fight("wild", options) end)
      for _ = 1, 1500 do if game.mode == "battle" then break end U.wait(1) end
      rt(3.5)
      U.shot(game, dir .. "/" .. shotName .. ".png")
      local b = game.battle
      check(b.game == game, "the battle knows its game")
      local foes = {}
      for _, lane in pairs(b.lanes or {}) do if type(lane) == "table" and lane.foe then foes[#foes + 1] = lane.foe.id end end
      log(shotName, "foe", b.foe and name(b.foe.id), "level", b.foe and b.foe.level, "lanes", #(b.lanes or {}), table.concat(foes, ","))
      return b
    end
    local o
    repeat o = Wild.step(game) until o and (not fresh or o.species > 649)
    fight(o, "02_battle")
    game.background, game.mode, game.script, game.reveal = "field", "field", nil, nil
    game:place({ map = "route", x = p.x, y = p.y, dir = "right" })
    rt(0.5)

    -- dark grass: both of a pair are the table's own
    game.field.encounterMethod = function() return 2 end
    local seen, wrong = {}, nil
    local real = Identity.encounter
    for i = 1, 60 do
      repeat o = Wild.step(game) until o
      if not dark[name(o.species)] then wrong = name(o.species) end
      local second = real(game.battle, o, true)
      local id = second and name(second.id)
      if id then seen[id] = true if not dark[id] then wrong = "second " .. id end end
    end
    list = {}
    for id in pairs(seen) do list[#list + 1] = id end
    check(#list > 0 and not wrong, "the second of a pair", table.concat(list, " "), wrong)
    repeat o = Wild.step(game) until o and (not fresh or o.species > 649)
    o.paired = true
    fight(o, "03_pair")
    log("done")
  end, debug.traceback)
  if not ok then log("FAIL", err) end
  out:close()
  love.event.quit()
end
