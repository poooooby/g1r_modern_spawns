-- Standalone: luajit mods/modern_spawns/tests/translation_test.lua [game] (from the gen1recomp
-- root; needs that Gen 3 cart imported, FireRed by default, and mods/national_dex_gen3).
--
-- A translation mod. On Gen 3 the engine makes a cart species' id from its name, so once the
-- species pack is read again (entering the game) a renamed species is listed under two ids. The
-- pool keeps one id per species, the English one, whether it was made before or after that, and
-- a seed's tables are the same in every language. Each case is a process of its own (WoobleDex
-- registers into the engine's own modules, once): this file run again with the case's arguments.
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local GAME = arg[1] or "firered"

-- one load, printed: the species doubled in the pool, every table's species slots
local function case(renamed, before)
  H.mountGen3(GAME)
  local data = H.gen3Data(GAME)
  local P = data.gen3Pokemon
  local list = { "mods/national_dex_gen3", "mods/modern_spawns" }
  if renamed then list[3] = "mods/modern_spawns/tests/fixtures/renamed" end
  local r = T.sdk.loadMods(list, { data = data, generation = 3 })
  local loader = r.loader
  loader.modSave.modern_spawns = { seed = "TRANSLATED" }
  loader.modOptions.modern_spawns = { enabled = "on", max_generation = "3" }
  local _, game = H.manager(loader)
  game.data = data
  require("src.mods.Gen3Compat").applyMerged(game)
  local ms, reg = loader.exports.modern_spawns, loader.content.pokemon
  if before then ms.candidates() ms.locate("WEEDLE") end
  P.install(P._cache)   -- what entering the game does
  local ids, doubled = {}, 0
  for _, c in ipairs(ms.candidates({ includeSpecial = true })) do
    local slot = reg:get(c.id).index
    if ids[slot] then doubled = doubled + 1 end
    ids[slot] = c.id
  end
  local maps, rows = {}, {}
  for id in pairs(data.gen3Encounters) do if type(id) == "string" then maps[#maps + 1] = id end end
  table.sort(maps)
  for _, id in ipairs(maps) do
    for _, kind in ipairs({ "land", "water", "fish.good", "fish.super" }) do
      local t = ms.tableFor(id, kind)
      if t then
        local s = {}
        for i, slot in ipairs(t.slots) do s[i] = tostring(reg:get(slot.species).index) end
        rows[#rows + 1] = id .. " " .. kind .. " " .. table.concat(s, ",")
      end
    end
  end
  -- the AREA page's question, by slot
  local screen = require((GAME == "firered" or GAME == "leafgreen") and "src.core.game3.pokedex_data"
    or "src.ui.game3.rse.pokedex_area")
  local wrong = 0
  for slot, id in pairs(ids) do
    local a, b = screen.__modernSpawnsMaps(slot) or {}, ms.locate(id) or {}
    for m in pairs(b) do if not a[m] then wrong = wrong + 1 break end end
  end
  local name = P.name(13)
  print("CASE errors " .. #r.errors)
  print("CASE doubled " .. doubled)
  print("CASE weedle " .. tostring(ids[13]))
  print("CASE wrong " .. wrong)
  print("CASE name " .. name)
  for _, row in ipairs(rows) do print("ROW " .. row) end
end
if arg[2] then return case(arg[2] == "renamed", arg[3] == "before") end

local function run(renamed, before)
  local pipe = io.popen(('luajit "%s" %s %s %s'):format(arg[0], GAME,
    renamed and "renamed" or "plain", before and "before" or "after"))
  local got = { rows = {} }
  for line in pipe:lines() do
    line = line:gsub("\r$", "")
    local key, value = line:match("^CASE (%S+) (.*)$")
    if key then got[key] = tonumber(value) or value end
    if line:sub(1, 4) == "ROW " then got.rows[#got.rows + 1] = line end
  end
  pipe:close()
  return got
end

local plain = run(false, true)
T.check(#plain.rows > 200, GAME .. "'s tables (" .. #plain.rows .. ")")
T.eq(plain.name, "WEEDLE", "the plain game's names")
for _, c in ipairs({ { false, false, "English, the pool made in the game" },
                        { true, true, "renamed, the pool made before the game" },
                        { true, false, "renamed, the pool made in the game" } }) do
  local got, label = run(c[1], c[2]), c[3] .. ": "
  T.eq(got.errors, 0, label .. "loads clean")
  if c[1] then T.check(got.name and got.name ~= "WEEDLE", label .. "the names are changed (" .. tostring(got.name) .. ")") end
  T.eq(got.doubled, 0, label .. "no species twice in the pool")
  T.eq(got.weedle, "WEEDLE", label .. "Weedle under its own id")
  T.eq(got.wrong, 0, label .. "the AREA page finds what the tables hold")
  local changed = 0
  for i, row in ipairs(plain.rows) do if got.rows[i] ~= row then changed = changed + 1 end end
  T.eq(changed, 0, label .. "the same tables as the plain game")
end

T.finish("modern_spawns translation mods (" .. GAME .. ")")
