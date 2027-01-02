-- Standalone: luajit mods/modern_spawns/tests/gen4_test.lua (from the gen1recomp root; needs
-- HeartGold imported). The wild Pokemon of HeartGold / SoulSilver, through the engine's own rolls:
--   * the API 3 load, and the features of Red to Emerald staying out;
--   * COMPLETE: every species can be had, nothing under 5%, no legendary in a table;
--   * a walking, surfing and fishing roll becomes the map's own Pokemon at the cart's levels;
--   * what is not the map's own (outbreaks, roamers, the Bug Contest, the Unown halls) stays;
--   * day and night, LEGENDARIES after the League, seeds typed or rerolled in the launcher.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_GEN4_VERSION or "heartgold" -- (the _ss suites set it)
local data, game = H.gen4Data(VERSION)
if not data then print("[skip] " .. VERSION .. " is not imported") return end

-- the clock the engine and the mod read (set before the load: the sandbox takes its own copy)
local realDate, hour = os.date, 12
os.date = function(fmt, t)
  if fmt == "*t" and not t then return { hour = hour, min = 0, sec = 0, day = 1, month = 1, year = 2026, wday = 5, yday = 1 } end
  return realDate(fmt, t)
end

local run = T.sdk.loadMods({ "mods/modern_spawns" }, { data = data, generation = 4, version = VERSION })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.game, game.mods, game.data = game, loader, data
local Runtime = require("src.mods.Runtime")
local DSHooks = require("src.mods.DSHooks")
local DSFishing = require("src.mods.DSFishing")
local Ids = require("src.mods.gen4.Ids")
local Maps = require("src.core.game4.Maps")
local Wild = require("src.core.game4.battle.Wild")
local api = assert(loader.exports.modern_spawns, "exports")
local options = { enabled = "on", max_generation = "9", spawn_mode = "complete", time_of_day = "off",
                  legendaries = "off" }
loader.modOptions.modern_spawns = options
loader.modSave.modern_spawns = { seed = "JOHTO" }

-- options change between launches, never in the game
local function with(changes)
  for k, v in pairs(changes) do options[k] = v end
  api.invalidate()
end
math.randomseed(7)

T.eq(api.generation(), 4, "the running game is a Gen 4 one")
T.eq(table.concat(api.generations(), ","), "1,2,3,4", "GEN 1-9 is the 493 the cart has")
T.check(api.starter == nil or api.starter() == nil, "no starter picked")
T.eq(api.trainerTeamFor("X", 1, {}), nil, "trainers keep their teams")

local content = require("src.mods.DSContent")
local function rec(name, id) return content.at(name)(data[content.NAMES[name]], id) end
local mapIds = content.ids("encounters")(data[content.NAMES.encounters])
T.check(#mapIds > 130, "wild maps read (" .. #mapIds .. ")")

local profile = {}
for _, c in ipairs(api.candidates({ maxGeneration = 9, includeSpecial = true })) do profile[c.id] = c end

-- ------- COMPLETE over the whole region

local KEPT = { "RUINS_OF_ALPH_UNDERGROUND_HALL", "RUINS_OF_ALPH_HALL_ENTRANCE_SINJOH_EVENT",
               "NATIONAL_PARK_BUG_CATCHING_CONTEST", "MOUNT_MOON_SQUARE_CLEFAIRY_EVENT",
               "SAFARI_ZONE_ENTRANCE_EXTERIOR" }
for _, setting in ipairs({ { "9", "off", 4 }, { "2", "off", 2 }, { "9", "prefer", 4 }, { "9", "strict", 4 } }) do
  local name = "GEN 1-" .. setting[1] .. " " .. setting[2]
  with({ max_generation = setting[1], time_of_day = setting[2], spawn_mode = "complete" })
  local seen, special, low, sums = {}, 0, {}, 0
  for _, mapId in ipairs(mapIds) do
    for _, period in ipairs({ "day", "night" }) do
      local e = api.encounters(mapId, { period = period, time = "all" })
      for _, s in ipairs(e and e.sections or {}) do
        local fixed = s.method == "old" or s.method == "rock"
        local total = 0
        for _, m in ipairs(s.mons) do
          total = total + m.chance
          local kept = false
          for _, k in ipairs(KEPT) do if k == mapId then kept = true end end
          if not (fixed or kept) then
            seen[m.id] = true
            if profile[m.id].special then special = special + 1 end
            if m.chance < 4.999 then low[#low + 1] = mapId .. " " .. s.method .. " " .. m.id .. " " .. m.chance end
          end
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

with({ max_generation = "9", time_of_day = "off" })
for _, mapId in ipairs(KEPT) do
  T.eq(api.tableFor(mapId, "grass"), nil, mapId .. " keeps the game's Pokemon")
end
T.eq(api.tableFor("MOUNT_SILVER_CAVE_3F", "water"), nil, "no seats in water that is not there")
T.check(api.tableFor("MOUNT_SILVER_CAVE_3F", "grass") ~= nil, "(its cave floor has its own)")

-- ------- rolls through the engine's own code

local function tableOf(mapId) return Wild.table(game.cart, Maps.all[Ids.mapNumber(mapId)].land) end
-- the two rolls that decide whether anything appears always say yes
local step = 0
local function rng(n)
  step = step + 1
  return step <= 2 and 1 or math.random(n)
end
local function roll(mapId, surf, own)
  step = 0
  local species, level = DSHooks.encounter(game, mapId, surf and "water" or "land", own or function()
    return Wild.roll(game.cart, tableOf(mapId), rng, hour, { surf = surf or nil })
  end)
  return species and Ids.of(game.cart):name("species", species), level
end
local function rolls(mapId, surf, count)
  local got, levels, n = {}, {}, 0
  for _ = 1, count * 4 do
    if n == count then break end
    local id, level = roll(mapId, surf)
    if id then n = n + 1 got[id] = (got[id] or 0) + 1 levels[level] = true end
  end
  return got, levels
end
local function chances(mapId, method, time)
  local out = {}
  for _, s in ipairs(api.encounters(mapId, { time = time }).sections) do
    if s.method == method then for _, m in ipairs(s.mons) do out[m.id] = m.chance end end
  end
  return out
end

for _, case in ipairs({ { "ROUTE_29", false, "grass", 12, "DAY" }, { "ROUTE_29", false, "grass", 23, "NITE" },
                        { "ROUTE_46", false, "grass", 6, "MORN" }, { "UNION_CAVE_1F", false, "cave", 12, "DAY" },
                        { "ROUTE_41", true, "surf", 12, nil } }) do
  local mapId, surf, method, at, time = case[1], case[2], case[3], case[4], case[5]
  local name = mapId .. " " .. method .. " " .. (time or "")
  hour = at
  local want = chances(mapId, method, time)
  local got, levels = rolls(mapId, surf, 4000)
  local foreign, far = {}, {}
  for id in pairs(got) do if not want[id] then foreign[#foreign + 1] = id end end
  for id, chance in pairs(want) do
    if math.abs((got[id] or 0) / 40 - chance) > 3 then far[#far + 1] = id .. " " .. (got[id] or 0) / 40 .. "/" .. chance end
  end
  T.eq(table.concat(foreign, " "), "", name .. ": only the map's own Pokemon")
  T.eq(table.concat(far, " "), "", name .. ": as often as the odds say")
  local area, cart = rec("encounters", mapId)[surf and "water" or "grass"], {}
  for _, s in ipairs(time and area.times[time].slots or area.slots) do
    for l = s.minLevel or s.level, s.maxLevel or s.level do cart[l] = true end
  end
  local off = 0
  for l in pairs(levels) do if not cart[l] then off = off + 1 end end
  T.eq(off, 0, name .. ": at the cart's levels")
end
hour = 12

-- ------- what is not the map's own

T.eq(roll("ROUTE_29", false, function() return 243, 40 end), "RAIKOU", "a roaming legendary stays itself")
T.eq(roll("ROUTE_29", false, function() return 16, 77 end), "PIDGEY", "a level no slot has is left alone")
T.eq(roll("NATIONAL_PARK_BUG_CATCHING_CONTEST", false, function() return 123, 13 end), "SCYTHER", "the Bug Contest too")
T.eq(roll("RUINS_OF_ALPH_UNDERGROUND_HALL", false, function() return 201, 5 end), "UNOWN", "and the Unown halls")
T.eq(roll("ROUTE_29", false, function() return nil end), nil, "no encounter stays none")

-- ------- the rods

local function cast(mapId, rod, number, rows)
  local tab = tableOf(mapId)
  return DSFishing.cast(game, rod, mapId, rows or Wild.pool(tab, hour, number), rng,
    function() return Wild.fish(game.cart, tab, rng, hour, number) end, function() return true end)
end
for _, at in ipairs({ 12, 23 }) do
  hour = at
  for number, rod in ipairs({ "OLD_ROD", "GOOD_ROD", "SUPER_ROD" }) do
    local want = chances("ROUTE_32", ({ "old", "good", "super" })[number])
    local foreign, n = {}, 0
    for _ = 1, 600 do
      local species = cast("ROUTE_32", rod, number)
      if species then
        n = n + 1
        local id = Ids.of(game.cart):name("species", species)
        if not want[id] then foreign[id] = true end
      end
    end
    T.check(n > 0 and next(foreign) == nil, rod .. " at " .. at .. ": what the list says (" .. tostring(next(foreign)) .. ")")
  end
end
hour = 12
do
  local rows = Wild.pool(tableOf("ROUTE_32"), 12, 3)
  for _, row in ipairs(rows) do row.species = 223 end -- an outbreak of Remoraid
  local id = Ids.of(game.cart):name("species", (cast("ROUTE_32", "SUPER_ROD", 3, function() return rows end)) or 223)
  local ok = Runtime.call("encounter.fishing", function(_, _, list) return list end, "SUPER_ROD", "ROUTE_32",
    { { species = "REMORAID", minLevel = 40, maxLevel = 40, chance = 100 } })
  T.eq(ok[1].species, "REMORAID", "rows that are not the map's own are left alone")
  T.check(id ~= nil, "(and the cast goes on)")
end

-- ------- the other modes

with({ spawn_mode = "seeded" })
do
  local want, got = chances("ROUTE_30", "grass", "DAY"), rolls("ROUTE_30", false, 400)
  local foreign = {}
  for id in pairs(got) do if not want[id] then foreign[#foreign + 1] = id end end
  T.eq(table.concat(foreign, " "), "", "LIMITED: the map's one roster")
  local before = H.serialize(api.tableFor("ROUTE_30", "grass"))
  api.invalidate()
  T.eq(H.serialize(api.tableFor("ROUTE_30", "grass")), before, "LIMITED: the same again from the same seed")
end
with({ spawn_mode = "map" })
Runtime.emit("map.entered", { mapId = "ROUTE_30" })
local first = H.serialize(api.tableFor("ROUTE_30", "grass"))
Runtime.emit("map.entered", { mapId = "ROUTE_30" })
T.check(H.serialize(api.tableFor("ROUTE_30", "grass")) ~= first, "EVERY MAP: drawn again on the next visit")
with({ spawn_mode = "random" })
do
  local kinds = 0
  for _ in pairs(rolls("ROUTE_30", false, 300)) do kinds = kinds + 1 end
  T.check(kinds > 20, "CHAOS: many species on one route (" .. kinds .. ")")
end
with({ spawn_mode = "complete", enabled = "off" })
do
  local cart, foreign = {}, 0
  for _, s in ipairs(rec("encounters", "ROUTE_29").grass.times.DAY.slots) do cart[s.species] = true end
  for id in pairs(rolls("ROUTE_29", false, 300)) do if not cart[id] then foreign = foreign + 1 end end
  T.eq(foreign, 0, "MODERN SPAWNS OFF: the game's own")
end
with({ enabled = "on" })

-- the preview (mod.world:effectiveEncounters) says what encounters() says on every map, for the
-- time of day asked about whatever the hour is
do
  local function call(cart, ctx) return Runtime.call("encounter.table", function(d) return d end, cart, ctx) end
  for _, time in ipairs({ "MORN", "DAY", "NITE" }) do
    local lists, longer, wrong = H.previewAgainstOdds(call, api, mapIds,
      { kinds = { grass = "grass", water = "water" }, total = 100, opts = { daytime = time }, each = { time = time } })
    T.check(lists >= 50 and longer > 30, time .. ": previews with pools read (" .. lists .. ", " .. longer .. ")")
    T.eq(wrong, "", time .. ": the preview lists what encounters() lists, at its odds")
  end
end

-- RANDOM: the same, and what is met is what it lists
with({ spawn_mode = "randomized" })
do
  local function call(cart, ctx) return Runtime.call("encounter.table", function(d) return d end, cart, ctx) end
  for _, time in ipairs({ "MORN", "DAY", "NITE" }) do
    local lists, longer, wrong = H.previewAgainstOdds(call, api, mapIds,
      { kinds = { grass = "grass", water = "water" }, total = 100, opts = { daytime = time }, each = { time = time } })
    T.check(lists >= 50 and longer > 30, "RANDOM, " .. time .. ": previews with pools read (" .. lists .. ", " .. longer .. ")")
    T.eq(wrong, "", "RANDOM, " .. time .. ": the preview lists what encounters() lists")
  end
  local foreign = {}
  for _, mapId in ipairs({ "ROUTE_29", "ROUTE_44", "ILEX_FOREST" }) do
    local listed = {}
    for _, s in ipairs(api.encounters(mapId, { time = "all" }).sections) do for _, m in ipairs(s.mons) do listed[m.id] = true end end
    for id in pairs(rolls(mapId, false, 300)) do if not listed[id] then foreign[#foreign + 1] = mapId .. " " .. id end end
  end
  T.eq(table.concat(foreign, " "), "", "RANDOM: every encounter is a listed one")
end
with({ spawn_mode = "complete" })

-- ------- STRICT, by the hour

with({ time_of_day = "strict" })
do
  local wrong = {}
  for _, at in ipairs({ 6, 12, 23 }) do
    hour = at
    local now = at == 23 and "night" or "day"
    for _, mapId in ipairs({ "ROUTE_29", "ROUTE_36", "ROUTE_44", "ILEX_FOREST" }) do
      for id in pairs(rolls(mapId, false, 200)) do
        local c = profile[id]
        if c.timeOfDayOnly and c.timeOfDay ~= now then wrong[#wrong + 1] = mapId .. " " .. at .. " " .. id end
      end
    end
  end
  T.eq(table.concat(wrong, ", "), "", "STRICT: nobody out at the wrong time")
end
hour = 12
with({ time_of_day = "off" })

-- ------- LEGENDARIES

with({ legendaries = "on" })
do
  local homes, home, host = api.legendaryHomes(), nil, nil
  for mapId, byKind in pairs(homes) do
    if byKind.grass and byKind.grass[1] then home, host = mapId, byKind.grass break end
  end
  T.check(home ~= nil, "legendaries have homes (" .. tostring(home) .. ")")
  local slot = rec("encounters", home).grass.times.DAY.slots[1]
  local number = Ids.of(game.cart):id("species", slot.species)
  local function met()
    local rare = 0
    for _ = 1, 3000 do
      local id = roll(home, false, function() return number, slot.level end)
      if id and profile[id].special then rare = rare + 1 end
    end
    return rare
  end
  T.eq(met(), 0, "none before the League")
  game.player.hallOfFame = { total = 1, teams = {} }
  local odds = api.encounters(home).rare
  T.check(#odds > 0, "after it they are listed")
  local realRandom = math.random
  math.random = function(a, b) if a and (b or a) >= 1024 then return 1 end if b then return realRandom(a, b) end if a then return realRandom(a) end return realRandom() end
  local rare = met()
  math.random = realRandom
  T.check(rare > 0, "and can be met")
  game.player.caught = {}
  for _, h in ipairs(host) do game.player.caught[tostring(profile[h.id].dex)] = true end
  local left = 0
  for _, r in ipairs(api.encounters(home).rare) do
    if r.method ~= "surf" and r.method ~= "good" and r.method ~= "super" then left = left + 1 end
  end
  T.eq(left, 0, "never one that is owned")
  game.player.hallOfFame, game.player.caught = nil, nil
end
with({ legendaries = "off" })

-- ------- a mod that rolls the tables itself (Vivid Worlds)

do
  local slot = rec("encounters", "ROUTE_29").grass.times.DAY.slots[1]
  local function own(mapId, surf)
    return function() step = 0 return Wild.roll(game.cart, tableOf(mapId), rng, hour, { surf = surf or nil }) end
  end
  H.speciesForChecks(T, { api = api, generation = 4, data = data, with = with,
    own = { "ROUTE_29", Ids.of(game.cart):id("species", slot.species), slot.level or slot.minLevel },
    cases = { { "ROUTE_29", { terrain = "grass" }, own("ROUTE_29"), want = chances("ROUTE_29", "grass", "DAY") },
              { "ROUTE_41", { terrain = "water" }, own("ROUTE_41", true), want = chances("ROUTE_41", "surf") } },
    foreign = { { "ROUTE_29", 243, 40, { terrain = "grass" } }, { "ROUTE_29", 16, 77, { terrain = "grass" } },
                { "NATIONAL_PARK_BUG_CATCHING_CONTEST", 123, 13, { terrain = "grass" } },
                { "ROUTE_29", 16, 2, { terrain = "grass", kind = "contest" } },
                { "RUINS_OF_ALPH_UNDERGROUND_HALL", 201, 5, { terrain = "grass" } } } })
end

-- ------- seeds from the launcher

local store = loader.modSave.modern_spawns
Runtime.emit("save.loaded", { save = game.player })
T.eq(options.seed, "JOHTO", "SEED shows the save's seed")
T.eq(game.options.modOptions.modern_spawns.seed, "JOHTO", "also in the options the game writes")
T.check((game.written or 0) > 0, "and they are written")
options.seed = "TYPED"
Runtime.emit("save.loaded", { save = game.player })
T.eq(loader.modSave.modern_spawns.seed, "TYPED", "a seed typed in the launcher becomes the save's")
loader.modSave.modern_spawns = { seed = "OTHER" }
Runtime.emit("save.loaded", { save = game.player })
T.eq(loader.modSave.modern_spawns.seed, "OTHER", "another save keeps its own")
T.eq(options.seed, "OTHER", "and shows it")
options.seed = ""
Runtime.emit("save.loaded", { save = game.player })
T.eq(loader.modSave.modern_spawns.seed, "OTHER", "RESET DEFAULTS never clears a seed")
options.reroll_seed = "reroll"
Runtime.emit("save.loaded", { save = game.player })
local rolled = loader.modSave.modern_spawns.seed
T.check(rolled ~= "OTHER" and options.reroll_seed == "idle", "REROLL SEED rolls once")
Runtime.emit("save.loaded", { save = game.player })
T.eq(loader.modSave.modern_spawns.seed, rolled, "and only once")
loader.modSave.modern_spawns = {}
Runtime.emit("save.created", { save = game.player })
T.check(loader.modSave.modern_spawns.seed ~= rolled, "a new adventure gets a seed of its own")
loader.modSave.modern_spawns = {}
options.seed = "SHARED"
Runtime.emit("save.created", { save = game.player })
T.eq(loader.modSave.modern_spawns.seed, "SHARED", "or the one typed for it")
options.seed_shown, options.seed = nil, "REDSEED" -- options from before this
loader.modSave.modern_spawns = { seed = "MINE" }
Runtime.emit("save.loaded", { save = game.player })
T.eq(loader.modSave.modern_spawns.seed, "MINE", "a seed Red's save left there is not a typed one")

os.date = realDate
T.finish("modern_spawns " .. VERSION)
