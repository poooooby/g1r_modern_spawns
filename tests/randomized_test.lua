-- Standalone: luajit mods/modern_spawns/tests/randomized_test.lua [game]   (from the gen1recomp
-- root; needs that game imported, and mods/national_dex_gen3 on Gen 1 to 3). Emerald by default;
-- randomized_<...>_test.lua run the others.
--
-- RANDOM (stored as "randomized"): a fixed world like COMPLETE's, every species the GENERATIONS
-- allow living somewhere, but dealt out with no regard for level, terrain or place.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local GAME = RANDOMIZED_GAME or arg[1] or "emerald"
local GEN = ({ red = 1, blue = 1, yellow = 1, gold = 2, silver = 2, crystal = 2, heartgold = 4, soulsilver = 4,
               black = 5, white = 5 })[GAME] or 3

-- ------- the game, with the mod on

local data, run, ids
local function skip() print("SKIP " .. GAME .. " is not imported") os.exit(0) end
if GEN >= 4 then
  local game
  data, game = (GEN == 4 and H.gen4Data or H.gen5Data)(GAME)
  if not data then skip() end
  run = H.loadDS(T, { "mods/modern_spawns" }, data, game, GAME, GEN)
  game.player = game.player or {}
  game.player.party, game.player.flags, game.player.caught = {}, {}, {}
  game.season = 1
  local content = require("src.mods.DSContent")
  ids = content.ids("encounters")(data[content.NAMES.encounters])
else
  if GEN == 3 then
    H.mountGen3(GAME)
    data = H.gen3Data(GAME)
  elseif GEN == 2 then
    data = H.gen2Data(GAME)
  else
    require("src.core.GameVersion").set(GAME)
    data = require("src.core.Data")
    data:load()
  end
  if not data then skip() end
  run = H.loadMods(T, { "mods/national_dex_gen3", "mods/modern_spawns" }, { data = data, generation = GEN, modOptions = {} })
  ids = {}
  local seen = {}
  local lists = GEN == 3 and { data.gen3Encounters } or GEN == 2 and { data.gen2Encounters.grass, data.gen2Encounters.water }
    or { data.encounters }
  for _, list in ipairs(lists) do
    for id in pairs(list) do
      if type(id) == "string" and not seen[id] then seen[id], ids[#ids + 1] = true, id end
    end
  end
end
table.sort(ids)
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.modSave.modern_spawns = { seed = "WOOBLE" }
loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9", spawn_mode = "randomized", time_of_day = "off" }
if GEN < 4 then
  local _, game = H.manager(loader)
  game.data = data
end
local ms = loader.exports.modern_spawns
local function set(key, value)
  loader.modOptions.modern_spawns[key] = value
  ms.invalidate()
end

T.eq(ms.spawnMode(), "randomized", "RANDOM is a SPAWN MODE")

-- ------- reading the world: every list this mod writes

-- { { map, section } } for a period, each map once; the lists the mod leaves to the game are out
local function lists(period)
  local out, done = {}, {}
  for _, id in ipairs(ids) do
    local e = ms.encounters(id, { time = "all", period = period })
    if e and not done[e.mapId] then
      done[e.mapId] = true
      for _, s in ipairs(e.sections) do
        if s.method ~= "old" and s.method ~= "rock" and ms.tableFor(e.mapId, s.kind) then
          out[#out + 1] = { map = e.mapId, section = s }
        end
      end
    end
  end
  return out
end

local lookOf, byId = {}, {}
local function readSpecies(cap)
  lookOf, byId = {}, {}
  for _, c in ipairs(ms.candidates({ maxGeneration = cap })) do
    byId[c.id] = c
    for _, v in ipairs(c.variants or {}) do lookOf[v] = c.id end
  end
end

-- one line per list: what lives there and how often
local function world()
  local out = {}
  for _, l in ipairs(lists("day")) do
    local row = {}
    for _, m in ipairs(l.section.mons) do row[#row + 1] = ("%s %.4f"):format(m.id, m.chance) end
    table.sort(row)
    out[l.map .. " " .. l.section.method .. " " .. tostring(l.section.time)] = table.concat(row, ",")
  end
  return out
end
local function differing(a, b)
  local n, all = 0, 0
  for key, row in pairs(a) do
    all = all + 1
    if b[key] ~= row then n = n + 1 end
  end
  return n, all
end

-- ------- everything lives somewhere, evolved species too, and nothing is rarer than 5%

for _, cap in ipairs({ 1, 5, 9 }) do
  set("max_generation", tostring(cap))
  readSpecies(cap)
  local total = 0
  for _ in pairs(byId) do total = total + 1 end
  local t0 = os.clock()
  ms.encounters(ids[1])
  local took = os.clock() - t0
  local seen, low, special, over, rows, evolved = {}, {}, {}, {}, 0, 0
  for _, l in ipairs(lists("day")) do
    for _, m in ipairs(l.section.mons) do
      local id = lookOf[m.id] or m.id
      local p = ms.profileOf(id)
      seen[id], rows = true, rows + 1
      if m.chance < 5 - 1e-6 then low[#low + 1] = l.map .. ":" .. m.id end
      if p and p.special then special[#special + 1] = id end
      if p and p.generation > cap then over[#over + 1] = id end
      if p and p.evolvesFrom then evolved = evolved + 1 end
    end
  end
  local obtainable, absent, wild = H.obtainable(seen, ms, cap), {}, 0
  for id in pairs(byId) do
    if seen[id] then wild = wild + 1 end
    if not obtainable(id) then absent[#absent + 1] = id end
  end
  local name = GAME .. " GEN 1-" .. cap .. ": "
  T.check(took < 3, name .. ("built in under 3 s (%.2f s)"):format(took))
  T.eq(table.concat(absent, " ", 1, math.min(#absent, 6)), "", name .. "every species can be caught, or evolves from one that can")
  T.check(wild >= total * 0.95, name .. ("nearly every species is in the wild itself (%d of %d)"):format(wild, total))
  T.check(evolved > rows * 0.35, name .. ("evolved species live anywhere (%d of %d entries)"):format(evolved, rows))
  T.eq(table.concat(low, " ", 1, math.min(#low, 6)), "", name .. "nothing under 5%")
  T.eq(table.concat(special, " ", 1, math.min(#special, 6)), "", name .. "no legendary, mythical or Ultra Beast")
  T.eq(table.concat(over, " ", 1, math.min(#over, 6)), "", name .. "nothing past GENERATIONS")
end

-- ------- a seed is a world

local a = world()
ms.invalidate()
T.eq((differing(a, world())), 0, "the same seed gives the same world")
ms.setSeed("OTHERSEED")
local moved, all = differing(a, world())
T.check(moved > all * 0.95, ("another seed gives another (%d of %d lists differ)"):format(moved, all))
ms.setSeed("WOOBLE")
T.eq((differing(a, world())), 0, "and the first seed brings its world back")
set("spawn_mode", "complete")
local unlike = differing(a, world())
T.check(unlike > all * 0.95, ("not COMPLETE's world (%d of %d lists differ)"):format(unlike, all))
set("spawn_mode", "randomized")
T.eq((differing(a, world())), 0, "switching modes and back keeps it")

-- ------- the places are random: a route's levels say nothing about what lives there

local weak, strong, nWeak, nStrong = 0, 0, 0, 0
for _, l in ipairs(lists("day")) do
  for _, m in ipairs(l.section.mons) do
    local p = ms.profileOf(lookOf[m.id] or m.id)
    if p and p.bst and m.maxLevel <= 12 then weak, nWeak = weak + p.bst, nWeak + 1 end
    if p and p.bst and m.minLevel >= 30 then strong, nStrong = strong + p.bst, nStrong + 1 end
  end
end
if nWeak > 40 and nStrong > 40 then
  local gap = math.abs(strong / nStrong - weak / nWeak)
  T.check(gap < 45, ("low and high level places hold species as strong (%.0f and %.0f)"):format(weak / nWeak, strong / nStrong))
end

-- ------- slots: the table shows each pool's first species

local kept, pools = true, 0
for _, l in ipairs(lists("day")) do
  local t, pool = ms.tableFor(l.map, l.section.kind), ms.poolFor(l.map, l.section.kind)
  for i, slot in ipairs(t and t.slots or {}) do
    if pool and pool[i] then
      pools = pools + 1
      if pool[i][1] ~= slot.species then kept = false end
      local twice = {}
      for _, id in ipairs(pool[i]) do
        if twice[id] then kept = false end
        twice[id] = true
      end
    end
  end
end
T.check(kept and pools > 0, "every slot's pool starts with its own species and holds none twice (" .. pools .. " slots)")

-- ------- STRICT: nothing that only comes out at one time shows at the other, and no list is empty
-- (a list of one time of day, Gen 2's and HeartGold's grass, keeps to that time)

for _, tod in ipairs({ "prefer", "strict" }) do
  set("time_of_day", tod)
  local seen, empty, wrong, keep = {}, {}, {}, 0
  for _, period in ipairs({ "day", "night" }) do
    for _, l in ipairs(lists(period)) do
      if #l.section.mons == 0 then empty[#empty + 1] = l.map end
      local time = l.section.time
      local at = time == "NITE" and "night" or time and "day" or period
      for _, m in ipairs(l.section.mons) do
        local id = lookOf[m.id] or m.id
        local p = ms.profileOf(id)
        seen[id] = true
        if tod == "strict" and p and p.timeOfDayOnly then
          keep = keep + 1
          if p.timeOfDay ~= at then wrong[#wrong + 1] = l.map .. ":" .. id .. ":" .. at end
        end
      end
    end
  end
  local obtainable, absent = H.obtainable(seen, ms, 9), {}
  for id in pairs(byId) do if not obtainable(id) then absent[#absent + 1] = id end end
  T.eq(#empty, 0, tod .. ": no empty list")
  T.check(tod ~= "strict" or GEN >= 4 or keep > 20, "strict: species of one time only are about (" .. keep .. ")")
  T.eq(table.concat(wrong, " ", 1, math.min(#wrong, 4)), "", tod .. ": species keep to their time")
  T.eq(table.concat(absent, " ", 1, math.min(#absent, 6)), "", tod .. ": everything can still be caught")
end
set("time_of_day", "off")

-- ------- LEGENDARIES ON: each has a home, as in COMPLETE

set("legendaries", "on")
local homed, unhomed = {}, {}
for _, byKind in pairs(ms.legendaryHomes() or {}) do
  for _, list in pairs(byKind) do
    for _, host in ipairs(list) do homed[host.id] = true end
  end
end
for _, c in ipairs(ms.candidates({ maxGeneration = 9, includeSpecial = true })) do
  if c.special and not homed[c.id] then unhomed[#unhomed + 1] = c.id end
end
T.eq(table.concat(unhomed, " ", 1, math.min(#unhomed, 6)), "", "LEGENDARIES ON: every one has a home")

run.release()
T.finish("modern_spawns RANDOM (" .. GAME .. ")")
