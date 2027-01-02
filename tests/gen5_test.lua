-- Standalone: luajit mods/modern_spawns/tests/gen5_test.lua (from the gen1recomp root; needs Black
-- imported). The wild Pokemon of Black / White, through the engine's own rolls:
--   * COMPLETE: every species can be had in every season, nothing under 5%, no legendary;
--   * grass, dark grass, rustling grass, dust clouds, water, ripples and both fishing tables become
--     the map's own Pokemon at the season's levels; the pair in dark grass too;
--   * the copies of one room are one map; what is not the map's own (an outbreak) stays;
--   * night by the game's own clock, LEGENDARIES after the League, launcher seeds.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_GEN5_VERSION or "black"
local data, game = H.gen5Data(VERSION)
if not data then print("[skip] " .. VERSION .. " is not imported") return end

local run = H.loadDS(T, { "mods/modern_spawns" }, data, game, VERSION, 5)
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
local Runtime = require("src.mods.Runtime")
local DSHooks = require("src.mods.DSHooks")
local Records = require("src.mods.DSRecords")
local Clock = require("src.core.game5.Clock")
local Identity = require("src.core.game5.Identity")
local api = assert(loader.exports.modern_spawns, "exports")
local options = { enabled = "on", max_generation = "9", spawn_mode = "complete", time_of_day = "off",
                  legendaries = "off" }
loader.modOptions.modern_spawns = options
loader.modSave.modern_spawns = { seed = "UNOVA" }
game.player = game.player or {}
local p = game.player
p.party, p.flags, p.caught = p.party or {}, p.flags or {}, p.caught or {}
game.season = 1
local function with(changes)
  for k, v in pairs(changes) do options[k] = v end
  api.invalidate()
end
math.randomseed(7)

T.eq(api.generation(), 5, "the running game is a Gen 5 one")
local DEX = os.getenv("MS_DEX") == "1"
T.eq(table.concat(api.generations(), ","), DEX and "1,2,3,4,5,6,7,8,9" or "1,2,3,4,5",
  "GEN 1-9 is what is registered")

local content = require("src.mods.DSContent")
local function rec(name, id) return content.at(name)(data[content.NAMES[name]], id) end
local mapIds = content.ids("encounters")(data[content.NAMES.encounters])
T.eq(#mapIds, 112, "every wild zone")
local function idOf(number) return Records.id(number, "species", 5, data) end
local profile = {}
for _, c in ipairs(api.candidates({ maxGeneration = 9, includeSpecial = true })) do profile[c.id] = c end

-- ------- the engine's preview (mod.world:effectiveEncounters) says what encounters() says, and
-- the same list in every season

-- (at a fixed time of day: night falls at another hour in each season)
local realPeriod = Clock.period
for _, try in ipairs({ { "off", 1 }, { "strict", 1 }, { "strict", 3 }, { "randomized", 1 }, { "randomized", 3 } }) do
  local tod = try[1]
  Clock.period = function() return try[2] end
  with({ time_of_day = tod == "off" and "off" or "strict", spawn_mode = tod == "randomized" and tod or "complete" })
  local function call(cart, ctx) return Runtime.call("encounter.table", function(d) return d end, cart, ctx) end
  local first, changed = {}, {}
  for season = 1, 4 do
    game.season = season
    local lists, longer, wrong = H.previewAgainstOdds(call, api, mapIds,
      { kinds = { grass = "grass", water = "water" }, total = 100 })
    T.check(lists >= 40 and longer > 30, "preview, " .. tod .. ", season " .. season .. ": lists with pools read (" .. lists .. ", " .. longer .. ")")
    T.eq(wrong, "", "preview, " .. tod .. ", season " .. season .. ": lists what encounters() lists, at its odds")
    for _, mapId in ipairs(mapIds) do
      local list = H.serialize(call({}, { mapId = mapId, terrain = "grass" }))
      first[mapId] = first[mapId] or list
      if first[mapId] ~= list then changed[#changed + 1] = mapId end
    end
  end
  T.eq(table.concat(changed, " "), "", "preview, " .. tod .. ": no season changes it")
end
Clock.period = realPeriod
with({ time_of_day = "off", spawn_mode = "complete" })
game.season = 1

-- ------- COMPLETE over the whole region, in every season

for _, setting in ipairs({ { "9", "off", 5 }, { "1", "off", 1 }, { "9", "prefer", 5 }, { "9", "strict", 5 } }) do
  with({ max_generation = setting[1], time_of_day = setting[2] })
  for season = 1, 4 do
    game.season = season
    local name = "GEN 1-" .. setting[1] .. " " .. setting[2] .. " season " .. season
    local seen, special, low, sums = {}, 0, {}, 0
    for _, mapId in ipairs(mapIds) do
      for _, period in ipairs({ "day", "night" }) do
        for _, s in ipairs((api.encounters(mapId, { period = period }) or {}).sections or {}) do
          local total = 0
          for _, m in ipairs(s.mons) do
            total, seen[m.id] = total + m.chance, true
            if profile[m.id].special then special = special + 1 end
            if m.chance < 4.999 then low[#low + 1] = mapId .. " " .. s.method .. " " .. m.id .. " " .. m.chance end
          end
          if math.abs(total - 100) > 0.01 then sums = sums + 1 end
        end
      end
    end
    local ok, missing = H.obtainable(seen, api, setting[3]), {}
    for id, c in pairs(profile) do
      if not c.special and c.generation <= setting[3] and not ok(id) then missing[#missing + 1] = id end
    end
    table.sort(missing)
    T.eq(table.concat(missing, " "), "", name .. ": every species can be caught or evolved")
    T.eq(special, 0, name .. ": no legendary in a table")
    T.eq(table.concat(low, ", ", 1, math.min(3, #low)), "", name .. ": nobody under 5%")
    T.eq(sums, 0, name .. ": each list adds up to 100%")
  end
end
with({ max_generation = "9", time_of_day = "off" })
game.season = 1

-- ------- places

local function methods(mapId)
  local out = {}
  for _, s in ipairs(api.encounters(mapId).sections) do out[#out + 1] = s.method end
  return table.concat(out, " ")
end
T.eq(methods("ZONE_152"), "grass dark rustle", "the Dreamyard: grass, dark grass, rustling grass")
T.eq(methods("ZONE_195"), "cave dust", "Chargestone Cave: its floor and its dust clouds")
T.eq(methods("ZONE_253"), "shadow", "Driftveil Drawbridge: its flying shadows alone")
T.eq(methods("ZONE_6"), "surf ripple super rippleRod", "Striaton City: its water")
T.eq(api.encounters("ZONE_6").name, "Striaton City", "by the game's own names")
game.season = 4
T.check(not methods("ZONE_113"):find("grass", 1, true), "no grass under Icirrus City's snow")
T.check(methods("ZONE_205"):find("dark", 1, true) ~= nil, "Dragonspiral Tower's dark grass is winter's")
game.season = 1
T.check(methods("ZONE_113"):find("grass", 1, true) ~= nil, "back in spring")
local a, b = api.encounters("ZONE_166"), api.encounters("ZONE_170")
T.eq(H.serialize(a.sections), H.serialize(b.sections), "Relic Castle's copied rooms share their Pokemon")
local s160, s166 = H.serialize(api.encounters("ZONE_160").sections), H.serialize(a.sections)
T.check(s160 ~= s166, "its other floors have their own")

-- ------- rolls through the engine's own code

local NUMBER = { grass = 1, darkGrass = 2, rustlingGrass = 3, water = 4, ripplingWater = 5, fishing = 6, ripplingFishing = 7 }
local METHOD = { grass = "grass", darkGrass = "dark", rustlingGrass = "rustle", water = "surf",
                 ripplingWater = "ripple", fishing = "super", ripplingFishing = "rippleRod" }
local function roll(mapId, kind, own)
  local bank = rec("encounters", mapId).native.bank
  local species, level = DSHooks.encounter(game, mapId, NUMBER[kind] > 3 and "water" or "land", own or function()
    return game.battle.data:wildSlot(math.random(100), bank, NUMBER[kind], game.season)
  end, NUMBER[kind] > 5 and "fishing" or "wild", kind)
  return species and idOf(species), level
end
local function chances(mapId, method)
  local out = {}
  for _, s in ipairs(api.encounters(mapId).sections) do
    if s.method == method then for _, m in ipairs(s.mons) do out[m.id] = m end end
  end
  return out
end
for _, case in ipairs({ { "ZONE_155", "grass", 1 }, { "ZONE_155", "darkGrass", 1 }, { "ZONE_155", "rustlingGrass", 1 },
                        { "ZONE_365", "water", 1 }, { "ZONE_365", "ripplingWater", 1 }, { "ZONE_365", "fishing", 1 },
                        { "ZONE_365", "ripplingFishing", 1 }, { "ZONE_331", "grass", 3 }, { "ZONE_200", "grass", 4 },
                        { "ZONE_170", "grass", 1 } }) do
  local mapId, kind = case[1], case[2]
  game.season = case[3]
  local want = chances(mapId, mapId == "ZONE_200" and "cave" or mapId == "ZONE_170" and "cave" or METHOD[kind])
  local got, bad, far, off = {}, {}, {}, 0
  local lookOf = {} -- a species with looks is listed once
  for _, c in ipairs(api.candidates({})) do for _, v in ipairs(c.variants or {}) do lookOf[v] = c.id end end
  for _ = 1, 4000 do
    local id, level = roll(mapId, kind)
    id = lookOf[id] or id
    got[id] = (got[id] or 0) + 1
    if not want[id] then bad[id] = true
    elseif level < want[id].minLevel or level > want[id].maxLevel then off = off + 1 end
  end
  for id, m in pairs(want) do
    if math.abs((got[id] or 0) / 40 - m.chance) > 3 then far[#far + 1] = id .. " " .. (got[id] or 0) / 40 .. "/" .. m.chance end
  end
  local name = mapId .. " " .. kind .. " season " .. case[3]
  T.check(next(want) ~= nil, name .. ": listed")
  T.eq(next(bad), nil, name .. ": only the map's own Pokemon")
  T.eq(table.concat(far, " "), "", name .. ": as often as the odds say")
  T.eq(off, 0, name .. ": at the levels the list says")
end
game.season = 1
T.eq(roll("ZONE_155", "grass", function() return 16, 77 end), "PIDGEY", "a level no slot has is left alone (an outbreak)")
T.eq(roll("ZONE_155", "grass", function() return nil end), nil, "no encounter stays none")

-- ------- the pair in dark grass, and Deerling's coat

do
  local field, zone = game.field, rec("encounters", "ZONE_155").native.bank
  local realZone = field.zone
  field.zone = function() return { id = 155, encounter = zone } end
  local want, foreign, n = chances("ZONE_155", "dark"), nil, 0
  for _ = 1, 300 do
    local o = { area = zone, method = 2, season = 1 }
    game.battle.season = 1
    local b = setmetatable({ game = game, season = 1, p = p }, { __index = game.battle })
    local ok, mon = pcall(Identity.encounter, b, o, true)
    if not ok then foreign = mon break end
    n = n + 1
    if not want[idOf(mon.id)] then foreign = idOf(mon.id) end
  end
  T.eq(foreign, nil, "the second Pokemon of a pair is the map's own (" .. n .. ")")
  options.enabled = "off"
  api.invalidate()
  local cart = {}
  for _, s in ipairs(rec("encounters", "ZONE_155").darkGrass.slots) do cart[s.species] = true end
  for _ = 1, 100 do
    local b = setmetatable({ game = game, season = 1, p = p }, { __index = game.battle })
    local mon = Identity.encounter(b, { area = zone, method = 2, season = 1 }, true)
    if not cart[idOf(mon.id)] then foreign = idOf(mon.id) end
  end
  T.eq(foreign, nil, "MODERN SPAWNS OFF: the game's own pair")
  options.enabled = "on"
  api.invalidate()
  game.season = 4
  local b = setmetatable({ game = game, season = 4, p = p }, { __index = game.battle })
  T.eq(Identity.encounter(b, { area = zone, method = 1, species = 585, level = 20 }).form, 3, "a Deerling wears the season")
  field.zone = realZone
  game.season = 1
end

-- ------- the other modes

for _, mode in ipairs({ "seeded", "randomized", "map" }) do
  with({ spawn_mode = mode })
  Runtime.emit("map.entered", { mapId = "ZONE_170" })
  local want, foreign = chances("ZONE_170", "cave"), nil
  for _ = 1, 300 do local id = roll("ZONE_170", "grass") if not want[id] then foreign = id end end
  T.eq(foreign, nil, mode .. ": the map's one roster")
end
Runtime.emit("map.entered", { mapId = "ZONE_155" })
local first = H.serialize(api.tableFor("ZONE_155", "grass"))
Runtime.emit("map.entered", { mapId = "ZONE_155" })
T.check(H.serialize(api.tableFor("ZONE_155", "grass")) ~= first, "EVERY MAP: drawn again on the next visit")
with({ spawn_mode = "random" })
do
  local seen, kinds = {}, 0
  for _ = 1, 200 do local id = roll("ZONE_155", "grass") if not seen[id] then seen[id], kinds = true, kinds + 1 end end
  T.check(kinds > 20, "CHAOS: many species in one wood (" .. kinds .. ")")
end
with({ spawn_mode = "complete", enabled = "off" })
do
  local cart, foreign = {}, nil
  for _, s in ipairs(rec("encounters", "ZONE_155").grass.slots) do cart[s.species] = true end
  for _ = 1, 200 do local id = roll("ZONE_155", "grass") if not cart[id] then foreign = id end end
  T.eq(foreign, nil, "MODERN SPAWNS OFF: the game's own")
  for id in pairs(chances("ZONE_155", "grass")) do if not cart[id] then foreign = id end end
  T.eq(foreign, nil, "and so says the list")
end
with({ enabled = "on" })

-- ------- night, by the game's clock

with({ time_of_day = "strict" })
do
  local real, wrong = Clock.period, {}
  for _, case in ipairs({ { 1, "day" }, { 2, "day" }, { 3, "night" }, { 4, "night" } }) do
    Clock.period = function() return case[1] end
    T.eq(api.encounters("ZONE_155").period, case[2], "the game's period " .. case[1] .. " is " .. case[2])
    for _, mapId in ipairs({ "ZONE_155", "ZONE_365", "ZONE_152" }) do
      for _ = 1, 200 do
        local c = profile[roll(mapId, "grass")]
        if c.timeOfDayOnly and c.timeOfDay ~= case[2] then wrong[#wrong + 1] = mapId .. " " .. c.id end
      end
    end
  end
  Clock.period = real
  T.eq(table.concat(wrong, ", "), "", "STRICT: nobody out at the wrong time")
end
with({ time_of_day = "off", legendaries = "on" })

-- ------- LEGENDARIES

do
  local home, host
  for mapId, byKind in pairs(api.legendaryHomes()) do
    if byKind.grass and byKind.grass[1] then home, host = mapId, byKind.grass break end
  end
  T.check(home ~= nil, "legendaries have homes (" .. tostring(home) .. ")")
  local function met()
    local rare = 0
    for _ = 1, 2000 do if profile[roll(home, "grass")].special then rare = rare + 1 end end
    return rare
  end
  T.eq(met(), 0, "none before the League")
  T.eq(#api.encounters(home).rare, 0, "nor listed")
  p.flags[0x960] = true
  T.check(#api.encounters(home).rare > 0, "after it they are listed")
  local realRandom = math.random
  math.random = function(x, y) if x and (y or x) >= 1024 then return 1 end if y then return realRandom(x, y) end if x then return realRandom(x) end return realRandom() end
  local rare = met()
  math.random = realRandom
  T.check(rare > 0, "and can be met")
  for _, h in ipairs(host) do p.caught[tostring(profile[h.id].dex)] = true end
  local left = 0
  for _, r in ipairs(api.encounters(home).rare) do
    for _, h in ipairs(host) do if r.id == h.id then left = left + 1 end end
  end
  T.eq(left, 0, "never one that is owned")
  p.flags[0x960], p.caught = nil, {}
end
with({ legendaries = "off" })

-- ------- a mod that rolls the tables itself (Vivid Worlds)

do
  local function own(mapId, kind)
    return function()
      return game.battle.data:wildSlot(math.random(100), rec("encounters", mapId).native.bank, NUMBER[kind], game.season)
    end
  end
  local function odds(mapId, method)
    local out = {}
    for id, m in pairs(chances(mapId, method)) do out[id] = m.chance end
    return out
  end
  game.season = 1
  local slot = rec("encounters", "ZONE_155").grass.slots[1]
  H.speciesForChecks(T, { api = api, generation = 5, data = data, with = with,
    own = { "ZONE_155", Records.number(slot.species, "species", 5, data), slot.minLevel },
    cases = { { "ZONE_155", { terrain = "grass" }, own("ZONE_155", "grass"), want = odds("ZONE_155", "grass") },
              { "ZONE_155", { terrain = "grass", table = "darkGrass" }, own("ZONE_155", "darkGrass"), want = odds("ZONE_155", "dark") },
              { "ZONE_365", { terrain = "water" }, own("ZONE_365", "water"), want = odds("ZONE_365", "surf") } },
    foreign = { { "ZONE_155", 16, 77, { terrain = "grass" } }, { "ZONE_155", 16, 5, { terrain = "grass", table = "nothing" } } } })
end

-- ------- seeds from the launcher

Runtime.emit("save.loaded", { save = p })
T.eq(options.seed, "UNOVA", "SEED shows the save's seed")
options.seed = "TYPED"
Runtime.emit("save.loaded", { save = p })
T.eq(loader.modSave.modern_spawns.seed, "TYPED", "a seed typed in the launcher becomes the save's")

T.finish("modern_spawns " .. VERSION)
