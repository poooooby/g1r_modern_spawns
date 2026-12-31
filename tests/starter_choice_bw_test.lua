-- Standalone: luajit mods/modern_spawns/tests/starter_choice_bw_test.lua (from the gen1recomp root;
-- needs Black imported). STARTER CHOICE and RIVAL STARTER on Black / White, through the engine's own
-- gift box (src/core/game5/Story.lua pickStarter) without its drawing:
--   * up and down cycle the ball looked at, left and right change balls; the question holds the pick;
--   * the box cries and names the pick; the gift is the pick at level 5, the story keeps the ball;
--   * Cheren and Bianca bring the pick's region, and the story names them so;
--   * the game's own pick, and STARTER CHOICE OFF, change nothing.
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
local DSHooks = require("src.mods.DSHooks")
local Story = require("src.core.game5.Story")
local Profile = require("src.core.game5.Profile")
local api = assert(loader.exports.modern_spawns, "exports")
local S = assert(api._starter, "starter choice is loaded")
T.check(S.Host ~= nil, "Black's part is loaded")
local options = { enabled = "off", max_generation = "9", starter_choice = "on", starter_rival = "same",
                  trainer_teams = "off" }
loader.modOptions.modern_spawns = options
loader.modSave.modern_spawns = { seed = "UNOVA" }

local now = 100
S.setClock(function() return now end)
local cries = {}
getmetatable(game.audio).__index.cry = function(_, species) cries[#cries + 1] = species return true end

local function tick(n)
  for _ = 1, n or 1 do game:step(1 / 60) now = now + 1 / 60 end
end
local function key(k) game:press(k) tick(20) end
local taken
local function open()
  game.player = Profile.new("boy", "Hilbert")
  game.script, game.player.party, taken = nil, {}, nil
  game:event(function(g)
    Story.pickStarter(g)
    g.player.starter = ({ 495, 498, 501 })[g.choice]
    taken = DSHooks.gift(g, { species = g.player.starter, level = 5 })
    g:scene("starter") -- (stay out of the field)
    g.mode = "taken"
    coroutine.yield()
  end)
  tick(2)
end
local function take()
  game:printAll()
  key("a")
  for _ = 1, 400 do if taken then break end tick() end
end

-- ------- cycling

open()
T.eq(game.mode, "starter", "the box is open")
T.eq(S.active, nil, "nothing before a ball is looked at")
key("a")
T.eq(S.active and S.active.ball, "grass", "the first ball has a picker")
T.eq(S.active:entry().id, "SNIVY", "it opens on the game's own")
T.eq(S.active:count(), os.getenv("MS_DEX") == "1" and 9 or 5, "one for each region there is")
T.eq(game.battle:name(495), "Snivy", "named by the game")
key("down")
T.eq(game.choice, 1, "down stays on the ball")
T.check(S.active:entry().id ~= "SNIVY", "and goes to the next region")
key("up")
T.eq(S.active:entry().id, "SNIVY", "up: back")
key("up")
T.eq(S.active:entry().id, "TURTWIG", "up again: the region before")
T.eq(cries[#cries], 387, "with its cry")
T.eq(game.battle:name(495), "Turtwig", "the box names it")
T.eq(game.battle:name(498), "Tepig", "(not the others)")
key("right")
T.eq(S.active and S.active.ball, "fire", "right: the next ball")
T.eq(S.active:entry().id, "TEPIG", "on its own")
key("left")
T.eq(S.active and S.active:entry().id, "TURTWIG", "back: the same one again")
key("a")
T.eq(game.mode, "confirm", "the question")
T.eq(cries[#cries], 387, "the opened ball cries as the pick")
game:printAll()
key("down")
T.eq(S.active and S.active:entry().id, "TURTWIG", "and holds it")
key("b")
T.eq(game.mode, "starter", "backed out")
key("down") key("up")
T.eq(S.active and S.active:entry().id, "TURTWIG", "the keys are back")

-- ------- the gift, the friends, the words

key("a")
take()
T.eq(taken and taken.species, 387, "the gift is the pick")
T.eq(taken and taken.level, 5, "at the game's level")
T.eq(game.player.starter, 495, "the story keeps the ball")
T.eq(api.starter() and api.starter().species, "TURTWIG", "exports.starter")
T.eq(S.active, nil, "nothing left open")
T.eq(rawget(game, "press"), nil, "the game's keys are its own again")
T.eq(rawget(game, "step"), nil, "and its step")
T.eq(rawget(game.audio, "cry"), nil, "and its cries")

local function friend(kind)
  local _, id, trainer = game.battle.data:rival(kind, game.player.starter)
  return DSHooks.trainerParty(game, trainer.class, id, trainer.party)[1].id
end
T.eq(friend("cheren"), 390, "Cheren: the pick's region, his beats yours")
T.eq(friend("bianca"), 393, "Bianca: the one left")
game.mode = "dialogue"
T.eq(game.battle:name(495), "Turtwig", "the story names yours")
T.eq(game.battle:name(498), "Chimchar", "and Cheren's")
T.eq(game.battle:name(501), "Piplup", "and Bianca's")
game.naming:begin(game.player, 495)
T.eq(game.naming.base, "Turtwig", "the name screen is about yours")
game.player.stage = 5
T.eq(game.battle:name(495), "Snivy", "past the opening the names are the species' own")
game.player.stage = 0

options.starter_rival = "1"
Runtime.emit("mod.options_changed", { mod = "modern_spawns", key = "starter_rival", value = "1" })
T.eq(friend("cheren"), 4, "RIVAL STARTER: a region of its own")
game.mode = "dialogue"
T.eq(game.battle:name(498), "Charmander", "and its name")
options.starter_rival = "same"
Runtime.emit("mod.options_changed", { mod = "modern_spawns", key = "starter_rival", value = "same" })

-- ------- the game's own pick

open()
key("a") key("a")
take()
T.eq(taken and taken.species, 495, "the game's own starter")
T.eq(api.starter(), nil, "is no pick")
T.eq(friend("cheren"), 498, "Cheren keeps his")
T.eq(friend("bianca"), 501, "and Bianca hers")
game.mode = "dialogue"
T.eq(game.battle:name(498), "Tepig", "named as ever")

options.starter_choice = "off"
open()
key("a")
T.eq(S.active, nil, "STARTER CHOICE OFF: the box is the game's")
key("down")
T.check(game.choice ~= 1, "its keys too")
options.starter_choice = "on"

-- ------- the game is left

open()
key("a")
Runtime.emit("session.ending", {})
T.eq(rawget(game, "press"), nil, "left with the box open: nothing stays behind")
T.eq(Story.__modernSpawnsStarter.on, nil, "the story is the engine's again")

T.finish("starter_choice_bw")
