-- Standalone: luajit mods/modern_spawns/tests/starter_choice_test.lua (from the gen1recomp root;
-- needs Red imported and the national_dex repo beside gen1recomp, at ../national_dex).
-- STARTER CHOICE:
--   * the lists: a ball keeps its type, opens on the cart's own region, lists only what
--     GENERATIONS (CUSTOM too) allows and the game has, nothing with one entry, OFF, or Yellow;
--   * the rival's line: the game's own rule (his beats yours) or MODERN TRAINERS' fair one,
--     from the pick's own region;
--   * Red's Oak's Lab rows (push_screen / ask / received / give / the rival's line), driven
--     through the real script.command hook;
--   * the rival's battles: his starter becomes the counter line, at the same stage, with
--     MODERN TRAINERS off and on; nothing changes without a pick from another region.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local Runtime = require("src.mods.Runtime")
local Data = require("src.core.Data")
Data:load()
local Starters = H.module("src/starters.lua")

-- ======================================================== the pure part

local function dexes(list)
  local out = {}
  for i, e in ipairs(list) do out[i] = e.dex end
  return table.concat(out, ",")
end
local function anyDex(dex) return "ID" .. dex end
local all = {}
for g = 1, 10 do all[g] = true end

local list, start = Starters.candidates("grass", all, 1, anyDex)
T.eq(dexes(list), "1,152,252,387,495,650,722,810,906,1026", "Grass: every region's Grass starter, in order")
T.eq(start, 1, "Red opens on Kanto")
list, start = Starters.candidates("fire", all, 3, anyDex)
T.eq(list[start].dex, 255, "Emerald's Fire ball opens on Torchic")
list = Starters.candidates("water", { [3] = true }, 1, anyDex)
T.eq(dexes(list), "7,258", "CUSTOM Gen 3 on FireRed: Kanto (the cart's own) and Hoenn")
list = Starters.candidates("water", { [3] = true }, 3, anyDex)
T.eq(dexes(list), "258", "Gen 3 only on Emerald: Mudkip alone")
list = Starters.candidates("grass", all, 2, function(dex) return dex <= 251 and anyDex(dex) or nil end)
T.eq(dexes(list), "1,152", "only species the game has (Crystal without later species)")

T.eq(Starters.counterOf(387, "beats"), 390, "his beats yours: Turtwig -> Chimchar")
T.eq(Starters.counterOf(387, "fair"), 393, "yours beats his: Turtwig -> Piplup")
T.eq(Starters.counterOf(909, "beats"), 912, "Fuecoco -> Quaxly")
T.eq(Starters.counterOf(4, "fair"), 1, "Charmander -> Bulbasaur")
T.eq(Starters.counterOf(25, "fair"), nil, "not a starter: nil")

-- ======================================================== Red, in the mod

local run = T.sdk.loadMods({ "../national_dex", "mods/modern_spawns" },
                           { data = Data, modOptions = { national_dex = { national_dex = "on" } } })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.modSave.modern_spawns = { seed = "KANTO" }
loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9" }
local set = H.manager(loader)
local api = loader.exports.modern_spawns
local S = api._starter
T.check(S ~= nil, "STARTER CHOICE loaded")
T.eq(api.starterChoice().enabled, true, "STARTER CHOICE is on by default")

local function names(l)
  local out = {}
  for i, e in ipairs(l or {}) do out[i] = e.name end
  return table.concat(out, " ")
end
local l, s = S.list("grass")
T.eq(names(l), "BULBASAUR CHIKORITA TREECKO TURTWIG SNIVY CHESPIN ROWLET GROOKEY SPRIGATITO",
  "GEN 1-9: the nine regions' Grass starters")
T.eq(l[s].name, "BULBASAUR", "opens on Bulbasaur")
T.eq(type(l[1].species), "string", "Red's handle for a species is its id")

set("max_generation", "3")
T.eq(names(S.list("fire")), "CHARMANDER CYNDAQUIL TORCHIC", "GEN 1-3")
set("max_generation", "custom")
for g = 1, 9 do set("gen_" .. g, g == 6) end
T.eq(names(S.list("water")), "SQUIRTLE FROAKIE", "CUSTOM Gen 6 alone: the cart's own and Kalos")
set("gen_6", false)
set("gen_1", true)
T.eq(S.list("water"), nil, "CUSTOM Gen 1 alone: one entry, no picker")
for g = 1, 9 do set("gen_" .. g, true) end
set("max_generation", "9")
set("starter_choice", "off")
T.eq(S.list("grass"), nil, "OFF: no picker")
T.eq(api.starterChoice().enabled, false, "OFF reported")
set("starter_choice", "on")
local GV = require("src.core.GameVersion")
local realGet = GV.get
GV.get = function() return "yellow" end
T.eq(S.list("grass"), nil, "Yellow stays as it is (Pikachu)")
GV.get = realGet

-- ------- Oak's Lab, through the hook

local calls = {}
local seenHooks
local function vanilla(ctx, name, args)
  calls[#calls + 1] = { name = name, args = args }
  if name == "push_screen" then
    -- the player, on the page: down three times (Bulbasaur -> Chikorita -> Treecko -> Turtwig)
    seenHooks = Runtime.wantsHook("input.pointer") and Runtime.wantsHook("render.hud")
    for _ = 1, 3 do S.active:step(1) end
  end
  return nil
end
local ctx = { game = { data = Data }, save = { flags = {} }, overworld = { map = { id = "OAKS_LAB" } } }
local function row(name, args)
  calls = {}
  Runtime.call("script.command", vanilla, ctx, name, args)
  return calls[#calls]
end

T.eq(Runtime.wantsHook("input.pointer"), false, "no pointer hook before the starter screen")
local r = row("push_screen", { "DexEntryMenu", { species = "BULBASAUR", forceOwned = true } })
T.eq(r.args[2].species, "BULBASAUR", "the page opens on the ball's own Pokemon")
T.eq(S.active, nil, "the picker closes with the page")
T.eq(seenHooks, true, "the card and the arrows are hooked while the page is open")
T.eq(Runtime.wantsHook("input.pointer"), false, "and unhooked once it closes")
r = row("ask", { "_OaksLabYouWantBulbasaurText" })
T.check(type(r.args[1]) == "string" and r.args[1]:find("TURTWIG") ~= nil and not r.args[1]:find("BULBASAUR"),
  "Oak asks about Turtwig (" .. tostring(r.args[1]) .. ")")
r = row("show_text", { "_OaksLabReceivedMonText", { RAM = "BULBASAUR" } })
T.eq(r.args[2].RAM, "TURTWIG", "RED received a TURTWIG!")
r = row("give_pokemon", { "BULBASAUR", 5 })
T.eq(r.args[1], "TURTWIG", "the gift is Turtwig, at the game's level")
T.eq(r.args[2], 5, "level 5")
T.eq(api.starter().species, "TURTWIG", "the pick is saved")
T.eq(api.starter().generation, 4, "from Sinnoh")
ctx.save.flags.EVENT_GOT_STARTER = true
r = row("show_text", { "_OaksLabRivalReceivedMonText", { RAM = "CHARMANDER" } })
T.eq(r.args[2].RAM, "CHIMCHAR", "BLUE received a CHIMCHAR! (his beats yours, from Sinnoh)")
set("starter_rival", "original")
r = row("show_text", { "_OaksLabRivalReceivedMonText", { RAM = "CHARMANDER" } })
T.eq(r.args[2].RAM, "CHARMANDER", "RIVAL STARTER ORIGINAL: his own Charmander")
set("starter_rival", "7")
r = row("show_text", { "_OaksLabRivalReceivedMonText", { RAM = "CHARMANDER" } })
T.eq(r.args[2].RAM, "LITTEN", "RIVAL STARTER ALOLA: Litten")
set("starter_rival", "same")

-- ------- the rival's battles

local function rivalParty(class, index)
  local p = Data.trainers[class] and Data.trainers[class].parties[index]
  if not p then return nil, nil end
  local out = Runtime.call("trainer.party", function(_, _, rows) return rows end, class, index, p)
  return out, p
end
local function has(rows, id)
  for _, m in ipairs(rows or {}) do
    if m.species == id then return true end
  end
  return false
end

-- OPP_RIVAL1 party 3 / OPP_RIVAL3 party 3: the rival's Charmander teams (the player took
-- Bulbasaur's ball)
local out = rivalParty("OPP_RIVAL1", 3)
T.check(has(out, "CHIMCHAR") and not has(out, "CHARMANDER"),
  "MODERN TRAINERS off: the rival's first battle has Chimchar for Charmander")
local later = rivalParty("OPP_RIVAL3", 3)
T.check(later ~= nil and (has(later, "INFERNAPE") or has(later, "MONFERNO")),
  "and his last battle the same line at the same stage")
T.check(not (has(later, "CHARIZARD") or has(later, "CHARMELEON")), "no Charmander line left")

set("trainer_teams", "on")
out = rivalParty("OPP_RIVAL1", 3)
local got = {}
for _, m in ipairs(out or {}) do got[#got + 1] = tostring(m.species) end
T.check(has(out, "PIPLUP"), "MODERN TRAINERS on: yours beats his, Piplup from Sinnoh (" .. table.concat(got, " ") .. ")")

-- a pick from the cart's own region clears the record: the game's own rival
set("trainer_teams", "off")
S.record({ dex = 1, gen = 1, ball = "grass" })
T.eq(api.starter(), nil, "Kanto's own starter: nothing recorded")
local own, data = rivalParty("OPP_RIVAL1", 3)
T.check(own == data or (has(own, "CHARMANDER") and not has(own, "CHIMCHAR")),
  "no pick from another region: the rival's own team")
T.eq(Runtime.wantsHook("trainer.party"), false, "and no trainer.party wrapper at all")

-- ------- RIVAL STARTER without a pick from another region (the player kept Bulbasaur)

set("starter_rival", "original")
T.eq(Runtime.wantsHook("trainer.party"), false, "ORIGINAL: nothing to change, no wrapper")
set("starter_rival", "6")
T.eq(Runtime.wantsHook("trainer.party"), true, "KALOS: the wrapper is on")
out = rivalParty("OPP_RIVAL1", 3)
T.check(has(out, "FENNEKIN") and not has(out, "CHARMANDER"), "KALOS: Fennekin for Charmander, no pick needed")
later = rivalParty("OPP_RIVAL3", 3)
T.check(later ~= nil and (has(later, "DELPHOX") or has(later, "BRAIXEN")) and not has(later, "CHARIZARD"),
  "and Delphox's line in his last battle")
r = row("show_text", { "_OaksLabRivalReceivedMonText", { RAM = "CHARMANDER" } })
T.eq(r.args[2].RAM, "FENNEKIN", "BLUE received a FENNEKIN!")
set("max_generation", "3")
out = rivalParty("OPP_RIVAL1", 3)
T.check(has(out, "FENNEKIN"), "a named region even outside GENERATIONS")
set("trainer_teams", "on")
out = rivalParty("OPP_RIVAL1", 3)
got = {}
for _, m in ipairs(out or {}) do got[#got + 1] = tostring(m.species) end
T.check(has(out, "FROAKIE"), "MODERN TRAINERS + GEN 1-3 + KALOS: Froakie, yours beats his (" .. table.concat(got, " ") .. ")")
T.eq(S.rivalSpecies(nil, "grass"), "FROAKIE", "and the lab's text says so")
set("trainer_teams", "off")
set("max_generation", "9")

set("starter_rival", "random")
local first = S.rivalRegion()
T.check(type(first) == "number" and first >= 1 and first <= 9, "RANDOM: a region (" .. tostring(first) .. ")")
T.eq(S.rivalRegion(), first, "the same one every time for a save")
local seen = { [first] = true }
for _, seed in ipairs({ "ALPHA", "BRAVO", "CHARLIE", "DELTA", "ECHO", "FOXTROT", "GOLF", "HOTEL" }) do
  loader.modSave.modern_spawns.seed = seed
  seen[S.rivalRegion() or 0] = true
end
local kinds = 0
for _ in pairs(seen) do kinds = kinds + 1 end
T.check(kinds >= 3, "and another for another seed (" .. kinds .. " regions over 9 seeds)")
loader.modSave.modern_spawns.seed = "KANTO"
set("max_generation", "custom")
for g = 1, 9 do set("gen_" .. g, g == 5) end
for _, seed in ipairs({ "ALPHA", "BRAVO", "CHARLIE", "DELTA" }) do
  loader.modSave.modern_spawns.seed = seed
  local reg = S.rivalRegion()
  T.check(reg == 1 or reg == 5, "RANDOM keeps to the game's own and GENERATIONS' regions (" .. tostring(reg) .. ")")
end
for g = 1, 9 do set("gen_" .. g, true) end
set("max_generation", "9")
loader.modSave.modern_spawns.seed = "KANTO"
set("starter_rival", "10")
T.eq(S.rivalRegion(), nil, "GENERATION X without its species: back to SAME REGION (none)")
set("starter_rival", "same")
T.eq(Runtime.wantsHook("trainer.party"), false, "SAME REGION without a pick: no wrapper")

run.release()
-- centring by WoobleSpritePack's restBox: from the first frame, whatever frame is playing
do
  local V, C = S.View, S.Compat
  T.check(V and C and C.restBox({}) == nil, "no sprite pack: no resting box")
  local real, asked = C.restBox, 0
  local function pic() return { getDimensions = function() return 56, 56 end } end
  local hop, still, other = pic(), pic(), pic()
  C.restBox = function(img)
    asked = asked + 1
    if img == hop or img == still then return 10, 30, 40, 56 end
  end
  T.eq(V.offsetOf(hop, "RESTBOX_MON"), -15, "the pack's box centres it at once")
  T.eq(V.offsetOf(still, "RESTBOX_MON"), -15, "the next frame stays put")
  T.eq(asked, 1, "asked once a species")
  T.eq(V.offsetOf(other, "OTHER_MON"), 0, "not the pack's picture: left to the sampling")
  C.restBox = real
end

T.finish("modern_spawns starter choice (Red)")
