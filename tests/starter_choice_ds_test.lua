-- Standalone: luajit mods/modern_spawns/tests/starter_choice_ds_test.lua (from the gen1recomp root;
-- needs HeartGold imported). STARTER CHOICE and RIVAL STARTER on HeartGold / SoulSilver, through
-- the engine's own starter machine (src/core/game4/Starter.lua) without its drawing:
--   * up and down cycle the ball in front; the question holds the pick; backing out remembers it;
--   * the machine's words name the pick; the gift is the pick at level 5, the story keeps the ball;
--   * Silver takes his line from the pick's region, and the game's own pick changes nothing;
--   * Sweet Scent meets the map's own Pokemon, the Bug Contest and the Safari Zone their own.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_GEN4_VERSION or "heartgold"
local data, game = H.gen4Data(VERSION)
if not data then print("[skip] " .. VERSION .. " is not imported") return end

local run = H.loadDS(T, { "mods/modern_spawns" }, data, game, VERSION)
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
local loader = run.loader
local Runtime = require("src.mods.Runtime")
local DSHooks = require("src.mods.DSHooks")
local Input = require("src.core.Input")
local Ids = require("src.mods.gen4.Ids")
local Starter = require("src.core.game4.Starter")
local Trainer = require("src.core.game4.battle.Trainer")
local api = assert(loader.exports.modern_spawns, "exports")
local S = assert(api._starter, "starter choice is loaded")
local options = { enabled = "off", max_generation = "9", starter_choice = "on", starter_rival = "same",
                  trainer_teams = "off" }
loader.modOptions.modern_spawns = options
loader.modSave.modern_spawns = { seed = "JOHTO" }

local now = 100
S.setClock(function() return now end)

-- the parts of the running game the machine uses
game.dialogue = require("src.core.game4.Dialogue").new(game.cart)
game.effect, game.audio = function() end, setmetatable({}, { __index = function() return function() end end })
local Sound = require("src.core.game4.field.Sound")
local cries = {}
Sound.cry = function(_, species) cries[#cries + 1] = species end
local pressed = {}
Input.wasPressed = function(_, k) return pressed[k] == true end
Input.isDown = function() return false end

local OWN = { 152, 155, 158 }
local function profile()
  local p = require("src.core.game4.Profile").new(0, "Ethan")
  p.map = Ids.mapNumber("NEW_BARK_ELMS_LAB_1F") or p.map
  p.party = p.party or {}
  return p
end
local view
local function tick(n) for _ = 1, n or 1 do view:update(1 / 60) now = now + 1 / 60 pressed = {} end end
local function ready()
  tick(4)
  for _ = 1, 4000 do if view.state == "ready" and not view.path then return true end tick() end
  return false
end
local function key(k) view:action(k) tick(4) ready() end
local function step(k) pressed = { [k] = true } tick(1) tick(20) end
local function open()
  game.player = profile()
  view = Starter.new(game.cart)
  for id = 0, 8 do view.messages[id] = game.dialogue:message(190, id, nil, true) end
  view:open(game)
  T.check(ready(), "the machine is ready")
end
local function take()
  view:action("z") tick(4)
  for _ = 1, 4000 do if not view.state then break end tick() end
end

-- Elm's script goes on after the machine: command 354 reads the first Pokemon's species, 131 sets
-- it as the ball that was picked. -> why the engine would refuse to save then, or nil
local Commands, Script = require("src.core.game4.field.Commands"), require("src.core.game4.field.Script")
local DSWorld, Profile = require("src.mods.DSWorld"), require("src.core.game4.Profile")
local world = { cart = game.cart, canStand = function() return true end }
local VAR = 0x8004
local function elm()
  local p = game.player
  local context = DSWorld.scriptStarted(game, 1)
  local s = Script.new(game)
  Commands.run(s, 354, 0, 0, VAR)
  Commands.run(s, 131, 0, VAR)
  local during = p.starter
  DSWorld.scriptEnded(game, context, true)
  return Profile.refusal(world, p, VERSION), during
end

-- ------- cycling

open()
T.eq(S.active, nil, "nothing before a ball is looked at")
key("z")
T.eq(S.active and S.active.ball, "grass", "the ball in front has a picker")
T.eq(S.active:entry().id, "CHIKORITA", "it opens on the game's own")
T.eq(S.active:count(), os.getenv("MS_DEX") == "1" and 9 or 4, "one for each region there is")
T.eq(cries[#cries], 152, "the game's own cry")
step("down")
T.eq(S.active:entry().id, "TREECKO", "down: the next region")
T.eq(cries[#cries], 252, "with its cry")
T.check(view.messages[4]:find("TREECKO", 1, true) and not view.messages[4]:find("CHIKORITA", 1, true), "the machine names it")
key("z")
T.eq(view.phase, "confirm", "the question")
T.check(view.messages[1]:find("TREECKO", 1, true) ~= nil, "asks about it")
step("down")
T.eq(S.active:entry().id, "TREECKO", "and holds it")
key("x")
key("z")
T.eq(S.active and S.active:entry().id, "TREECKO", "backed out: the same one again")
key("left")
T.eq(S.active and S.active.ball, "fire", "the machine turned: the next ball's")
T.eq(S.active:entry().id, "CYNDAQUIL", "on its own")
T.check(view.messages[4]:find("TREECKO", 1, true) ~= nil, "(the first ball keeps its pick's words)")

-- ------- the gift, and Silver

key("right")
T.eq(S.active and S.active:entry().id, "TREECKO", "turned back")
key("z")
take()
local p = game.player
T.eq(p.party[1] and p.party[1].species, 252, "the gift is the pick")
T.eq(p.party[1] and p.party[1].level, 5, "at the game's level")
T.eq(p.starter, 152, "the story keeps the ball")
T.eq(api.starter() and api.starter().species, "TREECKO", "exports.starter")
T.eq(S.active, nil, "nothing left open")

local function silver()
  local out = {}
  for id = 495, 497 do
    local t = Trainer.load(game.cart, game.player, id)
    local last = t.party[#t.party]
    out[#out + 1] = Ids.of(game.cart):name("species", last.species)
  end
  table.sort(out)
  return table.concat(out, " ")
end
T.eq(silver(), "MUDKIP TORCHIC TREECKO", "Silver's three parties are the pick's region")
do
  local why, during = elm()
  T.eq(during, 252, "Elm's script sets the gift's own species as the ball")
  T.eq(p.starter, 152, "the ball is back once it has ended")
  T.eq(why, nil, "and the game saves")
  T.eq(silver(), "MUDKIP TORCHIC TREECKO", "Silver's as before")
  T.eq(elm(), nil, "a script that does it again later: the same")
  -- (another player in the same session: nothing of the first one's)
  game.player = profile()
  game.player.starter = 155
  Runtime.emit("script.ended", { completed = true })
  T.eq(game.player.starter, 155, "another game's ball is left alone")
  game.player = p
end
options.starter_rival = "4"
Runtime.emit("mod.options_changed", { mod = "modern_spawns", key = "starter_rival", value = "4" })
T.eq(silver(), "CHIMCHAR PIPLUP TURTWIG", "RIVAL STARTER: a region of its own")
options.starter_rival = "same"
Runtime.emit("mod.options_changed", { mod = "modern_spawns", key = "starter_rival", value = "same" })

-- ------- the game's own pick

open()
key("z")
T.eq(S.active and S.active:entry().id, "CHIKORITA", "a new machine starts over")
key("z")
take()
T.eq(game.player.party[1].species, 152, "the game's own starter")
T.eq(api.starter(), nil, "is no pick")
T.eq(elm(), nil, "and the game saves with it")
T.eq(silver(), "CHIKORITA CYNDAQUIL TOTODILE", "and Silver is the game's own")

options.starter_choice = "off"
open()
key("z")
T.eq(S.active, nil, "STARTER CHOICE OFF: the machine is the game's")
T.check(view.messages[4]:find("CHIKORITA", 1, true) ~= nil, "in its own words")
take()
options.starter_choice = "on"

-- ------- Sweet Scent, the Bug Contest and the Safari Zone

options.enabled, options.spawn_mode, options.time_of_day, options.legendaries = "on", "complete", "off", "off"
api.invalidate()
local content = require("src.mods.DSContent")
local area = content.at("encounters")(data[content.NAMES.encounters], "ROUTE_29").grass
local first = (area.times and area.times.DAY or area).slots[1]
local number = Ids.of(game.cart):id("species", first.species)
local own, foreign = {}, 0
for _, time in ipairs({ "MORN", "DAY", "NITE" }) do
  for _, s in ipairs(api.encounters("ROUTE_29", { time = time }).sections) do
    if s.method == "grass" then for _, m in ipairs(s.mons) do own[m.id] = true end end
  end
end
local function meet(kind)
  local got = {}
  for _ = 1, 200 do
    local id = DSHooks.encounter(game, "ROUTE_29", "land", function() return number, first.minLevel or first.level end, kind)
    got[Ids.of(game.cart):name("species", id)] = true
  end
  return got
end
for id in pairs(meet("sweet_scent")) do if not own[id] then foreign = foreign + 1 end end
T.eq(foreign, 0, "Sweet Scent: the map's own Pokemon")
for _, kind in ipairs({ "contest", "safari" }) do
  local got = meet(kind)
  T.check(got[first.species] and next(got, next(got)) == nil, kind .. ": the game's own")
end

-- ------- the game is left

Runtime.emit("session.ending", {})
T.eq(Starter.__modernSpawnsStarter.on, nil, "the machine is the engine's again")

T.finish("starter_choice_ds")
