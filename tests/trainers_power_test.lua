-- Standalone: luajit mods/modern_spawns/tests/trainers_power_test.lua (from the gen1recomp root;
-- the Emerald part needs Emerald imported and mods/national_dex_gen3).
-- BOSS POWER-UPS (src/trainer_power.lua over TRAINER TEAMS, WoobleDex doing it in battle):
--   * who: the Elite Four, the champion, the rival's last battle and a villain leader's last
--     battle always; Gym Leaders, the rival, villain leaders most battles; their admins about
--     half, a Mega Evolution or Terastallization only; never the rival's first battle or an
--     ordinary trainer;
--   * never before the player could (WoobleDex's foeAllowed: no key item, none) nor outside
--     GENERATIONS;
--   * it fits: a Gym's Tera Type is its type, a Mega Stone is the ace's own;
--   * teams never change for it: species the same with it on or off, items too but the
--     ace's stone or crystal.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local Runtime = require("src.mods.Runtime")
local Power = H.module("src/trainer_power.lua")
local Rng = H.module("src/rng.lua")
local Config = H.module("src/config.lua")
local THEMES = H.module("src/trainers.lua").TEAM_THEMES

-- ======================================================== the rules alone

local function rows(...)
  local out = {}
  for i, l in ipairs({ ... }) do out[i] = { species = "X" .. i, level = l } end
  return out
end
-- tiers
local rivalInfo = { rival = true, firstTop = 5, lastTop = 60 }
T.eq(Power.tierOf({ identity = "rival", rows = rows(5) }, rivalInfo, 5), nil, "the rival's first battle: none")
T.eq(Power.tierOf({ identity = "rival", rows = rows(30) }, rivalInfo, 30), "boss", "the rival in between: a boss")
T.eq(Power.tierOf({ identity = "rival", rows = rows(60) }, rivalInfo, 60), "finale", "the rival's last battle: always")
T.eq(Power.tierOf({ elite = true, boss = true }, {}, 50), "finale", "the Elite Four and the champion: always")
T.eq(Power.tierOf({ boss = true, gymType = "ROCK" }, {}, 15), "boss", "a Gym Leader: a boss")
local maxie = { firstTop = 26, lastTop = 45 }
T.eq(Power.tierOf({ villain = "leader", boss = true }, maxie, 26), "boss", "Maxie before his last battle: a boss")
T.eq(Power.tierOf({ villain = "leader", boss = true }, maxie, 45), "finale", "Maxie's last battle: always")
T.eq(Power.tierOf({ villain = "leader", villainFinale = false }, { firstTop = 25, lastTop = 41 }, 41), "boss",
  "FireRed's Giovanni at Silph Co.: never his last (his Gym is)")
T.eq(Power.tierOf({ villain = "admin" }, {}, 20), "admin", "Tabitha: an admin")
T.eq(Power.tierOf({}, {}, 40), nil, "an ordinary trainer: none")

-- what fits
T.eq(Power.themeType({ gymType = "ROCK" }, { "WATER" }, THEMES), "ROCK", "a Gym's type, whatever the ace")
T.eq(Power.themeType({ team = "MAGMA" }, { "FIRE", "GROUND" }, THEMES), "FIRE", "Team Magma's Camerupt: Fire")
T.eq(Power.themeType({ team = "MAGMA" }, { "GROUND" }, THEMES), "GROUND", "Team Magma's Ground ace: Ground")
T.eq(Power.themeType({ team = "MAGMA" }, { "DARK" }, THEMES), "FIRE", "Team Magma's Mightyena: the team's Fire")
T.eq(Power.themeType({ team = "AQUA" }, { "DARK" }, THEMES), "WATER", "Team Aqua's: Water")
T.eq(Power.themeType({ identity = "rival" }, { "POISON", "GRASS" }, THEMES), "GRASS", "the rival: its starter's element")
T.eq(Power.themeType({}, { "ELECTRIC_TYPE" }, THEMES), "ELECTRIC", "anyone else: the ace's own type")

local STONES = { CHARIZARD = { { stone = "CHARIZARDITE_X" }, { stone = "CHARIZARDITE_Y" } },
                 RAYQUAZA = { { move = 620 } } }
local function plan(battle, info, ace, extra, seed)
  local p = { battle = battle, info = info, species = {},
    typesOf = function(id) return ({ CHARIZARD = { "FIRE", "FLYING" }, GEODUDE = { "ROCK", "GROUND" },
      RAYQUAZA = { "DRAGON", "FLYING" }, MIGHTYENA = { "DARK" } })[id] or { "NORMAL" } end,
    movesOf = function(id) return id == "CHARIZARD" and { { type = "FIRE", power = 90 } } or { { type = "NORMAL", power = 40 } } end,
    allowed = { mega = true, z = true, tera = true }, items = true,
    megaStonesFor = function(id) return STONES[id] or {} end,
    zCrystalFor = function(t) return t .. "IUM_Z" end, themes = THEMES,
    rng = Rng.new(Rng.hash("POWER", seed or 1)), config = Config.TrainerConfig.power }
  for i in ipairs(battle.rows) do p.species[i] = "PIDGEY" end
  p.species[ace] = battle.aceId
  for k, v in pairs(extra or {}) do p[k] = v end
  return Power.plan(p)
end
local elite = { elite = true, rows = rows(50, 52, 54), aceId = "CHARIZARD" }
local kinds = {}
for seed = 1, 200 do
  local r = plan(elite, {}, 3, nil, seed)
  T.check(r ~= nil, "the Elite Four always (seed " .. seed .. ")")
  if not r then break end
  kinds[r.kind] = true
  T.eq(r.slot, 3, "on its ace (the highest level)")
  if r.kind == "mega" then T.check(r.item == "CHARIZARDITE_X" or r.item == "CHARIZARDITE_Y", "a Mega Stone of its own") end
  if r.kind == "z" then T.eq(r.item, "FIREIUM_Z", "a Z-Crystal of the move it knows") end
end
T.check(kinds.mega and kinds.z and kinds.tera, "Mega Evolution, Z-Moves and Terastallization all come up")
T.eq(Power.ace(rows(30, 32, 32)), 3, "the ace: highest level, ties to the last")
T.eq(plan(elite, {}, 3, { allowed = {} }), nil, "nothing allowed: none")
local noItems = plan(elite, {}, 3, { items = false })
T.eq(noItems and noItems.kind, "tera", "no held items (Red): Terastallization only")
local ray = plan({ elite = true, rows = rows(70), aceId = "RAYQUAZA" }, {}, 1, { allowed = { mega = true } })
T.eq(ray, nil, "Rayquaza's Mega Evolution needs Dragon Ascent, not a stone: not planned")
local admins, adminKinds = 0, {}
for seed = 1, 400 do
  local r = plan({ villain = "admin", team = "MAGMA", rows = rows(30), aceId = "CHARIZARD" }, {}, 1, nil, seed)
  if r then admins = admins + 1; adminKinds[r.kind] = true end
end
T.check(admins > 140 and admins < 260, "an admin: about half its battles (" .. admins .. " of 400)")
T.check(not adminKinds.z and adminKinds.mega and adminKinds.tera, "an admin: a Mega Evolution or Terastallization, never a Z-Move")
local bosses = 0
for seed = 1, 400 do
  if plan({ boss = true, gymType = "ROCK", rows = rows(15), aceId = "GEODUDE" }, {}, 1, nil, seed) then bosses = bosses + 1 end
end
T.check(bosses > 260 and bosses < 340, "a Gym Leader: most battles (" .. bosses .. " of 400)")
local a1 = plan({ boss = true, gymType = "ROCK", rows = rows(15), aceId = "GEODUDE" }, {}, 1, nil, 7)
local a2 = plan({ boss = true, gymType = "ROCK", rows = rows(15), aceId = "GEODUDE" }, {}, 1, nil, 7)
T.eq(a1 and a1.kind, a2 and a2.kind, "one seed, one answer")
T.eq(plan({ rows = rows(40), aceId = "CHARIZARD" }, {}, 1), nil, "an ordinary trainer: none")

-- ======================================================== Emerald, with WoobleDex

local function exists(path)
  local f = io.open(path, "rb")
  if f then f:close() return true end
  return false
end

if exists("emerald/data/generated/gba/trainers.lua") and exists("mods/national_dex_gen3/main.lua") then
  H.mountGen3("emerald")
  local data = H.gen3Data("emerald")
  -- (the game's item tables bound, as in a game: WoobleDex's Mega Stones reach them)
  data.gen3Moves = require("src.core.game3.battle.moves")
  data.gen3Items = require("src.core.game3.items_data")
  local run = T.sdk.loadMods({ "mods/national_dex_gen3", "mods/modern_spawns" }, { data = data, generation = 3 })
  T.eq(#run.errors, 0, "emerald: loads clean (" .. tostring(run.errors[1]) .. ")")
  pcall(require("src.mods.Gen3Compat").applyMerged, { mods = run.loader, data = data })
  local loader = run.loader
  loader.modSave.modern_spawns = { seed = "POWER" }
  loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9" }
  local set, game_ = H.manager(loader)
  game_.data = data
  loader.events:emit("game.ready", { game = game_ })
  set("trainer_teams", "items")
  local dex = loader.exports.national_dex_gen3
  local G = dex and dex._gimmicks
  local spawns = loader.exports.modern_spawns
  T.check(G ~= nil and dex.gimmicks and dex.gimmicks.version >= 2, "WoobleDex's gimmicks, version 2")

  local Trainers = require("src.core.game3.scripting.trainers")
  local G3 = require("src.mods.Gen3Compat")
  local p = Trainers.pack()
  local ids = {}
  for id in pairs(p.trainers) do ids[#ids + 1] = id end
  table.sort(ids)
  local itemKind = {}
  for _, it in ipairs(dex.gimmicks.items()) do
    local ItemsData = require("src.core.game3.items_data")
    local ok, n = pcall(ItemsData.toNumericId, it.id)
    itemKind[(ok and n) or it.index] = it
  end
  local function sweep()
    local out = {}
    for _, id in ipairs(ids) do
      local t = p.trainers[id]
      local ok, foe = pcall(Trainers.foeFromId, id)
      if ok and foe and foe.party then
        local named = G3.partyNames(foe.party)
        local new = Runtime.call("trainer.party", function(_, _, x) return x end, foe.trainerClass, id, named)
        local cn = t.className or p.classNames[t.class]
        out[#out + 1] = { id = id, cn = cn, name = t.name, new = new,
          power = spawns._trainerPower({ trainerId = id, trainerClass = foe.trainerClass }) }
      end
    end
    return out
  end

  -- no key item yet: nobody
  G.testKeys({})
  local none = 0
  for _, b in ipairs(sweep()) do if b.power then none = none + 1 end end
  T.eq(none, 0, "emerald: no Mega Ring, Z-Ring or Tera Orb in your Bag, no boss power-ups")

  -- every key item
  G.testKeys({ MEGA_RING = true, Z_RING = true, TERA_ORB = true })
  local on = sweep()
  local count = { elite = 0, eliteGot = 0, gym = 0, gymGot = 0, admin = 0, adminGot = 0, ordinaryGot = 0,
                  maxieLast = false }
  local bad = { teraGym = {}, stone = {}, adminZ = {} }
  local function note(list, s) if #list < 5 then list[#list + 1] = s end end
  local maxieTop = 0
  for _, b in ipairs(on) do
    if b.cn == "MAGMA LEADER" then
      local top = 0
      for _, r in ipairs(b.new or {}) do top = math.max(top, tonumber(r.level) or 0) end
      maxieTop = math.max(maxieTop, top)
    end
  end
  for _, b in ipairs(on) do
    local pw = b.power
    local label = tostring(b.cn) .. ":" .. tostring(b.name) .. "#" .. b.id
    if b.cn == "ELITE FOUR" or b.cn == "CHAMPION" then
      count.elite = count.elite + 1
      if pw then count.eliteGot = count.eliteGot + 1 end
    elseif b.cn == "LEADER" then
      count.gym = count.gym + 1
      if pw then count.gymGot = count.gymGot + 1 end
      if pw and pw.kind == "tera" and not pw.teraType then note(bad.teraGym, label) end
    elseif b.cn == "MAGMA ADMIN" or b.cn == "AQUA ADMIN" then
      count.admin = count.admin + 1
      if pw then count.adminGot = count.adminGot + 1 end
      if pw and pw.kind == "z" then note(bad.adminZ, label) end
    elseif b.cn == "MAGMA LEADER" then
      local top = 0
      for _, r in ipairs(b.new or {}) do top = math.max(top, tonumber(r.level) or 0) end
      if top >= maxieTop and pw then count.maxieLast = true end
    elseif not (b.cn and b.cn:find("TRAINER")) and b.cn ~= "AQUA LEADER" then
      if pw then count.ordinaryGot = count.ordinaryGot + 1 end
    end
    if pw and pw.kind == "mega" then
      local held = b.new and b.new[pw.slot] and tonumber(b.new[pw.slot].heldItem)
      local it = held and itemKind[held]
      if not (it and it.kind == "megaStone") then note(bad.stone, label .. " holds " .. tostring(held)) end
    end
  end
  T.check(count.elite >= 5 and count.eliteGot == count.elite,
    ("emerald: the Elite Four and the Champion always (%d of %d)"):format(count.eliteGot, count.elite))
  T.check(count.gymGot > count.gym / 2 and count.gymGot < count.gym,
    ("emerald: Gym Leaders most battles (%d of %d)"):format(count.gymGot, count.gym))
  T.check(count.admin >= 6, "emerald: the admins' battles found (" .. count.admin .. ")")
  T.eq(table.concat(bad.adminZ, "; "), "", "emerald: an admin never uses a Z-Move")
  T.check(count.maxieLast, "emerald: Maxie's last battle has one")
  T.eq(count.ordinaryGot, 0, "emerald: ordinary trainers and grunts never")
  T.eq(table.concat(bad.stone, "; "), "", "emerald: a planned Mega Evolution's Pokemon holds its stone")

  -- teams never change for it
  set("boss_power", "off")
  local off = sweep()
  local diffSpecies, diffItems, planned, offPlans = {}, {}, 0, 0
  for i, b in ipairs(off) do
    if b.power then offPlans = offPlans + 1 end
    local o = on[i]
    for s, row in ipairs(b.new or {}) do
      local r2 = o.new and o.new[s]
      if r2 and r2.species ~= row.species and #diffSpecies < 5 then diffSpecies[#diffSpecies + 1] = o.id .. ":" .. s end
      local isPower = o.power and o.power.slot == s and o.power.kind ~= "tera"
      if r2 and not isPower and tonumber(r2.heldItem) ~= tonumber(row.heldItem) and #diffItems < 5 then
        diffItems[#diffItems + 1] = o.id .. ":" .. s
      end
    end
    if o.power then planned = planned + 1 end
  end
  T.eq(offPlans, 0, "emerald: BOSS POWER-UPS OFF: none")
  T.check(planned > 10, "emerald: power-ups were planned (" .. planned .. ")")
  T.eq(table.concat(diffSpecies, "; "), "", "emerald: species the same with BOSS POWER-UPS on or off")
  T.eq(table.concat(diffItems, "; "), "", "emerald: items the same, but the ace's stone or crystal")

  -- GENERATIONS without 6, 7 and 9: none
  set("boss_power", "on")
  set("max_generation", "5")
  local capped = 0
  for _, b in ipairs(sweep()) do if b.power then capped = capped + 1 end end
  T.eq(capped, 0, "emerald: GENERATIONS 1-5: no boss power-ups")
  G.testKeys(nil)
  run.release()
end

-- Red, Blue and Yellow: the Elite Four are elite (always a power-up, as on the other games); the
-- Champion is the rival's last battle, Gym Leaders are not
do
  local A = H.module("src/adapters/trainers_gen1.lua")({ ids = function() return {} end, get = function() return nil end })
  local party = { { species = "DEWGONG", level = 54 } }
  for _, class in ipairs({ "OPP_LORELEI", "OPP_BRUNO", "OPP_AGATHA", "OPP_LANCE" }) do
    local info = A.read(class, 1, party)
    T.check(info and info.elite == true, "red: " .. class .. " is elite")
    T.eq(info and Power.tierOf(info, {}, 54), "finale", "red: " .. class .. " always gets one")
  end
  local brock = A.read("OPP_BROCK", 1, party)
  T.check(brock and not brock.elite, "red: a Gym Leader is not elite")
end

T.finish("modern_spawns trainers (boss power-ups)")
