-- Standalone: luajit mods/modern_spawns/tests/trainers_power_ds_test.lua (from the gen1recomp root;
-- needs Black imported and a WoobleDex that knows the game). BOSS POWER-UPS on the DS games, over
-- every trainer built as the engine builds them, with the key items said to be owned:
--   * the last battles always (when one fits), Gym Leaders most, ordinary trainers and the rival's
--     first battle never; no key item, OFF or GENERATIONS 1-5: nobody;
--   * the stone or crystal is in the Pokemon's hands, by the engine's own number, and a Z-Crystal
--     is of a damaging move it really has;
--   * the team stays the same; Cheren on the player's side gets none.
package.path = "./?.lua;./?/init.lua;" .. package.path
local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_DS_VERSION or "black"
local gen = (VERSION == "black" or VERSION == "white") and 5 or 4
local data, game
if gen == 5 then data, game = H.gen5Data(VERSION) else data, game = H.gen4Data(VERSION) end
if not data then print("[skip] " .. VERSION .. " is not imported") return end
local run = H.loadDS(T, { "mods/national_dex_gen3", "mods/modern_spawns" }, data, game, VERSION, gen)
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
local dex = loader.exports.national_dex_gen3
local gimmicks = dex and dex.gimmicks
if not (gimmicks and gimmicks.setTrainerPlanner) then print("[skip] no WoobleDex power-ups on " .. VERSION) return end
local api = loader.exports.modern_spawns
local Runtime, Records, C = require("src.mods.Runtime"), require("src.mods.DSRecords"), require("src.mods.DSContent")
local function rec(name, id) return C.at(name)(data[C.NAMES[name]], id) end
game.player = game.player or {}
game.player.party, game.player.flags = game.player.party or {}, game.player.flags or {}

-- WoobleDex's two answers, as in a game (its controller starts with an adventure)
local owned, planner = {}, nil
gimmicks.foeAllowed = function(kind) return owned[kind] == true end
gimmicks.setTrainerPlanner = function(fn) planner = fn return true end

local options = { enabled = "on", max_generation = "9", spawn_mode = "complete", trainer_teams = "items",
                  trainer_levels = "off", boss_power = "on" }
loader.modOptions.modern_spawns = options
loader.modSave.modern_spawns = { seed = "POWER" }
local function with(changes)
  for k, v in pairs(changes) do options[k] = v end
  api.invalidate()
  Runtime.emit("save.loaded", { game = game })
end

local ids = C.ids("trainers")(data[C.NAMES.trainers])
local Trainer = gen == 4 and require("src.core.game4.battle.Trainer")
local DSHooks = require("src.mods.DSHooks")
local function load(id)
  if gen == 4 then return Trainer.load(game.cart, game.player, tonumber(id)) end
  local t = game.battle.data:trainer(tonumber(id))
  t.party = DSHooks.trainerParty(game, t.class, t.id, t.party)
  return t
end
local function speciesOf(m) return gen == 5 and m.id or m.species end
local function sweep()
  local out = {}
  for _, id in ipairs(ids) do
    local t = load(id)
    out[#out + 1] = { id = id, class = rec("trainers", id).native.class, party = t.party,
      name = rec("trainers", id).name, power = api._trainerPower({ trainerId = tonumber(id) }) }
  end
  return out
end
local function planned(list) local n = 0 for _, b in ipairs(list) do if b.power then n = n + 1 end end return n end

with({})
T.eq(planned(sweep()), 0, "no key item in the Bag: nobody")
T.eq(planner, nil, "and WoobleDex is not asked to do anything")

owned = { mega = true, z = true, tera = true }
with({})
local on = sweep()
T.eq(type(planner), "function", "WoobleDex gets the planner")

-- by class (src/adapters/trainers_gen<N>.lua)
local function set(...) local s = {} for _, c in ipairs({ ... }) do s[c] = true end return s end
local LAST = gen == 5 and set(78, 79, 80, 81, 82, 89, 97, 100, 101) or set(86, 87, 88, 89, 112)
local GYMS = gen == 5 and set(10, 11, 12, 19, 20, 21, 22, 23, 54, 55, 56)
  or set(66, 67, 70, 72, 73, 74, 75, 76, 98, 103, 104, 105, 106, 107, 108)
local ADMIN = gen == 5 and {} or set(114, 116, 117, 118)
local OTHER = gen == 5 and set(37, 38, 40, 47) or set(23, 119, 109, 110, 124)
local RIVALS = gen == 5 and { [37] = "Cheren", [38] = "Bianca" } or { [23] = "the rival", [119] = "the rival" }

local stones, crystals = {}, {}
for _, it in ipairs(gimmicks.items()) do
  local ok, n = pcall(Records.number, it.id, "item", gen, data)
  if ok then if it.kind == "megaStone" then stones[n] = it elseif it.kind == "zCrystal" then crystals[n] = it end end
end
T.check(next(stones) ~= nil and next(crystals) ~= nil, "stones and crystals have numbers of the engine's")

local function top(b) local l = 0 for _, m in ipairs(b.party) do l = math.max(l, m.level) end return l end
local first = {}
for _, b in ipairs(on) do
  local who = RIVALS[b.class]
  if who then first[who] = math.min(first[who] or 999, top(b)) end
end
local n, kinds, bad = { last = 0, lastGot = 0, gym = 0, gymGot = 0, admin = 0, adminGot = 0 }, {}, {}
local function fail(b, why) bad[#bad + 1] = b.id .. " " .. tostring(b.name) .. ": " .. why end
for _, b in ipairs(on) do
  local pw = b.power
  if LAST[b.class] then n.last = n.last + 1 if pw then n.lastGot = n.lastGot + 1 else fail(b, "a last battle without one") end
  elseif GYMS[b.class] then n.gym = n.gym + 1 if pw then n.gymGot = n.gymGot + 1 end
  elseif ADMIN[b.class] then n.admin = n.admin + 1 if pw then n.adminGot = n.adminGot + 1 if pw.kind == "z" then fail(b, "an admin's Z-Move") end end
  elseif pw and not OTHER[b.class] then fail(b, "an ordinary trainer, class " .. b.class) end
  local who = RIVALS[b.class]
  if who and pw and top(b) == first[who] then fail(b, who .. "'s first battle") end
  if pw then
    kinds[pw.kind] = (kinds[pw.kind] or 0) + 1
    local mon = b.party[pw.slot]
    if not mon or mon.level ~= top(b) then fail(b, "not the ace") else
      local held = gen == 5 and mon.item or mon.item
      if gen == 4 and pw.kind ~= "tera" and not (mon.holds and mon.holds.id == held) then fail(b, "the battle doesn't see what it holds") end
      if pw.kind == "mega" then
        local right = false
        for _, m in ipairs(gimmicks.megaStonesFor(Records.id(speciesOf(mon), "species", gen, data))) do
          right = right or stones[held] and stones[held].id == m.stone
        end
        if not right then fail(b, "Mega without its stone") end
      elseif pw.kind == "z" then
        local z, fits = crystals[held], false
        for _, mv in ipairs(mon.moves) do
          local m = rec("moves", Records.id(mv.id, "move", gen, data))
          if z and m and (m.type:gsub("_TYPE$", "")) == z.type and (tonumber(m.power) or 0) > 1 then fits = true end
        end
        if not fits then fail(b, "a Z-Crystal of no move it has") end
      elseif not pw.teraType then fail(b, "no Tera Type") end
    end
  end
end
print(("  %s: last %d/%d, gyms %d/%d, admins %d/%d, mega %d z %d tera %d"):format(VERSION, n.lastGot, n.last, n.gymGot, n.gym,
  n.adminGot, n.admin, kinds.mega or 0, kinds.z or 0, kinds.tera or 0))
T.eq(table.concat(bad, "; ", 1, math.min(8, #bad)), "", "who, what and what it holds (" .. #bad .. " wrong)")
-- over 60 saves: about three in four, and a save's Leaders don't all go the same way
do
  local got, all, extreme, leaders = 0, 0, 0, {}
  for _, b in ipairs(on) do if GYMS[b.class] then leaders[#leaders + 1] = b.id end end
  for s = 1, 60 do
    loader.modSave.modern_spawns = { seed = "SAVE" .. s }
    with({})
    local here = 0
    for _, id in ipairs(leaders) do load(id) if api._trainerPower({ trainerId = tonumber(id) }) then here = here + 1 end end
    got, all = got + here, all + #leaders
    if here == #leaders or here < #leaders * 0.4 then extreme = extreme + 1 end
  end
  loader.modSave.modern_spawns = { seed = "POWER" }
  with({})
  T.check(got / all > 0.68 and got / all < 0.82, ("Gym Leaders about three battles in four (%.2f)"):format(got / all))
  T.check(extreme <= 9, "rarely all or hardly any of a save's Leaders (" .. extreme .. " of 60)")
end
T.check(kinds.mega and kinds.z and kinds.tera, "all three kinds come up")

-- TRAINER LEVELS: the ace's moves are those of its new level
for i = 1, 6 do game.player.party[i] = { level = 90 } end
with({ trainer_levels = "tough" })
local none = 0
for _, b in ipairs(sweep()) do
  local mon = b.power and b.power.kind == "z" and b.party[b.power.slot]
  if mon then
    local z, fits = crystals[mon.item], false
    for _, mv in ipairs(mon.moves) do
      local m = rec("moves", Records.id(mv.id, "move", gen, data))
      if z and m and (m.type:gsub("_TYPE$", "")) == z.type and (tonumber(m.power) or 0) > 1 then fits = true end
    end
    if not fits then none = none + 1 end
  end
end
T.eq(none, 0, "raised teams: every Z-Crystal fits a move")
game.player.party = {}
with({ trainer_levels = "off" })

-- the team is the same without it, but for the ace's stone or crystal
with({ boss_power = "off" })
local off, differ = sweep(), {}
T.eq(planned(off), 0, "OFF: nobody")
for i, b in ipairs(off) do
  for s, m in ipairs(b.party) do
    local o = on[i].party[s]
    local given = on[i].power and on[i].power.kind ~= "tera" and on[i].power.slot == s
    if speciesOf(o) ~= speciesOf(m) or o.level ~= m.level or (o.item ~= m.item and not given) then differ[#differ + 1] = b.id .. ":" .. s end
  end
end
T.eq(table.concat(differ, " ", 1, math.min(8, #differ)), "", "teams and items the same with it on or off")
with({ boss_power = "on", max_generation = "5" })
T.eq(planned(sweep()), 0, "GENERATIONS 1-5: nobody")
with({ max_generation = "9" })

if gen == 5 then
  -- Cheren and Bianca beside the player: no plan, and no stone or crystal to hold
  local Formation = require("src.core.game5.battle.Formation")
  local held, tried = 0, 0
  local original = Formation.__modernSpawnsPartner.original
  Formation.__modernSpawnsPartner.original = function() end
  for _, b in ipairs(on) do
    if RIVALS[b.class] then
      local o = { allyTrainerId = tonumber(b.id) }
      Formation.configure({ game = game, data = game.battle.data }, o)
      tried = tried + (o.allyTrainer and 1 or 0)
      for _, m in ipairs(o.allyTrainer and o.allyTrainer.party or {}) do if stones[m.item] or crystals[m.item] then held = held + 1 end end
      if api._trainerPower({ trainerId = tonumber(b.id) }) then held = held + 1 end
    end
  end
  Formation.__modernSpawnsPartner.original = original
  T.check(tried > 0, "partners built (" .. tried .. ")")
  T.eq(held, 0, "a partner gets no power-up")
end
if gen == 4 then
  -- two trainers at once: the first may have a power-up; the second and the player's partner hold no
  -- stone or crystal they would never use, and the same trainer alone keeps its own
  local Modes = require("src.core.game4.battle.Modes")
  game.player.party = { { species = 143, level = 60, moves = { 33 }, pp = { ["33"] = 35 } } }
  game.player.settings = game.player.settings or {}
  local function holds(party) for _, m in ipairs(party) do if stones[m.item] or crystals[m.item] then return true end end return false end
  local LANCE, CLAIR, ARIANA, GRUNT, SILVER = 733, 734, 479, 499, 736
  local first, others, alone = 0, 0, 0
  for s = 1, 12 do
    loader.modSave.modern_spawns = { seed = "PAIR" .. s }
    with({})
    for _, c in ipairs({ { LANCE, CLAIR, SILVER }, { ARIANA, GRUNT, 675 } }) do
      local fields = Modes.trainer(game.cart, game.player, c[1], nil, { trainer = c[2], partner = c[3], beside = true })
      local t = fields.trainer
      if c[1] == LANCE and api._trainerPower({ trainerId = LANCE }) then first = first + 1 end
      if api._trainerPower({ trainerId = c[2] }) or api._trainerPower({ trainerId = c[3] }) then others = others + 1 end
      if holds(t.partnerTrainer.party) or holds(fields.partner.party) then others = others + 1 end
    end
    load(CLAIR)
    if api._trainerPower({ trainerId = CLAIR }) then alone = alone + 1 end
  end
  T.eq(first, 12, "Lance beside Clair keeps his")
  T.eq(others, 0, "the second trainer and the partner have none to waste")
  T.check(alone >= 5, "Clair alone still has hers (" .. alone .. " of 12)")
end
T.finish("modern_spawns boss power-ups " .. VERSION)
