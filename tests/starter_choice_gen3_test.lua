-- Standalone: luajit mods/modern_spawns/tests/starter_choice_gen3_test.lua (from the gen1recomp
-- root; needs Emerald, Ruby and FireRed imported and mods/national_dex_gen3 installed).
-- STARTER CHOICE on the Gen 3 games, through the engine's own Birch's bag
-- (src/ui/game3/rse/starter_choose.lua):
--   * every "which species is ball n" asks the pick: the label, the picture, the gift,
--     IsStarterInParty / the credits after the save has it;
--   * up / down cycle the ball in hand (only while choosing), left / right still move;
--   * Emerald's gift (FieldRse.giveStarter) and Ruby's named one both give the pick;
--   * nothing is touched with STARTER CHOICE off, and a pick of the cart's own is recorded as
--     nothing;
--   * FireRed's lists open on Kanto; its rival's species number follows the pick.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")

local function load(game)
  H.mountGen3(game)
  local data = H.gen3Data(game)
  local run = T.sdk.loadMods({ "mods/national_dex_gen3", "mods/modern_spawns" }, { data = data, generation = 3 })
  T.eq(#run.errors, 0, game .. ": loads clean (" .. tostring(run.errors[1]) .. ")")
  local loader = run.loader
  loader.modSave.modern_spawns = { seed = "HOENN" }
  loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9" }
  local set, game_ = H.manager(loader)
  game_.data = data
  return { run = run, loader = loader, set = set, api = loader.exports.modern_spawns, game = game_ }
end

local Choose = require("src.ui.game3.rse.starter_choose")
-- the bag's words come from the script cache, which a headless run hasn't got: their keys
local RomText = require("src.core.game3.rom_text")
local realPlain = RomText.plain
RomText.plain = function(key, ...)
  local ok, v = pcall(realPlain, key, ...)
  return ok and v or tostring(key)
end
local Party = require("src.core.game3.party")

-- one game frame of the bag, with `keys` newly pressed
local function frame(screen, keys)
  local inp = { new = {}, held = {} }
  for _, k in ipairs(keys or {}) do inp.new[k], inp.held[k] = true, true end
  return Choose.frame(screen, inp)
end

-- the gift: what reaches the engine's own giveMonToPlayer
local given = {}
local function recordGifts()
  local slot = Choose.__modernSpawnsStarter
  local real = slot.give
  slot.give = function(sess, species, level) given[#given + 1] = { species = species, level = level } return 0 end
  return function() slot.give = real end
end

local function run(game, giveNamed)
  local g = load(game)
  -- the bag's layout from the import (the engine reads it through love.filesystem)
  local manifest = dofile(game .. "/data/generated/gba/starter_choose/manifest.lua")
  Choose.manifest = function() return manifest end
  local S = g.api._starter
  T.check(S ~= nil, game .. ": STARTER CHOICE loaded")
  local slot = Choose.__modernSpawnsStarter
  T.check(slot ~= nil and slot.speciesFor ~= nil, game .. ": the bag's seams are in")
  local torchic = slot.species(nil, 1)
  T.eq(Choose.species(nil, 1), torchic, game .. ": no bag open, no pick: the cart's own Torchic")

  local restore = recordGifts()
  given = {}
  local done
  local screen = Choose.open({ onDone = function(sel)
    done = sel
    if giveNamed then
      -- Ruby / Sapphire (natives_rs.lua): the species by name, not by the bag
      Party.giveMonToPlayer({}, torchic, 5)
    else
      Party.giveMonToPlayer({}, Choose.species(nil, sel), 5)
    end
  end })
  frame(screen) -- choose -> input
  T.eq(screen.state, "input", game .. ": the bag waits for a ball")
  T.eq(screen.selection, 1, game .. ": on Torchic's ball")
  frame(screen)
  T.check(S.active ~= nil and S.active.ball == "fire", game .. ": the Fire ball's list is up")
  T.eq(S.active:entry().name, "TORCHIC", game .. ": opening on Hoenn")
  frame(screen, { "down" })
  T.eq(S.active:entry().name, "CHIMCHAR", game .. ": down -> Chimchar")
  T.eq(screen.label and screen.label.name, "CHIMCHAR", game .. ": the label follows")
  local cat = screen.label and screen.label.category or ""
  T.check(cat:upper():find("CHIMP", 1, true) ~= nil, game .. ": its category is WoobleDex's (" .. cat .. ")")
  frame(screen, { "up" })
  frame(screen, { "up" })
  T.eq(S.active:entry().name, "CYNDAQUIL", game .. ": up twice -> Cyndaquil")
  frame(screen, { "left" })
  T.eq(screen.selection, 0, game .. ": left still moves to Treecko's ball")
  frame(screen)
  T.eq(S.active.ball, "grass", game .. ": the Grass ball's list")
  T.eq(S.active:entry().name, "TREECKO", game .. ": opening on Hoenn")
  frame(screen, { "right" })
  frame(screen)
  T.eq(S.active.ball, "fire", game .. ": back on the Fire ball")
  T.eq(S.active:entry().name, "CYNDAQUIL", game .. ": it kept Cyndaquil")
  local pick = S.active:entry()
  frame(screen, { "a" })
  T.eq(screen.mon and screen.mon.species, pick.species, game .. ": the picture is Cyndaquil")
  for _ = 1, 300 do
    if screen.state == "confirm" then break end
    frame(screen)
  end
  T.eq(screen.state, "confirm", game .. ": YES / NO")
  local entryBefore = S.active and S.active:entry()
  frame(screen, { "down" })
  T.eq(S.active and S.active:entry(), entryBefore, game .. ": down at YES / NO moves the cursor, not the list")
  frame(screen, { "up" })
  frame(screen, { "a" })
  T.check(screen.done, game .. ": YES")
  screen.onDone(screen.result)
  T.eq(done, 1, game .. ": the Fire ball")
  T.eq(#given, 1, game .. ": one gift")
  T.eq(given[1] and given[1].species, pick.species, game .. ": the gift is Cyndaquil")
  T.eq(given[1] and given[1].level, 5, game .. ": at level 5")
  T.eq(g.api.starter() and g.api.starter().species, "CYNDAQUIL", game .. ": the pick is saved")
  T.eq(Choose.species(nil, 1), pick.species, game .. ": later (IsStarterInParty, the credits): Cyndaquil")
  T.eq(Choose.species(nil, 0), slot.species(nil, 0), game .. ": the other balls are the cart's own")
  T.eq(S.active, nil, game .. ": the pickers are closed")

  -- after the pick: Littleroot's type lesson ("For example, your TORCHIC is a FIRE type.")
  local Runtime = require("src.mods.Runtime")
  local rows = {}
  local function vanilla(_, op, row)
    local own = {} -- (what the engine runs: the row is put back after)
    for k, v in pairs(row) do own[k] = v end
    rows[#rows + 1] = { op = op, row = own }
    return false
  end
  local vm = { text = {}, getText = function(self, key)
    if key == "lesson" then
      return { { t = "text", s = "For example, your TORCHIC" }, { t = "nl" }, { t = "text", s = "is a FIRE type." } }
    end
    if key == "translated" then
      return { { t = "text", s = "Par exemple, ton TORCHIC est un" }, { t = "nl" }, { t = "text", s = "POKéMON du type FEU." } }
    end
    return { { t = "text", s = "TORCHIC is a POKéMON." } }
  end }
  Runtime.call("script.command", vanilla, { vm = vm }, "loadword", { op = "loadword", 0, "lesson", value = "lesson" })
  local key = rows[1] and rows[1].row.value
  local text = key and vm.text[key]
  T.eq(text and text[1].s, "For example, your CYNDAQUIL", game .. ": the lesson names Cyndaquil")
  T.eq(text and text[3].s, "is a FIRE type.", game .. ": the type stays the ball's")
  rows = {}
  Runtime.call("script.command", vanilla, { vm = vm }, "loadword", { op = "loadword", 0, "other", value = "other" })
  T.eq(rows[1] and rows[1].row.value, "other", game .. ": other texts are left alone")
  -- (a translation mod: the lesson known by its script, which asks IsStarterInParty before it)
  local function say(what)
    rows = {}
    Runtime.call("script.command", vanilla, { vm = vm }, "loadword", { op = "loadword", 0, what, value = what })
    local t = rows[1] and vm.text[rows[1].row.value]
    return t and t[1].s or rows[1] and rows[1].row.value
  end
  T.eq(say("translated"), "translated", game .. ": a translated line outside the lesson is left alone")
  Runtime.call("script.command", vanilla, { vm = vm }, "specialvar",
    { op = "specialvar", 0x800D, S.specialId("IsStarterInParty") })
  T.eq(say("translated"), "Par exemple, ton CYNDAQUIL est un", game .. ": the translated lesson names Cyndaquil")
  Runtime.call("script.command", vanilla, { vm = vm }, "end", { op = "end" })
  T.eq(say("translated"), "translated", game .. ": and only that script's line")
  if giveNamed then
    -- Ruby / Sapphire check the three Hoenn starters by name: with Cyndaquil in the party, yes
    local Rse = require("src.core.game3.rse.init")
    local realSession = Rse.session
    Rse.session = function() return { party = { { species = pick.species } } } end
    local id = S.specialId("IsStarterInParty")
    T.check(id ~= nil, game .. ": IsStarterInParty's number")
    rows = {}
    vm.ctx = { specialVars = {} }
    Runtime.call("script.command", vanilla, { vm = vm }, "specialvar", { op = "specialvar", 0x800D, id })
    T.check(vm.ctx.specialVars[0x800D] == 1, game .. ": IsStarterInParty: yes, Cyndaquil")
    Rse.session = function() return { party = { { species = torchic } } } end
    rows = {}
    Runtime.call("script.command", vanilla, { vm = vm }, "specialvar", { op = "specialvar", 0x800D, id })
    T.eq(#rows, 1, game .. ": without it the game's own answer stands")
    Rse.session = realSession
  end

  -- the cart's own: nothing recorded
  given = {}
  screen = Choose.open({ onDone = function(sel) Party.giveMonToPlayer({}, Choose.species(nil, sel), 5) end })
  frame(screen)
  frame(screen)
  for _ = 1, 3 do frame(screen, { "down" }) end
  for _ = 1, 6 do frame(screen, { "down" }) end -- nine regions: back on Hoenn
  T.eq(S.active:entry().name, "TORCHIC", game .. ": nine steps round the list")
  frame(screen, { "a" })
  for _ = 1, 300 do
    if screen.state == "confirm" then break end
    frame(screen)
  end
  frame(screen, { "a" })
  screen.onDone(screen.result)
  T.eq(given[1] and given[1].species, torchic, game .. ": Torchic itself")
  T.eq(g.api.starter(), nil, game .. ": the cart's own starter: no pick recorded")
  T.eq(Runtime.wantsHook("script.command"), false, game .. ": no pick: the script isn't hooked")

  -- OFF: the bag is the game's own
  g.set("starter_choice", "off")
  given = {}
  screen = Choose.open({ onDone = function(sel) Party.giveMonToPlayer({}, Choose.species(nil, sel), 5) end })
  frame(screen)
  frame(screen)
  T.eq(S.active, nil, game .. ": OFF: no list")
  frame(screen, { "down" })
  T.eq(screen.label and screen.label.name, "TORCHIC", game .. ": OFF: down does nothing")
  Choose.reset()
  g.set("starter_choice", "on")
  restore()
  g.run.release()
end

run("emerald", false)
run("ruby", true)

-- ------- FireRed: the lists and the rival's species number

local g = load("firered")
local S = g.api._starter
local l, s = S.list("water")
T.eq(l and l[s].name, "SQUIRTLE", "FireRed: the Water ball opens on Squirtle")
T.eq(l and #l, 9, "FireRed GEN 1-9: nine regions")
T.eq(type(l[1].species), "number", "FireRed's handle for a species is its number")
local froakie
for _, e in ipairs(l) do if e.name == "FROAKIE" then froakie = e end end
local rival = S.rivalSpecies(froakie)
T.eq(rival and S.nameOf(rival), "CHESPIN", "Froakie: the rival takes Chespin (his beats yours)")
-- Oak in the Champion's room: "...since you first left with <starter>"
local Runtime = require("src.mods.Runtime")
g.loader.modSave.modern_spawns.starter = { dex = froakie.dex, gen = froakie.gen, ball = "water" }
local rows = {}
local function vanilla(_, op, row)
    local own = {} -- (what the engine runs: the row is put back after)
    for k, v in pairs(row) do own[k] = v end
    rows[#rows + 1] = { op = op, row = own }
    return false
  end
local gss = S.specialId("GetStarterSpecies")
T.check(gss ~= nil, "FireRed: GetStarterSpecies' number")
local oak = { ctx = { specialVars = {} } }
Runtime.call("script.command", vanilla, { vm = oak }, "specialvar", { op = "specialvar", 0x800D, gss })
T.check(oak.ctx.specialVars[0x800D] == froakie.species, "FireRed: Oak's line names Froakie")
g.loader.modSave.modern_spawns.starter = nil
rows = {}
Runtime.call("script.command", vanilla, { vm = {} }, "specialvar", { op = "specialvar", 0x800D, gss })
T.eq(#rows, 1, "FireRed: no pick: the game's own starter")
T.eq(rows[1].row[2], gss, "asked with the script's own row")
-- RIVAL STARTER with the game's own starter (STARTER CHOICE off): after the gift, the rival's
-- species variable (his "received the CHARMANDER") is Sinnoh's
g.set("starter_choice", "off")
g.set("starter_rival", "4")
local vm = { store = { vars = { [0x4001] = 0, [0x4002] = 1, [0x4003] = 4 } }, ctx = {} }
rows = {}
Runtime.call("script.command", vanilla, { vm = vm }, "showmonpic", { op = "showmonpic", 0x4002, 10, 3 })
Runtime.call("script.command", vanilla, { vm = vm }, "givemon", { op = "givemon", 0x4002, 5, 0, 0 })
local chimchar = S.speciesOfDex(390)
T.eq(vm.store.vars[0x4003], S.engineSpecies(chimchar), "FireRed, RIVAL STARTER SINNOH: the rival takes Chimchar")
vm.store.vars[0x4003] = 4
g.set("starter_rival", "same")
rows = {}
Runtime.call("script.command", vanilla, { vm = vm }, "showmonpic", { op = "showmonpic", 0x4002, 10, 3 })
Runtime.call("script.command", vanilla, { vm = vm }, "givemon", { op = "givemon", 0x4002, 5, 0, 0 })
T.eq(vm.store.vars[0x4003], 4, "SAME REGION with the game's own starter: his own Charmander")
g.set("starter_choice", "on")
g.set("trainer_teams", "on")
rival = S.rivalSpecies(froakie)
T.eq(rival and S.nameOf(rival), "FENNEKIN", "MODERN TRAINERS: Fennekin (yours beats his)")
g.set("max_generation", "custom")
for gen = 1, 9 do g.set("gen_" .. gen, gen == 3) end
l = S.list("grass")
T.eq(l and #l, 2, "CUSTOM Gen 3 alone: Kanto and Hoenn")
T.eq(l and l[2].name, "TREECKO", "with Treecko, the cart's own picture")
g.run.release()

T.finish("modern_spawns starter choice (Gen 3)")
