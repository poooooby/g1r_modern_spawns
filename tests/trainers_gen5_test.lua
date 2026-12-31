-- Standalone: luajit mods/modern_spawns/tests/trainers_gen5_test.lua (from the gen1recomp root;
-- needs Black imported). MODERN TRAINERS and TRAINER LEVELS on Black, for every trainer in the
-- game, loaded and handed to the hook as src/core/game5/Battle.lua does:
--   * OFF is the cart's party; ON keeps size, levels and types of Gym Leaders and the Elite Four,
--     no legendary but N's own dragon, one to four different moves the species knows, full HP;
--   * Cheren's and Bianca's starters are ones the player's beats, the same line in every fight, also
--     when Cheren fights beside the player;
--   * ITEMS: held items the game has, none twice on a team; MATCH raises to the player's party.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_GEN5_VERSION or "black"
local data, game = H.gen5Data(VERSION)
if not data then print("[skip] " .. VERSION .. " is not imported") return end

local run = H.loadDS(T, { "mods/modern_spawns" }, data, game, VERSION, 5)
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
local api = loader.exports.modern_spawns
local Runtime = require("src.mods.Runtime")
local DSHooks = require("src.mods.DSHooks")
local Records = require("src.mods.DSRecords")
local C = require("src.mods.DSContent")
local function rec(name, id) return C.at(name)(data[C.NAMES[name]], id) end
local function named(kind, n) return Records.id(n, kind, 5, data) end
game.player = game.player or {}
game.player.party, game.player.flags = game.player.party or {}, game.player.flags or {}

local options = { enabled = "on", max_generation = "9", spawn_mode = "complete", trainer_teams = "off",
                  trainer_levels = "off" }
loader.modOptions.modern_spawns = options
loader.modSave.modern_spawns = { seed = "UNOVA" }
local function with(changes)
  for k, v in pairs(changes) do options[k] = v end
  api.invalidate()
  Runtime.emit("save.loaded", { game = game })
end

local ids = C.ids("trainers")(data[C.NAMES.trainers])
T.eq(#ids, 615, "every trainer")
local function load(id)
  local t = game.battle.data:trainer(tonumber(id))
  t.party = DSHooks.trainerParty(game, t.class, t.id, t.party)
  return t
end
local function show(t)
  local out = {}
  for i, m in ipairs(t.party) do
    local moves = {}
    for j, mv in ipairs(m.moves) do moves[j] = mv.id .. "/" .. tostring(mv.pp) end
    out[i] = table.concat({ m.id, m.level, m.hp, m.maxHp or 0, tostring(m.item), tostring(m.form),
      tostring(m.gender), tostring(m.nature), table.concat(moves, "+") }, ",")
  end
  return table.concat(out, " | ")
end

with({})
T.eq(Runtime.wantsHook("trainer.party"), false, "OFF leaves the hook alone")
local vanilla = {}
for _, id in ipairs(ids) do vanilla[id] = load(id) end

with({ trainer_teams = "on" })
T.eq(Runtime.wantsHook("trainer.party"), true, "ON wraps it")
local profile = {}
for _, c in ipairs(api.candidates({ maxGeneration = 9, includeSpecial = true })) do profile[c.id] = c end
-- a species' types and moves as a battle reads them (src/core/game5/battle/Data.lua), so WoobleDex's
-- species are judged by what they really have
local TYPES = { [0] = "NORMAL", "FIGHTING", "FLYING", "POISON", "GROUND", "ROCK", "BUG", "GHOST", "STEEL", "FIRE",
  "WATER", "GRASS", "ELECTRIC", "PSYCHIC", "ICE", "DRAGON", "DARK", "FAIRY" }
local function types(num)
  local s = game.battle.data:personal(num)
  return { [TYPES[s.kind]] = true, [TYPES[s.secondary]] = true }
end
local known = {}
local function knows(num, move, level)
  if not known[num] then
    local set = {}
    for _, row in ipairs(game.battle.data:personal(num).learn) do set[row.id] = math.min(set[row.id] or 100, row.level) end
    known[num] = set
  end
  local at = known[num][move]
  return at ~= nil and at <= level
end

local GYM = { [10] = "FIRE", [11] = "GRASS", [12] = "WATER", [19] = "NORMAL", [20] = "BUG", [21] = "ELECTRIC",
  [22] = "GROUND", [23] = "FLYING", [54] = "ICE", [55] = "DRAGON", [56] = "DRAGON", [78] = "GHOST",
  [79] = "FIGHTING", [80] = "DARK", [81] = "PSYCHIC" }
local changed, total, first, dragons = 0, 0, {}, 0
for _, id in ipairs(ids) do
  local old, new = vanilla[id], load(id)
  local label = id .. " class " .. old.class
  first[id] = show(new)
  T.eq(#new.party, #old.party, label .. ": the same team size")
  if old.class == 88 or old.class == 102 then
    T.eq(show(new), show(old), label .. " is left alone")
  else
    local off = 0
    for i, m in ipairs(new.party) do
      local was = old.party[i]
      total = total + 1
      if was.id == 643 or was.id == 644 then
        dragons = dragons + 1
        T.eq(m.id, was.id, label .. ": N keeps his dragon")
      elseif m.id ~= was.id then
        changed = changed + 1
        local sid = named("species", m.id)
        T.check(profile[sid] and not profile[sid].special, label .. ": " .. sid .. " is ordinary")
        local seen = {}
        T.check(#m.moves >= 1 and #m.moves <= 4, label .. ": one to four moves")
        for _, mv in ipairs(m.moves) do
          T.check(not seen[mv.id], label .. ": no move twice")
          seen[mv.id] = true
          T.check(knows(m.id, mv.id, m.level), label .. ": " .. sid .. " knows " .. tostring(named("move", mv.id)))
        end
        T.eq(m.form or 0, 0, label .. ": in its own form")
      end
      T.eq(m.level, was.level, label .. ": the game's level")
      T.eq(m.hp, m.maxHp, label .. ": full HP")
      T.eq(m.item, was.item, label .. ": the game's item")
      if GYM[old.class] and not types(m.id)[GYM[old.class]] then off = off + 1 end
    end
    -- (the Elite Four's Ghost and Dragon teams may have more families than there are)
    T.eq(off, 0, label .. " keeps its type")
  end
end
T.eq(dragons, 2, "N's two last battles")
T.check(changed / total > 0.8, ("most of the Pokemon change (%d of %d)"):format(changed, total))
api.invalidate()
for _, id in ipairs({ "21", "232", "407", "567" }) do T.eq(show(load(id)), first[id], id .. ": the same team again") end

-- ------- Cheren and Bianca

local BEATS = { FIRE = "GRASS", WATER = "FIRE", GRASS = "WATER" }
local ELEMENT = { [495] = "GRASS", [496] = "GRASS", [497] = "GRASS", [498] = "FIRE", [499] = "FIRE", [500] = "FIRE",
                  [501] = "WATER", [502] = "WATER", [503] = "WATER" }
local fights, families = {}, {}
for _, id in ipairs(ids) do
  local old = vanilla[id]
  if old.class == 37 or old.class == 38 then
    local new = load(id)
    for i, m in ipairs(old.party) do
      local e = ELEMENT[m.id]
      if e then
        -- (the player's: Cheren's beats it, it beats Bianca's)
        local yours = old.class == 37 and BEATS[e] or BEATS[BEATS[e]]
        fights[old.class] = (fights[old.class] or 0) + 1
        T.check(types(new.party[i].id)[BEATS[yours]], id .. ": " .. named("species", new.party[i].id)
          .. " is of the type the player's " .. yours .. " beats")
        local c = profile[named("species", new.party[i].id)]
        T.eq(c.stage, profile[named("species", m.id)].stage, id .. ": at the stage the game's was")
        families[old.class .. e] = families[old.class .. e] or c.family
        T.eq(c.family, families[old.class .. e], id .. ": the same line in every fight")
      end
    end
  end
end
T.check(fights[37] >= 24 and fights[38] >= 18, "in every fight (" .. fights[37] .. ", " .. fights[38] .. ")")

-- Cheren beside the player (src/core/game5/battle/Formation.lua)
do
  local Formation = require("src.core.game5.battle.Formation")
  local b = { data = game.battle.data, game = game, p = game.player, kind = "trainer" }
  Formation.configure(b, { allyTrainerId = 57 })
  T.eq(b.allyTrainer.party[1].id, load("57").party[1].id, "beside the player he has the team he fights with")
  Formation.configure(b, { allyTrainerId = 1 })
  T.eq(show(b.allyTrainer), show(vanilla["1"]), "any other partner is the game's own")
end

-- ------- items

with({ trainer_teams = "items" })
local held = 0
for _, id in ipairs(ids) do
  local new, names = load(id), {}
  for i, m in ipairs(new.party) do
    if m.item and m.item ~= 0 and m.item ~= vanilla[id].party[i].item then
      held = held + 1
      local item = named("item", m.item)
      T.check(not names[item], id .. ": one " .. item .. " a team")
      names[item] = true
      T.check(rec("items", item).native.holdEffect ~= 0, item .. " does something held")
    end
  end
end
T.check(held > 150, "items handed out (" .. held .. ")")
for _, m in ipairs(load("53").party) do T.check((m.item or 0) == 0, "none in Cheren's first battle") end
for _, m in ipairs(load("232").party) do T.check((m.item or 0) ~= 0, "all of Ghetsis' hold one") end

-- ------- TRAINER LEVELS, with MODERN TRAINERS off

game.player.party = { { id = 500, level = 40 }, { id = 504, level = 44 }, { id = 1, level = 5, egg = true } }
with({ trainer_teams = "off", trainer_levels = "match" })
local jimmy = load("1")
T.eq(jimmy.party[1].level, 42, "MATCH: Jimmy's at the party's average")
T.eq(named("species", jimmy.party[1].id), "WATCHOG", "and it evolved")
T.eq(jimmy.party[1].hp, jimmy.party[1].maxHp, "at full HP")
T.eq(show(load("232")), show(vanilla["232"]), "a stronger team keeps its levels")

with({ trainer_levels = "off" })
T.eq(Runtime.wantsHook("trainer.party"), false, "OFF again lets go of the hook")
T.eq(show(load("21")), show(vanilla["21"]), "and Lenora has her own team")
T.finish("modern_spawns trainers " .. VERSION)
