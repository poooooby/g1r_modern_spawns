-- Driver: the wild and trainer hooks in the running game, through the engine's own functions
-- (its step / roll / battle code, not the tests' stand-ins): thousands of steps over many maps,
-- every species met checked against the map's generated table, the live tables compared before
-- and after, and trainer parties built with TRAINER TEAMS on. Options are set in memory only.
--   SHOT_DIR=<dir> POKEPORT_GAME=red POKEPORT_VERSION=red \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/hooks_probe.lua love .

if (os.getenv("POKEPORT_GAME") or ""):match("^[gsc]") then
  function love.visible() end
  function love.focus() end
end

local function body(game, log)
  local U = require("tests.drivers.util")
  local loader = game.mods
  local ex = loader and loader.exports and loader.exports.modern_spawns
  if not ex then log("FAIL no exports") return end
  local gen = loader.generation
  local opts = loader.modOptions or game.mods.modOptions
  opts.modern_spawns = opts.modern_spawns or {}
  opts.modern_spawns.trainer_teams = "items"
  opts.modern_spawns.trainer_levels = "off"
  for _, k in ipairs({ "legendaries" }) do opts.modern_spawns[k] = false end
  if gen == 3 then
    for _ = 1, 900 do if game.phase == "boot" and game.boot then break end U.wait(1) end
    game:_handleBootAction({ action = "new_game", name = "RED" })
  elseif gen == 1 then
    U.wait(30)
    game:startNewGame({ intro = false })
  end
  U.wait(120)
  loader.events:emit("mod.options_changed", { modId = "modern_spawns", mod = "modern_spawns", key = "trainer_teams", value = "items" })
  log("active", tostring(ex.isActive()), "mode", ex.spawnMode(), "gens", #ex.generations(),
      "teams", ex.trainerTeams().mode, tostring(ex.trainerTeams().active))

  -- a short digest of a table's contents
  local function digest(t, seen)
    if type(t) ~= "table" then return tostring(t) end
    seen = seen or {}
    if seen[t] then return "*" end
    seen[t] = true
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. digest(t[k], seen) end
    return "{" .. table.concat(out, ",") .. "}"
  end

  local met, bad, none, maps, steps, spent = 0, 0, 0, 0, 0, 0
  local function known(mapId, terrain)
    local set = {}
    for _, list in ipairs(ex.poolFor(mapId, terrain) or {}) do
      for _, id in ipairs(list) do set[id] = true end
    end
    return next(set) and set or nil
  end
  local function check(mapId, set, id)
    met = met + 1
    if not (id and set[id]) then
      bad = bad + 1
      if bad <= 8 then log("BAD", mapId, tostring(id)) end
    end
  end
  local clock = love.timer.getTime

  local before, live
  if gen == 1 then
    live = game.data.encounters
    before = digest(live)
    local OC = require("src.world.OverworldController")
    local roll = (OC.OverworldState or OC).rollEncounter
    local ids = {}
    for id in pairs(live) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local set = live[id].grass and known(id, "grass")
      if set and (live[id].grass.rate or 0) > 0 then
        maps = maps + 1
        for _ = 1, 400 do
          steps = steps + 1
          local t = clock()
          local enc = roll({ map = { id = id } }, live[id], "grass")
          spent = spent + clock() - t
          if enc then check(id, set, enc.species) else none = none + 1 end
        end
      end
    end
  elseif gen == 2 then
    live = game.data.gen2Encounters
    before = digest(live)
    local E = require("src.battle.gen2.Encounter")
    for id in pairs(live.grass) do
      local set = known(id, "grass")
      if set then
        maps = maps + 1
        for _ = 1, 100 do
          steps = steps + 1
          local t = clock()
          local world = setmetatable({ map = { id = id, def = game.data.gen2Maps[id] }, tod = game.world.tod, game = game },
                                     { __index = getmetatable(game.world).__index })
          local enc = world:rollEncounter("wild", "grass", live, function(tables, ctx)
            return E.grassSlot(tables, ctx.mapId, ctx.daytime, function(n) return ctx.rng(n) - 1 end)
          end)
          spent = spent + clock() - t
          if enc then check(id, set, enc.species) else none = none + 1 end
        end
      end
    end
  else
    local E = require("src.core.game3.encounters")
    local P = require("src.core.game3.pokemon")
    E.ensureLoaded()
    live = game.data.gen3Encounters
    before = digest(live)
    local idOf = {}
    for _, c in ipairs(ex.candidates({}) or {}) do
      local rec = loader.content.pokemon:get(c.id)
      if rec and rec.index then idOf[tonumber(rec.index)] = c.id end
    end
    local maps3 = {}
    for id in pairs(game.data.maps or {}) do if E.tableFor(id) then maps3[#maps3 + 1] = id end end
    table.sort(maps3)
    for _, id in ipairs(maps3) do
      local set = known(id, "land")
      if set then
        maps = maps + 1
        for i = 1, 150 do
          steps = steps + 1
          local t = clock()
          local enc = E.onStep(id, "grass", { x = i % 7, y = i, behavior = 2, enterFromOther = false, terrain = "grass" })
          spent = spent + clock() - t
          if enc then
            local sid = ex._speciesOfSlot and ex._speciesOfSlot(enc.species) or idOf[enc.species]
            check(id, set, sid or (P.keyName(enc.species)))
          else none = none + 1 end
        end
      end
    end
  end
  log(("wild: maps %d steps %d met %d bad %d none %d  %.3f ms a step"):format(maps, steps, met, bad, none, spent / math.max(1, steps) * 1000))
  log("live tables untouched", tostring(digest(live) == before))

  -- trainers, as their battles build them
  local shown = 0
  local function team(label, list)
    local out = {}
    for _, m in ipairs(list or {}) do
      local moves = {}
      for _, mv in ipairs(m.moves or {}) do moves[#moves + 1] = tostring(type(mv) == "table" and mv.id or mv) end
      local p = m.species
      if tonumber(p) then p = require("src.core.game3.pokemon").keyName(p) end
      out[#out + 1] = ("%s L%s hp %s item %s [%s]"):format(tostring(p), tostring(m.level),
        tostring(m.hp or m.stats and m.stats.hp), tostring(m.item or m.heldItem), table.concat(moves, ","))
    end
    shown = shown + 1
    log(label .. ":", table.concat(out, " | "))
  end
  local function try(label, fn)
    local ok, err = pcall(function() team(label, fn()) end)
    if not ok then log("FAIL", label, err) end
  end
  if gen == 1 then
    local BS = require("src.battle.BattleState")
    for _, t in ipairs({ { "OPP_BROCK", 1 }, { "OPP_RIVAL1", 1 }, { "OPP_LANCE", 1 }, { "OPP_BUG_CATCHER", 1 } }) do
      local keep = game.save.party
      if #keep == 0 then
        game.save.party = { require("src.pokemon.Pokemon").new(game.data, "CHARMANDER", 5) }
      end
      try(t[1], function() return BS.newTrainer(game, t[1], t[2]).enemyParty end)
    end
  elseif gen == 2 then
    local B = require("src.battle.gen2.Battle")
    for _, t in ipairs({ "FALKNER", "RIVAL1", "CHAMPION", "YOUNGSTER" }) do
      try(t, function()
        local list = game.data.trainers and game.data.trainers.classes and game.data.trainers or game.data.gen2Trainers
        local TR = require("src.world.gen2.Trainers")
        local first = list.classes[t].trainers[1].id
        local rec = TR.lookup(list, list.classes[t].index, 1)
        local b = B.new({ data = game.data, party = {}, save = game.save,
          trainer = { class = rec.class, classId = t, memberId = first, party = TR.party(game.data, rec) } })
        return b.enemyParty
      end)
    end
  else
    local Bridge = require("src.core.game3.battle_bridge")
    local T = require("src.core.game3.scripting.trainers")
    -- (a local of the bridge's: found through its functions)
    local hooked
    local seen = {}
    local function find(fn, depth)
      if hooked or seen[fn] or depth > 4 then return end
      seen[fn] = true
      for i = 1, 60 do
        local n, v = debug.getupvalue(fn, i)
        if not n then break end
        if n == "hooked_trainer_party" then hooked = v return end
        if type(v) == "function" then find(v, depth + 1) end
      end
    end
    for _, fn in pairs(Bridge) do if type(fn) == "function" then find(fn, 0) end end
    local ids = {}
    for id, t in pairs(T.pack().trainers) do
      if tostring(t.name):match("ROXANNE") or tostring(t.name):match("BROCK") or tostring(t.name):match("WALLACE")
         or tostring(t.name):match("LORELEI") then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for i = 1, math.min(5, #ids) do
      try("trainer " .. ids[i], function() return hooked(T.foeFromId(ids[i]), ids[i]).party end)
    end
  end
  log("teams shown", shown)
  log(bad == 0 and met > 0 and "DONE ok" or "DONE with problems")
end

return function(game)
  local dir = os.getenv("SHOT_DIR") or "/tmp/hooks"
  local logFile = io.open(dir .. "/driver.log", "w")
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local line = table.concat(parts, " ")
    print("[driver]", line)
    if logFile then logFile:write(line, "\n"); logFile:flush() end
  end
  local ok, err = xpcall(function() body(game, log) end, debug.traceback)
  if not ok then log("DRIVER ERROR:", tostring(err)) end
  if logFile then logFile:close() end
  love.event.quit()
end
