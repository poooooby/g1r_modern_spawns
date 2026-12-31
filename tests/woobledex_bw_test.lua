-- Standalone: luajit mods/modern_spawns/tests/woobledex_bw_test.lua (from the gen1recomp root; needs
-- Black imported and a WoobleDex that knows the game). Its species join the pool; its battle-only forms
-- (Megas, Primals: registered, on neither of its lists) are never wild, on a trainer or a starter.
package.path = "./?.lua;./?/init.lua;" .. package.path
local T = require("tests.modkit")
local H = dofile((arg[0]:gsub("\\", "/"):match("^(.*)/") or ".") .. "/_helpers.lua")
local VERSION = _G.MS_DS_VERSION or "black"
local gen = (VERSION == "black" or VERSION == "white") and 5 or 4
local data, game
if gen == 5 then data, game = H.gen5Data(VERSION) else data, game = H.gen4Data(VERSION) end
if not data then print("[skip] " .. VERSION .. " is not imported") return end
local run = H.loadDS(T, { "mods/national_dex_gen3", "mods/modern_spawns" }, data, game, VERSION, gen)
local dex = run.loader.exports.national_dex_gen3
if not (dex and dex.listForms and dex.listSpecies) then print("[skip] no WoobleDex on " .. VERSION) return end
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")

local Content = require("src.mods.DSContent")
local cart, newer, form = gen == 5 and 649 or 493, {}, {}
for _, s in ipairs(dex.listSpecies()) do newer[type(s) == "table" and s.id or s] = true end
for _, f in ipairs(dex.listForms()) do form[f.id] = f end
local records = data[Content.NAMES.pokemon]
local api = run.loader.exports.modern_spawns
local n, regional, wrong = 0, 0, {}
local function look(id)
  local rec = Content.at("pokemon")(records, id)
  if newer[id] then n = n + 1
  elseif form[id] then regional = regional + 1
  elseif not rec or rec.index > cart then wrong[#wrong + 1] = id end
end
for _, c in ipairs(api.candidates({ maxGeneration = 10, includeSpecial = true })) do
  look(c.id)
  for _, v in ipairs(c.variants or {}) do if not form[v] and not newer[v] then wrong[#wrong + 1] = v end end
end
T.eq(table.concat(wrong, " ", 1, math.min(8, #wrong)), "", "nothing but the cart's, the newer ones and listed forms")
local want = 0
for _ in pairs(newer) do want = want + 1 end
T.eq(n, want, "every newer species is in the pool")
T.check(regional > 40, "and the regional forms (" .. regional .. ")")
if dex.listBattleForms then
  local pool, battle = {}, dex.listBattleForms()
  for _, c in ipairs(api.candidates({ maxGeneration = 10, includeSpecial = true })) do
    pool[c.id] = true
    for _, v in ipairs(c.variants or {}) do pool[v] = true end
  end
  local met = {}
  for _, f in ipairs(battle) do if pool[f.id] then met[#met + 1] = f.id end end
  T.check(#battle > 0, "WoobleDex lists its battle-only forms (" .. #battle .. ")")
  T.eq(table.concat(met, " "), "", "none of them is in the pool")
end
T.finish("modern_spawns WoobleDex " .. VERSION)
