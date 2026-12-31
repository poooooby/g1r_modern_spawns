-- Standalone: luajit mods/modern_spawns/tests/woobnav_ds_test.lua (from the gen1recomp root; needs
-- Black imported; Kanto Gear from the sibling checkout ../kanto-gear when it is there, else a stand-in
-- for its Store). The WoobNav in Kanto Gear on the DS games, WoobleDex's species included:
--   * registered and offered there, its hooks in, and none on the WoobPad beside it;
--   * the route's list, every species' page, and the pictures' and caught marks' numbers the engine's own;
--   * shown on the window as on the Game Boy games, away in a battle and back after it.
package.path = "./?.lua;./?/init.lua;" .. package.path
local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local Runtime = require("src.mods.Runtime")
local VERSION = _G.MS_DS_VERSION or "black"
local gen = (VERSION == "black" or VERSION == "white") and 5 or 4
local data, game
if gen == 5 then data, game = H.gen5Data(VERSION) else data, game = H.gen4Data(VERSION) end
if not data then print("[skip] " .. VERSION .. " is not imported") return end

local GEAR = "../kanto-gear/mod/kanto_gear"
local f = io.open(GEAR .. "/manifest.json")
local text = f and f:read("*a") or ""
if f then f:close() end
local paths = { "mods/national_dex_gen3", "mods/modern_spawns" }
if text:find('"' .. VERSION .. '"', 1, true) then table.insert(paths, 1, GEAR) end
local run = H.loadDS(T, paths, data, game, VERSION, gen)
local loader = run.loader
local ex = loader.exports.modern_spawns
local dex = loader.exports.national_dex_gen3 ~= nil
if gen == 5 then game.player = require("src.core.game5.Profile").new("boy", "Hilbert")
else game.player = game.player or {} end
game.player.caught = {}
loader.modSave.modern_spawns = { seed = "WOOBNAV" }
loader.modOptions.modern_spawns = { enabled = "on", max_generation = dex and "9" or tostring(gen),
                                    spawn_mode = "complete", time_of_day = "prefer" }

local N, P = ex._woobnav, ex._woobpad
local gear = loader.mods.kanto_gear
if gear and gear.state == "loaded" then
  T.eq(N.registered, true, "Kanto Gear on " .. VERSION .. ": the WoobNav is in its Store")
else
  print("[note] a stand-in for Kanto Gear (" .. tostring(gear and (gear.error or gear.state) or "no checkout") .. ")")
  T.eq(N.registered, false, "without Kanto Gear it isn't registered")
  T.eq(Runtime.wantsHook("render.compose"), false, "...and holds none of the hooks the wide field needs free")
  N.register({ api = 1, register = function() return true end })
end
T.eq(Runtime.wantsHook("render.window"), true, "its display hooks are in")
local app
P.register({ register = function(a) app = a return true end })
T.eq(app and app.available({}), false, "no second WoobNav on the WoobPad")

local spec = H.module("src/woobnav/gear.lua")({ shown = N.shown, open = N.open })
for g = 1, 5 do T.eq(spec.available({ generation = g, gen3 = g == 3 }), true, "offered on Gen " .. g) end
T.eq(spec.available({ generation = 6, gen3 = false }), false, "not on a game it doesn't know")
T.eq(spec.available({}), false, "nor without one")

-- ------- the list and the pages
local map = gen == 5 and "ZONE_155" or "ROUTE_30"
T.eq(N.open(), true, "opens")
loader.events:emit("map.entered", { mapId = map })
N.prepare()
local s = N.state
T.eq(s.mapId, map, "the player's map")
T.check(#s.rows > 6, "its Pokemon (" .. #s.rows .. ")")
local Records = require("src.mods.DSRecords")
local Species = require("src.core.game" .. gen .. ".Species")
local wrongPage, wrongKind, wrongCaught, added = {}, {}, {}, 0
for _, row in ipairs(s.rows) do
  local pg = N.Info.page(row.id)
  if not (pg.dex and #pg.types >= 1 and #pg.stats == 6 and pg.total > 0 and #pg.line >= 1) then
    wrongPage[#wrongPage + 1] = row.id
  end
  if pg.category and pg.category:lower():find("pok[^%s]*mon") then wrongKind[#wrongKind + 1] = row.id end
  local number = Records.number(row.id, "species", gen, data)
  if number ~= pg.dex then added = added + 1 end
  game.player.caught = { [Species.key(number)] = true }
  if not N.Info.caught(row.id) then wrongCaught[#wrongCaught + 1] = row.id end
end
game.player.caught = {}
T.eq(table.concat(wrongPage, " "), "", "every page has its number, types, stats and line")
T.eq(table.concat(wrongKind, " "), "", "a category says Pokemon once")
T.eq(table.concat(wrongCaught, " "), "", "a caught mark by the engine's own key")

-- the WoobPad's pictures by the engine's number (WoobleDex's species have one of their own)
do
  local wrong, seen = {}, 0
  local W = P.window({}, { K = setmetatable({}, { __index = function() return function() return 0 end end }) })
  for _, row in ipairs(W.state.rows) do
    if not row.head then
      seen = seen + 1
      if row.sp ~= Records.number(row.id or row.key:match(":(.+)$"), "species", gen, data) then wrong[#wrong + 1] = row.key end
    end
  end
  T.check(seen > 6, "the WoobPad's list (" .. seen .. ")")
  T.eq(table.concat(wrong, " "), "", "its pictures by the engine's number")
end
if dex then T.check(added > 0, "species whose number in the game isn't their National one were among them (" .. added .. ")") end

-- ------- the screen
local D = N.Display
D.state.gearOptions = { display_mode = "combined" }
T.eq(D.wantedMode(), "split", "COMBINED SCREEN: the window split")
local got = Runtime.call("render.viewport", function(c) return { x = 0, y = 0, width = c.width, height = c.height } end,
  { width = 1280, height = 720, generation = gen })
T.check(got.capture == true and got.width < 1280 and D.state.rect ~= nil and D.state.rect.x >= got.x + got.width,
  "the game beside the WoobNav (" .. tostring(got.width) .. " wide)")
local before, mode = game.battle, game.mode
if gen == 4 then game.battle = {} else game.mode = "battle" end
T.eq(N.inBattle(), true, "a battle is known")
T.eq(N.shown(), false, "the Gear has the screen in it")
T.eq(D.wantedMode(), "off", "its display stands down")
if gen == 4 then game.battle = nil else game.mode = "field" end
T.eq(N.shown(), true, "back after it")
game.battle, game.mode = before, mode
N.close()
T.eq(N.isOpen(), false, "closed")
D.state.gearOptions = nil
T.finish("modern_spawns WoobNav in Kanto Gear on " .. VERSION)
