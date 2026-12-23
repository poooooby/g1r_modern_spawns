-- STARTER CHOICE, the pure part: every region's three starter lines, the list a ball cycles
-- through, and the line the rival takes against a pick. No engine access.
--
-- A ball keeps its type: the Grass ball cycles the Grass starters (Bulbasaur, Chikorita,
-- Treecko ... Sprigatito, Browt), so the game's own rival pick and the type triangle still hold.

local Starters = {}

Starters.ELEMENTS = { "grass", "fire", "water" }

-- by generation: the first stage of each line (national dex) and the region's name
Starters.LINES = {
  [1] = { grass = 1, fire = 4, water = 7 },
  [2] = { grass = 152, fire = 155, water = 158 },
  [3] = { grass = 252, fire = 255, water = 258 },
  [4] = { grass = 387, fire = 390, water = 393 },
  [5] = { grass = 495, fire = 498, water = 501 },
  [6] = { grass = 650, fire = 653, water = 656 },
  [7] = { grass = 722, fire = 725, water = 728 },
  [8] = { grass = 810, fire = 813, water = 816 },
  [9] = { grass = 906, fire = 909, water = 912 },
  [10] = { grass = 1026, fire = 1029, water = 1032 }, -- WoobleDex's Generation X (GENERATION X on)
}
Starters.GENERATIONS = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }

-- the card's words: lang/<code>.lua `starter.region.<gen>`
Starters.REGION_KEYS = {}
for _, g in ipairs(Starters.GENERATIONS) do Starters.REGION_KEYS[g] = "starter.region." .. g end

-- every first stage of a starter line, by dex (trainers.lua's STARTERS)
Starters.FIRST_STAGES = {}
for _, g in ipairs(Starters.GENERATIONS) do
  for _, e in ipairs(Starters.ELEMENTS) do Starters.FIRST_STAGES[Starters.LINES[g][e]] = true end
end

-- dex -> { gen, element } for a first stage, or nil
function Starters.lineOf(dex)
  for _, g in ipairs(Starters.GENERATIONS) do
    for _, e in ipairs(Starters.ELEMENTS) do
      if Starters.LINES[g][e] == dex then return g, e end
    end
  end
  return nil
end

-- Which element beats which (FIRE beats GRASS), as trainers.lua's BEATS but lower case.
Starters.BEATS = { fire = "grass", water = "fire", grass = "water" }
local BEATEN_BY = {}
for k, v in pairs(Starters.BEATS) do BEATEN_BY[v] = k end
Starters.BEATEN_BY = BEATEN_BY

-- The list one ball cycles through, in region order:
--   ball     "grass" | "fire" | "water"
--   gens     { [gen] = true } in force (GENERATIONS + GENERATION X), or nil for none
--   cartGen  the cart's own region (Red/FireRed 1, Crystal 2, Emerald 3): always listed
--   speciesOf(dex) -> the registered species id, or nil when the game doesn't have it
-- Returns { { dex, gen, id }, ... } and the index of the cart's own (where the ball opens).
function Starters.candidates(ball, gens, cartGen, speciesOf)
  local list, start = {}, 1
  for _, g in ipairs(Starters.GENERATIONS) do
    local dex = Starters.LINES[g][ball]
    if dex and (g == cartGen or (gens and gens[g])) then
      local id = speciesOf(dex)
      if id ~= nil then
        list[#list + 1] = { dex = dex, gen = g, id = id }
        if g == cartGen then start = #list end
      end
    end
  end
  return list, start
end

-- The rival's line against a pick, from the pick's own region: `rule` "beats" (the game's own
-- way: the rival's starter beats yours) or "fair" (MODERN TRAINERS: yours beats the rival's).
-- Returns the first stage's dex, or nil for anything that isn't a starter.
function Starters.counterOf(dex, rule)
  local g, e = Starters.lineOf(dex)
  if not g then return nil end
  local want = rule == "fair" and Starters.BEATS[e] or BEATEN_BY[e]
  return Starters.LINES[g][want]
end

return Starters
