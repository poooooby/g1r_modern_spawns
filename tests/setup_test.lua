-- Standalone: luajit mods/modern_spawns/tests/setup_test.lua (from the gen1recomp root; needs Red
-- imported).
-- The first-run setup (src/setup/):
--   * only a NEW save is marked; while it is, the HUD hook waits for the player to be free in the
--     field, then opens the setup on the game's own screen stack (an existing save never sees it);
--   * the pages: welcome, the options (BOSS POWER-UPS only with MODERN TRAINERS, nothing about the
--     starter on Yellow), summary; left/right change, A next, B back, the summary's rows edit;
--   * DONE writes only what changed, through the Mod Manager's own setOption (so the rest of the
--     mod hears it), clears the mark, closes and lets go of every hook;
--   * every choice has its line, in every language.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local Runtime = require("src.mods.Runtime")
local Data = require("src.core.Data")
Data:load()

local run = T.sdk.loadMods({ "mods/modern_spawns" }, { data = Data })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
loader.modSave.modern_spawns = { seed = "KANTO" }
loader.modOptions.modern_spawns = { enabled = "on" }
local _, game = H.manager(loader)
local api = loader.exports.modern_spawns
local Setup = api._setup
T.check(Setup ~= nil, "the setup loaded")

-- the game's screen stack and field, as Red has them
local stack = { states = {} }
function stack:push(s) self.states[#self.states + 1] = s end
function stack:pop() return table.remove(self.states) end
function stack:top() return self.states[#self.states] end
local ow = { player = {}, scriptMoves = {} }
stack:push(ow)
game.stack, game.overworld, game.data = stack, ow, Data
local pressed = {}
game.input = { wasPressed = function(_, b) return pressed[b] == true end,
               isDown = function() return false end }

local now = 100
Setup.setClock(function() return now end)
local vp = { gameX = 0, gameY = 0, gameWidth = 160, gameHeight = 144 }
local function frame(dt)
  now = now + (dt or 0.1)
  Runtime.call("render.hud", function() end, game, vp)
end
local function press(b)
  pressed = { [b] = true }
  now = now + 0.4
  for i = #stack.states, 1, -1 do
    if stack.states[i] ~= ow and stack.states[i].update then stack.states[i]:update(0.016) break end
  end
  pressed = {}
end

-- ------- an existing save: nothing

loader.events:emit("save.loaded", {})
T.eq(Setup.pending(), false, "an existing save isn't marked")
T.eq(Runtime.wantsHook("render.hud"), false, "and nothing watches the screen")

-- ------- a new save: the mark, then free in the field

loader.events:emit("save.created", {})
T.eq(Setup.pending(), true, "NEW GAME marks the save")
T.eq(Runtime.wantsHook("render.hud"), true, "the HUD hook watches for the field")
ow.player.moving = true
for _ = 1, 10 do frame() end
T.eq(Setup.session, nil, "not while the player is walking")
ow.player.moving = false
frame()
T.eq(Setup.session, nil, "nor on the first free frame")
for _ = 1, 8 do frame() end
local s = Setup.session
T.check(s ~= nil, "it opens once the player has been free a moment")
T.eq(#stack.states, 2, "on the game's own screen stack")
T.eq(stack.states[2].isOpaque, false, "with the field drawn under it")
T.eq(Setup.Host.free(game), false, "the field isn't free while it is open")

-- ------- the pages

local function pageList()
  return table.concat(s:pages(), " ")
end
T.eq(pageList(), "welcome max_generation spawn_mode time_of_day starter_choice starter_rival trainer_teams "
  .. "trainer_levels summary", "BOSS POWER-UPS is left out while MODERN TRAINERS is off")
T.eq(s:page(), "welcome", "it opens on the welcome")
press("b")
T.eq(s:page(), "welcome", "B on the welcome does nothing")
press("a")
T.eq(s:page(), "max_generation", "A: GENERATIONS")
T.eq(s:value("max_generation"), "9", "showing what is set now")
press("right")
T.eq(s:value("max_generation"), "1", "right wraps from GEN 1-9 to GEN 1")
press("left")
press("left")
T.eq(s:value("max_generation"), "8", "left steps back")
local labels = {}
for _, c in ipairs(s.choices.max_generation) do labels[#labels + 1] = c.value end
T.eq(table.concat(labels, ","), "1,2,3,4,5,6,7,8,9", "no CUSTOM to step into (its picks live in the Manager)")
press("a")
T.eq(s:page(), "spawn_mode", "SPAWN MODE")
T.eq(s:labelOf("spawn_mode"), "COMPLETE", "the Mod Manager's own words")
press("a") -- TIME OF DAY
press("right")
T.eq(s:value("time_of_day"), "prefer", "TIME OF DAY: PREFER")
press("a") -- STARTER CHOICE
press("a") -- RIVAL STARTER
T.eq(s:page(), "starter_rival", "RIVAL STARTER")
for _ = 1, 6 do press("right") end
T.eq(s:value("starter_rival"), "4", "six steps right: SINNOH")
T.eq(s:labelOf("starter_rival"), "SINNOH", "named in the player's language")
press("a") -- MODERN TRAINERS
press("right")
T.eq(s:value("trainer_teams"), "on", "MODERN TRAINERS: ON")
T.check(pageList():find("boss_power", 1, true) ~= nil, "and BOSS POWER-UPS joins the pages")
press("a") -- TRAINER LEVELS
press("a") -- BOSS POWER-UPS
T.eq(s:page(), "boss_power", "BOSS POWER-UPS")
press("b")
T.eq(s:page(), "trainer_levels", "B goes back a page")
press("a")
press("a")
T.eq(s:page(), "summary", "then the summary")
T.eq(s.cursor, #s:pages() - 1, "on DONE")

-- the summary's rows: up to one, A edits it, A comes back
press("up")
press("up")
local row = s.cursor
T.eq(s:pages()[row + 1], "trainer_levels", "up twice: TRAINER LEVELS")
press("a")
T.eq(s:page(), "trainer_levels", "A opens its page")
press("right")
press("a")
T.eq(s:page(), "summary", "A from there comes back to the summary")
T.eq(s.cursor, row, "on the same row")
T.eq(s:value("trainer_levels"), "match", "with the change kept")
press("down")
press("down")
T.eq(s.cursor, #s:pages() - 1, "down to DONE")

-- ------- DONE

local heard = {}
loader.events:on("mod.options_changed", function(ev)
  if ev.mod == "modern_spawns" then heard[#heard + 1] = ev.key .. "=" .. tostring(ev.value) end
end)
press("a")
T.eq(table.concat(heard, " "), "max_generation=8 time_of_day=prefer starter_rival=4 trainer_teams=on "
  .. "trainer_levels=match", "DONE writes only what changed, as the Mod Manager does")
local opts = loader.modOptions.modern_spawns
T.eq(opts.max_generation, "8", "kept in the options")
T.eq(game.save.options.modOptions.modern_spawns.trainer_teams, "on", "and the saved options")
T.eq(api.settings().maxGeneration, 8, "in force at once")
T.eq(api.settings().rivalStarter, "4", "RIVAL STARTER too")
T.eq(Setup.pending(), false, "the mark is cleared")
T.check(s.closing ~= nil, "it closes")
press("a")
T.eq(Setup.session, nil, "and is gone")
T.eq(#stack.states, 1, "off the stack")
T.eq(Runtime.wantsHook("render.hud"), false, "every hook let go")
T.eq(Runtime.wantsHook("input.pointer"), false, "the pointer too")

-- ------- nothing changed: nothing written

loader.events:emit("save.created", {})
for _ = 1, 10 do frame() end
s = Setup.session
T.check(s ~= nil, "a second new save gets it again")
heard = {}
for _ = 1, #s:pages() do press("a") end
T.eq(#heard, 0, "A all the way through changes nothing")
press("a")
T.eq(Setup.session, nil, "and closes")

-- ------- Yellow: nothing about the starter

local GV = require("src.core.GameVersion")
local realGet = GV.get
GV.get = function() return "yellow" end
loader.events:emit("save.created", {})
for _ = 1, 10 do frame() end
s = Setup.session
T.check(s ~= nil and not pageList():find("starter", 1, true), "Yellow: no STARTER CHOICE or RIVAL STARTER page")
GV.get = realGet
while Setup.session and not Setup.session.closing do press("a") end
press("a")

-- ------- a choice's own key, and the rows they stand in

Setup.open()
s = Setup.session
while s:page() ~= "spawn_mode" do s:next() end
local list = s.choices.spawn_mode
T.check(s:choose(list[1].value) or s.values.spawn_mode == list[1].value, "a key picks its choice")
T.eq(s:choose(list[1].value), false, "the same key again changes nothing")
T.eq(s:choose("nonsense"), false, "no such choice")
T.eq(s:moveRow(1), false, "keys in one row: down does nothing")
T.eq(#list, 5, "five spawn modes")
s.cols = 3
T.eq(s:moveRow(1) and s.values.spawn_mode, list[4].value, "three over two: down is the key under it")
T.eq(s:moveRow(1), false, "none under the last row")
T.eq(s:moveRow(-1) and s.values.spawn_mode, list[1].value, "and up is back")
s:choose(list[3].value)
T.eq(s:moveRow(1) and s.values.spawn_mode, list[5].value, "down from the third is the last key")
T.eq(s:moveRow(-1) and s.values.spawn_mode, list[2].value, "and up from there the key over it")
s:choose(list[1].value)
s:next()
T.eq(s.cols, nil, "a page turned: its own rows")
Setup.close()

-- ------- the theme: Retro on Red to Crystal, the modern look on Gen 3, light or dark as WoobOS is

for _, c in ipairs({ { 1, nil, "retro" }, { 1, "dark", "retroDark" }, { 2, "oled", "retroDark" }, { 2, "light", "retro" },
    { 3, nil, "light" }, { 3, "retro", "light" }, { 3, "retroDark", "dark" }, { 3, "oled", "oled" } }) do
  local wos = c[2] and { exports = { _test = { kit = { themeName = function() return c[2] end } } } } or nil
  local L = dofile(H.MOD and H.MOD .. "/src/look/init.lua" or "mods/modern_spawns/src/look/init.lua")(
    { mod = { generation = c[1], find = function() return wos end }, load = function() end })
  T.eq(L.theme(), c[3], "Gen " .. c[1] .. " with WoobOS " .. tostring(c[2]))
end

-- ------- where the box goes: whole on any screen, clear of a notch

for _, c in ipairs({ { 1024, 768 }, { 1920, 1080 }, { 640, 480 }, { 480, 432 }, { 400, 866 }, { 800, 360, { 40, 0, 720, 345 } },
    { 720, 1280, { 0, 60, 720, 1180 } } }) do
  local ww, wh, safe = c[1], c[2], c[3] or { 0, 0, c[1], c[2] }
  local sc, x, y, w, h = Setup.View.place(ww, wh, c[3], 0, 0, ww, ww * 2 / 3)
  T.check(x >= safe[1] and x + w * sc <= safe[1] + safe[3] and y - 7 * sc >= safe[2] and y + (h + 2.4) * sc <= safe[2] + safe[4],
    ww .. "x" .. wh .. ": the box is inside")
end

-- ------- words

local View = Setup.View
local missing = {}
for _, key in ipairs(Setup.KEYS) do
  for _, c in ipairs(Setup.rows[key].choices) do
    local line = View.describe(key, tostring(c[2]))
    if type(line) ~= "string" or line:find("^setup%.") then missing[#missing + 1] = key .. "=" .. tostring(c[2]) end
  end
end
T.eq(table.concat(missing, " "), "", "every choice has its line")
local makeI18n = H.module("src/i18n.lua")
local I = makeI18n({ read = function(path)
  local f = io.open(H.modRoot() .. "/" .. path, "rb")
  if not f then return nil end
  local src = f:read("*a")
  f:close()
  return src
end })
local master = I.raw("en")
for _, code in ipairs(I.CODES) do
  local own = I.raw(code)
  local gaps = {}
  for k in pairs(master) do
    if k:find("^setup%.") and own[k] == nil then gaps[#gaps + 1] = k end
  end
  table.sort(gaps)
  T.eq(table.concat(gaps, " "), "", code .. ": every setup word translated")
end

run.release()
T.finish("modern_spawns first-run setup")
