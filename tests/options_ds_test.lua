-- Standalone: luajit mods/modern_spawns/tests/options_ds_test.lua (from the gen1recomp root; needs
-- HeartGold imported). HeartGold / SoulSilver's settings in the game:
--   * the WOOBLESPAWNS row on the game's own OPTIONS screen opens a page of this mod's options, in
--     the engine's own page stack (src/core/ds/Recomp.lua);
--   * a change is written and announced as the Mod Manager's; CUSTOM shows its nine; SEED goes
--     through the game's naming screen, an empty name keeps it; B goes back to OPTIONS;
--   * the first-run setup: a new adventure only, once the player is free, with the pages that work
--     there, the game held while it is open, DONE written the same way.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_GEN4_VERSION or "heartgold"
local data, game = H.gen4Data(VERSION)
if not data then print("[skip] " .. VERSION .. " is not imported") return end

local run = T.sdk.loadMods({ "mods/modern_spawns" }, { data = data, generation = 4, version = VERSION })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.game, game.mods, game.data = game, loader, data
local Runtime = require("src.mods.Runtime")
local api = assert(loader.exports.modern_spawns, "exports")
loader.modOptions.modern_spawns = {}
local own = loader.modOptions.modern_spawns
loader.modSave.modern_spawns = { seed = "JOHTO" }
local heard = {}
loader.events:on("mod.options_changed", function(ev) heard[#heard + 1] = ev.key .. "=" .. tostring(ev.value) end)

-- the parts of the running game the OPTIONS screen uses
game.dialogue = { message = function(_, bank, id) return bank .. ":" .. id end }
game.font = { width = function(_, s) return #s * 6 end }
game.audio, game.effect, game.applyOptions = {}, function() end, function() end
game.player.settings = { 1, 0, 0, 0, 0, 0 }
function game:naming(kind, _, after)
  self.namingScreen = { kind = kind, name = {}, accept = function(s)
    self.namingScreen = nil
    after(#s.name > 0 and table.concat(s.name) or "SILVER")
  end }
end

local screen = require("src.core.game4.Recomp").new(game)
game.menu = { recomp = screen }
local root = screen:top()
local function rowOf(page, id)
  for i, row in ipairs(page.view) do if row.id == id then return row, i end end
end
local function press(key) screen:action(key) end

-- ------- the row and the page

local row, at = rowOf(root, "modern_spawns:settings")
T.check(row ~= nil, "the WOOBLESPAWNS row is on the OPTIONS screen")
T.eq(row.label, "WOOBLESPAWNS", "labelled WOOBLESPAWNS")
root.index = at
press("z")
local page = screen:top()
T.check(page ~= root and page.title == "WOOBLESPAWNS", "A opens the mod's own page")
local ids = {}
for _, r in ipairs(page.view) do ids[#ids + 1] = r.id end
T.eq(table.concat(ids, " "), "enabled max_generation gen_x starter_choice starter_rival spawn_mode time_of_day legendaries shiny_chain "
  .. "trainer_teams trainer_levels seed reroll_seed language __reset", "every option, BOSS POWER-UPS once MODERN TRAINERS is on")

local function go(id) local _, i = rowOf(page, id) page.index = assert(i, id) return page.view[i] end

-- ------- changing

go("trainer_teams") press("right")
T.check(rowOf(page, "boss_power") ~= nil, "MODERN TRAINERS ON shows BOSS POWER-UPS")
T.eq(go("boss_power").get(), 1, "ON by default")
go("trainer_teams") press("left")
T.eq(rowOf(page, "boss_power"), nil, "and OFF hides it")

T.eq(go("spawn_mode").value(), "COMPLETE", "SPAWN MODE reads its default")
local before = game.written or 0
press("right")
T.eq(own.spawn_mode, "seeded", "right steps it, wrapping")
T.eq(game.options.modOptions.modern_spawns.spawn_mode, "seeded", "kept in the game's options")
T.eq(heard[#heard], "spawn_mode=seeded", "and announced, so the mod hears it")
T.eq((game.written or 0) - before, 1, "the file is written once")
press("left")
T.eq(own.spawn_mode, "complete", "left steps back")

T.eq(go("enabled").choices[2], "OFF", "two short choices stand side by side")
go("enabled").set(2)
T.eq(own.enabled, "off", "a tap on one picks it")
T.eq(api.isActive(), false, "MODERN SPAWNS OFF is in force at once")
go("enabled").set(1)
T.eq(api.isActive(), true, "and ON again")
T.eq(go("gen_x").get(), 2, "a toggle's OFF is lit")
T.eq(go("time_of_day").label, "TIME OF DAY", "a long name is shortened to the game's column")
T.eq(go("trainer_teams").choices, nil, "ON + ITEMS is too wide for that: arrows")

go("max_generation")
local n = #page.view
press("right")
T.eq(own.max_generation, "custom", "GEN 1-9 steps on to CUSTOM")
T.eq(#page.view, n + 9, "whose nine rows appear")
T.eq(page.view[page.index].id, "max_generation", "with the cursor where it was")
go("gen_4")
press("left")
T.eq(own.gen_4, false, "GEN 4 off")
T.eq(table.concat(api.generations(), ","), "1,2,3", "and out of the wild")
go("max_generation")
press("left")
T.eq(#page.view, n, "GEN 1-9 again: the nine are gone")

-- ------- the seed

go("seed")
press("z")
local naming = game.namingScreen
T.check(naming and naming.prompt == "SEED" and naming.max == 10, "SEED opens the game's naming screen")
naming:accept()
T.eq(api.seed(), "JOHTO", "an empty name keeps the seed")
press("z")
game.namingScreen.name = { "K", "A", "N", "T", "O" }
game.namingScreen:accept()
T.eq(api.seed(), "KANTO", "a typed one is the adventure's")
T.eq(go("seed").value(), "KANTO", "and shown")
go("reroll_seed")
press("right")
T.check(api.seed() ~= "KANTO", "REROLL SEED draws another")
T.eq(go("reroll_seed").value(), "-", "and rests again")
T.eq(go("seed").value(), api.seed(), "the row above shows the one drawn")

-- ------- reset, back

local seed = api.seed()
go("time_of_day")
press("right")
before = game.written
go("__reset")
press("z")
T.eq(own.time_of_day, "off", "RESET DEFAULTS")
T.check(page.footer ~= nil, "says so")
T.eq(api.seed(), seed, "the seed stays")
T.check(game.written - before <= 4, "in a write or two (" .. game.written - before .. ")")
press("x")
T.eq(screen:top(), root, "B goes back to OPTIONS")
game.menu = nil

-- ------- the first-run setup

local Setup = api._setup
T.check(Setup ~= nil, "the setup is there")
local pressed = {}
game.input = { wasPressed = function(_, b) return pressed[b] == true end, isDown = function() return false end,
               step = function() end }
require("src.mods.DSScreens").start(game)
local now, free = 100, false
Setup.setClock(function() return now end)
function game:roaming() return free end
game.adopted = true
local DSScreens = require("src.mods.DSScreens")
local vp = { width = 1024, height = 768, gameX = 0, gameY = 0, gameWidth = 1024, gameHeight = 768 }
local function frame() now = now + 0.1 Runtime.call("render.hud", function() end, game, vp) end
local isBusy = Setup.Host.free
T.eq(type(isBusy), "function", "the host asks whether the player is free")

loader.events:emit("save.loaded", {})
T.eq(Setup.pending(), false, "an old adventure isn't marked")
loader.events:emit("save.created", {})
T.eq(Setup.pending(), true, "a new one is")
for _ = 1, 12 do frame() end
T.eq(Setup.session, nil, "not while the story has the player")
-- (the engine's own idea of busy needs the whole game: the host's other half is checked here)
free = true
T.eq(Setup.Host.free({ player = game.player }), false, "nor before an adventure runs")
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
tap("a")
T.eq(s:page(), "max_generation", "A goes on")
tap("a") tap("right")
T.eq(s:value("spawn_mode"), "seeded", "right changes")
while s:page() ~= "summary" do tap("a") end
local heardBefore = #heard
tap("a")
T.eq(own.spawn_mode, "seeded", "DONE writes the change")
T.eq(#heard - heardBefore, 1, "and announces only that")
now = now + 1
DSScreens.step(game, 0.016)
T.eq(Setup.session, nil, "then it closes")
T.eq(DSScreens.isOpen(game), false, "and the game goes on")
T.eq(Setup.pending(), false, "for good")
T.eq(Runtime.wantsHook("render.hud"), false, "with no hook left behind")

T.finish("modern_spawns " .. VERSION .. " settings")
