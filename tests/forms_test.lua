-- Standalone: luajit mods/modern_spawns/tests/forms_test.lua (from the gen1recomp
-- root). The alternate forms national_dex_gen3 registers: which of them spawn, and how.
-- Regional forms (Galarian Darumaka) are candidates of their own; looks (Flabebe's
-- colours, Rotom's appliances) are swapped in for their base species after it is chosen.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")

local Config = H.module("src/config.lua")
local Rng = H.module("src/rng.lua")
local MapContext = H.module("src/map_context.lua")
local SpeciesPool = H.module("src/species_pool.lua")
local Generator = H.module("src/generator.lua")

local function form(id, dex, base, name, types, stats, evolutions)
  return H.mon(id, dex, types, stats, evolutions, { form = name, baseSpecies = base })
end

local function species()
  local list = H.species()
  local function add(r) list[#list + 1] = r end
  add(H.mon("FLABEBE", 669, { "FAIRY" }, { 44, 38, 39, 42, 61 }))
  for _, c in ipairs({ "YELLOW", "ORANGE", "BLUE", "WHITE" }) do
    add(form("FLABEBE_" .. c, 669, "FLABEBE", c, { "FAIRY" }, { 44, 38, 39, 42, 61 }))
  end
  add(H.mon("DARUMAKA", 554, { "FIRE" }, { 70, 90, 45, 50, 45 },
            { { method = "EVO_LEVEL", level = 35, species = "DARMANITAN" } }))
  add(H.mon("DARMANITAN", 555, { "FIRE" }, { 105, 140, 55, 95, 55 }))
  add(form("DARUMAKA_GALAR", 554, "DARUMAKA", "GALAR", { "ICE" }, { 70, 90, 45, 50, 45 },
           { { method = "EVO_ITEM", species = "DARMANITAN_GALAR_STANDARD" } }))
  add(form("DARMANITAN_GALAR_STANDARD", 555, "DARMANITAN", "GALAR_STANDARD", { "ICE" }, { 105, 140, 55, 95, 55 }))
  add(H.mon("ROTOM", 479, { "ELECTRIC", "GHOST" }, { 50, 50, 77, 91, 95 }))
  add(form("ROTOM_HEAT", 479, "ROTOM", "HEAT", { "ELECTRIC", "FIRE" }, { 50, 65, 107, 86, 105 }))
  add(H.mon("GIRATINA", 487, { "GHOST", "DRAGON" }, { 150, 100, 120, 90, 120 }))
  add(form("GIRATINA_ORIGIN", 487, "GIRATINA", "ORIGIN", { "GHOST", "DRAGON" }, { 150, 120, 100, 90, 120 }))
  add(H.mon("FLOETTE", 670, { "FAIRY" }, { 54, 45, 47, 52, 75 }))
  add(form("FLOETTE_ETERNAL", 670, "FLOETTE", "ETERNAL", { "FAIRY" }, { 74, 65, 67, 92, 125 }))
  add(H.mon("LYCANROC", 745, { "ROCK" }, { 75, 115, 65, 112, 80 }))
  add(form("LYCANROC_MIDNIGHT", 745, "LYCANROC", "MIDNIGHT", { "ROCK" }, { 85, 115, 75, 82, 82 }))
  add(form("LYCANROC_DUSK", 745, "LYCANROC", "DUSK", { "ROCK" }, { 75, 117, 65, 110, 76 }))
  -- a regional form of a cart species (national_dex_gen3 0.7)
  add(form("MEOWTH_ALOLA", 52, "MEOWTH", "ALOLA", { "DARK" }, { 40, 35, 35, 90, 50 }))
  add(form("TAUROS_PALDEA_AQUA_BREED", 128, "TAUROS", "PALDEA_AQUA_BREED", { "FIGHTING", "WATER" },
           { 75, 110, 105, 100, 30 }))
  return list
end

local function worldOf(generation)
  local world = H.world({ species = species() })
  world.generation = generation
  return world
end

-- ------- the pool

local pool = SpeciesPool.build(worldOf(3), H.profiles(), Config.generationOfDex)
T.check(pool.byId.DARUMAKA_GALAR ~= nil, "a Galarian Darumaka is a candidate of its own")
T.eq(pool.byId.DARUMAKA_GALAR.source, "estimate", "scored on the runtime estimate, not Darumaka's profile")
T.check(pool.byId.DARUMAKA_GALAR.types.ICE and not pool.byId.DARUMAKA_GALAR.types.FIRE, "from its own typing")
T.check(pool.byId.DARUMAKA_GALAR.habitats.snow, "and its own habitats")
T.eq(pool.byId.DARUMAKA_GALAR.family, pool.byId.DARUMAKA.family, "it shares its base species' family")
T.eq(pool.byId.DARMANITAN_GALAR_STANDARD.stage, 2, "and keeps its place in its own evolution line")
T.check(pool.byId.DARMANITAN_GALAR_STANDARD ~= nil, "regional evolutions are candidates too")
T.check(pool.byId.MEOWTH_ALOLA ~= nil, "a regional form of a cart species is a candidate")
T.eq(pool.byId.MEOWTH_ALOLA.gen, 7, "counted in its region's generation (Alola, 7), not its base's")
T.eq(pool.byId.DARUMAKA_GALAR.gen, 8, "Galar is 8")
T.eq(pool.byId.TAUROS_PALDEA_AQUA_BREED and pool.byId.TAUROS_PALDEA_AQUA_BREED.gen, 9, "and a Paldean breed 9")

for _, id in ipairs({ "FLABEBE_YELLOW", "LYCANROC_MIDNIGHT" }) do
  T.eq(pool.byId[id], nil, id .. " is a look, not a candidate")
end
T.eq(table.concat(pool.byId.FLABEBE.variants, ","),
     "FLABEBE_BLUE,FLABEBE_ORANGE,FLABEBE_WHITE,FLABEBE_YELLOW", "Flabebe's colours hang off it, in a fixed order")
-- a form a Pokemon is only put into is not wild: Rotom's appliances (the Rotom Catalog)
T.eq(pool.byId.ROTOM_HEAT, nil, "an appliance Rotom is not a candidate")
T.eq(pool.byId.ROTOM.variants, nil, "nor a look of Rotom any more")
T.eq(pool.byId.ROTOM.retiredLooks, 1, "it keeps its place in the look draw (tables already generated stay as they are)")
T.eq(pool.byId.PIDGEY.variants, nil, "a species with no looks has none")
for _, id in ipairs({ "GIRATINA_ORIGIN", "FLOETTE_ETERNAL", "LYCANROC_DUSK" }) do
  T.eq(pool.byId[id], nil, id .. " is not a wild Pokemon: left out")
end
T.eq(pool.byId.GIRATINA.variants, nil, "and not offered as a look either")

-- against WoobleDex's own data, where it is installed beside this mod: no form a change rule
-- makes is wild (Oricorio's styles aside, wild on Alola's islands), and no form a battle makes
do
  local okR, changes = pcall(dofile, "mods/national_dex_gen3/data/form_changes.lua")
  local file = io.open("mods/national_dex_gen3/data/species/forms.lua", "r")
  if okR and type(changes) == "table" and file then
    local text = file:read("*a")
    file:close()
    local wrong, n = {}, 0
    local function kindOf(id) return SpeciesPool.formKind({ id = id }) end
    for _, r in ipairs(changes.rules) do
      if r.form ~= r.base and not r.form:match("^ORICORIO_") then
        n = n + 1
        local kind = kindOf(r.form)
        if kind == "regional" or kind == "look" then wrong[#wrong + 1] = r.form end
      end
    end
    for id in text:gmatch('id = "([A-Z0-9_]+)"[^\n]-battleOnly = true') do
      n = n + 1
      local kind = kindOf(id)
      if kind == "regional" or kind == "look" then wrong[#wrong + 1] = id end
    end
    T.check(n > 80, "WoobleDex's changing forms were read (" .. n .. ")")
    T.eq(table.concat(wrong, ","), "", "none of them is a wild Pokemon")
  end
end
T.eq(pool.byId.FLOETTE.variants, nil, "Floette Eternal is not Floette's look")
T.eq(#pool.byId.LYCANROC.variants, 1, "Lycanroc has Midnight only")

-- Gen 1 and Gen 2 without WoobleDex keep leaving every form out, whatever its id (the older
-- national_dex registers forms under some of the same ids)
local old = SpeciesPool.build(worldOf(1), H.profiles(), Config.generationOfDex)
T.eq(old.byId.DARUMAKA_GALAR, nil, "no regional form on Gen 1 without WoobleDex")
T.eq(old.byId.FLABEBE.variants, nil, "and no looks")
local gen2 = SpeciesPool.build(worldOf(2), H.profiles(), Config.generationOfDex)
T.eq(gen2.byId.DARUMAKA_GALAR, nil, "nor on Gen 2")

-- With WoobleDex on Red to Crystal: its regional forms are candidates, numbered as their base
-- (its Gen 1/2 forms carry a made-up dex of 20000 and up, and baseDex); looks stay out
local function woobleWorld(generation)
  local list = species()
  for n, r in ipairs(list) do
    if r.baseSpecies then
      local copy = {}
      for k, v in pairs(r) do copy[k] = v end
      copy.baseDex, copy.dex = r.dex, 20000 + n
      list[n] = copy
    end
  end
  local world = H.world({ species = list })
  world.generation, world.woobleDexForms = generation, true
  return world
end
for _, g in ipairs({ 1, 2 }) do
  local p = SpeciesPool.build(woobleWorld(g), H.profiles(), Config.generationOfDex)
  local label = "Gen " .. g .. " with WoobleDex: "
  T.check(p.byId.MEOWTH_ALOLA ~= nil, label .. "Alolan Meowth is a candidate")
  T.eq(p.byId.MEOWTH_ALOLA and p.byId.MEOWTH_ALOLA.dex, 52, label .. "under Meowth's number")
  T.eq(p.byId.MEOWTH_ALOLA and p.byId.MEOWTH_ALOLA.gen, 7, label .. "in Alola's generation")
  T.eq(p.byId.DARUMAKA_GALAR and p.byId.DARUMAKA_GALAR.family, p.byId.DARUMAKA.family,
       label .. "Galarian Darumaka in Darumaka's family")
  T.eq(p.byId.MEOWTH_ALOLA and p.byId.MEOWTH_ALOLA.form, "ALOLA", label .. "marked as its form")
  T.check(p.byId.DARMANITAN_GALAR_STANDARD ~= nil, label .. "regional evolutions too")
  T.eq(p.byId.FLABEBE.variants, nil, label .. "no looks (WoobleDex picks them itself)")
  T.eq(p.byId.ROTOM.retiredLooks, nil, label .. "nothing in the look draw")
  T.eq(p.byId.GIRATINA_ORIGIN, nil, label .. "an item form never")
  local last = 0
  for _, c in ipairs(p.list) do
    T.check(c.dex >= last, label .. "the list stays in National order (" .. c.id .. ")")
    last = c.dex
  end
end

-- ------- the generator swaps a look in for its species

local function run(seed)
  local world = worldOf(3)
  local p = SpeciesPool.build(world, H.profiles(), Config.generationOfDex)
  return Generator.buildAll({
    world = world, pool = p, seed = seed, maxGen = 9, config = Config.SpawnConfig,
    dataVersion = 1, MapContext = MapContext, Rng = Rng,
  })
end

local seen, flabebe, others = {}, 0, {}
for seed = 1, 600 do
  local tables = run(seed)
  for _, map in pairs(tables) do
    for _, def in pairs(map) do
      for _, slot in ipairs(def.slots or {}) do
        seen[slot.species] = (seen[slot.species] or 0) + 1
      end
    end
  end
end
local looks = { "FLABEBE", "FLABEBE_YELLOW", "FLABEBE_ORANGE", "FLABEBE_BLUE", "FLABEBE_WHITE" }
local min, max = math.huge, 0
for _, id in ipairs(looks) do
  T.check((seen[id] or 0) > 0, id .. " spawns somewhere across 600 seeds (" .. tostring(seen[id]) .. ")")
  min, max = math.min(min, seen[id] or 0), math.max(max, seen[id] or 0)
end
T.check(max <= min * 3, "the five looks are about equally likely (" .. min .. " to " .. max .. ")")
T.eq(seen.FLABEBE_FAKE, nil, "no id that was never registered")
T.eq(seen.GIRATINA_ORIGIN, nil, "an item form never spawns")
T.eq(seen.FLOETTE_ETERNAL, nil, "nor Floette Eternal")
T.eq(seen.LYCANROC_DUSK, nil, "nor Dusk Lycanroc")

T.finish("modern_spawns forms")
