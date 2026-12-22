-- Standalone: luajit mods/modern_spawns/tests/trainer_levels_test.lua (from the gen1recomp root;
-- needs Red imported and the national_dex repo beside gen1recomp, at ../national_dex).
-- TRAINER LEVELS on Red:
--   * OFF (with MODERN TRAINERS OFF): no trainer.party wrapper at all;
--   * MATCH: a weaker team is raised by one amount until its average meets the party's
--     average (spread kept), never lowered, never past Lv 100, eggs left out;
--   * a raised Pokemon evolves by its new level, within the cart's own generations
--     (Geodude -> Graveler, Onix never Steelix on Red);
--   * TOUGH: Gym Leaders +2, the Elite Four and the rival's last battle +4, others +0;
--   * with MODERN TRAINERS ON: the modern teams at the raised levels, a Gym keeps its type, the
--     rival's starter evolves; the shared party data is never changed.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local Runtime = require("src.mods.Runtime")
local Data = require("src.core.Data")
Data:load()

local run = T.sdk.loadMods({ "../national_dex", "mods/modern_spawns" },
                           { data = Data, modOptions = { national_dex = { national_dex = "on" } } })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.modSave.modern_spawns = { seed = "KANTO" }
loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9" }
local set, game = H.manager(loader)
local api = loader.exports.modern_spawns
local snapshot = H.serialize(Data.trainers)

local function partyOf(...)
  local out = {}
  for i, level in ipairs({ ... }) do out[i] = { species = "PIDGEY", level = level } end
  game.save.party = out
end
local function battle(class, index)
  local p = Data.trainers[class].parties[index]
  return Runtime.call("trainer.party", function(_, _, rows) return rows end, class, index, p), p
end
local function mean(rows)
  local s = 0
  for _, r in ipairs(rows) do s = s + r.level end
  return s / #rows
end
local function stageOf(id) return (api.profileOf(id) or {}).stage or 1 end

-- ------- OFF

T.eq(api.settings().trainerLevels, "off", "TRAINER LEVELS is off by default")
T.eq(api.trainerTeams().levels, "off", "trainerTeams() reports it")
T.eq(Runtime.wantsHook("trainer.party"), false, "both OFF: no trainer.party wrapper")

-- ------- MATCH, MODERN TRAINERS OFF

set("trainer_levels", "match")
T.eq(Runtime.wantsHook("trainer.party"), true, "MATCH: trainer.party is wrapped")

partyOf(30, 30, 20, 26)                       -- average 26.5
local brock, own = battle("OPP_BROCK", 1)     -- Geodude 12, Onix 14 (average 13)
T.eq(brock[1].level, 26, "Brock's Geodude raised 12 -> 26 (13 levels)")
T.eq(brock[2].level, 28, "Brock's Onix raised 14 -> 28: the spread stays")
T.eq(brock[1].species, "GRAVELER", "a Lv 26 Geodude evolves (a trade evolution from Lv 25)")
T.eq(brock[2].species, "ONIX", "Onix stays Onix on Red: Steelix is not the cart's own")
T.eq(own[1].level, 12, "the shared party data keeps its level")

partyOf(10, 8)
local low, lowOwn = battle("OPP_BROCK", 1)
T.check(low == lowOwn, "a team already stronger than the party keeps its own object")

-- eggs are left out of the average
game.save.party = { { species = "PIDGEY", level = 30 }, { species = "EGG", level = 1, isEgg = true } }
local egg = battle("OPP_BROCK", 1)
T.eq(egg[2].level, 31, "an egg doesn't pull the average down (30: Onix 14 -> 31)")

-- never past Lv 100
partyOf(100, 100, 100)
local lance = battle("OPP_LANCE", 1)
for _, row in ipairs(lance) do T.check(row.level <= 100, "Lance's " .. row.species .. " stays at Lv 100 or below") end

-- an ordinary trainer
partyOf(40)
local class, index = "OPP_BUG_CATCHER", 1
local bug, bugOwn = battle(class, index)
T.eq(math.floor(mean(bug) + 0.5), 40, "a Bug Catcher's team averages the party's 40")
for i, row in ipairs(bug) do
  T.check(stageOf(row.species) >= stageOf(bugOwn[i].species), "a raised Bug Catcher's Pokemon never devolves")
end

-- ------- TOUGH

set("trainer_levels", "tough")
partyOf(30)
local tough = battle("OPP_BROCK", 1)
T.eq(math.floor(mean(tough) + 0.5), 32, "TOUGH: Brock aims 2 above the party")
local lorelei = battle("OPP_LORELEI", 1)
local own_lorelei = Data.trainers.OPP_LORELEI.parties[1]
if mean(own_lorelei) < 34 then
  T.eq(math.floor(mean(lorelei) + 0.5), 34, "TOUGH: the Elite Four aims 4 above")
end
partyOf(60)
local lorelei60 = battle("OPP_LORELEI", 1)
T.eq(math.floor(mean(lorelei60) + 0.5), 64, "TOUGH: Lorelei at 64 against a Lv 60 party")
local bugT = battle("OPP_BUG_CATCHER", 1)
T.eq(math.floor(mean(bugT) + 0.5), 60, "TOUGH: an ordinary trainer just matches")
-- the rival's last battle (the Champion) counts as the Elite Four
local rival3 = Data.trainers.OPP_RIVAL3.parties
local champ = battle("OPP_RIVAL3", #rival3)
T.eq(math.floor(mean(champ) + 0.5), 64, "TOUGH: the rival's last battle aims 4 above")

-- ------- with MODERN TRAINERS ON

set("trainer_levels", "match")
set("trainer_teams", "on")
partyOf(40, 40)
local modern = battle("OPP_BROCK", 1)
local typesOf = function(id)
  local s = {}
  for _, t in ipairs((api.profileOf(id) or {}).types or {}) do s[(t:gsub("_TYPE$", ""))] = true end
  return s
end
T.eq(modern[1].level, 39, "MODERN TRAINERS + MATCH: Brock's first raised 12 -> 39")
T.eq(modern[2].level, 41, "and his second 14 -> 41")
for _, row in ipairs(modern) do
  T.check(Data.pokemon[row.species] ~= nil, row.species .. " is registered")
  T.check(typesOf(row.species).ROCK, "Brock's raised " .. row.species .. " is still a Rock type")
end
-- the rival's first battle against a Lv 40 party: its starter line evolves
local first = battle("OPP_RIVAL1", 1)
local firstOwn = Data.trainers.OPP_RIVAL1.parties[1]
local starter
for i, row in ipairs(first) do
  if (api.profileOf(firstOwn[i].species) or {}).family == (api.profileOf("CHARMANDER") or {}).family
      or firstOwn[i].species == "SQUIRTLE" or firstOwn[i].species == "BULBASAUR"
      or firstOwn[i].species == "CHARMANDER" then
    starter = row
  end
end
T.check(starter ~= nil and stageOf(starter.species) >= 2,
  "the rival's raised starter evolves (" .. tostring(starter and starter.species) .. " Lv "
  .. tostring(starter and starter.level) .. ")")

-- without TRAINER LEVELS the modern teams are the game's levels again
set("trainer_levels", "off")
local plain = battle("OPP_BROCK", 1)
T.eq(plain[1].level, 12, "MODERN TRAINERS alone: the game's level")
set("trainer_teams", "off")
T.eq(Runtime.wantsHook("trainer.party"), false, "both OFF again: no wrapper")

T.eq(H.serialize(Data.trainers), snapshot, "the shared trainer data is never changed")

run.release()
T.finish("modern_spawns trainer levels")
