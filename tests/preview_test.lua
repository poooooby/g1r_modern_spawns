-- From gen1recomp: luajit mods/modern_spawns/tests/preview_test.lua
-- Hand-built native and generated tables. No imported games or species mods.
package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local Engine = require("src.mods.Runtime")
local Hooks = require("src.mods.Hooks")
local function slots(id, n)
  local out = {}
  for i = 1, n do out[i] = { species = id, level = 5, minLevel = 5, maxLevel = 5 } end
  return out
end

local function fixture(gen, native, generated)
  local hooks = Hooks.new()
  local events = { on = function() end, emit = function() end }
  local options = { mode = "complete", tod = "off", enabled = true }
  local mod = { generation = gen, id = "modern_spawns", hooks = hooks, events = events,
    log = { info = function() end }, game = { world = { tod = "DAY" } },
    content = {
      pokemon = { get = function(_, id) return { id = id } end },
      maps = { get = function() return {} end },
      encounters = { get = function(_, id) return native[id] end, each = function() return { gen == 3 and "FR_MAP" or "MAP" } end },
    } }
  local a = { id = "A", gen = 1, tod = "day" }
  local b = { id = "B", gen = 1, tod = "night", todOnly = true }
  local candidates = { list = { a, b }, byId = { A = a, B = b } }
  local config = {
    spawnMode = function() return options.mode end, timeOfDay = function() return options.tod end,
    legendaries = function() return false end,
    SpawnConfig = { time_of_day = { off_hours = 3 }, complete = { min_share = 5 } },
  }
  local rt = H.module("src/runtime.lua")({
    mod = mod, Config = config, Rates = H.module("src/rates.lua"), Rng = H.module("src/rng.lua"),
    makeClock = H.module("src/clock.lua"), timeOfDay = {}, Generator = { newMemory = function() return {} end },
    MapContext = { landTerrain = function() return "grass" end },
    SpeciesPool = { build = function() return candidates end },
    adapters = { [gen] = H.module("src/adapters/gen" .. gen .. ".lua") },
  })
  rt.pool()
  rt.seed = function() return "PREVIEW" end
  rt.effectiveGenerations = function() return options.enabled and { max = 1 } or nil end
  rt.tables = function() return { [gen == 3 and "FR_MAP" or "MAP"] = generated } end
  rt.install()
  Engine.install(events, hooks, {})
  return rt, options, a
end

-- Gen 1 uses native ladder weights, including on cave floors.
local grass = { rate = 32, slots = slots("NATIVE", 2), buckets = { 100, 256 } }
local red = { MAP = { grass = grass } }
local land = { slots = slots("A", 2), buckets = grass.buckets, rate = 32 }
local _, options = fixture(1, red, { grass = land, pools = { grass = { { "A", "B" } } } })
local g1 = require("src.world.WorldAPI").new({ data = { encounters = red } }, "test")
local info = g1:effectiveEncounters("MAP", "indoor")
T.eq(info.chance, 32 / 256, "native step chance")
T.eq(info.dist.A, 206, "Gen 1 aggregates duplicate A in /256 units")
T.eq(info.dist.B, 50, "Gen 1 second pool member")
options.mode = "random"
T.eq(g1:effectiveEncounters("MAP", "grass").dist.NATIVE, 256, "RANDOM leaves native weights")
options.mode, options.enabled = "complete", false
T.eq(g1:effectiveEncounters("MAP", "grass").dist.NATIVE, 256, "inactive leaves native weights")

-- Gen 2: the engine may give the hook only the selected native distribution.
local blocks, flat, pools = {}, {}, {}
for _, time in ipairs({ "MORN", "DAY", "NITE" }) do
  blocks[time] = slots("old_" .. time, 7)
  pools[#flat + 1] = { time, "extra_" .. time }
  for _, s in ipairs(slots(time, 7)) do flat[#flat + 1] = s end
end
local gold = { grass = { MAP = { slots = blocks, rates = { MORN = 15, DAY = 20, NITE = 30 } } } }
local _, opts = fixture(2, gold, { grass = { slots = flat }, pools = { grass = pools } })
local g2 = require("src.world.gen2.WorldAPI").new({ data = { gen2Encounters = gold } }, "test")
for _, mode in ipairs({ "off", "prefer", "strict" }) do
  opts.tod = mode
  for _, time in ipairs({ "MORN", "DAY", "NITE", "DARK" }) do
    local expected = time == "DARK" and "NITE" or time
    local d = g2:effectiveEncounters("MAP", "grass", { daytime = time }).dist
    T.eq(d[expected], 85, mode .. " primary " .. time)
    T.eq(d["extra_" .. expected], 15, mode .. " pool " .. time)
  end
end
local function read(ctx)
  ctx.mapId, ctx.terrain = "MAP", "grass"
  return Engine.call("encounter.table", function(d) return d end, {}, ctx)
end
opts.mode = "limited"
T.eq(read({ daytime = "MORN" }).MORN, 100, "explicit morning, LIMITED")
T.eq(read({ opts = { daytime = "DARK" } }).NITE, 100, "nested DARK")
blocks.MORN = blocks.DAY
T.eq(g2:effectiveEncounters("MAP", "grass").dist.DAY, 100, "ambiguous native blocks use the clock")

-- Gen 3: exercise the public reader on both terrains, including raw form ids.
local record = { mapGroup = 1, mapNum = 2,
  land = { rate = 20, slots = slots("C", 12) }, water = { rate = 10, slots = slots("C", 5) } }
local native = { FR_MAP = record }
local generated = { land = { rate = 20, slots = slots("C", 12) },
  water = { rate = 10, slots = slots("C", 5) },
  pools = { land = { { "A", "B" } }, water = { { "A", "B" } } } }
generated.land.slots[1].species = "A"
local before = H.serialize({ native, generated })
local rt, settings, a = fixture(3, native, generated)
local encounters = require("src.core.game3.encounters")
local old, loaded = encounters._tables, encounters._loaded
encounters._tables, encounters._loaded = native, true
local g3 = require("src.world.game3.WorldAPI").new({ data = {} }, "test")
local function preview(terrain)
  return g3:effectiveEncounters("FR_MAP", terrain or "grass").dist
end
T.eq(preview("water").B, 30, "Gen 3 water")
for _, case in ipairs({ {"off","day",10}, {"prefer","day",5}, {"prefer","night",15},
                        {"strict","day",0}, {"strict","night",15} }) do
  settings.tod = case[1]
  rt.pinPeriod(case[2])
  local dist = preview()
  T.eq(dist.B or 0, case[3], case[1] .. " " .. case[2])
  T.eq(dist.A + (dist.B or 0) + dist.C, 100, "full distribution")
end
-- A 10% slot cannot split 3:1 without breaking the 5% minimum.
settings.tod = "prefer"
rt.pinPeriod("day")
generated.pools.land[3] = { "A", "B" }
T.eq(preview().B, 10, "minimum applies to the second pool")
generated.pools.land[3] = nil
generated.pools.land[7] = { "A", "B" }
generated.land.slots[7].species = "A"
generated.night = { land = { slots = slots("C", 12) } }
generated.night.land.slots[7].species = "B"
T.eq(preview().B, 5, "night primary steps aside in a 5% day slot")
generated.night, generated.pools.land[7], generated.land.slots[7].species = nil, nil, "C"
settings.tod = "strict"
generated.pools.land[2] = { "B" }
T.eq(preview().C, 80, "all members excluded leaves the original slot")
generated.pools.land[2] = nil
settings.tod = "off"
a.variants, a.retiredLooks = { "A_FORM" }, 2
local d = preview()
local byId = {}
for _, section in ipairs(rt.encountersAt("FR_MAP").sections) do
  if section.kind == "land" then
    for _, m in ipairs(section.mons) do byId[m.id] = m.chance end
  end
end
T.eq(byId.A, 10, "WoobNav groups looks by base")
T.eq(byId.A_FORM, nil, "no separate look in WoobNav")
T.eq(d.A, 7.5, "retired looks roll back onto the base")
T.eq(d.A_FORM, 2.5, "registered form keeps its id")
T.eq(d.B, 10, "other pool member unchanged")
T.eq(H.serialize({ native, generated }), before, "preview never writes to the tables")
local control, _, other = fixture(3, native, generated)
other.variants, other.retiredLooks = { "A_FORM" }, 2
for i = 1, 20 do
  local actual = rt.drawFor("FR_MAP", "grass").slots[1].species
  local expected = control.drawFor("FR_MAP", "grass").slots[1].species
  T.eq(actual, expected, "preview did not advance draw " .. i)
end
encounters._tables, encounters._loaded = old, loaded
Engine.reset()
T.finish("modern_spawns public encounter preview")
