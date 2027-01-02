-- Runtime wiring: the per-save seed, the generated-table cache, the three
-- encounter hooks, and live_sync (src/live_sync.lua).
--
-- Most of what the engine rolls on is read from the running game through
-- mod.content (the merged, frozen registries): encounter tables, Super Rod
-- groups, map order, map tilesets and the species registry. The
-- redistributed tables are handed to the engine per roll through the hooks,
-- so switching MODERN SPAWNS off is immediate there.
--
-- Separately, live_sync ALSO writes the generated species directly into the
-- running game's own data (game.data.encounters / gen2Encounters /
-- gen3Encounters, Gen 1's Super Rod groups) -- restorable, species only,
-- never mechanics -- for a mod that reads those tables itself instead of
-- going through encounter.roll/encounter.table (a wild-encounter guide, for
-- instance). See src/live_sync.lua for exactly what, when and how OFF
-- restores it.
--
-- Hook priority: every wrapper sits INNERMOST (lowest priority), right next
-- to the engine's own roll. An outer mod can still suppress an encounter
-- (return nil) or post-process the result (encounter.species); the table the
-- engine finally rolls on is this mod's while it is active.
--
-- SPAWN MODE decides how often a map's roster is drawn, always from the one
-- per-save seed:
--   seeded  every map generated once, in map order, for the playthrough
--   map     the entered map is generated again on every entry (nonce =
--           its visit count this session), with a session-long history
--   random  the engine rolls the game's own table; encounter.species then
--           swaps the rolled slot's species for a fresh draw (nonce = the
--           session's encounter count)
--   complete  like seeded, but every role also holds a pool (every species
--           under the cap is in one); encounter.species draws the rolled
--           slot's species from its pool

return function(deps)
  local mod, Config, Generator, SpeciesPool, MapContext, Rng =
    deps.mod, deps.Config, deps.Generator, deps.SpeciesPool, deps.MapContext, deps.Rng
  local profiles = deps.profiles
  -- TIME OF DAY SPAWNS: data/time_of_day.lua (which species keep to the day or
  -- the night) and src/clock.lua; without either the option acts as OFF
  local timeData = deps.timeOfDay
  local TOD_VERSION = timeData and timeData.version or 0
  local log = mod.log

  local HOOK_PRIORITY = -100
  local Chain = deps.Chain
  local SEED_KEY = "seed"
  local DATA_VERSION = profiles and profiles.version or 0

  local Runtime = {}
  -- the map the player last entered (map.entered), for the WoobNav
  local currentMap
  -- per-map odds (src/rates.lua), for exports.encounters
  local Rates = deps.Rates
  local pool, poolMaxGen, poolGens
  local cache = { key = nil, tables = nil }       -- seeded: every map
  local visits = {}                                -- map mode: entries per map
  local visitTables = {}                           -- map mode: [mapId] = { key, result }
  local memory = Generator.newMemory()             -- map/random: session history
  local encounterCount = 0                         -- random: draws this session
  local speciesIndex                               -- dex area: species -> maps
  local warned = {}

  local function warnOnce(key, fmt, ...)
    if warned[key] then return end
    warned[key] = true
    log:warn(fmt, ...)
  end

  -- ------------------------------------------------------------- world

  -- (src/content.lua: mod.content's records, in the engine's own spelling)
  local Content = deps.makeContent(mod)
  local registryGet, registryIds = Content.get, Content.ids

  -- One id per species. On Gen 3 the engine makes a cart species' id from its name, so once the
  -- species pack is read again a renamed one (a translation mod: WEEDLE, ASPICOT) is listed under
  -- its new name as well as the id it was patched or registered with, and the cart's own slots
  -- name it by the new one. The id that is not just its present name is kept, the patched or
  -- registered one: the same whenever this is read, so a seed's tables are the same in every
  -- language.
  local generation = tonumber(mod.generation) or 1
  local idOfSlot, oneIds
  local function readSpecies()
    if oneIds then return end
    local ids, slots, keep = registryIds("pokemon"), {}, {}
    local function named(id, rec)
      local name = type(rec.name) == "string" and rec.name:upper():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
      return name == id
    end
    for i, id in ipairs(ids) do
      local rec = registryGet("pokemon", id)
      slots[i] = type(rec) == "table" and tonumber(rec.index) or false
      if slots[i] and (keep[slots[i]] == nil or not named(id, rec)) then keep[slots[i]] = id end
    end
    local out = {}
    for i, id in ipairs(ids) do
      if not slots[i] or keep[slots[i]] == id then out[#out + 1] = id end
    end
    if #out == 0 then return end
    idOfSlot, oneIds = keep, out
  end
  local function speciesIds()
    if generation ~= 3 then return registryIds("pokemon") end
    readSpecies()
    return oneIds or {}
  end
  -- any id the registry knows a species by -> the one kept for it
  local function canonicalSpecies(id)
    if generation ~= 3 or type(id) ~= "string" then return Content.speciesId(id) end
    readSpecies()
    local rec = registryGet("pokemon", id)
    local slot = type(rec) == "table" and tonumber(rec.index)
    return slot and idOfSlot and idOfSlot[slot] or id
  end

  -- The species mod for this game: national_dex (Red..Crystal),
  -- national_dex_gen3 (Gen 3). Read for evolutionsOf.
  local function nationalDexExports()
    for _, id in ipairs({ "national_dex", "national_dex_gen3" }) do
      local ok, found = pcall(function() return mod:find(id) end)
      if ok and type(found) == "table" and type(found.exports) == "table"
        and type(found.exports.evolutionsOf) == "function" then
        return found.exports
      end
    end
    return nil
  end

  -- The game's shapes (tables, hooks, save) live in an adapter per
  -- generation: src/adapters/gen1.lua (Red/Blue/Yellow) and gen2.lua
  -- (Gold/Silver/Crystal). Everything below them is shared.
  local makeAdapter = deps.adapters[generation] or deps.adapters[1]
  local world = makeAdapter({ get = registryGet, ids = registryIds, speciesId = canonicalSpecies },
                            MapContext, mod)
  local Clock = deps.makeClock and deps.makeClock({ mod = mod, generation = generation })
  -- (HeartGold's rolls do not say what time they were made at; Black's grass has no hours)
  if generation == 4 and Clock then world.now = Clock.slotTime end

  function world.species()
    local out = {}
    for _, id in ipairs(speciesIds()) do
      local record = registryGet("pokemon", id)
      if type(record) == "table" then
        if record.id == nil or (generation == 3 and record.id ~= id) then
          -- registries key by id; a record may omit its own (or, on Gen 3, carry its new name's)
          local copy = {}
          for k, v in pairs(record) do copy[k] = v end
          copy.id = id
          record = copy
        end
        if generation == 3 and type(record.evolutions) == "table" then
          -- (an evolution names its target by the id of the moment)
          local steps, moved = {}, false
          for i, evo in ipairs(record.evolutions) do
            local to = type(evo) == "table" and canonicalSpecies(evo.species)
            if to and to ~= evo.species then
              local step = {}
              for k, v in pairs(evo) do step[k] = v end
              step.species = to
              evo, moved = step, true
            end
            steps[i] = evo
          end
          if moved then
            local copy = {}
            for k, v in pairs(record) do copy[k] = v end
            copy.evolutions = steps
            record = copy
          end
        end
        out[#out + 1] = record
      end
    end
    return out
  end

  function world.hasSpecies(id)
    return type(id) == "string" and registryGet("pokemon", id) ~= nil
  end

  -- Whether the loaded save owns a species (the adapter knows where each
  -- generation records it). mod.game is re-read on every touch (the save is
  -- replaced on NEW GAME / CONTINUE). Unknown -- no game or no save -- reads
  -- as not owned.
  local ownedIn = world.owned -- the adapter's owned(game, id)
  function world.owned(id)
    local ok, owned = pcall(function() return ownedIn(mod.game, id) end)
    return ok and owned == true
  end

  -- Whether the loaded save has beaten the League (the LEGENDARIES roll waits
  -- for it). Unknown reads as not yet.
  local clearedIn = world.leagueCleared -- the adapter's leagueCleared(game)
  function world.leagueCleared()
    local ok, cleared = pcall(clearedIn, mod.game)
    return ok and cleared == true
  end

  Runtime.world = world
  -- the merged registries, for TRAINER TEAMS' adapters (src/adapters/trainers_gen*.lua)
  Runtime.registry = { get = registryGet, speciesId = canonicalSpecies,
                       ids = function(name) return name == "pokemon" and speciesIds() or registryIds(name) end }

  -- -------------------------------------------------------------- pool

  function Runtime.pool()
    if pool then return pool end
    local dex = nationalDexExports()
    world.evolutionOf = dex and type(dex.evolutionsOf) == "function"
      and dex.evolutionsOf or nil
    -- WoobleDex's forms (regional forms spawn on Red to Crystal only with it: SpeciesPool.build)
    local okW, wooble = pcall(function() return mod:find("national_dex_gen3") end)
    world.woobleDexForms = okW and type(wooble) == "table"
    local ok, result = pcall(SpeciesPool.build, world, profiles, Config.generationOfDex, timeData)
    if not ok then
      warnOnce("pool", "candidate pool failed to build (%s) -- wild tables "
        .. "stay as the game has them", tostring(result))
      return nil
    end
    pool = result
    poolMaxGen, poolGens = 1, {}
    for _, c in ipairs(pool.list) do
      if c.gen > poolMaxGen then poolMaxGen = c.gen end
      poolGens[c.gen] = true
    end
    return pool
  end

  -- ------------------------------------------------------------ seed

  local function randomInt(lo, hi)
    local ok, value = pcall(function() return love.math.random(lo, hi) end)
    if ok and tonumber(value) then return value end
    return lo + (os.time() + math.floor(os.clock() * 1e6)) % (hi - lo + 1)
  end

  -- Drops every generated table and the session history, so the next roll
  -- draws from the current seed/settings. The seed itself is untouched.
  local homesCache = { key = nil, homes = nil }   -- legendary homes

  local invalidateListeners = {}
  function Runtime.invalidate()
    cache.key, cache.tables = nil, nil
    visitTables = {}
    memory = Generator.newMemory()
    homesCache.key, homesCache.homes = nil, nil
    speciesIndex = nil
    Content.forget()
    for _, fn in ipairs(invalidateListeners) do pcall(fn) end
  end

  -- TRAINER TEAMS drops its plans whenever the wild tables are dropped (seed
  -- change, save loaded/created, checkpoint restored, an option changed).
  function Runtime.onInvalidate(fn)
    invalidateListeners[#invalidateListeners + 1] = fn
  end

  -- The Mod Manager's SEED row shows the `seed` OPTION, which is global,
  -- while the real seed lives in the save. Mirror the save's seed into the
  -- option whenever it is created or changes, so the row always reads the
  -- loaded save's seed. Config.write needs the live game (mod.game) and
  -- raises no event, so this never loops back into the change handler.
  -- `seed_shown` (no row of its own) is what was mirrored last, which tells a
  -- seed typed in the launcher from a mirrored one (adoptLauncherSeed).
  local function syncSeedOption(seed)
    pcall(function() Config.write(mod, mod.game, { seed = seed, seed_shown = seed }) end)
  end

  -- The per-save seed as a string. A save that has none gets one; a numeric
  -- seed written by 0.1.0 reads back as its digits and hashes identically.
  function Runtime.seed()
    local seed = Config.normalizeSeed(mod.save:get(SEED_KEY))
    if seed then return seed end
    seed = Config.newSeed(randomInt)
    mod.save:set(SEED_KEY, seed)
    syncSeedOption(seed)
    return seed
  end

  -- Replace the save's seed (typed by the player, or from another mod).
  -- Returns the stored seed, or nil for an empty value.
  function Runtime.setSeed(value)
    local seed = Config.normalizeSeed(value)
    if not seed then return nil end
    seed = seed:sub(1, Config.SEED_MAX_LEN)
    mod.save:set(SEED_KEY, seed)
    Runtime.invalidate()
    syncSeedOption(seed)
    return seed
  end

  function Runtime.rerollSeed()
    local current, seed = Runtime.seed(), nil
    repeat seed = Config.newSeed(randomInt) until seed ~= current
    return Runtime.setSeed(seed)
  end

  -- HeartGold has no Mod Manager in the game: its options are set in the launcher and there is no
  -- mod.options_changed. So SEED and REROLL SEED are taken up when an adventure opens: a SEED other
  -- than the one last shown there was typed by the player and becomes this save's. One never shown
  -- (options from before this, or typed before the first adventure) counts only for a new
  -- adventure or a save with no seed yet.
  local function adoptLauncherSeed(fresh)
    local ok, options = pcall(function() return mod.game.mods.modOptions[mod.id] end)
    if not ok or type(options) ~= "table" then return end
    local function clean(value)
      local seed = Config.normalizeSeed(value)
      return seed and seed:sub(1, Config.SEED_MAX_LEN)
    end
    local typed, shown = clean(options.seed), clean(options.seed_shown)
    local reroll = options.reroll_seed == "reroll"
    if typed and typed ~= shown and (shown or fresh or not clean(mod.save:get(SEED_KEY))) then
      Runtime.setSeed(typed)
    elseif reroll then
      Runtime.rerollSeed()
    end
    if reroll then pcall(function() Config.write(mod, mod.game, "reroll_seed", "idle") end) end
  end

  -- --------------------------------------------------------- activity

  -- The generations GENERATIONS picked that have registered species, as a
  -- Config.genSet ({ has, list, max, key }), whatever MODERN SPAWNS says; nil
  -- when none has (no species at all, CUSTOM with every generation OFF, or
  -- only generations no species mod has added). Its key is "N" for Gen 1-N,
  -- exactly the old min(cap, highest registered) -- so no existing setting's
  -- tables or teams drift. TRAINER TEAMS uses it too.
  function Runtime.registeredGenerations()
    local p = Runtime.pool()
    if not p or #p.list == 0 then return nil end
    local picked, set, missing = Config.generations(mod), {}, {}
    for g in pairs(picked) do
      if poolGens[g] then set[g] = true else missing[#missing + 1] = g end
    end
    if #missing > 0 then
      table.sort(missing)
      warnOnce("pool_below_cap", "GENERATIONS includes Gen %s but no species of %s registered "
        .. "-- a species mod (national_dex, national_dex_gen3) adds more", table.concat(missing, ", "),
        #missing == 1 and "it is" or "them are")
    end
    local gs = Config.genSet(set)
    if not gs then
      warnOnce("no_generations", "GENERATIONS leaves no generation with registered species "
        .. "(CUSTOM with every generation OFF?) -- wild tables stay as the game has them")
    end
    return gs
  end

  -- The generation set in force for wild spawns: nil means "leave the
  -- runtime tables alone" (MODERN SPAWNS off, no species registered at all,
  -- or no picked generation has any).
  function Runtime.effectiveGenerations()
    if not Config.enabled(mod) then return nil end
    -- the cart's own species are enough (Red's 151, Emerald's 386): a species mod only widens
    -- the pool. GEN 1 shuffles Gen 1 like any other setting; MODERN SPAWNS OFF is the way back
    -- to the game's own tables.
    return Runtime.registeredGenerations()
  end

  -- The highest generation in force, or nil when inactive.
  function Runtime.effectiveGeneration()
    local gs = Runtime.effectiveGenerations()
    return gs and gs.max or nil
  end

  function Runtime.isActive()
    return Runtime.effectiveGeneration() ~= nil
  end

  -- The highest generation among the registered species (whatever MODERN
  -- SPAWNS says), and the profile data version: TRAINER TEAMS' cap and key.
  function Runtime.poolMaxGeneration()
    if not Runtime.pool() then return nil end
    return poolMaxGen
  end

  function Runtime.dataVersion()
    return DATA_VERSION
  end

  function Runtime.spawnMode()
    return Config.spawnMode(mod)
  end

  -- ------------------------------------------------------- time of day

  -- TIME OF DAY SPAWNS in force: "off" | "prefer" | "strict" ("off" without
  -- the day/night data or the clock).
  local function todMode()
    if not (Clock and timeData) then return "off" end
    return Config.timeOfDay(mod)
  end
  Runtime.timeOfDay = todMode

  -- "day" | "night" for an encounter's ctx (nil: now), or nil while OFF. The
  -- answer is kept per ctx, so a roll and the species hook after it agree
  -- even when the clock turns between them.
  local periodMemo = setmetatable({}, { __mode = "k" })
  local function periodFor(ctx)
    if todMode() == "off" then return nil end
    if type(ctx) ~= "table" then return Clock.period(nil) end
    local period = periodMemo[ctx]
    if not period then
      period = Clock.period(ctx)
      periodMemo[ctx] = period
    end
    return period
  end

  -- A caller's period argument ("day"/"night"), else the one in force now;
  -- nil while OFF, whatever the caller asked (there is one roster then).
  local function periodOrNow(period)
    if todMode() == "off" then return nil end
    if period == "day" or period == "night" then return period end
    return periodFor(nil)
  end

  -- The clock's period whatever the option says (exports.period).
  function Runtime.period()
    if not Clock then return nil end
    local ok, period = pcall(Clock.period, nil)
    return ok and period or nil
  end

  -- gs: a Config.genSet. maxGen carries its key into every RNG hash (the
  -- generator compares with gens).
  local function context(gs, seed, only)
    local tod = todMode()
    return {
      world = world, pool = Runtime.pool(), seed = seed, maxGen = gs.key, gens = gs.has,
      config = Config.SpawnConfig, dataVersion = DATA_VERSION,
      MapContext = MapContext, Rng = Rng,
      selection = Config.SpawnConfig.selection[Config.spawnMode(mod)],
      timeOfDay = tod ~= "off" and tod or nil, only = only,
    }
  end

  -- the cache-key part of TIME OF DAY SPAWNS: nothing while OFF, so every
  -- key (and table) stays what it was before the option existed
  local function todKey()
    local tod = todMode()
    if tod == "off" then return nil end
    return tod .. ":" .. TOD_VERSION
  end

  local function announce(gs, seed)
    pcall(function()
      local list = {}
      for i, g in ipairs(gs.list) do list[i] = g end
      mod.events:emit("mod." .. mod.id .. ".tables_changed",
        { maxGeneration = gs.max, generations = list, seed = seed, mode = Config.spawnMode(mod),
          timeOfDay = todMode() })
    end)
  end

  -- SEEDED: every map, generated once per (seed, cap, data version).
  -- COMPLETE DEX: the same, plus every role's pool (Generator.buildAtlas).
  function Runtime.tables()
    local gen = Runtime.effectiveGenerations()
    if not gen then return nil end
    local seed = Runtime.seed()
    local complete = Config.spawnMode(mod) == "complete"
    local key = table.concat({ seed, gen.key, DATA_VERSION, complete and "complete" or "seeded",
                               todKey() }, ":")
    if cache.key == key then return cache.tables end
    local build = complete and Generator.buildAtlas or Generator.buildAll
    local ok, result = pcall(build, context(gen, seed))
    if not ok then
      warnOnce("generate", "table generation failed (%s) -- wild tables stay "
        .. "as the game has them", tostring(result))
      return nil
    end
    cache.key, cache.tables = key, result
    announce(gen, seed)
    return result
  end

  -- EVERY MAP: the map as generated for its current visit.
  local function visitEntry(mapId, gen, seed)
    local visit = visits[mapId] or 0
    local key = table.concat({ seed, gen.key, DATA_VERSION, visit, todKey() }, ":")
    local held = visitTables[mapId]
    if held and held.key == key then return held.result end
    local ok, result = pcall(Generator.buildMap, context(gen, seed), mapId,
                             memory, "visit:" .. visit)
    if not ok then
      warnOnce("generate", "table generation failed (%s) -- wild tables stay "
        .. "as the game has them", tostring(result))
      return nil
    end
    visitTables[mapId] = { key = key, result = result }
    speciesIndex = nil
    announce(gen, seed)
    return result
  end

  -- Black / White: several zones are copies of one place (the adapter's sharedMap) and are one map
  -- to everything below; any other id is its own.
  local function sharedMap(mapId)
    return world.sharedMap and type(mapId) == "string" and world.sharedMap(mapId) or mapId
  end

  -- The fixed generated entry for a map under the current mode, or nil
  -- (inactive, no wild data, or RANDOM, which has no fixed table).
  local function entryFor(mapId)
    local gen = Runtime.effectiveGenerations()
    if not gen or type(mapId) ~= "string" then return nil end
    mapId = sharedMap(mapId)
    local mode = Config.spawnMode(mod)
    if mode == "random" then return nil end
    if mode == "map" then return visitEntry(mapId, gen, Runtime.seed()) end
    local tables = Runtime.tables()
    return tables and tables[mapId]
  end

  -- The generated table kind an API/preview terrain refers to. Fishing is
  -- "superRod" on Gen 1 and the Super Rod's "fish.super" on Gen 2.
  local function kindOf(terrain)
    if world.kindOfTerrain then
      local kind = world.kindOfTerrain(terrain)
      if kind then return kind end
    end
    if terrain == "water" then return "water" end
    if terrain == "superRod" or terrain == "fish" then
      return world.generation == 2 and "fish.super" or "superRod"
    end
    if terrain == "fish.good" or terrain == "fish.super" then return terrain end
    return "grass" -- grass and indoor (cave floors) share the grass table
  end

  -- A generated table (generator shape), only when every species in it is
  -- registered (the engine's wild-battle setup has no guard for an unknown id).
  local function checked(def)
    if type(def) ~= "table" or type(def.slots) ~= "table" then return nil end
    for _, slot in ipairs(def.slots) do
      if not world.hasSpecies(slot.species) then return nil end
    end
    return def
  end

  -- `period` "night" reads TIME OF DAY SPAWNS' night roster when the map has
  -- one; any other value (and every table with a time per slot: Gen 2 grass)
  -- the day roster, which is the only one while OFF.
  local function generated(mapId, kind, period)
    local entry = entryFor(mapId)
    if not entry then return nil end
    local def = period == "night" and entry.night and entry.night[kind] or entry[kind]
    return checked(def)
  end

  -- The running game's own shape of a generated table (Gen 1 { rate, slots,
  -- buckets? } or a Super Rod list; Gen 2 grass { rates, slots = {MORN,
  -- DAY, NITE} }, water { rate, slots }, fish rows). With TIME OF DAY SPAWNS,
  -- the roster for `period` ("day"/"night"), by default the one in force now.
  function Runtime.tableFor(mapId, terrain, period)
    local kind = kindOf(terrain)
    local def = generated(mapId, kind, periodOrNow(period))
    return def and world.assemble(mapId, kind, def) or nil
  end

  function Runtime.explain(mapId, terrain, period)
    local entry = entryFor(mapId)
    if not entry then return nil end
    local kind = kindOf(terrain)
    if periodOrNow(period) == "night" and entry.night and entry.night.explain[kind] then
      return entry.night.explain[kind]
    end
    return entry.explain[kind]
  end

  -- RANDOM: a one-off generation of the map for this draw only; it is not
  -- remembered as a visit, so it never shifts another map's history. With TIME
  -- OF DAY SPAWNS, a roster for `period` alone.
  local function randomDraw(mapId, period)
    local gen = Runtime.effectiveGenerations()
    if not gen or Config.spawnMode(mod) ~= "random" then return nil end
    encounterCount = encounterCount + 1
    local ok, result = pcall(Generator.buildMap, context(gen, Runtime.seed(), period),
                             mapId, memory, "encounter:" .. encounterCount, false)
    if ok then return result end
    warnOnce("generate", "table generation failed (%s) -- wild encounters stay "
      .. "as the game has them", tostring(result))
    return nil
  end

  -- The slot the engine just rolled. When the roll could have come from several (a table whose
  -- slots all held one species, levels overlapping), one is picked by the cart's own odds, from
  -- the save's seed, so every slot's species turns up as often as its slot does.
  local slotDraws = 0
  local function rolledSlot(mapId, kind, ctx, rolled)
    if not world.slotCandidates then return world.slotIndex(mapId, kind, ctx, rolled) end
    local list = world.slotCandidates(mapId, kind, ctx, rolled) or {}
    if #list <= 1 then return list[1] end
    local odds = world.slotWeights and world.slotWeights(kind, mapId) or {}
    local weights = {}
    for i, index in ipairs(list) do weights[i] = odds[index] or 1 end
    slotDraws = slotDraws + 1
    -- (the count goes before the words: last, as in poolPick, the two draws would move in step
    -- and one species of a pool would come up more often than its share)
    local rng = Rng.new(Rng.hash(Runtime.seed(), "slot", slotDraws, mapId, kind))
    return list[rng:weighted(weights) or 1]
  end

  -- RANDOM: the species a fresh draw puts in the slot the engine just rolled
  -- (the adapter maps the roll back to a slot of the game's own table), or nil.
  local function randomSpecies(mapId, kind, ctx, rolled)
    local index = rolledSlot(mapId, kind, ctx, rolled)
    if not index then return nil end
    local draw = randomDraw(mapId, periodFor(ctx))
    local fresh = draw and checked(draw[kind])
    return fresh and fresh.slots[index] and fresh.slots[index].species or nil
  end

  -- COMPLETE DEX: the pool behind each slot of a generated table, or nil.
  local function poolsOf(mapId, kind)
    if Config.spawnMode(mod) ~= "complete" then return nil end
    local entry = entryFor(mapId)
    return entry and entry.pools and entry.pools[kind] or nil
  end

  -- TIME OF DAY SPAWNS: how likely a pool species is drawn at `period`
  -- (SpawnConfig.time_of_day): `off_hours` when it is out at that time or
  -- keeps no time, 1 at the other time, 0 under STRICT when it only comes out
  -- at the other time. A look (Rotom's appliances) counts as its base species.
  local lookBase
  local function todWeight(id, period)
    local rules = Config.SpawnConfig.time_of_day
    if not lookBase then
      lookBase = {}
      for _, c in ipairs(pool and pool.list or {}) do
        for _, v in ipairs(c.variants or {}) do lookBase[v] = c.id end
      end
    end
    local c = pool and (pool.byId[id] or pool.byId[lookBase[id]])
    if not (c and c.tod) or c.tod == period then return rules.off_hours end
    if c.todOnly and todMode() == "strict" then return 0 end
    return 1
  end

  -- COMPLETE DEX's pools for a terrain: { [slot] = { species ids } }. With TIME
  -- OF DAY SPAWNS, what each slot can turn into at `period` (default: now),
  -- that period's primary first.
  function Runtime.poolFor(mapId, terrain, period)
    local kind = kindOf(terrain)
    local pools = poolsOf(mapId, kind)
    if not pools or todMode() == "off" then return pools end
    period = periodOrNow(period)
    local def = generated(mapId, kind, period)
    local out = {}
    for index, list in pairs(pools) do
      local primary = def and def.slots[index] and def.slots[index].species
      local filtered = {}
      for _, id in ipairs(list) do
        if todWeight(id, period) > 0 then
          if id == primary then table.insert(filtered, 1, id) else filtered[#filtered + 1] = id end
        end
      end
      out[index] = filtered
    end
    return out
  end

  -- ------------------------------------------------- area rates (WoobNav)

  -- What each table kind is to a player: how it is met.
  local METHOD = {
    grass = "grass", land = "grass", water = "surf", superRod = "super",
    ["fish.old"] = "old", ["fish.good"] = "good", ["fish.super"] = "super", rocks = "rock",
    -- Black / White (on a cave floor and on a bridge the adapter says so itself: entry.method)
    darkGrass = "dark", rustlingGrass = "rustle", ripplingWater = "ripple", fishing = "super",
    ripplingFishing = "rippleRod",
  }
  local METHOD_ORDER = { grass = 1, cave = 1, dark = 1.1, rustle = 1.2, dust = 1.2, shadow = 1.2, surf = 2,
                         ripple = 2.1, old = 3, good = 4, super = 5, rippleRod = 5.1, rock = 6 }

  -- The player's map: the last map.entered (the id the hooks see), else the
  -- engine's live position (a Gen 1 checkpoint load enters no map), made
  -- canonical where the adapter names maps by several aliases.
  function Runtime.currentMap()
    local id = currentMap
    if id == nil then
      local ok, here = pcall(function() return mod.world:current() end)
      id = ok and type(here) == "table" and here.mapId or nil
    end
    if id ~= nil and world.canonicalMap then id = world.canonicalMap(id) or id end
    return id
  end

  function Runtime.areaName(mapId)
    if mapId == nil then return nil end
    if world.mapName then
      local ok, name = pcall(world.mapName, mapId)
      if ok and type(name) == "string" then return name end
    end
    return (tostring(mapId):gsub("_", " "))
  end

  -- Every species on a map with how likely it is, method by method, under the
  -- current settings (exports.encounters). Read only: it reads the same
  -- cached tables the hooks roll, and never draws, counts a visit or touches
  -- generator memory.
  --   opts.period  "day" | "night" (TIME OF DAY SPAWNS; default now)
  --   opts.time    Gen 2 grass: "MORN" | "DAY" | "NITE" | "all" (default now)
  -- -> { mapId, name, active, random, mode, period, time, sections = {
  --        { method, kind, time?, rate, mons = { { id, chance, minLevel, maxLevel, pooled } } } },
  --      rare = { { id, category, method, odds } } }
  -- `only` (a table kind): that table's sections alone, Black / White's in every season.
  function Runtime.encountersAt(mapId, opts, only)
    opts = opts or {}
    mapId = mapId or Runtime.currentMap()
    if mapId == nil or not Rates then return nil end
    if world.canonicalMap then mapId = world.canonicalMap(mapId) or mapId end
    local active = Runtime.isActive()
    local mode = Config.spawnMode(mod)
    local random = active and mode == "random"
    local period = active and periodOrNow(opts.period) or nil
    local nowTime = Clock and Clock.slotTime and Clock.slotTime() or nil
    local wantTime = opts.time or nowTime
    local out = { mapId = mapId, name = not only and Runtime.areaName(mapId) or nil, active = active, random = random,
                  mode = mode, period = period, time = nowTime,
                  sections = {}, rare = {} }
    local okT, entries = pcall(world.tables, mapId)
    entries = okT and entries or {}
    local fixed = {}
    if world.fixedTables then
      local okF, f = pcall(world.fixedTables, mapId)
      fixed = okF and f or {}
    end
    local baseOf = function(id)
      if not lookBase then todWeight(id, "day") end -- builds lookBase
      return lookBase and lookBase[id]
    end
    local floor = Config.SpawnConfig.complete and Config.SpawnConfig.complete.min_share
    local function push(entry, def, pools, weightOf, time, indices, spareOf)
      local mons = Rates.section({ slots = def.slots, weights = entry.weights, indices = indices,
                                   pools = pools, weightOf = weightOf, floor = floor, spareOf = spareOf,
                                   baseOf = baseOf })
      if #mons == 0 then return end
      local method = entry.method or METHOD[entry.kind] or entry.kind
      if method == "grass" and entry.terrain == "cave" then method = "cave" end
      out.sections[#out.sections + 1] = { method = method, kind = entry.kind, time = time,
                                          rate = def.rate, mons = mons }
    end
    for _, entry in ipairs(entries) do
      local kind = entry.kind
      local skip = random and entry.def ~= nil or only and kind ~= only
      -- Gen 2's rods on a map without water (the generator gives every wild
      -- map its fish group's rods) are not fishable there
      if world.hasWater and (kind == "fish.good" or kind == "fish.super") and not world.hasWater(mapId) then
        skip = true
      end
      -- Black / White: the table as the season has it, or nothing there in this one
      local seasonal = world.defNow and world.defNow(mapId, kind)
      if world.defNow and not seasonal and not only then skip = true end
      if not skip then
        local def = active and generated(mapId, kind, period) or nil
        local pools = def and poolsOf(mapId, kind) or nil
        if def and seasonal then
          local slots = {}
          for i, s in ipairs(def.slots) do
            local own = seasonal.slots[i] or s
            slots[i] = { species = s.species, level = own.level, maxLevel = own.maxLevel }
          end
          def = { rate = seasonal.rate, slots = slots }
        end
        def = def or seasonal or entry.def
        if entry.times then
          -- Gen 2 grass: one flat table, MORN 1-7, DAY 8-14, NITE 15-21
          for _, time in ipairs({ "MORN", "DAY", "NITE" }) do
            if wantTime == "all" or wantTime == time or wantTime == nil then
              local indices = {}
              for i, t in ipairs(entry.times) do
                if t == time then indices[#indices + 1] = i end
              end
              local p = todMode() ~= "off" and (time == "NITE" and "night" or "day") or nil
              local weightOf = pools and p and function(id) return todWeight(id, p) end or nil
              push(entry, def, pools, weightOf, time, indices)
            end
          end
        else
          local weightOf = pools and period and function(id) return todWeight(id, period) end or nil
          local spareOf
          if weightOf then
            local otherDef = generated(mapId, kind, period == "night" and "day" or "night")
            spareOf = function(i) return otherDef and otherDef.slots[i] and otherDef.slots[i].species end
          end
          push(entry, def, pools, weightOf, nil, nil, spareOf)
        end
      end
    end
    for _, entry in ipairs(only and {} or fixed) do push(entry, entry.def, nil, nil, nil, nil) end
    table.sort(out.sections, function(a, b)
      local oa, ob = METHOD_ORDER[a.method] or 9, METHOD_ORDER[b.method] or 9
      if oa ~= ob then return oa < ob end
      local ta = ({ MORN = 1, DAY = 2, NITE = 3 })[a.time or ""] or 0
      local tb = ({ MORN = 1, DAY = 2, NITE = 3 })[b.time or ""] or 0
      return ta < tb
    end)
    -- LEGENDARIES: once the League is beaten, each unowned host may appear
    if active and not random and not only and Config.legendaries(mod) and world.leagueCleared() then
      local homes = Runtime.legendaryHomes()
      for kind, hosts in pairs(homes and homes[sharedMap(mapId)] or {}) do
        for _, host in ipairs(hosts) do
          if world.hasSpecies(host.id) and not world.owned(host.id)
            and not (world.defNow and not world.defNow(mapId, kind)) then
            local method = METHOD[kind] or kind
            for _, entry in ipairs(entries) do
              if entry.kind == kind and entry.method then method = entry.method end
            end
            out.rare[#out.rare + 1] = { id = host.id, category = host.category, method = method,
              odds = Config.legendaryOdds(host.category) }
          end
        end
      end
      table.sort(out.rare, function(a, b)
        if a.odds ~= b.odds then return a.odds < b.odds end
        return tostring(a.id) < tostring(b.id)
      end)
    end
    return out
  end

  -- What the engine's preview (encounter.table) answers: { [species] = weight }
  -- on the game's own scale, or nil to leave it. COMPLETE lists every species
  -- the pools can give, at the odds encountersAt works out: once per pools
  -- (new tables bring new ones), time and period, since a guide asks for the
  -- same maps again and again. Every answer is the caller's own copy.
  local pooledPreviews = setmetatable({}, { __mode = "k" })
  function Runtime.previewOf(ctx)
    if type(ctx) ~= "table" then return nil end
    local mapId = world.canonicalMap and world.canonicalMap(ctx.mapId) or ctx.mapId
    local kind, period = kindOf(ctx.terrain), periodFor(ctx)
    local def = generated(mapId, kind, period)
    if not def then return nil end
    local time = world.previewTime and world.previewTime(period, ctx.opts) or nil
    local pools = Rates and poolsOf(mapId, kind)
    local held = pools and (pooledPreviews[pools] or {})
    local key = tostring(time) .. ":" .. tostring(period)
    local dist = held and held[key]
    if not dist then
      dist = world.distribution(world.assemble(mapId, kind, def), kind, time)
      if not pools then return dist end
      local total = 0
      for _, weight in pairs(dist) do total = total + weight end
      local odds = Runtime.encountersAt(mapId, { period = period, time = time }, kind)
      local section = odds and odds.sections[1]
      if section then
        dist = {}
        for _, m in ipairs(section.mons) do dist[m.id] = m.chance * total / 100 end
      end
      held[key] = dist
      pooledPreviews[pools] = held
    end
    local out = {}
    for id, weight in pairs(dist) do out[id] = weight end
    return out
  end

  -- COMPLETE DEX: one species out of a slot's pool, each equally likely (TIME
  -- OF DAY SPAWNS: weighted by todWeight at `period`; nil when nothing in the
  -- pool may come out now); a species with looks (Rotom's appliances, ...)
  -- shows as itself or one of them. Only registered species are ever answered.
  -- The share of its table (Gen 2 grass: of its time's block) that the slots
  -- drawing from `list` hold, as a fraction; cached per pool list.
  local shareCache = setmetatable({}, { __mode = "k" })
  local function poolShare(mapId, kind, index, list)
    local byIndex = shareCache[list]
    if byIndex and byIndex[index] ~= nil then return byIndex[index] or nil end
    local share = false
    local okT, entries = pcall(world.tables, mapId)
    local pools = poolsOf(mapId, kind)
    for _, e in ipairs(okT and entries or {}) do
      if e.kind == kind and pools then
        local total, mine = 0, 0
        for j, w in ipairs(e.weights or {}) do
          if not (e.times and e.times[j] ~= e.times[index]) then
            total = total + w
            if pools[j] == list then mine = mine + w end
          end
        end
        if total > 0 and mine > 0 then share = mine / total end
      end
    end
    shareCache[list] = byIndex or {}
    shareCache[list][index] = share
    return share or nil
  end

  local completeCount = 0
  local function poolPick(mapId, kind, index, list, period)
    completeCount = completeCount + 1
    local rng = Rng.new(Rng.hash(Runtime.seed(), "complete", mapId, kind, index, completeCount))
    local id
    if period == nil then
      id = list[rng:int(1, #list)]
    else
      local weights, any = {}, false
      for i, sid in ipairs(list) do
        weights[i] = todWeight(sid, period)
        if weights[i] > 0 then any = true end
      end
      if not any then return nil end
      -- the lean never takes anyone under COMPLETE's minimum share (rates.lua)
      local minShare = Config.SpawnConfig.complete and Config.SpawnConfig.complete.min_share
      local share = minShare and Rates and poolShare(mapId, kind, index, list)
      if share then
        -- a small slot's day pick and night pick: the other time's steps aside
        local here = generated(mapId, kind, period)
        local there = generated(mapId, kind, period == "night" and "day" or "night")
        local mine = here and here.slots[index] and here.slots[index].species
        local other = there and there.slots[index] and there.slots[index].species
        local spare
        if other ~= nil and other ~= mine then
          spare = {}
          for i, sid in ipairs(list) do if sid == other then spare[#spare + 1] = i end end
        end
        weights = Rates.floored(weights, minShare / 100 / share, spare)
      end
      id = list[rng:weighted(weights) or 1]
    end
    local c = pool and pool.byId[id]
    if c and (c.variants or c.retiredLooks) then
      local options = { id }
      for _, v in ipairs(c.variants or {}) do options[#options + 1] = v end
      id = options[rng:int(1, #options + (c.retiredLooks or 0))] or id
    end
    return world.hasSpecies(id) and id or nil
  end

  -- COMPLETE DEX: the pool species for the slot the engine just rolled.
  -- The engine rolls the game's own table; the adapter maps the roll back to a slot.
  local function completeSpecies(mapId, kind, ctx, rolled)
    local pools = poolsOf(mapId, kind)
    if not pools then return nil end
    local period = periodFor(ctx)
    local index = rolledSlot(mapId, kind, ctx, rolled)
    local list = index and pools[index]
    return list and #list > 0 and poolPick(mapId, kind, index, list, period) or nil
  end

  -- For consumers that pick species themselves, one pick per call (visible
  -- overworld spawns): the fixed table under SEEDED / EVERY MAP, a fresh
  -- one-off draw under RANDOM, and under COMPLETE DEX the primary table with
  -- each slot drawn from its pool. Same shape as tableFor.
  local drawForImpl
  local drawLogged = {}
  local checkPeriod -- below, with live sync
  -- The first request per map and terrain is logged with what it answered, so a report of
  -- "the visible spawns ignore Modern Spawns" can tell whether the spawning mod asked at all.
  -- With TIME OF DAY SPAWNS, a draw for `period` (default: now).
  function Runtime.drawFor(mapId, terrain, period)
    if checkPeriod then checkPeriod(periodFor(nil)) end
    local result = drawForImpl(mapId, terrain, period)
    local key = tostring(mapId) .. ":" .. tostring(terrain)
    if not drawLogged[key] then
      drawLogged[key] = true
      local species = {}
      for _, s in ipairs(type(result) == "table" and type(result.slots) == "table" and result.slots or {}) do
        species[#species + 1] = tostring(s.species)
      end
      log:info("drawFor %s %s (%s): %s", tostring(mapId), tostring(terrain),
        tostring(Config.spawnMode(mod)), #species > 0 and table.concat(species, " ") or "nothing")
    end
    return result
  end

  drawForImpl = function(mapId, terrain, period)
    period = periodOrNow(period)
    if Config.spawnMode(mod) == "complete" then
      local kind = kindOf(terrain)
      local def = generated(mapId, kind, period)
      local pools = poolsOf(mapId, kind)
      if not (def and pools) then return Runtime.tableFor(mapId, terrain, period) end
      local copy = { rate = def.rate, buckets = def.buckets, slots = {} }
      for i, slot in ipairs(def.slots) do
        local s = { level = slot.level, maxLevel = slot.maxLevel, species = slot.species }
        local list = pools[i]
        if list and #list > 0 then s.species = poolPick(mapId, kind, i, list, period) or s.species end
        copy.slots[i] = s
      end
      return world.assemble(mapId, kind, copy)
    end
    if Config.spawnMode(mod) ~= "random" then return Runtime.tableFor(mapId, terrain, period) end
    local kind = kindOf(terrain)
    local draw = type(mapId) == "string" and randomDraw(mapId, period) or nil
    local def = draw and checked(draw[kind])
    return def and world.assemble(mapId, kind, def) or nil
  end

  -- -------------------------------------------------------- live sync

  -- (HeartGold's registries are frozen, and nothing there reads them for a guide: world.noLiveSync)
  local LiveSync = not world.noLiveSync and deps.makeLiveSync and deps.makeLiveSync({ world = world })

  -- Writes this map's currently generated species into the live game data
  -- (src/live_sync.lua), for a reader that never goes through the hooks.
  -- The same species drawFor would hand a per-pick consumer -- under
  -- RANDOM, one fresh draw, with the same caveat drawFor's own callers get:
  -- it reflects that one draw, not the full distribution.
  local syncedOnce = {}
  -- TIME OF DAY SPAWNS: the period live sync last wrote, the period last seen,
  -- and the map the player is on (EVERY MAP / RANDOM re-sync only that one)
  local syncedPeriod, seenPeriod
  local function liveSyncMap(mapId)
    if not (LiveSync and Runtime.isActive() and type(mapId) == "string") then return end
    if not syncedOnce[mapId] then
      syncedOnce[mapId] = true
      local arrays = world.liveSlots(mapId, world.generation == 3 and "land" or "grass",
        world.generation == 2 and "DAY" or nil)
      log:info("live sync: first write for %s (live table found: %s)", mapId,
        tostring(arrays ~= nil and #arrays or "no"))
    end
    -- the roster in force now (one roster while OFF: period nil)
    local period = periodFor(nil)
    syncedPeriod = period
    -- COMPLETE DEX writes each slot's primary species (one per slot)
    local drawFor = Config.spawnMode(mod) == "complete" and Runtime.tableFor or Runtime.drawFor
    if world.generation == 2 then
      local grass = drawFor(mapId, "grass", period)
      if grass and type(grass.slots) == "table" then
        for _, time in ipairs({ "MORN", "DAY", "NITE" }) do
          local list = grass.slots[time]
          if list then LiveSync.apply(mapId, "grass", time, list) end
        end
      end
      local water = drawFor(mapId, "water", period)
      if water and water.slots then LiveSync.apply(mapId, "water", nil, water.slots) end
      return
    end
    local terrains = world.generation == 3 and { "land", "water" }
      or { "grass", "water", "superRod" }
    for _, terrain in ipairs(terrains) do
      local t = drawFor(mapId, terrain, period)
      -- Gen 1's Super Rod assembles to a bare list, not { slots = ... }.
      local slots = t and (t.slots or t)
      if type(slots) == "table" then LiveSync.apply(mapId, terrain, nil, slots) end
    end
  end

  -- SEEDED only: every map Runtime.tables() has, synced at once. EVERY MAP
  -- and RANDOM have nothing fixed to sync ahead of a visit; map.entered
  -- (Runtime.install) covers those as the player reaches them instead.
  local function liveSyncAll()
    local mode = Config.spawnMode(mod)
    if world.noLiveSync then return end
    if not (LiveSync and Runtime.isActive() and (mode == "seeded" or mode == "complete")) then
      log:info("live sync: skipped (module %s, active %s, spawn mode %s) -- "
        .. "only SEEDED syncs every map up front; other modes sync per map entered",
        tostring(LiveSync ~= nil), tostring(Runtime.isActive()),
        tostring(Config.spawnMode(mod)))
      return
    end
    local tables = Runtime.tables()
    if not tables then return end
    local maps = 0
    for mapId in pairs(tables) do liveSyncMap(mapId) maps = maps + 1 end
    -- One line per sync so a report of "the guide still shows vanilla" can be
    -- told apart: did live sync run, and is the table it wrote the one the
    -- engine itself rolls on (Gen 3 re-creates Encounters._tables on reload).
    local engineTable
    if world.generation == 3 then
      local ok, Enc = pcall(require, "src.core.game3.encounters")
      local data = mod.game and mod.game.data
      engineTable = ok and type(Enc) == "table" and data
        and (data.gen3Encounters == Enc._tables) or "unknown"
    end
    log:info("live sync: %d maps written (game.data is the engine's own table: %s)",
      maps, tostring(engineTable))
  end

  -- TIME OF DAY SPAWNS: the clock turned (or the clock source changed). Tells
  -- other mods (mod.modern_spawns.period_changed { period, previous }) and
  -- re-writes live sync's tables for the new period. Gen 3 re-reads its live
  -- tables on every roll, so this runs in the roll hook before the engine
  -- rolls. A no-op while OFF (period nil).
  checkPeriod = function(period)
    if not period then return end
    local previous = seenPeriod
    seenPeriod = period
    if previous and previous ~= period then
      pcall(function()
        mod.events:emit("mod." .. mod.id .. ".period_changed",
          { period = period, previous = previous })
      end)
    end
    if LiveSync and syncedPeriod and syncedPeriod ~= period then
      syncedPeriod = period -- before re-syncing: the writes below ask drawFor, which checks again
      LiveSync.restore()
      local mode = Config.spawnMode(mod)
      if mode == "seeded" or mode == "complete" then
        liveSyncAll()
      elseif currentMap then
        liveSyncMap(currentMap)
      end
    end
  end

  -- Tests (and exports._pinPeriod) pin the clock's period; nil follows it again.
  function Runtime.pinPeriod(period)
    if Clock then Clock.pin(period) end
    checkPeriod(periodFor(nil))
  end

  -- -------------------------------------------------------- legendaries

  -- Home maps for every legendary/mythical/Ultra Beast under the current cap, or nil
  -- when inactive. Independent of seed and SPAWN MODE.
  function Runtime.legendaryHomes()
    local gen = Runtime.effectiveGenerations()
    if not gen then return nil end
    -- COMPLETE DEX guarantees every legendary/mythical/Ultra Beast a home
    local complete = Config.spawnMode(mod) == "complete"
    local key = gen.key .. ":" .. DATA_VERSION .. (complete and ":complete" or "")
    if homesCache.key == key then return homesCache.homes end
    local ctx = context(gen, Runtime.seed())
    ctx.guaranteeHomes = complete
    local ok, homes = pcall(Generator.legendaryHomes, ctx)
    if not ok then
      warnOnce("legendary", "legendary homes failed to build (%s) -- no "
        .. "legendary encounters this session", tostring(homes))
      return nil
    end
    homesCache.key, homesCache.homes = key, homes
    return homes
  end

  -- -------------------------------------------------------- dex area

  -- The species registered at a numeric species slot (Gen 3 hands its
  -- Pokedex pages a slot, not an id).
  local slotIds
  function Runtime.speciesOfSlot(slot)
    slot = tonumber(slot)
    if not slot then return nil end
    if not slotIds then
      slotIds = {}
      for _, id in ipairs(speciesIds()) do
        local rec = registryGet("pokemon", id)
        local index = type(rec) == "table" and tonumber(rec.index)
        if index then slotIds[index] = id end
      end
    end
    return slotIds[slot]
  end

  -- Where a species can be met under the current settings, for the
  -- Pokedex's AREA page: { [mapId] = { [kind] = true } }. nil while inactive
  -- (the page keeps the cart's own answer); empty under RANDOM, which has no
  -- fixed tables. SEEDED (LIMITED) and COMPLETE read every map's tables and
  -- pools; EVERY MAP only the maps generated this session (a map is drawn
  -- again on each visit). With LEGENDARIES ON, a legendary's home maps.
  -- Built once and reused: the Pokedex asks about every row of a 1025-row
  -- list (src/dex_area.lua's peek), so each answer must be a lookup. Dropped
  -- with the tables (Runtime.invalidate) and whenever EVERY MAP draws a map.
  local function buildSpeciesIndex()
    local index = {}
    local function mark(id, mapId, kind)
      local maps = index[id] or {}
      index[id] = maps
      maps[mapId] = maps[mapId] or {}
      maps[mapId][kind] = true
    end
    local entries = {}
    if Config.spawnMode(mod) == "map" then
      for mapId, held in pairs(visitTables) do entries[mapId] = held.result end
    else
      entries = Runtime.tables() or {}
    end
    for mapId, entry in pairs(entries) do
      for kind, def in pairs(entry) do
        if kind ~= "explain" and kind ~= "pools" and kind ~= "night" and type(def) == "table" then
          for _, slot in ipairs(def.slots or {}) do mark(slot.species, mapId, kind) end
        end
      end
      -- TIME OF DAY SPAWNS: the night roster's places count too (AREA lists a
      -- species wherever it can be met, by day or at night)
      for kind, def in pairs(entry.night or {}) do
        if kind ~= "explain" and type(def) == "table" then
          for _, slot in ipairs(def.slots or {}) do mark(slot.species, mapId, kind) end
        end
      end
      for kind, pools in pairs(entry.pools or {}) do
        for _, list in pairs(pools) do
          for _, sid in ipairs(list) do mark(sid, mapId, kind) end
        end
      end
    end
    if Config.legendaries(mod) then
      for mapId, byKind in pairs(Runtime.legendaryHomes() or {}) do
        for kind, hosts in pairs(byKind) do
          for _, host in ipairs(hosts) do mark(host.id, mapId, kind) end
        end
      end
    end
    -- a species with looks matches its looks, and a look its base
    local baseOf = {}
    for _, c in ipairs((Runtime.pool() or {}).list or {}) do
      for _, v in ipairs(c.variants or {}) do baseOf[v] = c.id end
    end
    return { maps = index, baseOf = baseOf }
  end

  function Runtime.mapsWithSpecies(id)
    if not Runtime.isActive() or type(id) ~= "string" then return nil end
    local out = {}
    if Config.spawnMode(mod) == "random" then return out end
    speciesIndex = speciesIndex or buildSpeciesIndex()
    local match = { id }
    local p = Runtime.pool()
    local c = p and p.byId[id]
    for _, v in ipairs(c and c.variants or {}) do match[#match + 1] = v end
    if speciesIndex.baseOf[id] then match[#match + 1] = speciesIndex.baseOf[id] end
    for _, one in ipairs(match) do
      for mapId, kinds in pairs(speciesIndex.maps[one] or {}) do
        out[mapId] = out[mapId] or {}
        for kind in pairs(kinds) do out[mapId][kind] = true end
      end
    end
    return out
  end

  -- LEGENDARIES ON (every mode but RANDOM): like a roaming legendary after
  -- the news report, every hosted legendary/mythical/Ultra Beast is marked SEEN in the
  -- Pokedex, so its AREA page shows where to look before it is ever met.
  -- Gen 3 only (the dex the AREA page reads). A seen flag is permanent, the
  -- same as the cart's own; turning LEGENDARIES off later does not unsee.
  local function markLegendariesSeen()
    if world.generation ~= 3 or not Runtime.isActive() or not Config.legendaries(mod)
      or Config.spawnMode(mod) == "random" then
      return
    end
    local dex = mod.game and mod.game.session and mod.game.session.dex
    local okDex, Dex = pcall(require, "src.core.game3.dex")
    if not (dex and okDex and type(Dex) == "table" and type(Dex.setSeen) == "function") then
      return
    end
    for _, byKind in pairs(Runtime.legendaryHomes() or {}) do
      for _, hosts in pairs(byKind) do
        for _, host in ipairs(hosts) do
          local rec = registryGet("pokemon", host.id)
          local slot = type(rec) == "table" and tonumber(rec.index)
          if slot then pcall(Dex.setSeen, dex, slot) end
        end
      end
    end
  end
  Runtime.markLegendariesSeen = markLegendariesSeen

  -- An integer source for the rare roll: the engine's own encounter RNG when
  -- the hook got one (love.math.random), else a seeded fallback.
  local fallbackRng
  local function rollInt(ctx, lo, hi)
    if world.useEngineRng ~= false and ctx and type(ctx.rng) == "function" then
      return ctx.rng(lo, hi)
    end
    fallbackRng = fallbackRng or Rng.new(Rng.hash(Runtime.seed(), "legendary"))
    return fallbackRng:int(lo, hi)
  end

  -- A hosted legendary (1 in `chance`), mythical (1 in `mythical_chance`) or
  -- Ultra Beast (1 in `ultra_beast_chance`) for this encounter, or nil. Only once the League is beaten (the game's
  -- own Hall of Fame / game-clear state); owned and unregistered species never
  -- appear.
  local function legendaryFor(ctx, kind)
    if not Config.legendaries(mod) then return nil end
    if not world.leagueCleared() then return nil end
    local homes = Runtime.legendaryHomes()
    local byKind = homes and ctx and homes[sharedMap(ctx.mapId)]
    local hosts = byKind and byKind[kind]
    if not hosts then return nil end
    for _, category in ipairs(Config.LEGENDARY_CATEGORIES) do
      local pick = {}
      for _, host in ipairs(hosts) do
        if host.category == category and world.hasSpecies(host.id)
          and not world.owned(host.id) then
          pick[#pick + 1] = host
        end
      end
      local chance = Config.legendaryOdds(category)
      if #pick > 0 and rollInt(ctx, 1, chance) == 1 then
        return pick[rollInt(ctx, 1, #pick)].id
      end
    end
    return nil
  end

  -- The rare roll for a consumer's own encounter on a map (a visible
  -- overworld spawn): a hosted legendary/mythical/Ultra Beast species id, or nil.
  function Runtime.legendaryFor(mapId, terrain)
    if not Runtime.isActive() or type(mapId) ~= "string" then return nil end
    local ok, species = pcall(legendaryFor, { mapId = mapId }, kindOf(terrain))
    return ok and species or nil
  end

  -- ------------------------------------------------------------- chain

  -- Shiny chains (src/chain.lua), kept in the save. Only while this mod is
  -- active: it decides where the chained species can be met.
  local chain = Chain and Chain.new({
    get = function(key)
      local ok, value = pcall(mod.save.get, mod.save, key)
      return ok and value or nil
    end,
    set = function(key, value) pcall(mod.save.set, mod.save, key, value) end,
  }) or nil
  Runtime.chain = chain

  -- This mod's id for a species the engine names by number (Gen 3) or by id.
  local function chainId(species)
    if type(species) == "number" then return Runtime.speciesOfSlot(species) end
    if type(species) == "string" then
      return Runtime.speciesOfSlot(tonumber(species)) or species
    end
    return nil
  end
  Runtime.chainId = chainId

  -- the chain works while MODERN SPAWNS and SHINY CHAINS are both on
  local function chainOn()
    return chain ~= nil and Config.shinyChain(mod) and Runtime.isActive()
  end

  -- `period`: under STRICT, a species that only comes out at the other time
  -- cannot be met now
  local function canMeet(mapId, kind, species, period)
    if period and todMode() == "strict" then
      local c = Runtime.pool() and pool.byId[species]
      if c and c.todOnly and c.tod ~= period then return false end
    end
    local maps = Runtime.mapsWithSpecies(species)
    mapId = sharedMap(mapId)
    return maps ~= nil and maps[mapId] ~= nil and maps[mapId][kind] == true
  end

  -- a 0..1 draw for a consumer's own encounter (no engine RNG handed in)
  local function chainDraw()
    return math.random()
  end

  --- The chained species for an encounter on this map and kind, when the
  --- chain makes it so (rolled here), else nil.
  function Runtime.chainSpeciesFor(mapId, terrain)
    if not (chainOn() and type(mapId) == "string") then return nil end
    local kind = kindOf(terrain)
    return chain:forced(chain.species and canMeet(mapId, kind, chain.species, periodFor(nil)),
                        chainDraw)
  end

  --- { shiny = chance, perfectIvs = n } for an encounter of `species` (this
  --- mod's id or the engine's number), or nil.
  function Runtime.chainBonus(species)
    if not chainOn() then return nil end
    return chain:bonus(chainId(species))
  end

  --- A wild Pokemon fought outside a real battle (an overworld companion's
  --- fight) counts like one.
  function Runtime.chainRecord(species, result)
    if chainOn() then chain:record(chainId(species), result) end
  end

  -- ------------------------------------------------------------- hooks

  -- a species as the hooks take it (Gen 3: by number; see the adapter)
  local function hookId(species) return world.hookId and world.hookId(species) or species end

  -- The encounter with a new species. It is the one the engine rolled, changed in place: mod API
  -- 3 then writes the species back in every shape that game keeps it in (Gen 3: the id and the
  -- numeric slot), which it cannot do for a table of our own.
  local function withSpecies(out, species)
    if not world.hasSpecies(species) then return nil end
    out.species = hookId(species)
    return out
  end

  -- The last wild encounter this mod decided ({ mapId, species, level }),
  -- for compat layers that must tell our encounters from anyone else's.
  Runtime.lastEncounter = nil
  -- Never below the species' first move (Gen 3: the battle stops the game on a wild
  -- Pokemon with no move; world.firstMoveLevel). The level is raised, the species kept.
  local function fitLevel(out, species)
    if not world.firstMoveLevel or type(out) ~= "table" or type(out.level) ~= "number" then
      return out
    end
    local ok, first = pcall(world.firstMoveLevel, species or out.species)
    if ok and type(first) == "number" and out.level < first then out.level = first end
    return out
  end
  Runtime._fitLevel = fitLevel

  local function decided(ctx, out, species)
    out = fitLevel(out, species)
    if type(out) == "table" then
      Runtime.lastEncounter = { mapId = ctx and ctx.mapId, species = species or out.species,
                                speciesId = out.speciesId, level = out.level }
    end
    return out
  end

  -- A rod's candidate list with each row's species swapped for the generated one: new rows (the
  -- game's own are never changed), its levels, odds and items kept. nil (left alone) when a slot
  -- has no species. Gold's day / night variants of a row go: the generated species is the row's.
  local FISH_KEYS = { "level", "minLevel", "maxLevel", "chance", "item" }
  local function fishRows(candidates, slots)
    local out = {}
    for i, row in ipairs(candidates) do
      local species = slots[i] and slots[i].species
      if not (species and world.hasSpecies(species)) then return nil end
      local new = { species = hookId(species) }
      for _, key in ipairs(FISH_KEYS) do
        if row[key] ~= 0 then new[key] = row[key] end
      end
      -- Gold writes its last row's odds as 255 of 256; API 3 takes rows whose odds end on 256, and
      -- would even out any others. The last row takes every roll left either way.
      if generation == 2 and new.chance and i == #candidates then new.chance = 256 end
      -- never below the species' first move (Gen 3)
      local first = world.firstMoveLevel and world.firstMoveLevel(species)
      for _, key in ipairs({ "level", "minLevel", "maxLevel" }) do
        if first and tonumber(new[key]) and new[key] < first then new[key] = first end
      end
      out[i] = new
    end
    return out
  end

  -- The species an encounter becomes: `rolled` = { species = id, level } came from a slot of the
  -- map's `kind` table. The rare LEGENDARIES roll, then the chain, then the spawn mode; nil keeps
  -- the game's. Nothing is written: the hook and Runtime.speciesFor share it.
  local function decide(ctx, kind, rolled)
    local function known(ok, species) return ok and species and world.hasSpecies(species) and species or nil end
    local legend = known(pcall(legendaryFor, ctx, kind))
    if legend then return legend end
    -- the chained species, when the chain makes it so
    if chainOn() and chain.species then
      local forced = known(true, chain:forced(canMeet(ctx.mapId, kind, chain.species, periodFor(ctx)),
        function() return (rollInt(ctx, 1, 10000) - 1) / 10000 end))
      if forced then return forced end
    end
    local mode = Config.spawnMode(mod)
    if mode == "random" then return known(pcall(randomSpecies, ctx.mapId, kind, ctx, rolled)) end
    local pooled = mode == "complete" and known(pcall(completeSpecies, ctx.mapId, kind, ctx, rolled))
    if pooled then return pooled end
    -- the slot the engine rolled, as its generated species
    return known(pcall(function()
      local index = rolledSlot(ctx.mapId, kind, ctx, rolled)
      local def = index and generated(ctx.mapId, kind, periodFor(ctx))
      return def and def.slots[index] and def.slots[index].species
    end))
  end

  -- HeartGold and Black, for a mod that rolls the map's table itself (visible overworld Pokemon):
  -- what the hook would make of that roll, as id, level, the engine's number; nil keeps the
  -- game's. One roll per call. `rolled` = { species = number or id, level }; `opts` = { terrain,
  -- table, kind, rng } as the hook's ctx (rng(lo, hi) optional).
  function Runtime.speciesFor(mapId, rolled, opts)
    if world.generation < 4 or type(mapId) ~= "string" or type(rolled) ~= "table" then return nil end
    if not Runtime.isActive() then return nil end
    local ctx = { mapId = mapId, rng = math.random }
    for k, v in pairs(type(opts) == "table" and opts or {}) do if k ~= "mapId" then ctx[k] = v end end
    local out = { species = chainId(rolled.species), level = tonumber(rolled.level) }
    local kind = out.species and world.rollKind(ctx)
    if not (kind and world.slotIndex(mapId, kind, ctx, out)) then return nil end
    pcall(function() checkPeriod(periodFor(ctx)) end)
    local species = decide(ctx, kind, out)
    if not species then return nil end
    fitLevel(out, species)
    local rec = registryGet("pokemon", species)
    return species, out.level, type(rec) == "table" and tonumber(rec.index) or nil
  end

  function Runtime.install()
    -- The engine always rolls the game's own table (rate, slot odds and levels are the game's);
    -- encounter.species below turns the slot it rolled into the generated species. A table handed
    -- to `next` here would be written into the game's own by mod API 3.
    mod.hooks:wrap("encounter.roll", function(nextFn, value, ctx)
      -- TIME OF DAY SPAWNS: a turned clock re-syncs the live tables BEFORE the engine rolls
      pcall(function() checkPeriod(periodFor(ctx)) end)
      return nextFn(value, ctx)
    end, HOOK_PRIORITY)

    -- After the engine's own roll picked the slot (so rate, slot odds and
    -- level stay the game's): first the rare LEGENDARIES roll, then RANDOM's
    -- fresh draw.
    mod.hooks:wrap("encounter.species", function(nextFn, enc, ctx)
      local out = nextFn(enc, ctx)
      if type(out) ~= "table" or not ctx then return out end
      local kind = world.rollKind(ctx)
      if not kind then return out end
      if not Runtime.isActive() then return out end
      -- Gold's swarms roll a table of their own in the map's place: theirs stays the game's
      if world.swarming and world.swarming(ctx, kind) then return out end
      -- HeartGold and Black: a roll that is none of the map's own slots (a roaming legendary, an
      -- outbreak, a radio Sound, the Bug-Catching Contest, the Safari Zone) stays the game's
      if world.generation >= 4 then
        local okI, index = pcall(world.slotIndex, ctx.mapId, kind, ctx, out)
        if not (okI and index) then return out end
      end
      -- Gen 3: the roll itself says which table it came from when the terrain did not
      -- (a surfing roll reported as land would match no slot and keep the cart's species)
      if world.generation == 3 and world.slotIndex then
        local okI, index = pcall(world.slotIndex, ctx.mapId, kind, ctx, out)
        if not (okI and index) then
          local other = kind == "water" and "land" or "water"
          local okO, otherIndex = pcall(world.slotIndex, ctx.mapId, other, ctx, out)
          if okO and otherIndex then
            kind = other
          else
            warnOnce("noslot:" .. tostring(ctx.mapId) .. ":" .. kind,
              "%s: a %s roll (%s, level %s, terrain %s) matches no slot of the map's tables -- "
              .. "this encounter keeps the game's species", tostring(ctx.mapId), kind,
              tostring(out.species), tostring(out.level), tostring(ctx.terrain))
          end
        end
      end
      local species = decide(ctx, kind, out)
      if species and withSpecies(out, species) then return decided(ctx, out, species) end
      return decided(ctx, out)
    end, HOOK_PRIORITY)

    -- Black / White: the second Pokemon of a pair in dark grass, which the engine draws without a
    -- hook (never a legendary, and it is no part of the chain)
    if world.installPairs then
      local ok, err = pcall(world.installPairs, function(mapId, kind, rolled)
        if not Runtime.isActive() or not world.slotIndex(mapId, kind, nil, rolled) then return nil end
        local mode = Config.spawnMode(mod)
        if mode == "random" then return randomSpecies(mapId, kind, nil, rolled) end
        local one = mode == "complete" and completeSpecies(mapId, kind, nil, rolled)
        if one then return one end
        local index = rolledSlot(mapId, kind, nil, rolled)
        local def = index and generated(mapId, kind, periodFor(nil))
        return def and def.slots[index] and def.slots[index].species or nil
      end)
      if not ok then log:warn("the second Pokemon in dark grass stays the game's: %s", tostring(err)) end
    end

    -- Rods with per-map data (Gen 1: the Super Rod; Gen 2 and 3: Good and
    -- Super). A map with no group keeps "Not even a nibble!", and the Old Rod
    -- stays the game's own everywhere. Extra arguments (Gen 2's time-of-day
    -- ctx) are always forwarded. The engine rolls the list handed on with the
    -- game's own odds; COMPLETE first draws each slot from its pool (Gen 3,
    -- the only rods with pools), as a walking slot is drawn after its roll.
    mod.hooks:wrap("encounter.fishing", function(nextFn, rod, mapId, candidates, ...)
      local extra = select(1, ...)
      -- Gen 2 hands its time of day (extra.tod / daytime); Gen 1 and 3 read the clock
      local period = periodFor(type(extra) == "table" and extra or nil)
      pcall(function() checkPeriod(period) end)
      local ok, replaced = pcall(function()
        local kind = world.fishingKind(rod, mapId, candidates, extra)
        if not kind then return nil end
        local def
        if Config.spawnMode(mod) == "random" then
          local draw = randomDraw(mapId, period)
          def = draw and checked(draw[kind])
        else
          def = generated(mapId, kind, period)
        end
        local pools = def and poolsOf(mapId, kind)
        if pools then
          local drawn = { rate = def.rate, slots = {} }
          for i, slot in ipairs(def.slots) do
            local copy = {}
            for k, v in pairs(slot) do copy[k] = v end
            local list = pools[i]
            local pick = list and #list > 0 and poolPick(mapId, kind, i, list, period)
            if pick then copy.species = pick end
            drawn.slots[i] = copy
          end
          def = drawn
        end
        return def and fishRows(candidates, def.slots)
      end)
      if ok and replaced ~= nil then return nextFn(rod, mapId, replaced, ...) end
      return nextFn(rod, mapId, candidates, ...)
    end, HOOK_PRIORITY)

    -- Preview (mod.world:effectiveEncounters) reads what the roll will use,
    -- COMPLETE's pools included. RANDOM has no fixed table, so its preview is
    -- the game's own odds.
    mod.hooks:wrap("encounter.table", function(nextFn, dist, ctx)
      local result = nextFn(dist, ctx)
      local ok, preview = pcall(Runtime.previewOf, ctx)
      if ok and preview then return preview end
      return result
    end, HOOK_PRIORITY)

    -- EVERY MAP: each entry is a new visit, so the map is drawn again.
    -- Also (co, every mode): live_sync picks the entered map up here, since
    -- EVERY MAP/RANDOM have nothing fixed to sync ahead of a visit.
    mod.events:on("map.entered", function(ev)
      local mapId = type(ev) == "table" and ev.mapId or nil
      if type(mapId) == "string" then
        mapId = sharedMap(mapId)
        visits[mapId] = (visits[mapId] or 0) + 1
        visitTables[mapId] = nil
        currentMap = mapId
        pcall(function() checkPeriod(periodFor(nil)) end)
        liveSyncMap(mapId)
      end
    end)

    -- TIME OF DAY SPAWNS: Gold/Silver/Crystal (and a Red/Blue/Yellow world.tod
    -- mod) announce the clock turning; Gen 3 has no such event, so the roll
    -- hook and map.entered above check instead
    mod.events:on("world.tod_changed", function()
      pcall(function() checkPeriod(periodFor(nil)) end)
    end)

    -- A seed typed or rerolled in the Mod Manager applies to the loaded save
    -- at once, and is also held for the next NEW GAME: typed at the title
    -- screen, it is the seed that game starts with. CONTINUE-ing an existing
    -- save keeps that save's own seed.
    local pendingSeed

    -- Each handler below restores live_sync's previous writes right after
    -- Runtime.invalidate() (so a stale map is never left mutated), and
    -- re-syncs (SEEDED: eagerly; other modes: on the next map.entered)
    -- only once the seed for THIS save is settled -- save.created applies
    -- pendingSeed after invalidating, so syncing any earlier would use the
    -- wrong seed.
    -- the chain: every wild battle won or caught, or run from
    local battleSpecies
    mod.events:on("battle.started", function(ev)
      battleSpecies = nil
      if type(ev) == "table" and ev.kind == "wild" then
        battleSpecies = chainId(ev.speciesId) or chainId(ev.species)
      end
    end)
    mod.events:on("battle.ended", function(ev)
      local species = battleSpecies
      battleSpecies = nil
      if chainOn() and species then chain:record(species, type(ev) == "table" and ev.result or nil) end
    end)
    mod.events:on("world.blacked_out", function()
      if chain then chain:clear() end
    end)

    mod.events:on("save.created", function()
      if chain then chain:load() end
      Runtime.invalidate()
      if LiveSync then LiveSync.restore() end
      if pendingSeed then Runtime.setSeed(pendingSeed) end
      pendingSeed = nil
      if generation >= 4 then adoptLauncherSeed(true) end
      syncSeedOption(Runtime.seed())
      liveSyncAll()
      markLegendariesSeen()
    end)
    mod.events:on("save.loaded", function()
      if chain then chain:load() end
      Runtime.invalidate()
      if LiveSync then LiveSync.restore() end
      pendingSeed = nil
      if generation >= 4 then adoptLauncherSeed(false) end
      syncSeedOption(Runtime.seed())
      liveSyncAll()
      markLegendariesSeen()
    end)
    mod.events:on("checkpoint.restored", function()
      if chain then chain:load() end
      Runtime.invalidate()
      if LiveSync then LiveSync.restore() end
      syncSeedOption(Runtime.seed())
      liveSyncAll()
      markLegendariesSeen()
    end)

    mod.events:on("mod.options_changed", function(ev)
      if type(ev) ~= "table" then return end
      -- WoobleDex's CLOCK SOURCE moves the clock TIME OF DAY SPAWNS follows;
      -- the tables hold both periods, so only the period in force changes
      if ev.mod == "national_dex_gen3" and ev.key == "clock_source" then
        pcall(function() checkPeriod(periodFor(nil)) end)
        return
      end
      if ev.mod ~= mod.id then return end
      -- MODERN TRAINERS, TRAINER LEVELS and BOSS POWER-UPS never touch the wild tables
      -- (src/trainer_runtime.lua handles their change)
      if ev.key == "trainer_teams" or ev.key == "trainer_levels" or ev.key == "boss_power"
         or ev.key == "starter_choice" or ev.key == "starter_rival" then return end
      -- LANGUAGE only changes the WoobNav's words (src/woobnav/init.lua): no table is
      -- dropped, so EVERY MAP's rosters and the session memory stay as they are
      if ev.key == "language" then return end
      Runtime.invalidate()
      if LiveSync then LiveSync.restore() end
      if ev.key == "seed" then
        local seed = Runtime.setSeed(ev.value)
        if seed then
          pendingSeed = seed
        else
          -- empty text or RESET DEFAULTS: keep the seed, restore the row
          syncSeedOption(Runtime.seed())
        end
      elseif ev.key == "reroll_seed" then
        if ev.value == "reroll" then pendingSeed = Runtime.rerollSeed() end
        -- an action, not a setting: the row always rests on "-"
        pcall(function() Config.write(mod, mod.game, "reroll_seed", "idle") end)
      end
      liveSyncAll()
      markLegendariesSeen()
    end)
  end

  return Runtime
end
