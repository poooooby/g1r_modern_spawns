-- Standalone: luajit mods/modern_spawns/tests/first_move_test.lua (from the gen1recomp root;
-- needs Pokemon FireRed imported and mods/national_dex_gen3 installed).
-- The Gen 3 battle builds a wild Pokemon's moves from its learnset and stops the game on none
-- ("species 803 has no moves at level 3": WoobleDex 1.22.3's Crabrawler started at Rock Smash
-- 5). No wild Pokemon this mod hands the engine is ever below its species' first move: the
-- walking / surfing encounter and the Good / Super Rod lists raise the level instead. Here
-- every learnset is pushed up to start at level 10, so every early slot needs the guard.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local Runtime = require("src.mods.Runtime")

local FIRST = 10

local data = H.gen3Data()
local P = data.gen3Pokemon
local run = T.sdk.loadMods({ "mods/national_dex_gen3", "mods/modern_spawns" },
                           { data = data, generation = 3 })
T.eq(#run.errors, 0, "loads clean on FireRed (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.modSave.modern_spawns = { seed = "KANTO" }
local live = data.gen3Encounters

local function encounter(mapId, kind, slot)
  return H.engineEncounter(P, Runtime.call("encounter.species", function(e) return e end,
    { species = P.keyName(slot.species), speciesId = slot.species, level = slot.minLevel },
    { mapId = mapId, terrain = kind, rng = function() return 4321 end }))
end

local RANGES = { GOOD_ROD = { 3, 5 }, SUPER_ROD = { 6, 10 } }
local function cast(mapId, rod)
  local list, r = {}, RANGES[rod]
  for i = r[1], r[2] do
    local s = live[mapId].fishing.slots[i]
    list[#list + 1] = { species = P.keyName(s.species), level = s.minLevel, minLevel = s.minLevel,
                        maxLevel = s.maxLevel, chance = 10 * i }
  end
  return Runtime.call("encounter.fishing", function(_, _, l) return l end, rod, mapId, list)
end

-- what Pokemon.movesAtLevel finds (src/core/game3/pokemon.lua): a move learned at or below
local function knowsMove(species, level)
  for _, r in ipairs(P._learnsets[species] or {}) do
    local l, m = tonumber(r.level or r[1]), tonumber(r.move or r[2])
    if l and m and m > 0 and l <= level then return true end
  end
  return false
end

local maps = {}
for id, rec in pairs(live) do
  if type(id) == "string" and id:match("^FR_") and data.maps[id] then maps[#maps + 1] = id end
end
table.sort(maps)

-- every learnset starts at FIRST (rows below it moved up), restored afterwards
local function shifted(rows)
  local out = {}
  for i, r in ipairs(rows) do
    local copy = {}
    for k, v in pairs(r) do copy[k] = v end
    if copy.level then copy.level = math.max(copy.level, FIRST) else copy[1] = math.max(copy[1], FIRST) end
    out[i] = copy
  end
  return out
end

local function walk(label)
  local low, raised, stuck, fish = 0, 0, 0, 0
  for _, mode in ipairs({ "seeded", "random", "complete" }) do
    loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9", spawn_mode = mode }
    H.manager(loader)
    local saved = {}
    for slot, rows in pairs(P._learnsets) do saved[slot] = rows; P._learnsets[slot] = shifted(rows) end
    for _, mapId in ipairs(maps) do
      for _, kind in ipairs({ "land", "water" }) do
        local area = live[mapId][kind]
        for _, slot in ipairs(area and (area.rate or 0) > 0 and area.slots or {}) do
          if slot.minLevel < FIRST then
            low = low + 1
            local out = encounter(mapId, kind, slot)
            if not knowsMove(out.species, out.level) then
              stuck = stuck + 1
              if stuck <= 3 then
                print(("  %s %s %s: species %s has no moves at level %s"):format(label, mode, mapId,
                  tostring(out.species), tostring(out.level)))
              end
            elseif out.level == FIRST then
              raised = raised + 1
            end
          end
        end
      end
      if live[mapId].fishing then
        for _, rod in ipairs({ "GOOD_ROD", "SUPER_ROD" }) do
          for _, e in ipairs(cast(mapId, rod) or {}) do
            fish = fish + 1
            local lo = e.minLevel or e.level
            if not knowsMove(e.species, lo) then stuck = stuck + 1 end
            if e.maxLevel and e.maxLevel < lo then stuck = stuck + 1 end
          end
        end
      end
    end
    for slot, rows in pairs(saved) do P._learnsets[slot] = rows end
  end
  return low, raised, stuck, fish
end

local low, raised, stuck, fish = walk("FireRed")
T.check(low > 100, ("walking / surfing slots below level %d (%d)"):format(FIRST, low))
T.check(raised > 100, ("each raised to the first move's level (%d)"):format(raised))
T.check(fish > 50, ("Good / Super Rod slots (%d)"):format(fish))
T.eq(stuck, 0, "no wild Pokemon without a move, walking, surfing or fishing")

-- with today's learnsets (every species knows a move at level 1) nothing moves
loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9", spawn_mode = "seeded" }
H.manager(loader)
local same = true
for _, mapId in ipairs(maps) do
  local area = live[mapId].land
  for _, slot in ipairs(area and (area.rate or 0) > 0 and area.slots or {}) do
    if encounter(mapId, "land", slot).level ~= slot.minLevel then same = false end
  end
end
T.check(same, "levels stay the game's when every species has a level-1 move")

run.release()
T.finish("modern_spawns first move")
