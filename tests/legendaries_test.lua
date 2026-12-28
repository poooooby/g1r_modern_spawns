-- Standalone: luajit mods/modern_spawns/tests/legendaries_test.lua (from the
-- gen1recomp root; needs Red's imported data under red/).
-- LEGENDARIES: hosted legendary/mythical/Ultra Beast encounters at 1/1024, 1/2048 and 1/1024,
-- only on their home maps, never once owned, never in the tables themselves.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local Runtime = require("src.mods.Runtime")
local Data = require("src.core.Data")
Data:load()

local run = T.sdk.loadMods({ H.modRoot() .. "/tests/fixtures/modern/national_dex",
                             "mods/modern_spawns" }, { data = Data })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.modSave.modern_spawns = { seed = "PALLET" }
loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9" }
local api = loader.exports.modern_spawns
local set, game = H.manager(loader)

local function setOption(key, value)
  loader.modOptions.modern_spawns[key] = value
  loader.events:emit("mod.options_changed", { mod = "modern_spawns", key = key, value = value })
end

-- an encounter the engine rolled, run through encounter.species with a
-- fixed integer RNG (1 always wins a 1-in-N roll, 2 never does)
local function encounter(mapId, terrain, rngValue)
  local def = Data.encounters[mapId][terrain == "water" and "water" or "grass"]
  local slot = def.slots[1]
  return Runtime.call("encounter.species", function(e) return e end,
    { species = slot.species, level = slot.level },
    { mapId = mapId, terrain = terrain, rng = function(lo) return rngValue or lo end }), slot
end

local function homeOf(homes, id)
  local found = {}
  for mapId, byKind in pairs(homes) do
    for kind, list in pairs(byKind) do
      for _, h in ipairs(list) do
        if h.id == id then found[#found + 1] = mapId .. ":" .. kind end
      end
    end
  end
  table.sort(found)
  return found
end

-- ------- homes

T.eq(api.settings().legendaries, false, "LEGENDARIES defaults to OFF")
local homes = api.legendaryHomes()
T.check(type(homes) == "table", "homes are computed")
local function anyAt(mapId, prefix)
  for _, where in ipairs(homeOf(homes, mapId)) do
    if where:sub(1, #prefix) == prefix then return true end
  end
  return false
end
T.check(anyAt("ZAPDOS", "POWER_PLANT"), "Zapdos lives in the Power Plant ("
  .. table.concat(homeOf(homes, "ZAPDOS"), ", ") .. ")")
T.check(anyAt("ARTICUNO", "SEAFOAM_ISLANDS"), "Articuno lives in the Seafoam Islands ("
  .. table.concat(homeOf(homes, "ARTICUNO"), ", ") .. ")")
T.check(anyAt("MEWTWO", "CERULEAN_CAVE"), "Mewtwo lives in Cerulean Cave ("
  .. table.concat(homeOf(homes, "MEWTWO"), ", ") .. ")")
for _, early in ipairs({ "ROUTE_1", "ROUTE_2", "VIRIDIAN_FOREST", "MT_MOON_1F", "ROUTE_3" }) do
  T.eq(homes[early], nil, early .. " hosts no legendary")
end
for mapId, byKind in pairs(homes) do
  for kind in pairs(byKind) do
    local top = 0
    for _, slot in ipairs(Data.encounters[mapId][kind].slots) do
      top = math.max(top, slot.level)
    end
    T.check(top >= 30, mapId .. " " .. kind .. " reaches level 30")
  end
end

-- ------- the rare roll

local plain = encounter("POWER_PLANT", "grass", 1)
T.neq(plain.species, "ZAPDOS", "OFF: even a winning roll gives no legendary")

setOption("legendaries", "on")
local hostList = homes.POWER_PLANT.grass
local hostSet = {}
for _, h in ipairs(hostList) do hostSet[h.id] = h.category end
-- only once the League is beaten: the save's Hall of Fame holds a team
local early = encounter("POWER_PLANT", "grass", 1)
T.check(hostSet[early.species] == nil, "before the Hall of Fame even a winning roll gives no legendary")
T.eq(api.legendaryFor("POWER_PLANT", "grass"), nil, "legendaryFor waits for the League too")
game.save.hallOfFame = { { { species = "VENUSAUR", level = 60 } } }
local won, slot = encounter("POWER_PLANT", "grass", 1)
T.check(hostSet[won.species] ~= nil, "ON + winning roll: a Power Plant host appears ("
  .. tostring(won.species) .. ")")
T.eq(won.level, slot.level, "at the level the engine rolled")
T.eq(hostSet[won.species], "legendary", "the legendary roll comes first")
local lost = encounter("POWER_PLANT", "grass", 2)
T.check(hostSet[lost.species] == nil, "a losing roll changes nothing")
local elsewhere = encounter("ROUTE_1", "grass", 1)
T.check(Data.pokemon[elsewhere.species] and not hostSet[elsewhere.species],
        "a map with no home never gets one")

-- the odds the roll asks for
local asked = {}
Runtime.call("encounter.species", function(e) return e end,
  { species = Data.encounters.POWER_PLANT.grass.slots[1].species,
    level = Data.encounters.POWER_PLANT.grass.slots[1].level },
  { mapId = "POWER_PLANT", terrain = "grass",
    rng = function(lo, hi) asked[#asked + 1] = hi return 2 end })
T.eq(asked[1], 1024, "legendaries roll 1 in 1024")

-- Ultra Beasts: hosted under a category of their own, at a legendary's odds (complete_test
-- checks every one has a home with the real WoobleDex; this fixture may register none)
T.eq(H.module("src/config.lua").legendaryOdds("ultra_beast"), 1024,
  "an Ultra Beast rolls 1 in 1024, as a legendary")
local UB = { NIHILEGO = true, BUZZWOLE = true, PHEROMOSA = true, XURKITREE = true, CELESTEELA = true,
  KARTANA = true, GUZZLORD = true, POIPOLE = true, NAGANADEL = true, STAKATAKA = true, BLACEPHALON = true }
local ubHomes, ubWrong, ubMap, ubId = 0, {}, nil, nil
for mapId, byKind in pairs(homes) do
  for _, list in pairs(byKind) do
    for _, h in ipairs(list) do
      if UB[h.id] then
        ubHomes = ubHomes + 1
        if h.category ~= "ultra_beast" then ubWrong[#ubWrong + 1] = h.id end
        if not ubMap or mapId < ubMap then ubMap, ubId = mapId, h.id end
      elseif h.category == "ultra_beast" then ubWrong[#ubWrong + 1] = h.id end
    end
  end
end
T.eq(#ubWrong, 0, "an Ultra Beast host is an ultra_beast, and only they are ("
  .. table.concat(ubWrong, ", ") .. ")")
if ubMap then
  local rare
  for _, r in ipairs((api.encounters(ubMap) or {}).rare or {}) do
    if r.id == ubId then rare = r end
  end
  T.eq(rare and rare.category, "ultra_beast", ubMap .. ": its area list names " .. ubId .. " an Ultra Beast")
  T.eq(rare and rare.odds, 1024, "at 1 in 1024, a legendary's odds")
end

-- legendaryFor: the same roll for a mod that picks species itself (a
-- visible overworld spawn), on the mod's own seeded RNG
local hits, onlyHosts = 0, true
for _ = 1, 20000 do
  local id = api.legendaryFor("POWER_PLANT", "grass")
  if id then
    hits = hits + 1
    if not hostSet[id] then onlyHosts = false end
  end
end
T.check(hits > 0 and hits < 200, "legendaryFor hits about 1 in 1024 on a home map (" .. hits .. "/20000)")
T.check(onlyHosts, "and only ever with that map's hosts")
local strays = 0
for _ = 1, 5000 do
  if api.legendaryFor("ROUTE_1", "grass") then strays = strays + 1 end
end
T.eq(strays, 0, "legendaryFor never answers on a map with no home")

-- ------- owned species stop appearing

local owned = {}
for _, h in ipairs(hostList) do
  if h.category == "legendary" then owned[h.id] = true end
end
game.save.pokedex = { owned = owned, seen = {} }
local afterCatch = encounter("POWER_PLANT", "grass", 1)
T.check(not owned[afterCatch.species], "an owned legendary never appears again ("
  .. tostring(afterCatch.species) .. ")")
if next(owned) then
  local mythicalLeft = false
  for _, h in ipairs(hostList) do
    if h.category == "mythical" then mythicalLeft = true end
  end
  if mythicalLeft then
    T.eq(hostSet[afterCatch.species], "mythical", "a mythical host can still appear")
  end
end
game.save.pokedex = nil

-- ------- every SPAWN MODE, and the tables stay clean

setOption("spawn_mode", "random")
local randomWin = encounter("POWER_PLANT", "grass", 1)
T.check(hostSet[randomWin.species] ~= nil, "RANDOM mode still rolls legendaries first")
setOption("spawn_mode", "map")
T.check(hostSet[encounter("POWER_PLANT", "grass", 1).species] ~= nil,
        "EVERY MAP mode too")
setOption("spawn_mode", "seeded")
for mapId in pairs(Data.encounters) do
  for _, terrain in ipairs({ "grass", "water" }) do
    local tbl = api.tableFor(mapId, terrain)
    for _, s in ipairs(tbl and tbl.slots or {}) do
      T.check(not hostSet[s.species] and s.species ~= "MEWTWO" and s.species ~= "MEW"
              and not UB[s.species],
              "no special species in " .. mapId .. " " .. terrain)
    end
  end
end

-- ------- the MODS -> Modern Spawns row

local _, schemaByKey = H.schema()
T.eq(schemaByKey.legendaries.label, "LEGENDARIES", "LEGENDARIES is a Mod Manager row")
T.eq(schemaByKey.legendaries.default, "off", "defaulting to OFF")
set("legendaries", "off")
T.eq(api.settings().legendaries, false, "turned OFF from the MODS menu")
T.check(not hostSet[encounter("POWER_PLANT", "grass", 1).species],
        "and a winning roll gives no legendary")
local offHits = 0
for _ = 1, 5000 do
  if api.legendaryFor("POWER_PLANT", "grass") then offHits = offHits + 1 end
end
T.eq(offHits, 0, "legendaryFor answers nil with LEGENDARIES OFF")

run.release()
T.finish("modern_spawns legendaries")
