-- Shared test helpers (the "_" prefix keeps tests/tier_runner.lua from
-- running this file as a suite).
--
-- Suites run from the gen1recomp root as
--   luajit mods/modern_spawns/tests/<name>_test.lua
-- so the mod's own directory is derived from the suite's path.

local H = {}

-- T.sdk.loadMods with the mods' options given here (opts.modOptions). The sdk itself reads the
-- options.lua of the engine folder it runs in, so a suite without this depends on whoever plays
-- there. Nothing is saved while the mods load.
function H.loadMods(T, paths, opts)
  local SaveData = require("src.core.SaveData")
  local load, save = SaveData.loadOptions, SaveData.saveOptions
  SaveData.loadOptions = function()
    return SaveData.mergeOptions({ modOptions = opts.modOptions or {}, modsByVersionMigrated = true })
  end
  SaveData.saveOptions = function() return true end
  local ok, run = pcall(T.sdk.loadMods, paths, opts)
  SaveData.loadOptions, SaveData.saveOptions = load, save
  if not ok then error(run, 0) end
  return run
end

function H.modRoot()
  local script = (arg and arg[0]) or ""
  script = script:gsub("\\", "/")
  return script:match("^(.*)/tests/[^/]+$") or "mods/modern_spawns"
end

-- Load one of the mod's own modules straight from disk, the same way
-- main.lua's loadSibling does (mod:read + load), minus the sandbox.
function H.module(name)
  local path = H.modRoot() .. "/" .. name
  local chunk, err = loadfile(path)
  assert(chunk, "cannot load " .. path .. ": " .. tostring(err))
  return chunk()
end

-- Deterministic serialisation for equality checks between generated tables.
function H.serialize(value)
  if type(value) ~= "table" then return tostring(value) end
  local keys = {}
  for k in pairs(value) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for _, k in ipairs(keys) do
    parts[#parts + 1] = tostring(k) .. "=" .. H.serialize(value[k])
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- The Mod Manager's own option writer (src/mods/ManagerState.lua setOption),
-- driven against a loader: it writes the buckets and emits
-- mod.options_changed exactly as MODS -> Modern Spawns does. Also injects a
-- stub game as the loader's live game, so mod.game resolves headlessly.
-- Returns set(key, value) and the stub game.
-- COMPLETE's bar: a species is obtainable when it is caught somewhere
-- (`seen[id]`) or evolves from an obtainable, non-special species under the
-- cap (api profileOf's `evolvesFrom`). `cap` is a number (Gen 1 through it)
-- or a set { [gen] = true } (CUSTOM GENERATIONS). Returns a function(id) -> boolean.
function H.obtainable(seen, ms, cap)
  local inCap = type(cap) == "table" and function(g) return cap[g] == true end
    or function(g) return g <= cap end
  local memo = {}
  local function ok(id, depth)
    if seen[id] then return true end
    if memo[id] ~= nil then return memo[id] end
    memo[id] = false
    local p = ms.profileOf(id)
    local parent = p and p.evolvesFrom and ms.profileOf(p.evolvesFrom)
    local result = parent ~= nil and not parent.special and inCap(parent.generation)
      and (depth or 0) < 6 and ok(parent.id, (depth or 0) + 1)
    memo[id] = result and true or false
    return memo[id]
  end
  return function(id) return ok(id, 0) end
end

function H.manager(loader, save)
  local ManagerState = require("src.mods.ManagerState")
  -- the live game always has its data; without the wild tables live sync has nothing to write
  -- (a test of live sync sets game.data to the data itself)
  local data = loader.baseData
  local game = { mods = loader, save = save or { options = {} },
                 data = data and setmetatable({ encounters = false, gen2Encounters = false,
                                                gen3Encounters = false }, { __index = data }) or nil,
                 writeOptions = function() end }
  loader.game = game
  local state = setmetatable({ game = game }, { __index = ManagerState })
  return function(key, value)
    ManagerState.setOption(state, "modern_spawns", key, value)
  end, game
end

-- A wild table as the game meets it: every slot of the cart's list run through the encounter
-- hooks the way the engine does (the roll on the game's own table, then encounter.species).
-- `tables` is what the engine hands encounter.roll; extra ctx fields in `ctx`.
-- The engine's preview (encounter.table, what mod.world:effectiveEncounters and the guides
-- reading it get) against exports.encounters: the same species at the same odds on every map in
-- `ids`. `o`: kinds = { [terrain] = section kind }, total = the weights' sum, opts = the preview's
-- own options, each = encounters' options. Answers how many lists were compared, how many held
-- more species than the table's own slots, and what differed.
function H.previewAgainstOdds(call, ex, ids, o)
  local lists, longer, wrong = 0, 0, {}
  for _, id in ipairs(ids) do
    for terrain, kind in pairs(o.kinds) do
      local section
      for _, s in ipairs((ex.encounters(id, o.each) or {}).sections or {}) do
        if s.kind == kind then section = s end
      end
      -- (a map this mod leaves alone keeps the game's own preview)
      if section and ex.tableFor(id, terrain) then
        local cart = {}
        local dist = call(cart, { mapId = id, terrain = terrain, preview = true, opts = o.opts })
        local sum, count, pooled = 0, 0, false
        for _, w in pairs(dist) do sum, count = sum + w, count + 1 end
        local same = dist ~= cart and count == #section.mons and math.abs(sum - o.total) < 1e-6
        for _, m in ipairs(section.mons) do
          local w = dist[m.id]
          if not w or math.abs(w * 100 / o.total - m.chance) > 1e-6 then same = false end
          pooled = pooled or m.pooled == true
        end
        lists = lists + 1
        if pooled then longer = longer + 1 end
        if not same then wrong[#wrong + 1] = id .. "/" .. terrain end
      end
    end
  end
  return lists, longer, table.concat(wrong, " ", 1, math.min(#wrong, 6))
end

function H.met(tables, list, mapId, terrain, ctx)
  local Runtime = require("src.mods.Runtime")
  local out = {}
  for i, slot in ipairs(list) do
    local c = { mapId = mapId, terrain = terrain, rng = function() return 4321 end }
    for k, v in pairs(ctx or {}) do c[k] = v end
    local enc = Runtime.call("encounter.roll", function(t)
      assert(t == tables, "the engine rolls its own table")
      return { species = list[i].species, level = list[i].level, slot = i }
    end, tables, c)
    out[i] = Runtime.call("encounter.species", function(e) return e end, enc, c)
  end
  return out
end

-- What the Gen 3 engine makes of an encounter the hooks hand back (src/core/game3/encounters.lua
-- engine_encounter): its species as a numeric slot, in both fields.
function H.engineEncounter(P, enc)
  local id = tonumber(enc.species) or P.speciesFromName(enc.species) or tonumber(enc.speciesId)
  return { species = id, speciesId = tonumber(enc.speciesId), level = enc.level }
end

-- A Gen 2 dataset shaped the way Game2 builds it before mods load
-- (src/core/Game2.lua), read from an imported cart: "gold" or "crystal".
-- There is no headless Gen 2 Data loader, so the modules are read directly.
function H.gen2Data(version)
  local function load(name)
    return dofile(version .. "/data/generated/" .. name .. ".lua")
  end
  return {
    pokemon = load("pokemon"), items = load("items"), moves = load("moves"),
    type_chart = load("type_chart"),
    gen2Encounters = load("encounters"), gen2Maps = load("maps"),
    gen2Constants = load("constants"), gen2Landmarks = load("landmarks"),
    -- the engine's mod load registers the phone book from the event tables
    -- (src/core/gen2/Phone.lua registerInto, since gen1recomp 2026-11-16)
    gen2EventTables = load("events"),
    gen2Trainers = load("trainers"),
  }
end

-- A FireRed dataset shaped the way Game3 exposes it to mods
-- (src/core/Game3.lua _exposeModData), from the imported cart under
-- firered/data/generated/gba. The species tables live on the real
-- src.core.game3.pokemon module, as in the game.
-- game: "firered" (default, matching every existing call site), "leafgreen",
-- "emerald", "ruby" or "sapphire" -- any imported <game>/ cart. All five
-- share one game3 engine and schema, so nothing else here is game-specific.
-- Mount an imported Gen 3 cart's cache (the dev checkout's own <game>/...
-- import) so engine modules that read it -- the trainers pack, items, the
-- Battle Frontier data -- load headlessly. tests/game3_cache.lua only looks in
-- LOVE's save folders, so the steps are taken here directly.
function H.mountGen3(game)
  local GC = require("tests.game3_cache")
  GC.use(game)
  local root = game .. "/data/generated/gba"
  require("src.core.GameVersion").set(game)
  require("src.import.gba.versions").selectCache(game, GC.cache(root))
  require("src.core.game3.profile").reset()
  local Dataset = require("src.core.game3.dataset")
  Dataset.cacheRootOverride = root
  Dataset.mountExtractRoots()
  pcall(function() require("src.core.game3.items_data").install(nil) end)
  -- the species pack (battle moves, learnsets) of this cart, which the
  -- facilities' Pokemon are built from
  -- (installed from disk: its paths are the versioned cache root's)
  local disk = { read = function(_, rel)
    local f = io.open(rel, "rb")
    if not f then return Dataset.cache():read(rel) end
    local s = f:read("*a")
    f:close()
    return s
  end }
  pcall(function() require("src.core.game3.pokemon").install(disk) end)
  pcall(function() require("src.core.game3.battle.moves").loadRomPack(disk) end)
  H._mountedGen3 = game
  -- packs an earlier cart in the same process cached
  require("src.core.game3.scripting.trainers")._pack = nil
  return root
end

function H.gen3Data(game)
  local root = (game or "firered") .. "/data/generated/gba/"
  local function load(path) return dofile(root .. path) end
  local Json = require("src.link.Json")
  local MapCatalog = require("src.import.gba.map_catalog")
  local maps = {}
  local pipe = io.popen('ls "' .. root .. 'map_tree/maps"')
  for dir in pipe:lines() do
    local f = io.open(root .. "map_tree/maps/" .. dir .. "/header.json")
    if f then
      local ok, h = pcall(Json.decode, f:read("*a"))
      f:close()
      local id = ok and type(h) == "table"
        and (MapCatalog.mapIdFor(h.group, h.num) or MapCatalog.pretToEngine(h.id))
      if id then
        maps[id] = { id = id, name = id, mapType = h.mapType,
                     regionMapSectionId = h.regionMapSectionId }
      end
    end
  end
  pipe:close()
  local P = require("src.core.game3.pokemon")
  for field, file in pairs({ _names = "names", _types = "types", _stats = "stats",
      _speciesMeta = "meta", _abilities = "abilities", _abilityNames = "ability_names",
      _learnsets = "learnsets", _eggMoves = "egg_moves", _evolutions = "evolutions",
      _dex = "dex", _moveNames = "move_names", _national = "national" }) do
    P[field] = load("pokemon/" .. file .. ".lua")
  end
  P._byName = {}
  return {
    maps = maps, tilesets = {}, gen3Pokemon = P,
    -- a mounted cart (H.mountGen3) gets the engine's own move module, as in
    -- the game, so moves another mod registers land where battles read them
    gen3Moves = H._mountedGen3 == (game or "firered") and require("src.core.game3.battle.moves")
      or { _rom = load("pokemon/battle_moves.lua").moves },
    gen3Items = { _byId = load("items/pack.lua").items },
    gen3Encounters = load("encounters.lua"),
  }
end

-- HeartGold's imported cart (heartgold/data in the dev checkout), read from disk, or nil when it is
-- not imported; and the dataset a DS game hands its mods (src/mods/DSHost.lua start), with a
-- stand-in for the running game: game.cart, game.player, game.options, game.mods (set by the test).
function H.gen4Data(version)
  version = version or "heartgold"
  local Cart = require("src.import.gen4.Cart")
  local probe = io.open(version .. "/" .. Cart.fileFor("a/0/3/7"), "rb")
  if not probe then return nil end
  probe:close()
  require("src.core.GameVersion").set(version)
  local cart = Cart.new(function(path)
    local f = assert(io.open(version .. "/" .. Cart.fileFor(path), "rb"), path)
    local s = f:read("*a")
    f:close()
    return s
  end, version)
  local game = { cart = cart, version = version, options = {}, player = { party = {}, flags = {} } }
  function game.save() end
  function game.writeOptions(self) self.written = (self.written or 0) + 1 end
  local data = {}
  require("src.mods.DSRecords").bind(data, game)
  require("src.mods.DSContent").bind(data, game, 4)
  return data, game
end

-- Black's or White's imported cart as a running Game5 without its pictures or sound, and the dataset
-- it hands its mods; nil when it is not imported.
function H.gen5Data(version)
  version = version or "black"
  local Cart = require("src.import.gen5.Cart")
  local probe = io.open(version .. "/" .. Cart.fileFor("a/0/1/2"), "rb")
  if not probe then return nil end
  probe:close()
  require("src.core.GameVersion").set(version)
  love.audio = nil
  local cart = Cart.new(function(path)
    local f = assert(io.open(version .. "/" .. Cart.fileFor(path), "rb"), path)
    local s = f:read("*a")
    f:close()
    return s
  end, version)
  local game = require("src.core.Game5").new()
  -- (its options are never read from the checkout or written there)
  local ok, err = pcall(game.init, game, cart, { blackMusicVol = 0, blackSfxVol = 0 })
  if not ok then error(err, 0) end
  game.host = game.host or {}
  function game.writeOptions(self) self.written = (self.written or 0) + 1 return true end
  local data = {}
  require("src.mods.DSRecords").bind(data, game)
  require("src.mods.DSContent").bind(data, game, 5)
  return data, game
end

-- Mods on a DS game with the running game there while they load, as src/mods/DSHost.lua has it
-- (WoobleDex registers its species into game.cart then). -> loadMods' result
function H.loadDS(T, paths, data, game, version, generation)
  -- MS_DEX=1: the same suite with WoobleDex's species beside the cartridge's
  if os.getenv("MS_DEX") == "1" then
    local all = { "mods/national_dex_gen3" }
    for _, path in ipairs(paths) do all[#all + 1] = path end
    paths = all
  end
  local Loader = require("src.mods.Loader")
  local new = Loader.new
  Loader.new = function(opts)
    local loader = new(opts)
    loader.game = game
    return loader
  end
  local ok, run = pcall(T.sdk.loadMods, paths, { data = data, generation = generation or 4, version = version })
  Loader.new = new
  if not ok then error(run, 0) end
  game.mods, game.data = run.loader, data
  -- (the running game, which DSHost.start would have remembered)
  require("src.mods.DSHost").game = function() return game end
  return run
end

-- The mod's options.lua schema rows, by key.
function H.schema()
  local rows = H.module("options.lua")
  local byKey = {}
  for _, row in ipairs(rows) do byKey[row.key] = row end
  return rows, byKey
end

-- ------------------------------------------------------------ fake world

local function mon(id, dex, types, stats, evolutions, extra)
  local record = {
    id = id, name = id, dex = dex, types = types,
    baseStats = { hp = stats[1], attack = stats[2], defense = stats[3],
                  speed = stats[4], special = stats[5] },
    evolutions = evolutions or {},
  }
  for k, v in pairs(extra or {}) do record[k] = v end
  return record
end
H.mon = mon

-- A small species roster spanning several generations, with a legendary
-- that would otherwise fit every table perfectly.
function H.species()
  return {
    mon("PIDGEY", 16, { "NORMAL", "FLYING" }, { 40, 45, 40, 56, 35 },
        { { method = "LEVEL", level = 18, species = "PIDGEOTTO" } }),
    mon("PIDGEOTTO", 17, { "NORMAL", "FLYING" }, { 63, 60, 55, 71, 50 }),
    mon("RATTATA", 19, { "NORMAL" }, { 30, 56, 35, 72, 25 }),
    mon("ZUBAT", 41, { "POISON", "FLYING" }, { 40, 45, 35, 55, 40 }),
    mon("GEODUDE", 74, { "ROCK", "GROUND" }, { 40, 80, 100, 20, 30 }),
    mon("TENTACOOL", 72, { "WATER", "POISON" }, { 40, 40, 35, 70, 100 }),
    mon("MAGIKARP", 129, { "WATER" }, { 20, 10, 55, 80, 20 }),
    mon("SENTRET", 161, { "NORMAL" }, { 35, 46, 34, 20, 40 }),
    mon("HOOTHOOT", 163, { "NORMAL", "FLYING" }, { 60, 30, 30, 50, 46 }),
    mon("MARILL", 183, { "WATER" }, { 70, 20, 50, 40, 20 }),
    mon("RAIKOU", 243, { "ELECTRIC" }, { 90, 85, 75, 115, 115 }),
    mon("STARLY", 396, { "NORMAL", "FLYING" }, { 40, 55, 30, 60, 30 }),
    mon("ROGGENROLA", 524, { "ROCK" }, { 55, 75, 85, 15, 25 }),
    mon("LECHONK", 915, { "NORMAL" }, { 54, 45, 40, 35, 35 }),
    mon("WIGLETT", 960, { "WATER" }, { 10, 55, 25, 95, 35 }),
    -- an alternate form must never enter the pool
    mon("PIDGEY_FORM", 16, { "NORMAL" }, { 40, 45, 40, 56, 35 }, nil,
        { form = "test", baseSpecies = "PIDGEY" }),
  }
end

function H.profiles()
  return {
    version = 1,
    generation = { [243] = 2 },
    special = { [243] = "legendary" },
    species = {
      [16] = { lo = 3, hi = 16, typ = 10, r = "c", h = { "route", "forest" }, t = { "grass" } },
      [17] = { lo = 15, hi = 30, typ = 22, r = "u", h = { "route" }, t = { "grass" } },
      [19] = { lo = 2, hi = 15, typ = 8, r = "c", h = { "route" }, t = { "grass" } },
      [41] = { lo = 6, hi = 30, typ = 15, r = "c", h = { "cave" }, t = { "cave", "grass" } },
      [74] = { lo = 6, hi = 25, typ = 14, r = "c", h = { "cave", "mountain" }, t = { "cave" } },
      [72] = { lo = 5, hi = 40, typ = 20, r = "c", h = { "water", "coast" }, t = { "water", "fish" } },
      [129] = { lo = 5, hi = 20, typ = 10, r = "c", h = { "water" }, t = { "fish", "water" } },
      [161] = { lo = 2, hi = 12, typ = 5, r = "c", h = { "route" }, t = { "grass" } },
      [163] = { lo = 2, hi = 14, typ = 6, r = "u", h = { "forest", "route" }, t = { "grass" } },
      [183] = { lo = 5, hi = 20, typ = 12, r = "u", h = { "water" }, t = { "water", "grass" } },
      -- the legendary fits a low-level route perfectly: it must still lose
      [243] = { lo = 2, hi = 10, typ = 5, r = "c", h = { "route" }, t = { "grass" } },
      [396] = { lo = 2, hi = 14, typ = 6, r = "c", h = { "route" }, t = { "grass" } },
      [524] = { lo = 8, hi = 25, typ = 15, r = "u", h = { "cave" }, t = { "cave" } },
      -- LECHONK / WIGLETT (Gen 9) have no profile: estimated at runtime
    },
  }
end

local LADDER = { 51, 102, 141, 166, 191, 216, 229, 242, 253, 256 }
H.LADDER = LADDER

local function slots(pairs_)
  local out = {}
  for i, p in ipairs(pairs_) do out[i] = { level = p[1], species = p[2] } end
  return out
end
H.slots = slots

function H.encounters()
  return {
    ROUTE_A = { grass = { rate = 25, slots = slots({
      { 3, "PIDGEY" }, { 3, "RATTATA" }, { 4, "PIDGEY" }, { 4, "RATTATA" },
      { 2, "PIDGEY" }, { 3, "RATTATA" }, { 3, "PIDGEY" }, { 4, "RATTATA" },
      { 5, "PIDGEY" }, { 5, "RATTATA" } }) } },
    ROUTE_B = { grass = { rate = 15, buckets = { 128, 200, 256 }, slots = slots({
      { 6, "PIDGEY" }, { 7, "RATTATA" }, { 8, "PIDGEOTTO" } }) } },
    CAVE_1F = { grass = { rate = 10, slots = slots({
      { 8, "ZUBAT" }, { 9, "ZUBAT" }, { 9, "GEODUDE" }, { 10, "GEODUDE" },
      { 10, "ZUBAT" }, { 11, "GEODUDE" }, { 11, "ZUBAT" }, { 12, "GEODUDE" },
      { 12, "ZUBAT" }, { 13, "GEODUDE" } }) } },
    SEA_ROUTE = { water = { rate = 5, slots = slots({
      { 5, "TENTACOOL" }, { 10, "TENTACOOL" }, { 15, "TENTACOOL" }, { 5, "TENTACOOL" },
      { 10, "TENTACOOL" }, { 15, "TENTACOOL" }, { 20, "TENTACOOL" }, { 30, "TENTACOOL" },
      { 35, "TENTACOOL" }, { 40, "TENTACOOL" } }) } },
  }
end

function H.world(opts)
  opts = opts or {}
  local encounters = opts.encounters or H.encounters()
  local superRod = opts.superRod or {
    TOWN = { { level = 15, species = "MAGIKARP" }, { level = 20, species = "TENTACOOL" } },
  }
  local maps = opts.maps or {
    ROUTE_A = { tileset = "OVERWORLD" }, ROUTE_B = { tileset = "OVERWORLD" },
    CAVE_1F = { tileset = "CAVERN" }, SEA_ROUTE = { tileset = "OVERWORLD" },
    TOWN = { tileset = "OVERWORLD" },
  }
  local order = opts.order or { "ROUTE_A", "ROUTE_B", "CAVE_1F", "SEA_ROUTE", "TOWN" }
  local species = opts.species or H.species()
  -- a fake mod.content in front of the real Gen 1 adapter, so these suites
  -- exercise the adapter exactly as the game drives it
  local registries = {
    encounters = encounters, maps = maps,
    field = { superRod = superRod },
    constants = { mapOrder = order, encounterBuckets = LADDER },
  }
  local reg = {
    get = function(name, id) return (registries[name] or {})[id] end,
    ids = function(name)
      local ids = {}
      for id in pairs(registries[name] or {}) do ids[#ids + 1] = id end
      table.sort(ids)
      return ids
    end,
  }
  local world = H.module("src/adapters/gen1.lua")(reg, H.module("src/map_context.lua"),
    { game = { data = { encounters = encounters } } })
  world.species = function() return species end
  world.evolutionOf = opts.evolutionOf
  return world
end

-- TRAINER TEAMS: the rival's starter. `from` / `to` are profileOf records (the
-- game's Pokemon and its replacement). For a starter line (one of the three
-- first-stage starters of Gen 1-3 and its evolutions), the replacement must be
-- of the type the player's starter beats, have no type resisting the player's
-- starter's type, and show the original's stage. Returns nil when `from` is no
-- starter, else ok, a description.
local STARTER_DEX = {}
for _, d in ipairs({ 1, 4, 7, 152, 155, 158, 252, 255, 258 }) do
  for k = 0, 2 do STARTER_DEX[d + k] = true end
end
local WEAKER = { FIRE = "WATER", WATER = "GRASS", GRASS = "FIRE" } -- original -> replacement
local PLAYER = { FIRE = "GRASS", WATER = "FIRE", GRASS = "WATER" } -- original -> player's starter
local RESISTS = {
  GRASS = { FIRE = true, GRASS = true, POISON = true, FLYING = true, BUG = true, DRAGON = true, STEEL = true },
  FIRE = { FIRE = true, WATER = true, ROCK = true, DRAGON = true },
  WATER = { WATER = true, GRASS = true, DRAGON = true },
}
function H.rivalStarterOk(from, to)
  if not (from and STARTER_DEX[from.dex]) then return nil end
  local function typeSet(p)
    local s = {}
    for _, t in ipairs(p and p.types or {}) do s[(tostring(t):gsub("_TYPE$", ""):gsub("^TYPE_", ""))] = true end
    return s
  end
  local fromTypes, toTypes = typeSet(from), typeSet(to)
  local el
  for _, t in ipairs({ "GRASS", "FIRE", "WATER" }) do if fromTypes[t] then el = t break end end
  local why = tostring(from.id) .. " -> " .. tostring(to and to.id)
  if not (el and to) then return false, why end
  if not toTypes[WEAKER[el]] then return false, why .. " (not " .. WEAKER[el] .. ")" end
  for t in pairs(toTypes) do
    if RESISTS[PLAYER[el]][t] then return false, why .. " (" .. t .. " resists " .. PLAYER[el] .. ")" end
  end
  if from.stage ~= to.stage then return false, why .. " (stage " .. tostring(to.stage) .. ")" end
  return true, why
end

--- exports.speciesFor (DS games), for a mod that rolls the map's table itself. `o`:
---   api, generation, data, with(changes)
---   cases   { { mapId, ctx, roll() -> number, level, want = { [id] = percent } } }
---   own     { mapId, number, level }: a slot of that map, LEGENDARIES off
---   foreign { mapId, number, level, ctx }: rolls that are not the map's own
function H.speciesForChecks(T, o)
  local api, Records, Runtime = o.api, require("src.mods.DSRecords"), require("src.mods.Runtime")
  local function numberOf(id) return Records.number(id, "species", o.generation, o.data) end
  T.eq(type(api.speciesFor), "function", "speciesFor is there")

  local lookOf = {} -- a species with looks is listed once
  for _, c in ipairs(api.candidates({})) do for _, v in ipairs(c.variants or {}) do lookOf[v] = c.id end end
  for _, case in ipairs(o.cases) do
    local mapId, ctx, name = case[1], case[2], "speciesFor " .. case[1] .. " " .. (case[2].table or case[2].terrain)
    local got, numbers, changed, levels, kept, n = {}, 0, 0, 0, 0, 0
    while n < 3000 do
      local number, level = case[3]()
      if number then
        n = n + 1
        -- (a number and an id mean the same)
        local rolled = { species = n % 2 == 0 and number or Records.id(number, "species", o.generation, o.data), level = level }
        local before = rolled.species
        local id, newLevel, index = api.speciesFor(mapId, rolled, ctx)
        if not id then kept = kept + 1 else
          got[lookOf[id] or id] = (got[lookOf[id] or id] or 0) + 1
          if index ~= numberOf(id) then numbers = numbers + 1 end
          if newLevel ~= level then levels = levels + 1 end
        end
        if rolled.species ~= before or rolled.level ~= level then changed = changed + 1 end
      end
    end
    local far, foreign = {}, {}
    for id, chance in pairs(case.want) do
      if math.abs((got[id] or 0) / 30 - chance) > 3.5 then far[#far + 1] = id .. " " .. (got[id] or 0) / 30 .. "/" .. chance end
    end
    for id in pairs(got) do if not case.want[id] then foreign[#foreign + 1] = id end end
    T.check(next(case.want) ~= nil, name .. ": listed")
    T.eq(kept, 0, name .. ": every roll of its own is answered")
    T.eq(table.concat(foreign, " "), "", name .. ": only the map's own Pokemon")
    T.eq(table.concat(far, " "), "", name .. ": as often as the odds say")
    T.eq(numbers, 0, name .. ": with the engine's own number")
    T.eq(levels, 0, name .. ": at the level rolled")
    T.eq(changed, 0, name .. ": the caller's roll is not written to")
  end
  for _, f in ipairs(o.foreign) do
    T.eq(api.speciesFor(f[1], { species = f[2], level = f[3] }, f[4]), nil,
      "speciesFor leaves " .. f[1] .. " " .. f[2] .. " level " .. f[3] .. " " .. tostring(f[4].kind or "") .. " alone")
  end
  local mapId, number, level = o.own[1], o.own[2], o.own[3]
  local grass = { terrain = "grass" }
  for _, mode in ipairs({ "seeded", "map", "random" }) do
    o.with({ spawn_mode = mode })
    T.check(api.speciesFor(mapId, { species = number, level = level }, grass) ~= nil, "speciesFor answers under " .. mode)
  end
  o.with({ spawn_mode = "complete", enabled = "off" })
  T.eq(api.speciesFor(mapId, { species = number, level = level }, grass), nil, "speciesFor is nil with MODERN SPAWNS off")
  o.with({ enabled = "on" })
  for _, bad in ipairs({ { nil, {} }, { mapId, nil }, { mapId, {} }, { mapId, { species = 99999, level = 5 } }, { "NOWHERE", { species = number, level = level } } }) do
    T.eq(api.speciesFor(bad[1], bad[2]), nil, "speciesFor answers nonsense with nil")
  end

  -- every species it can choose, forms and looks too, is known by the engine's number
  local wrong, forms = {}, 0
  for _, c in ipairs(api.candidates({ maxGeneration = 10, includeSpecial = true })) do
    local ids = { c.id }
    for _, v in ipairs(c.variants or {}) do ids[#ids + 1] = v end
    if c.form or #ids > 1 then forms = forms + 1 end
    for _, id in ipairs(ids) do
      if not c.special then
        api.chainRecord(id, "win")
        local bonus = api.chainBonus(numberOf(id))
        if not bonus or api.chain().species ~= id then wrong[#wrong + 1] = id end
        api.chainRecord(numberOf(id), "run")
        if api.chain() then wrong[#wrong + 1] = id .. " (run)" end
      end
    end
  end
  T.eq(table.concat(wrong, " ", 1, math.min(8, #wrong)), "", "chainBonus and chainRecord take the engine's number (" .. forms .. " with forms)")

  -- the engine's own events (src/core/game<N>/Lifecycle.lua) count, and the chain reaches speciesFor
  local chained
  for id in pairs(o.cases[1].want) do if not chained or id < chained then chained = id end end
  for _ = 1, 9 do
    Runtime.emit("battle.started", { kind = "wild", speciesId = numberOf(chained),
      species = o.generation == 4 and chained or numberOf(chained) })
    Runtime.emit("battle.ended", { result = "win" })
  end
  local chain = api.chain()
  T.check(chain and chain.species == chained and chain.count == 9, "battle.started / battle.ended count the chain")
  local id = api.speciesFor(o.cases[1][1], { species = number, level = level }, grass)
  T.eq(id, chained, "at 9 speciesFor answers the chained species")
  api.chainRecord(chained, "run")
end

return H
