-- HeartGold / SoulSilver: the same interface as gen1.lua over the DS games' data.
--
-- The records are the API 3 ones (mod.content on a DS game, src/mods/gen4/Records.lua):
--   encounters[mapId] = {
--     grass   = { rate, slots (DAY's), times = { MORN, DAY, NITE = { rate, slots = {12} } } },
--     water   = { rate, slots = {5} },  rocks = { rate, slots = {2} },
--     fishing = { rate, slots = {15}: Old Rod 1-5, Good 6-10, Super 11-15 },
--     native  = { bank, swarm, nightFishing } }
--   with slots { species, level, minLevel, maxLevel, chance (percent of its own table) }.
-- Registries are frozen once the mods are loaded, so nothing here is written: every species is
-- swapped after the engine's own roll.
--
-- Grass is ONE 36-slot table for the generator (MORN 1-12, DAY 13-24, NITE 25-36), as Gold's 21:
-- a species that is out all day keeps one role over the three times.
--
-- The roll (src/mods/DSHooks.lua encounter): `encounter.roll` pipes an empty table and its answer
-- says { species, level } only, so `encounter.species` maps the roll back to the slots it can have
-- come from. A roll that matches none is not one of the map's own and is left alone: roaming
-- legendaries, outbreaks, the Hoenn and Sinnoh Sounds, the Safari Zone.
--
-- Left as the game has them: the Old Rod (as on every other game), Rock Smash, Headbutt and Sweet
-- Scent (no hook), and the maps in KEPT below.

return function(reg, MapContext, mod)
  local A = { generation = 4, noLiveSync = true }

  local TIMES = { "MORN", "DAY", "NITE" }
  local GRASS_SLOTS = 12
  local RODS = {
    { kind = "fish.good", rod = "GOOD_ROD", first = 6, last = 10 },
    { kind = "fish.super", rod = "SUPER_ROD", first = 11, last = 15 },
  }

  -- Maps whose Pokemon are the point of the place: the Unown halls (their letters are a quest,
  -- and "!" and "?" live only at the entrance), the Bug-Catching Contest, the Clefairy dance, and
  -- the Safari Zone's own table, which the game never rolls.
  local KEPT = { "^RUINS_OF_ALPH_UNDERGROUND_HALL", "^RUINS_OF_ALPH_HALL_ENTRANCE",
                 "BUG_CATCHING_CONTEST$", "CLEFAIRY_EVENT$", "^SAFARI_ZONE" }
  -- Maps with a water and a fishing table but no water (checked against every tile of the cart):
  -- a species living only there could never be met.
  local DRY = { CERULEAN_CAVE_2F = true, MOUNT_SILVER_CAVE_UPPER_MOUNTAINSIDE = true,
                MOUNT_SILVER_CAVE_MOLTRES_CHAMBER = true, MOUNT_SILVER_CAVE_2F = true,
                MOUNT_SILVER_CAVE_3F = true }

  -- Places the rules of map_context.lua know under another game's name.
  local PLACES = { { "^MOUNT_MOON", "MT_MOON" }, { "^BELL_TOWER", "TIN_TOWER" } }

  local function engine(name)
    local ok, module = pcall(require, name)
    return ok and type(module) == "table" and module or nil
  end

  local function kept(mapId)
    for _, pattern in ipairs(KEPT) do if mapId:find(pattern) then return true end end
    return false
  end

  -- Each record is decoded from the cart when it is asked for; they never change after the load.
  local records = {}
  local function record(mapId)
    if type(mapId) ~= "string" then return nil end
    local rec = records[mapId]
    if rec == nil then
      rec = reg.get("encounters", mapId) or false
      if rec then records[mapId] = rec end
    end
    return type(rec) == "table" and rec or nil
  end

  -- { slots, weights } of a table's slots first..last, or nil when it is empty or never rolled
  local function area(def, first, last)
    if type(def) ~= "table" or (tonumber(def.rate) or 0) <= 0 then return nil end
    local slots, weights = {}, {}
    for i = first or 1, last or #(def.slots or {}) do
      local s = def.slots and def.slots[i]
      if not (type(s) == "table" and type(s.species) == "string") then return nil end
      local low = s.minLevel or s.level or 1
      slots[#slots + 1] = { species = s.species, level = low, maxLevel = s.maxLevel or low }
      weights[#weights + 1] = tonumber(s.chance) or 0
    end
    return #slots > 0 and slots or nil, weights
  end

  -- the map's header row (kind: 1 town, 2 route, 3 cave, 4 building; section: its place name)
  local function header(mapId)
    local Ids, Maps = engine("src.mods.gen4.Ids"), engine("src.core.game4.Maps")
    local number = Ids and Ids.mapNumber and Ids.mapNumber(mapId)
    return number and Maps and (Maps.all and Maps.all[number] or Maps[number]) or nil
  end

  function A.mapInfo(mapId)
    if type(mapId) ~= "string" then return nil end
    local row = header(mapId)
    local environment = ({ [1] = "TOWN", [3] = "CAVE", [4] = "INDOOR" })[row and row.kind] or "ROUTE"
    local tileset
    -- woods and towers are headed as caves; the park as a town
    if mapId:find("FOREST", 1, true) then tileset = "TILESET_FOREST"
    elseif mapId:find("^NATIONAL_PARK") then tileset = "TILESET_PARK"
    elseif mapId:find("TOWER", 1, true) then environment = "DUNGEON"
    elseif mapId:find("MOUNTAINSIDE$") then environment = "ROUTE" end
    local place
    for _, rule in ipairs(PLACES) do
      if mapId:find(rule[1]) then place = mapId:gsub(rule[1], rule[2]) end
    end
    return { environment = environment, tileset = tileset, place = place,
             landmark = row and row.section }
  end

  local MORN_FIRST = { MORN = 0, DAY = GRASS_SLOTS, NITE = 2 * GRASS_SLOTS }

  local tablesOf = {}
  function A.tables(mapId)
    if type(mapId) ~= "string" or kept(mapId) then return {} end
    if tablesOf[mapId] then return tablesOf[mapId] end
    local entries = {}
    local rec = record(mapId)
    if not rec then return entries end
    local grass = rec.grass
    if type(grass) == "table" and type(grass.times) == "table" and (tonumber(grass.rate) or 0) > 0 then
      local slots, weights, times, whole = {}, {}, {}, true
      for _, time in ipairs(TIMES) do
        local list, odds = area(grass.times[time], 1, GRASS_SLOTS)
        if not list then whole = false break end
        for i, s in ipairs(list) do
          slots[#slots + 1], weights[#weights + 1], times[#times + 1] = s, odds[i], time
        end
      end
      if whole then
        entries[#entries + 1] = { kind = "grass", terrain = MapContext.landTerrain(A.mapInfo(mapId)),
                                  def = { rate = grass.rate, slots = slots }, weights = weights, times = times,
                                  perTime = true }
      end
    end
    if not DRY[mapId] then
      local slots, weights = area(rec.water)
      if slots then
        entries[#entries + 1] = { kind = "water", terrain = "water",
                                  def = { rate = rec.water.rate, slots = slots }, weights = weights }
      end
      -- as on the Gen 3 games: COMPLETE seats species in the rods, and their picks stay out of the
      -- map's shared memory
      for _, r in ipairs(RODS) do
        local fish, odds = area(rec.fishing, r.first, r.last)
        if fish then
          entries[#entries + 1] = { kind = r.kind, terrain = "fish", pooled = true, isolated = true,
                                    def = { rate = rec.fishing.rate, slots = fish }, weights = odds }
        end
      end
    end
    tablesOf[mapId] = entries
    return entries
  end

  -- By average wild level, as on Gen 3: "the previous few maps" are then maps of about the same
  -- strength, Johto's and Kanto's alike.
  function A.mapOrder()
    local order, level = {}, {}
    for _, id in ipairs(reg.ids("encounters")) do
      local sum, n = 0, 0
      for _, entry in ipairs(A.tables(id)) do
        if not entry.isolated then
          for _, s in ipairs(entry.def.slots) do sum, n = sum + (s.level + s.maxLevel) / 2, n + 1 end
        end
      end
      if n > 0 then order[#order + 1], level[id] = id, sum / n end
    end
    table.sort(order, function(a, b)
      if level[a] ~= level[b] then return level[a] < level[b] end
      return a < b
    end)
    return order
  end

  -- "night" for a species the cart's grass only has at night, "day" for one never out then
  local habits
  function A.timeOf(id)
    if not habits then
      habits = {}
      local seen = {}
      for _, mapId in ipairs(reg.ids("encounters")) do
        for _, entry in ipairs(A.tables(mapId)) do
          for i, time in ipairs(entry.times or {}) do
            local species = entry.def.slots[i].species
            seen[species] = seen[species] or {}
            seen[species][time == "NITE" and "night" or "day"] = true
          end
        end
      end
      for species, s in pairs(seen) do
        habits[species] = s.night and not s.day and "night" or s.day and not s.night and "day" or nil
      end
    end
    return habits[id]
  end

  local function copies(list, from, to)
    local out = {}
    for i = from or 1, to or #list do
      local s = list[i]
      out[#out + 1] = { species = s.species, level = s.level, minLevel = s.level, maxLevel = s.maxLevel or s.level }
    end
    return out
  end

  -- Generator output -> the record's shapes: grass { rate, slots = { MORN, DAY, NITE } } as on
  -- Gold, everything else { rate, slots }.
  function A.assemble(_, kind, result)
    if kind ~= "grass" then return { rate = result.rate, slots = copies(result.slots) } end
    local slots = {}
    for _, time in ipairs(TIMES) do
      slots[time] = copies(result.slots, MORN_FIRST[time] + 1, MORN_FIRST[time] + GRASS_SLOTS)
    end
    return { rate = result.rate, slots = slots }
  end

  -- ---------------------------------------------------------------- hooks

  function A.kindOfTerrain(terrain)
    if terrain == "water" then return "water" end
    if terrain == "land" or terrain == "grass" or terrain == "indoor" then return "grass" end
    if terrain == "fish" or terrain == "superRod" or terrain == "fish.super" then return "fish.super" end
    if terrain == "goodRod" or terrain == "fish.good" then return "fish.good" end
    return nil
  end

  function A.rollKind(ctx)
    if type(ctx) ~= "table" then return nil end
    -- (the Bug Contest and the Safari Zone roll the map they are on, never its table)
    if ctx.kind == "contest" or ctx.kind == "safari" then return nil end
    return ctx.terrain == "water" and "water" or "grass"
  end

  -- (the engine rolls the cart's own table whatever is handed on)

  local function entryOf(mapId, kind)
    for _, entry in ipairs(A.tables(mapId)) do if entry.kind == kind then return entry end end
    return nil
  end

  -- The engine's word for an hour (src/core/game4/battle/Wild.lua): 4-9 MORN, 10-19 DAY, else NITE.
  -- The runtime sets A.now to the clock's (src/clock.lua slotTime).
  function A.timeOfHour(hour)
    return (hour < 4 or hour >= 20) and "NITE" or hour < 10 and "MORN" or "DAY"
  end
  A.now = function() return A.timeOfHour(tonumber(os.date("*t").hour) or 12) end

  -- Every slot the roll can have come from: its species, a level in the slot's range, and for
  -- grass the time it is.
  function A.slotCandidates(mapId, kind, _, rolled)
    local entry = entryOf(mapId, kind)
    if not entry then return {} end
    local time = entry.times and A.now()
    local level, out = tonumber(rolled.level), {}
    for i, s in ipairs(entry.def.slots) do
      if s.species == rolled.species and (not time or entry.times[i] == time)
        and (not level or level >= s.level and level <= s.maxLevel) then
        out[#out + 1] = i
      end
    end
    return out
  end

  function A.slotIndex(mapId, kind, ctx, rolled)
    return A.slotCandidates(mapId, kind, ctx, rolled)[1]
  end

  local ODDS
  function A.slotWeights(kind)
    if not ODDS then
      local grass, base = {}, { 20, 20, 10, 10, 10, 10, 5, 5, 4, 4, 1, 1 }
      for i = 0, 35 do grass[i + 1] = base[i % GRASS_SLOTS + 1] end
      ODDS = { grass = grass, water = { 60, 30, 5, 4, 1 } }
    end
    return ODDS[kind]
  end

  -- encounter.fishing hands the rod's five rows { species, minLevel, maxLevel, chance }. Rows that
  -- are not the map's own (an outbreak, the Safari Zone's empty list) are left alone; at night the
  -- cart puts another species in one of them.
  function A.fishingKind(rod, mapId, candidates)
    if type(candidates) ~= "table" then return nil end
    for _, r in ipairs(RODS) do
      if r.rod == rod then
        local entry = entryOf(mapId, r.kind)
        if not entry or #candidates ~= #entry.def.slots then return nil end
        local native = (record(mapId) or {}).native
        local night = type(native) == "table" and native.nightFishing or nil
        for i, row in ipairs(candidates) do
          if row.species ~= entry.def.slots[i].species and row.species ~= night then return nil end
        end
        return r.kind
      end
    end
    return nil
  end

  -- Which of the grass's lists the preview shows: the one asked for (effectiveEncounters'
  -- `daytime`), else that of `period` or of now.
  function A.previewTime(period, opts)
    local asked = type(opts) == "table" and opts.daytime
    for _, time in ipairs(TIMES) do if asked == time then return time end end
    local time = A.now()
    if period == "night" then return "NITE" end
    return period == "day" and time == "NITE" and "DAY" or time
  end

  -- encounter.table's preview: { [species] = percent }, the grass at `time`
  function A.distribution(table_, kind, time)
    local slots = table_.slots
    if kind == "grass" then slots = slots[time] or {} end
    local weights = A.slotWeights(kind) or { 40, 30, 15, 10, 5 }
    local dist = {}
    for i, slot in ipairs(slots) do
      if slot.species then dist[slot.species] = (dist[slot.species] or 0) + (weights[i] or 0) end
    end
    return dist
  end

  -- -------------------------------------------------------------- area

  function A.hasWater(mapId) return entryOf(mapId, "water") ~= nil end

  -- What the cart rolls and this mod never touches: the Old Rod and Rock Smash.
  function A.fixedTables(mapId)
    local rec, out = record(mapId), {}
    if not rec then return out end
    local old, odds = area(rec.fishing, 1, 5)
    if old and not DRY[mapId] and not kept(mapId) then
      out[1] = { kind = "fish.old", terrain = "fish", def = { rate = rec.fishing.rate, slots = old }, weights = odds }
    end
    local rocks, share = area(rec.rocks)
    if rocks then
      out[#out + 1] = { kind = "rocks", terrain = "rocks", def = { rate = rec.rocks.rate, slots = rocks }, weights = share }
    end
    return out
  end

  -- The place's name in the cart's own words (message bank 279), else the id made readable.
  function A.mapName(mapId)
    local name
    pcall(function()
      local row, dialogue = header(mapId), mod and mod.game and mod.game.dialogue
      name = row and row.section and dialogue and dialogue:message(279, row.section)
    end)
    if type(name) ~= "string" or not name:find("%S") then name = tostring(mapId):gsub("_", " ") end
    return (name:gsub("[\r\n\f]", " "))
  end

  -- -------------------------------------------------------------- save

  -- game.player.caught is keyed by the National number, as text (src/core/game4/dex/Seen.lua).
  function A.owned(game, id)
    local rec = reg.get("pokemon", id)
    local caught = game and game.player and game.player.caught
    return type(rec) == "table" and rec.dex ~= nil and type(caught) == "table"
      and caught[tostring(rec.dex)] == true
  end

  -- The League is beaten once a team is in the Hall of Fame (src/core/game4/HallOfFame.lua).
  function A.leagueCleared(game)
    local hall = game and game.player and game.player.hallOfFame
    return type(hall) == "table" and (tonumber(hall.total) or 0) > 0
  end

  return A
end
