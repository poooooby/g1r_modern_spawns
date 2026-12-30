-- Standalone: luajit mods/modern_spawns/tests/trainers_gen4_test.lua (from the gen1recomp root;
-- needs HeartGold imported). MODERN TRAINERS and TRAINER LEVELS on HeartGold, through the engine's
-- own Trainer.load for every trainer in the game:
--   * OFF is the cart's party, byte for byte;
--   * ON: same size and levels, Gym Leaders, the Elite Four and Lance keep their type, no
--     legendary, one to four different moves the species knows, full HP, the same team every time;
--   * the player's partners and the Frontier's stand-ins are left alone;
--   * the rival's starter is one the player's beats, the same line in every fight;
--   * ITEMS: held items the game has, none twice on a team; MATCH raises to the player's party.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_GEN4_VERSION or "heartgold" -- (the _ss suites set it)
local data, game = H.gen4Data(VERSION)
if not data then print("[skip] " .. VERSION .. " is not imported") return end

local run = T.sdk.loadMods({ "mods/modern_spawns" }, { data = data, generation = 4, version = VERSION })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.game, game.mods, game.data = game, loader, data
local api = loader.exports.modern_spawns
local Runtime = require("src.mods.Runtime")
local Trainer = require("src.core.game4.battle.Trainer")
local DSHooks = require("src.mods.DSHooks")
local Ids = require("src.mods.gen4.Ids").of(game.cart)
local C = require("src.mods.DSContent")
local function rec(name, id) return C.at(name)(data[C.NAMES[name]], id) end
-- (the player's game, as the engine finds it from the save)
local owner = DSHooks.owner
DSHooks.owner = function() return game end

local options = { enabled = "on", max_generation = "9", spawn_mode = "complete", trainer_teams = "off",
                  trainer_levels = "off" }
loader.modOptions.modern_spawns = options
loader.modSave.modern_spawns = { seed = "JOHTO" }
local function with(changes)
  for k, v in pairs(changes) do options[k] = v end
  api.invalidate()
  Runtime.emit("save.loaded", { game = game })
end

local ids = C.ids("trainers")(data[C.NAMES.trainers])
T.check(#ids > 700, "every trainer read (" .. #ids .. ")")
local function load(id) return Trainer.load(game.cart, game.player, tonumber(id)) end
local function row(m)
  local moves = {}
  for i, mv in ipairs(m.moves) do moves[i] = mv.id .. "/" .. tostring(m.pp[mv.key]) end
  return table.concat({ m.species, m.level, m.hp, m.maxHp, m.attack, m.speed, tostring(m.item), tostring(m.name),
                        tostring(m.gender), tostring(m.ability), table.concat(moves, "+") }, ",")
end
local function show(t)
  local out = {}
  for i, m in ipairs(t.party) do out[i] = row(m) end
  return table.concat(out, " | ") .. " $" .. t.prize
end

with({})
T.eq(Runtime.wantsHook("trainer.party"), false, "OFF leaves the hook alone")
local vanilla = {}
for _, id in ipairs(ids) do vanilla[id] = load(id) end

with({ trainer_teams = "on" })
T.eq(Runtime.wantsHook("trainer.party"), true, "ON wraps it")
local profile = {}
for _, c in ipairs(api.candidates({ maxGeneration = 9, includeSpecial = true })) do profile[c.id] = c end
local function types(num)
  local out = {}
  for _, t in ipairs(rec("pokemon", Ids:name("species", num)).types) do out[(t:gsub("_TYPE$", ""))] = true end
  return out
end
local known = {}
local function knows(num, move, level)
  if not known[num] then
    local r, set = rec("pokemon", Ids:name("species", num)), {}
    for _, m in ipairs(r.level1Moves) do set[m] = 1 end
    for _, l in ipairs(r.learnset) do set[l.move] = math.min(set[l.move] or 100, l.level) end
    known[num] = set
  end
  local at = known[num][Ids:name("move", move)]
  return at ~= nil and at <= level
end

local GYM = { [66] = "FLYING", [67] = "BUG", [70] = "NORMAL", [72] = "GHOST", [73] = "ICE", [74] = "STEEL",
  [75] = "FIGHTING", [76] = "DRAGON", [98] = "ROCK", [103] = "WATER", [104] = "ELECTRIC", [105] = "GRASS",
  [106] = "POISON", [107] = "PSYCHIC", [108] = "FIRE", [87] = "PSYCHIC", [88] = "DARK", [89] = "POISON",
  [112] = "FIGHTING", [86] = "DRAGON" }
local ALONE = { [90] = true, [91] = true, [92] = true, [93] = true, [94] = true, [123] = true, [97] = true,
  [99] = true, [100] = true, [101] = true, [102] = true }
local changed, total, first = 0, 0, {}
for _, id in ipairs(ids) do
  local old, new = vanilla[id], load(id)
  local off = 0
  local label = id .. " " .. tostring(old.title) .. " " .. tostring(old.name)
  first[id] = show(new)
  if ALONE[old.class] then
    T.eq(show(new), show(old), label .. " is left alone")
  else
    T.eq(#new.party, #old.party, label .. ": the same team size")
    T.eq(new.prize, old.prize, label .. ": the same prize")
    for i, m in ipairs(new.party) do
      local was = old.party[i]
      total = total + 1
      if m.species ~= was.species then
        changed = changed + 1
        local sid = Ids:name("species", m.species)
        T.check(profile[sid] and not profile[sid].special, label .. ": " .. sid .. " is ordinary")
        T.eq(m.name, rec("pokemon", sid).name, label .. ": its own name")
        local seen = {}
        T.check(#m.moves >= 1 and #m.moves <= 4, label .. ": one to four moves")
        for _, mv in ipairs(m.moves) do
          T.check(not seen[mv.id], label .. ": no move twice")
          seen[mv.id] = true
          T.check(knows(m.species, mv.id, m.level), label .. ": " .. sid .. " knows " .. tostring(Ids:name("move", mv.id)))
          T.eq(m.pp[mv.key], mv.maxPP, label .. ": full PP")
        end
      end
      T.eq(m.level, was.level, label .. ": the game's level")
      T.eq(m.hp, m.maxHp, label .. ": full HP")
      T.eq(m.item, was.item, label .. ": the game's item")
      if GYM[old.class] and not types(m.species)[GYM[old.class]] then off = off + 1 end
    end
    -- (Lance's fights have more families than there are ordinary Dragon ones: one may be another)
    T.check(off <= (old.class == 86 and 1 or 0), label .. " keeps its type")
  end
end
T.check(changed / total > 0.8, ("most of the Pokemon change (%d of %d)"):format(changed, total))
api.invalidate()
for _, id in ipairs({ "20", "244", "264", "700", "4" }) do T.eq(show(load(id)), first[id], id .. ": the same team again") end

-- ------- the rival: a line the player's starter beats, the same one in every fight

local WEAKER = { FIRE = "WATER", WATER = "GRASS", GRASS = "FIRE" }
local LINES = { [152] = "GRASS", [153] = "GRASS", [154] = "GRASS", [155] = "FIRE", [156] = "FIRE", [157] = "FIRE",
                [158] = "WATER", [159] = "WATER", [160] = "WATER" }
local fights = 0
for _, id in ipairs(ids) do
  local old = vanilla[id]
  if old.class == 23 or old.class == 119 then
    local new = load(id)
    for i, m in ipairs(old.party) do
      local e = LINES[m.species]
      if e then
        fights = fights + 1
        T.check(types(new.party[i].species)[WEAKER[e]], id .. ": the rival's " .. m.name .. " becomes "
          .. new.party[i].name .. ", of the type the player's starter beats")
      end
    end
  end
end
T.check(fights >= 20, "the rival's starter in every fight (" .. fights .. ")")

-- ------- items

with({ trainer_teams = "items" })
local held = 0
for _, id in ipairs(ids) do
  local new, names = load(id), {}
  if not ALONE[new.class] then
    for i, m in ipairs(new.party) do
      if m.item and m.item ~= 0 and m.item ~= vanilla[id].party[i].item then
        held = held + 1
        local item = Ids:name("item", m.item)
        T.check(not names[item], id .. ": one " .. item .. " a team")
        names[item] = true
        T.check(rec("items", item).native.holdEffect ~= 0, item .. " does something held")
      end
    end
  end
end
T.check(held > 200, "items handed out (" .. held .. ")")
for _, m in ipairs(load("2").party) do T.check((m.item or 0) == 0, "none in the rival's first battle") end
for _, m in ipairs(load("701").party) do T.check((m.item or 0) ~= 0, "all of Lance's hold one") end

-- ------- TRAINER LEVELS, with MODERN TRAINERS off

game.player.party = { { species = 157, level = 40 }, { species = 25, level = 44 }, { species = 1, level = 5, egg = true } }
with({ trainer_teams = "off", trainer_levels = "match" })
local joey = load("8")
T.eq(joey.party[1].level, 42, "MATCH: Joey's at the party's average")
T.eq(Ids:name("species", joey.party[1].species), "RATICATE", "and it evolved")
T.eq(joey.party[1].hp, joey.party[1].maxHp, "at full HP")
T.eq(show(load("244")), show(vanilla["244"]), "a stronger team keeps its levels")

with({ trainer_levels = "off" })
T.eq(Runtime.wantsHook("trainer.party"), false, "OFF again lets go of the hook")
T.eq(show(load("20")), show(vanilla["20"]), "and Falkner has his own team")
DSHooks.owner = owner
T.finish("modern_spawns trainers " .. VERSION)
