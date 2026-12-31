-- Black / White: the same interface as gen1.lua over the DS games' data.
--
-- The records are the API 3 ones (mod.content on a DS game, src/mods/gen5/Content.lua):
--   encounters["ZONE_n"] = {
--     grass, darkGrass, rustlingGrass           = { rate, slots = {12} }
--     water, ripplingWater, fishing, ripplingFishing = { rate, slots = {5} }
--     native = { bank, seasons } }
--   with slots { species, minLevel, maxLevel, chance (percent of its own table) }.
-- The record is spring's. A place with four seasons has its own species, levels and rates in each:
-- the generated species belong to the slot, all year, and a roll is matched to its slot by the
-- table of the season it is.
--
-- Cave and tower floors roll "grass"; there "rustlingGrass" is the dust clouds, and on the two
-- bridges the flying shadows. There is one rod, the Super Rod.
--
-- The roll (src/core/game5/field/Wild.lua, src/mods/DSHooks.lua encounter) names the table in
-- ctx.table. A roll that matches none of its slots is not the map's own and is left alone:
-- outbreaks, White Forest. Roaming legendaries come after the hook. A rod's cast raises both
-- `encounter.fishing` and `encounter.species`: only the second is answered, so nothing is swapped
-- twice.
--
-- The deep rooms of Relic Castle and a few more are copies of one another (same place, same
-- tables): they are one map here (A.sharedMap), so its Pokemon don't change from door to door and
-- one place doesn't fill a quarter of the region.

return function(reg, MapContext, mod)
  local A = { generation = 5, noLiveSync = true }

  -- the seven tables, by the engine's number for each (its "method")
  local KINDS = { "grass", "darkGrass", "rustlingGrass", "water", "ripplingWater", "fishing", "ripplingFishing" }
  local NUMBER = {}
  for i, kind in ipairs(KINDS) do NUMBER[kind] = i end
  local LAND, WATER = { 20, 20, 10, 10, 10, 10, 5, 5, 4, 4, 1, 1 }, { 60, 30, 5, 4, 1 }
  local ODDS = { grass = LAND, darkGrass = LAND, rustlingGrass = LAND, water = WATER, ripplingWater = WATER,
                 fishing = { 40, 40, 15, 4, 1 }, ripplingFishing = { 40, 40, 15, 4, 1 } }
  local WET = { water = "water", ripplingWater = "water", fishing = "fish", ripplingFishing = "fish" }
  -- now and then, never on a plain step: COMPLETE seats species there, and their picks stay out of
  -- the map's shared memory (as the rods on every other game)
  local RARE = { rustlingGrass = true, ripplingWater = true, fishing = true, ripplingFishing = true }

  -- What a place is, by its landmark; the names map_context.lua knows them by are UNOVA_<landmark>.
  local CAVES = { WELLSPRING_CAVE = true, CHARGESTONE_CAVE = true, TWIST_MOUNTAIN = true, MISTRALTON_CAVE = true,
                  GUIDANCE_CHAMBER = true, CHALLENGERS_CAVE = true, VICTORY_ROAD = true, TRIAL_CHAMBER = true,
                  GIANT_CHASM = true }
  local TOWERS = { RELIC_CASTLE = true, CELESTIAL_TOWER = true, DRAGONSPIRAL_TOWER = true }
  local BRIDGES = { DRIFTVEIL_DRAWBRIDGE = true, MARVELOUS_BRIDGE = true }
  -- under the open sky, though the place is a cave or a tower
  local OUTSIDE = { ZONE_205 = true, ZONE_206 = true, ZONE_214 = true, ZONE_230 = true, ZONE_232 = true }

  local function engine(name)
    local ok, module = pcall(require, name)
    return ok and type(module) == "table" and module or nil
  end
  local function game() return mod and mod.game or nil end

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

  -- the zone's own row (place: its landmark's number)
  local function zone(mapId)
    local ok, z = pcall(function()
      local field = game().field
      return field:zone(field:mapName(tonumber(mapId:match("^ZONE_(%d+)$"))))
    end)
    return ok and type(z) == "table" and z or nil
  end

  local landmarks
  local function landmark(mapId)
    if not landmarks then
      landmarks = {}
      for _, id in ipairs(reg.ids("landmarks") or {}) do
        local rec = reg.get("landmarks", id)
        if type(rec) == "table" and rec.index then landmarks[rec.index] = (tostring(id):gsub("^LANDMARK_", "")) end
      end
    end
    local z = zone(mapId)
    return z and landmarks[z.place] or nil
  end

  -- ------------------------------------------------------------- seasons

  local function season()
    local Clock = engine("src.core.game5.Clock")
    local ok, n = pcall(function() return Clock.season(game()) end)
    return ok and tonumber(n) or 1
  end
  A.season = season

  -- a table as the game has it in season `n`: { rate, slots = { { species, minLevel, maxLevel } } },
  -- species by their registry id
  local seasonal = {}
  local function seasonTable(mapId, kind, n)
    local rec = record(mapId)
    local own = rec and rec[kind]
    if type(own) ~= "table" then return nil end
    local native = type(rec.native) == "table" and rec.native or {}
    if n == 1 or (tonumber(native.seasons) or 1) < 2 then return own end
    local key = mapId .. ":" .. kind .. ":" .. n
    if seasonal[key] == nil then
      local ok, made = pcall(function()
        local battle, Records = game().battle, engine("src.mods.DSRecords")
        local slots = {}
        for i, s in ipairs(battle.data:wildSlots(native.bank, NUMBER[kind], n)) do
          slots[i] = { species = Records.id(s.species, "species", 5, game().data) or false,
                       minLevel = s.minLevel, maxLevel = s.maxLevel }
        end
        return { rate = battle:rate(native.bank, NUMBER[kind], n) or 0, slots = slots }
      end)
      seasonal[key] = ok and made or false
    end
    return seasonal[key] or own
  end

  -- A table as the season it is has it, in the generator's shape; nil when there is nothing in it
  -- (Icirrus City has no grass under the snow).
  function A.defNow(mapId, kind)
    local t = NUMBER[kind] and seasonTable(mapId, kind, season())
    if not t or (tonumber(t.rate) or 0) <= 0 then return nil end
    local slots = {}
    for i, s in ipairs(t.slots) do
      slots[i] = { species = s.species, level = s.minLevel, maxLevel = s.maxLevel }
    end
    return { rate = t.rate, slots = slots }
  end

  -- ------------------------------------------------------------- places

  -- The map standing for a group of copies: the first zone of the same landmark with the very same
  -- tables, itself for every other.
  local shared
  function A.sharedMap(mapId)
    if not shared then
      shared = {}
      local first, ids = {}, {}
      for _, id in ipairs(reg.ids("encounters")) do ids[#ids + 1] = id end
      table.sort(ids, function(a, b)
        return (tonumber(a:match("%d+")) or 0) < (tonumber(b:match("%d+")) or 0)
      end)
      for _, id in ipairs(ids) do
        local rec, words = record(id), { tostring(landmark(id) or id) }
        for _, kind in ipairs(KINDS) do
          local t = rec and rec[kind] or {}
          words[#words + 1] = kind .. (t.rate or 0)
          for _, s in ipairs((tonumber(t.rate) or 0) > 0 and t.slots or {}) do
            words[#words + 1] = tostring(s.species) .. s.minLevel .. "-" .. s.maxLevel
          end
        end
        local key = table.concat(words, ",")
        first[key] = first[key] or id
        shared[id] = first[key]
      end
    end
    return shared[mapId] or mapId
  end

  function A.canonicalMap(mapId) return record(mapId) and A.sharedMap(mapId) or nil end

  function A.mapInfo(mapId)
    if type(mapId) ~= "string" then return nil end
    local name = landmark(mapId) or ""
    local environment = "ROUTE"
    if not OUTSIDE[mapId] and CAVES[name] then environment = "CAVE"
    elseif not OUTSIDE[mapId] and TOWERS[name] then environment = "DUNGEON"
    elseif name:find("_CITY$") or name:find("_TOWN$") then environment = "TOWN" end
    return { environment = environment, place = "UNOVA_" .. name, landmark = name,
             tileset = name:find("FOREST$") and "TILESET_FOREST" or nil }
  end

  -- ------------------------------------------------------------- tables

  local tablesOf = {}
  function A.tables(mapId)
    if type(mapId) ~= "string" then return {} end
    if tablesOf[mapId] then return tablesOf[mapId] end
    local entries, rec = {}, record(mapId)
    if not rec then return entries end
    local info = A.mapInfo(mapId)
    local ground = MapContext.landTerrain(info)
    for _, kind in ipairs(KINDS) do
      -- (spring's, or the first season that has any)
      local def, passing
      for n = 1, tonumber((rec.native or {}).seasons) or 1 do
        local t = seasonTable(mapId, kind, n)
        if t and (tonumber(t.rate) or 0) > 0 then def = def or t else passing = true end
      end
      local slots, whole = {}, def ~= nil
      for i, s in ipairs(def and def.slots or {}) do
        if type(s.species) ~= "string" then whole = false break end
        slots[i] = { species = s.species, level = s.minLevel, maxLevel = s.maxLevel }
      end
      if whole and #slots == #ODDS[kind] then
        local method
        if kind == "rustlingGrass" and ground == "cave" then method = "dust"
        elseif kind == "rustlingGrass" and BRIDGES[info.landmark] then method = "shadow" end
        entries[#entries + 1] = { kind = kind, terrain = WET[kind] or ground, method = method,
                                  def = { rate = def.rate, slots = slots }, weights = ODDS[kind],
                                  pooled = (RARE[kind] or kind == "darkGrass") or nil,
                                  isolated = RARE[kind] or nil,
                                  -- (gone in some season: no species may live there alone)
                                  passing = passing }
      end
    end
    tablesOf[mapId] = entries
    return entries
  end

  -- By average wild level, as on Gen 3 and 4; of a group of copies only the first.
  function A.mapOrder()
    local order, level = {}, {}
    for _, id in ipairs(reg.ids("encounters")) do
      if A.sharedMap(id) == id then
        local sum, n, any = 0, 0, false
        for _, entry in ipairs(A.tables(id)) do
          any = true
          for _, s in ipairs(entry.isolated and {} or entry.def.slots) do
            sum, n = sum + (s.level + s.maxLevel) / 2, n + 1
          end
        end
        -- (a bridge has its shadows alone)
        if any and n == 0 then
          for _, s in ipairs(A.tables(id)[1].def.slots) do sum, n = sum + (s.level + s.maxLevel) / 2, n + 1 end
        end
        if n > 0 then order[#order + 1], level[id] = id, sum / n end
      end
    end
    table.sort(order, function(a, b)
      if level[a] ~= level[b] then return level[a] < level[b] end
      return a < b
    end)
    return order
  end

  -- (its grass has no hours: nothing in the cart says who keeps to the night)
  function A.timeOf() return nil end

  function A.assemble(_, _, result)
    local out = {}
    for i, s in ipairs(result.slots) do
      out[i] = { species = s.species, level = s.level, minLevel = s.level, maxLevel = s.maxLevel or s.level }
    end
    return { rate = result.rate, slots = out }
  end

  -- ---------------------------------------------------------------- hooks

  function A.kindOfTerrain(terrain)
    if NUMBER[terrain] then return terrain end
    if terrain == "land" or terrain == "indoor" then return "grass" end
    if terrain == "fish" or terrain == "superRod" or terrain == "fish.super" then return "fishing" end
    -- (there is no Good Rod)
    if terrain == "goodRod" or terrain == "fish.good" then return "goodRod" end
    return nil
  end

  function A.rollKind(ctx)
    if type(ctx) ~= "table" then return nil end
    if ctx.table ~= nil then return NUMBER[ctx.table] and ctx.table or nil end
    return ctx.terrain == "water" and "water" or "grass"
  end

  -- Every slot the roll can have come from, in the season it is.
  function A.slotCandidates(mapId, kind, _, rolled)
    local t = NUMBER[kind] and seasonTable(mapId, kind, season())
    local level, out = tonumber(rolled.level), {}
    for i, s in ipairs(t and t.slots or {}) do
      if s.species == rolled.species and (not level or level >= s.minLevel and level <= s.maxLevel) then
        out[#out + 1] = i
      end
    end
    return out
  end

  function A.slotIndex(mapId, kind, ctx, rolled)
    return A.slotCandidates(mapId, kind, ctx, rolled)[1]
  end

  function A.slotWeights(kind) return ODDS[kind] end

  function A.fishingKind() return nil end

  -- encounter.table's preview: { [species] = percent }
  function A.distribution(table_, kind)
    local weights, dist = ODDS[kind] or LAND, {}
    for i, slot in ipairs(table_.slots) do
      if slot.species then dist[slot.species] = (dist[slot.species] or 0) + (weights[i] or 0) end
    end
    return dist
  end

  -- What no hook reaches: the second Pokemon of a pair in dark grass, drawn when the battle is
  -- made (src/core/game5/Identity.lua), and Deerling's and Sawsbuck's coat, which a species
  -- answered by a hook loses. `pick(mapId, kind, rolled)` answers a species id or nil. Once per
  -- engine module, re-pointed on every load.
  local COATS = { [585] = true, [586] = true }
  function A.installPairs(pick)
    local Identity, Records = engine("src.core.game5.Identity"), engine("src.mods.DSRecords")
    if not (Identity and Records and Identity.encounter) then return end
    local slot = Identity.__modernSpawnsPair
    if not slot then
      slot = { original = Identity.encounter }
      Identity.__modernSpawnsPair = slot
      Identity.encounter = function(b, o, second)
        if slot.on then pcall(slot.on, b, o, second) end
        return slot.original(b, o, second)
      end
    end
    slot.on = function(b, o, second)
      local g = game()
      if not (g and b and b.game == g and type(o) == "table") then return end
      if second and o.method == 2 and not o.second then
        local id, level, form = b.data:wildSlot(math.random(100), o.area, o.method, b.season)
        if id then o.second = { species = id, level = level, form = form } end
      end
      local found = second and o.second or not second and o.species and o
      if not found then return end
      if second and o.method == 2 and not found.__modernSpawns then
        found.__modernSpawns = true
        local z = g.field:zone(g.player.map)
        local own = Records.id(found.species, "species", 5, g.data)
        local id = own and pick("ZONE_" .. z.id, "darkGrass", { species = own, level = found.level })
        local number = id and id ~= own and Records.number(id, "species", 5, g.data)
        if number then found.species, found.form = number, nil end
      end
      if COATS[found.species] and found.form == nil then found.form = season() - 1 end
    end
    mod.events:on("session.ending", function() slot.on = nil end)
  end

  -- -------------------------------------------------------------- area

  function A.hasWater(mapId)
    for _, entry in ipairs(A.tables(mapId)) do if entry.kind == "water" then return true end end
    return false
  end

  -- The place's name in the cart's own words (message bank 89), else the id made readable.
  function A.mapName(mapId)
    local name
    pcall(function() name = game().text:get(89, zone(mapId).place) end)
    if type(name) ~= "string" or not name:find("%S") then name = tostring(mapId):gsub("_", " ") end
    return (name:gsub("[\r\n\f]", " "))
  end

  -- -------------------------------------------------------------- save

  -- game.player.caught is keyed by the National number, as text.
  function A.owned(g, id)
    local rec = reg.get("pokemon", id)
    local caught = g and g.player and g.player.caught
    return type(rec) == "table" and rec.dex ~= nil and type(caught) == "table"
      and caught[tostring(rec.dex)] == true
  end

  -- The Hall of Fame's own flag (src/world/game5/WorldAPI.lua N.weekly).
  function A.leagueCleared(g)
    local flags = g and g.player and g.player.flags
    return type(flags) == "table" and flags[0x960] == true
  end

  return A
end
