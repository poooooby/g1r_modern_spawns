-- Standalone: luajit mods/modern_spawns/tests/options_bw_test.lua (from the gen1recomp root; needs
-- Black imported). Black / White's settings in the game, as options_ds_test.lua has HeartGold's:
-- the WOOBLESPAWNS page on the OPTIONS screen, SEED through Black's own name screen, the engine's
-- own MODS page, and the first-run setup.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_GEN5_VERSION or "black"
local data, game = H.gen5Data(VERSION)
if not data then print("[skip] " .. VERSION .. " is not imported") return end

local run = H.loadDS(T, { "mods/modern_spawns" }, data, game, VERSION, 5)
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
local Runtime = require("src.mods.Runtime")
local api = assert(loader.exports.modern_spawns, "exports")
loader.modOptions.modern_spawns = {}
local own = loader.modOptions.modern_spawns
loader.modSave.modern_spawns = { seed = "UNOVA" }
local heard = {}
loader.events:on("mod.options_changed", function(ev) heard[#heard + 1] = ev.key .. "=" .. tostring(ev.value) end)

game.player = require("src.core.game5.Profile").new("boy", "Hilbert")
game.menu = game.menu or {}
game.menu.recomp = require("src.core.game5.Recomp").new(game)
game.mode = "options"
local screen = game.menu.recomp
local root = screen:top()
local function rowOf(page, id)
  for i, row in ipairs(page.view) do if row.id == id then return row, i end end
end

-- ------- the page

local row, at = rowOf(root, "modern_spawns:settings")
T.check(row ~= nil, "the WOOBLESPAWNS row is on the OPTIONS screen")
root.index = at
game:press("a")
local page = screen:top()
T.check(page ~= root and page.title == "WOOBLESPAWNS", "A opens the mod's own page")
local ids = {}
for _, r in ipairs(page.view) do ids[#ids + 1] = r.id end
T.eq(table.concat(ids, " "), "enabled max_generation gen_x starter_choice starter_rival spawn_mode time_of_day legendaries shiny_chain "
  .. "trainer_teams trainer_levels seed reroll_seed language __reset", "every option, BOSS POWER-UPS once MODERN TRAINERS is on")
local function go(id) local _, i = rowOf(page, id) page.index = assert(i, id) return page.view[i] end

go("trainer_teams") game:press("right")
T.check(rowOf(page, "boss_power") ~= nil, "MODERN TRAINERS ON shows BOSS POWER-UPS")
T.eq(go("boss_power").get(), 1, "ON by default")
go("trainer_teams") game:press("left")
T.eq(rowOf(page, "boss_power"), nil, "and OFF hides it")

T.eq(go("spawn_mode").value(), "COMPLETE", "SPAWN MODE reads its default")
local before = game.written or 0
game:press("right")
T.eq(own.spawn_mode, "seeded", "right steps it, wrapping")
T.eq(game.host.modOptions and game.host.modOptions.modern_spawns.spawn_mode, "seeded", "kept in the game's options")
T.eq(heard[#heard], "spawn_mode=seeded", "and announced, so the mod hears it")
T.check((game.written or 0) > before, "and written")
game:press("left")
T.eq(own.spawn_mode, "complete", "left steps back")
go("enabled").set(2)
T.eq(api.isActive(), false, "MODERN SPAWNS OFF is in force at once")
go("enabled").set(1)
T.eq(api.isActive(), true, "and ON again")

-- ------- the seed

local function typeName(chars)
  for _, ch in ipairs(chars) do game.naming.chars[#game.naming.chars + 1] = ch end
  game:press("start")
  if game.mode == "name" then game:press("a") end
  for _ = 1, 60 do if game.mode ~= "name" then break end game:step(1 / 60) end
end
go("seed")
game:press("a")
T.eq(game.mode, "name", "SEED opens the game's name screen")
T.eq(game.naming.prompt, "SEED", "asking for it")
T.eq(game.naming.limit, 10, "ten letters")
typeName({ "K", "A", "N", "T", "O" })
T.eq(api.seed(), "KANTO", "a typed one is the adventure's")
T.eq(game.mode, "options", "back on OPTIONS")
T.eq(game.menu.recomp, screen, "the same page")
T.eq(rawget(game, "acceptName"), nil, "the name screen is the game's again")
T.eq(go("seed").value(), "KANTO", "and shown")
game:press("a")
typeName({})
T.eq(game.mode, "options", "an empty name goes back too")
T.eq(api.seed(), "KANTO", "and keeps the seed")
go("reroll_seed")
game:press("right")
T.check(api.seed() ~= "KANTO", "REROLL SEED draws another")
game:press("b")
T.eq(screen:top(), root, "B goes back to OPTIONS")

-- ------- the engine's own MODS page

local mods = rowOf(root, "mods")
T.check(mods ~= nil, "the engine lists the mod's options too")
if mods then
  mods.activate(root.game)
  local list = screen:top()
  local ours = rowOf(list, "mod:modern_spawns")
  ours.activate(list.game)
  local p2 = screen:top()
  T.check(rowOf(p2, "option:trainer_levels") ~= nil, "with the ones that work")
  local r2 = rowOf(p2, "option:enabled")
  local n = #heard
  r2.step(nil, 1)
  T.eq(api.isActive(), false, "a change there reaches the mod")
  T.eq(#heard - n, 1, "announced once")
  r2.step(nil, 1)
  T.eq(api.isActive(), true, "and back")
end
game.menu.recomp = nil

-- ------- the first-run setup

local Setup = api._setup
T.check(Setup ~= nil, "the setup is there")
local pressed = {}
game.input = { wasPressed = function(_, b) return pressed[b] == true end, isDown = function() return false end,
               step = function() end }
local DSScreens = require("src.mods.DSScreens")
DSScreens.start(game)
local now = 100
Setup.setClock(function() return now end)
Runtime.emit("save.loaded", {})
T.eq(Setup.pending(), false, "an old adventure isn't marked")
Runtime.emit("save.created", {})
T.eq(Setup.pending(), true, "a new one is")
-- (a new game's bedroom, before the gift box: the engine's own test for a quick save)
local isFree, was = Setup.Host.free, { game.adopted, game.background, game.script, game.player.stage }
game.quickSaveAllowed = game.quickSaveAllowed or require("src.core.Game5").quickSaveAllowed
game.adopted, game.background, game.mode, game.player.stage = game.adopted or {}, "field", "field", 0
T.eq(isFree(game), true, "free in the bedroom, before the starters")
for _, what in ipairs({ "script", "motion", "route", "pending", "cruise" }) do
  local had = game[what]
  game[what] = {}
  T.eq(isFree(game), false, "not with a " .. what .. " on")
  game[what] = had
end
game.background = "gender"
T.eq(isFree(game), false, "nor while Juniper asks")
game.background, game.mode = "field", "dialogue"
T.eq(isFree(game), false, "not while the story has the player")
game.mode = "field"
local vp = { width = 1024, height = 768, gameX = 0, gameY = 0, gameWidth = 1024, gameHeight = 768 }
for _ = 1, 4 do now = now + 0.1 Runtime.call("render.hud", function() end, game, vp) end
T.eq(Setup.session, nil, "not at once")
for _ = 1, 6 do now = now + 0.1 Runtime.call("render.hud", function() end, game, vp) end
T.check(Setup.session ~= nil, "it opens by itself there")
T.eq(isFree(game), false, "and its own screen is over the field")
local s = Setup.open()
T.eq(table.concat(s:pages(), " "), "welcome max_generation spawn_mode time_of_day starter_choice starter_rival trainer_teams trainer_levels summary",
  "its pages are the options that work there")
T.eq(DSScreens.isOpen(game), true, "the game is held while it is open")
T.eq(Setup.Host.isTop(), true, "and the setup has the buttons")
local function tap(b)
  now = now + 0.5
  pressed = { [b] = true }
  DSScreens.step(game, 0.016)
  pressed = {}
end
tap("a") tap("a") tap("right")
T.eq(s:value("spawn_mode"), "seeded", "right changes")
for _ = 1, 12 do if s:page() == "summary" then break end tap("a") end
tap("a")
T.eq(own.spawn_mode, "seeded", "DONE writes the change")
now = now + 1
DSScreens.step(game, 0.016)
T.eq(Setup.session, nil, "then it closes")
T.eq(DSScreens.isOpen(game), false, "and the game goes on")
T.eq(Setup.pending(), false, "for good")
game.adopted, game.background, game.script, game.player.stage = was[1], was[2], was[3], was[4]

T.finish("modern_spawns " .. VERSION .. " settings")
