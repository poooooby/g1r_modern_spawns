-- WoobleSpawns (modern_spawns): dynamic Gen 1-9 wild encounter tables for Pokemon Red,
-- Blue, Yellow, Gold, Silver, Crystal, FireRed, LeafGreen, Ruby, Sapphire
-- and Emerald, Gen 1-4 ones for HeartGold and SoulSilver, and Gen 1-5 ones for Black and White.
--
-- The game's own encounter tables are the skeleton (rate, slot levels, odds
-- ladder, Super Rod groups); only species are redistributed, from the
-- species the running game actually has registered (national_dex supplies
-- #152-1025). The appended payload is data/spawn_profiles.lua -- PokéAPI-
-- derived wild levels, habitats and rarity -- and data/time_of_day.lua, which
-- species keep to the day or the night, both built by
-- pokemon_spawn_generator/generate_spawn_data.py (--lua, --time-of-day).
--
-- Module map:
--   src/content.lua       the game's records, through mod API 3's one shape for every game
--   src/config.lua        options, SpawnConfig tuning, option-bucket writer
--   src/rng.lua           deterministic PRNG + hash
--   src/map_context.lua   runtime map -> habitat tags
--   src/species_pool.lua  runtime species + profiles -> candidates
--   src/generator.lua     full redistribution, scoring, explain records
--   src/adapters/gen1.lua Red/Blue/Yellow data + hook shapes
--   src/adapters/gen2.lua Gold/Silver/Crystal data + hook shapes
--   src/adapters/gen3.lua every Gen 3 game's data + hook shapes
--   src/adapters/gen4.lua HeartGold/SoulSilver data + hook shapes
--   src/adapters/gen5.lua Black/White data + hook shapes
--   src/chain.lua         shiny chains (one species beaten in a row)
--   src/clock.lua         day or night now, on WoobleDex's clock (TIME OF DAY SPAWNS)
--   src/live_sync.lua     writes generated species into the live game data,
--                         restorable, for mods that read it directly
--   src/runtime.lua       seed, cache, encounter hooks, events, seed option sync
--   src/api.lua           mod.exports framework surface
--
-- Settings live only in the Mod Manager (OPTIONS -> MODS -> WoobleSpawns),
-- rendered from options.lua; the top-level OPTION screen is left untouched.

-- A mod's own files load as chunks through mod:read; require() cannot see
-- them. A sibling that fails to read or compile returns nil and is reported
-- with the file that broke, so the load degrades instead of failing.
local function loadSibling(mod, name, optional)
  local source = mod:read(name)
  if not source then
    if not optional then
      mod.log:error("%s is missing -- reinstall the mod; modern spawns stay off", name)
    end
    return nil
  end
  local chunk, err = load(source, "@" .. mod.path .. "/" .. name)
  if not chunk then
    mod.log:error("%s failed to compile (%s) -- reinstall the mod", name, tostring(err))
    return nil
  end
  local ok, result = pcall(chunk)
  if not ok then
    mod.log:error("%s errored while loading (%s) -- reinstall the mod", name, tostring(result))
    return nil
  end
  return result
end

return function(mod)
  local schema = loadSibling(mod, "options.lua")
  local Config = loadSibling(mod, "src/config.lua")
  if type(schema) == "table" then
    -- (the DS games' OPTIONS > MODS page lists what is defined: only the options that work there)
    local here = {}
    for _, row in ipairs(schema) do
      if Config.optionHere(row.key, tonumber(mod.generation)) then here[#here + 1] = row end
    end
    mod.options:define(here)
  end
  local Rng = loadSibling(mod, "src/rng.lua")
  local MapContext = loadSibling(mod, "src/map_context.lua")
  local SpeciesPool = loadSibling(mod, "src/species_pool.lua")
  local Generator = loadSibling(mod, "src/generator.lua")
  local makeRuntime = loadSibling(mod, "src/runtime.lua")
  local makeContent = loadSibling(mod, "src/content.lua")
  local makeLiveSync = loadSibling(mod, "src/live_sync.lua")
  local makeApi = loadSibling(mod, "src/api.lua")
  local makeDexArea = loadSibling(mod, "src/dex_area.lua")
  local Chain = loadSibling(mod, "src/chain.lua", true)
  local Rates = loadSibling(mod, "src/rates.lua", true)
  -- one adapter per engine: Red/Blue/Yellow, Gold/Silver/Crystal,
  -- FireRed to Emerald, HeartGold/SoulSilver
  local adapters = {
    [1] = loadSibling(mod, "src/adapters/gen1.lua"),
    [2] = loadSibling(mod, "src/adapters/gen2.lua"),
    [3] = loadSibling(mod, "src/adapters/gen3.lua"),
    [4] = loadSibling(mod, "src/adapters/gen4.lua"),
    [5] = loadSibling(mod, "src/adapters/gen5.lua"),
  }
  if not (Config and Rng and MapContext and SpeciesPool and Generator
          and makeRuntime and makeContent and makeLiveSync and makeApi and adapters[1]
          and adapters[2] and adapters[3] and adapters[4] and adapters[5]) then
    return
  end

  -- The appended payload. Missing or wrong-shaped, every species falls back
  -- to a runtime-estimated profile; spawns still work, less faithfully.
  local profiles = loadSibling(mod, "data/spawn_profiles.lua", true)
  if type(profiles) ~= "table" or type(profiles.species) ~= "table" then
    mod.log:warn("data/spawn_profiles.lua is missing -- every "
      .. "species uses an estimated profile; reinstall the mod for the "
      .. "PokéAPI-derived levels and habitats")
    profiles = nil
  end

  -- TIME OF DAY SPAWNS: which species keep to the day or the night, and the
  -- clock (WoobleDex's). Either missing, the option acts as OFF.
  local timeOfDay = loadSibling(mod, "data/time_of_day.lua", true)
  if type(timeOfDay) ~= "table" or type(timeOfDay.species) ~= "table" then
    mod.log:warn("data/time_of_day.lua is missing -- TIME OF DAY SPAWNS stays off; "
      .. "reinstall the mod")
    timeOfDay = nil
  end
  local makeClock = loadSibling(mod, "src/clock.lua", true)

  local Runtime = makeRuntime({
    mod = mod, Config = Config, Generator = Generator, SpeciesPool = SpeciesPool,
    MapContext = MapContext, Rng = Rng, profiles = profiles, adapters = adapters,
    makeLiveSync = makeLiveSync, makeContent = makeContent, Chain = Chain, Rates = Rates,
    timeOfDay = timeOfDay, makeClock = makeClock,
  })
  Runtime.install()

  -- TRAINER TEAMS (optional: missing or broken, wild spawns still work)
  local Trainers
  local Planner = loadSibling(mod, "src/trainers.lua", true)
  local Items = loadSibling(mod, "src/trainer_items.lua", true)
  local Power = loadSibling(mod, "src/trainer_power.lua", true)
  local makeTrainerRuntime = loadSibling(mod, "src/trainer_runtime.lua", true)
  local generation = tonumber(mod.generation) or 1
  local makeTrainerAdapter = loadSibling(mod, "src/adapters/trainers_gen" .. generation .. ".lua", true)
  local makeFacilities = loadSibling(mod, "src/facilities_gen" .. generation .. ".lua", true)
  local Starters = loadSibling(mod, "src/starters.lua", true) -- STARTER CHOICE's lines
  if Planner and Items and makeTrainerRuntime and makeTrainerAdapter then
    local ok, err = pcall(function()
      local adapter = makeTrainerAdapter(Runtime.registry, mod, Runtime.world)
      adapter.Planner = Planner -- built movesets (src/trainers.lua buildSet)
      local facilities = makeFacilities and makeFacilities({ mod = mod, Planner = Planner,
        adapter = adapter, Runtime = Runtime, Rng = Rng, Config = Config }) or nil
      Trainers = makeTrainerRuntime({ mod = mod, Config = Config, Rng = Rng, Runtime = Runtime,
        Planner = Planner, Items = Items, Power = Power, adapter = adapter, facilities = facilities,
        Starters = Starters })
      if facilities and facilities.bind then facilities.bind(Trainers) end
      Trainers.install()
    end)
    if not ok then
      mod.log:warn("TRAINER TEAMS is off: %s", tostring(err))
      Trainers = nil
    end
  end

  -- The DS games: the WoobNav is WoobOS's app alone (Kanto Gear doesn't run there yet), and the
  -- settings are a page of the game's own OPTIONS (src/options_page_ds.lua)
  local ds = generation > 3

  -- the words of STARTER CHOICE's card and the first-run setup (lang/*.lua, LANGUAGE)
  local makeI18n = loadSibling(mod, "src/i18n.lua", true)
  local T = makeI18n and makeI18n({ read = function(path) return mod:read(path) end,
    log = function(fmt, ...) mod.log:warn(fmt, ...) end })
  if T then
    local function language()
      local okL, v = pcall(function() return mod.options:get("language") end)
      return okL and type(v) == "string" and v or "en"
    end
    T.set(language())
    mod.events:on("mod.options_changed", function(ev)
      if type(ev) == "table" and ev.mod == mod.id and ev.key == "language" then T.set(language()) end
    end)
  end

  -- the look the setup and the starter screens share (optional: without it neither draws anything)
  local makeLook = loadSibling(mod, "src/look/init.lua", true)
  local Look = makeLook and makeLook({ mod = mod, load = function(name) return loadSibling(mod, name, true) end })

  -- STARTER CHOICE: the starter screen's region card (optional: missing or broken, the game's
  -- own three starters)
  local StarterChoice
  local makeStarterChoice = Starters and loadSibling(mod, "src/starter_choice/init.lua", true)
  if makeStarterChoice then
    local ok, result = pcall(makeStarterChoice, { mod = mod, Config = Config, Runtime = Runtime,
      Starters = Starters, T = T, Trainers = Trainers, Rng = Rng, Look = Look,
      load = function(name) return loadSibling(mod, name, true) end })
    if ok then StarterChoice = result else mod.log:warn("STARTER CHOICE is off: %s", tostring(result)) end
  end

  -- the first-run setup: a new save's guided pick of the key options (optional: missing or
  -- broken, everything stays in the Mod Manager)
  local Setup
  local makeSetup = loadSibling(mod, "src/setup/init.lua", true)
  if makeSetup then
    local ok, result = pcall(makeSetup, { mod = mod, Config = Config, T = T, schema = schema, Look = Look,
      load = function(name) return loadSibling(mod, name, true) end })
    if ok then Setup = result else mod.log:warn("the first-run setup is off: %s", tostring(result)) end
  end

  makeApi({ mod = mod, Runtime = Runtime, Config = Config, Trainers = Trainers,
            StarterChoice = StarterChoice, Setup = Setup })
  -- the WoobNav as a WoobOS app, where Kanto Gear can't show it (optional, as below)
  local function recordOf(id) return Runtime.registry.get("pokemon", id) end
  local function woobPad(inGear)
    local function sub(name) return loadSibling(mod, "src/woobnav/" .. name .. ".lua", true) end
    local makePad, makeInfo, makeHere = sub("pad"), sub("info"), sub("here")
    if not (T and Rates and makePad and makeInfo and makeHere) then return end
    local ok, err = pcall(function()
      local Info = makeInfo({ mod = mod, T = T, recordOf = recordOf, profileOf = function(id)
        local okP, p = pcall(mod.exports.profileOf, id)
        return okP and p or nil
      end })
      mod.exports._woobpad = makePad({ mod = mod, T = T, Rates = Rates, Info = Info, makeHere = makeHere,
        recordOf = recordOf, inGear = inGear })
    end)
    if not ok then mod.log:warn("WoobNav: the WoobPad app is off: %s", tostring(err)) end
  end

  if ds then
    local makePage = loadSibling(mod, "src/options_page_ds.lua", true)
    if makePage then
      local ok, err = pcall(function()
        makePage({ mod = mod, Config = Config, schema = schema }).install()
      end)
      if not ok then mod.log:warn("the OPTIONS page is off: %s", tostring(err)) end
    end
    woobPad(function() return false end)
    return
  end
  -- a WOOBLESPAWNS row on the game's OPTION screen that opens this mod's
  -- settings page (optional: missing or broken, the Mod Manager still has it)
  local makeShortcut = loadSibling(mod, "src/options_shortcut.lua", true)
  if makeShortcut then
    local ok, err = pcall(function() makeShortcut({ mod = mod }).install() end)
    if not ok then mod.log:warn("OPTION shortcut is off: %s", tostring(err)) end
  end
  -- Gen 3's Pokedex AREA page reads the generated tables (src/dex_area.lua)
  if makeDexArea then makeDexArea({ mod = mod, Runtime = Runtime })() end
  -- the WoobNav, a Kanto Gear app (optional: without the Gear, or broken, nothing changes)
  local makeWoobNav = loadSibling(mod, "src/woobnav/init.lua", true)
  local WoobNav
  if makeWoobNav then
    local ok, err = pcall(makeWoobNav, { mod = mod, Rates = Rates, recordOf = recordOf,
      load = function(name) return loadSibling(mod, name, true) end })
    if not ok then mod.log:warn("WoobNav is off: %s", tostring(err)) else WoobNav = err end
  end
  woobPad(function() return WoobNav ~= nil and WoobNav.registered == true end)
end
