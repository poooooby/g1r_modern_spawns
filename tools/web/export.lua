-- Export a game for the web spawn finder (dev tool, not shipped).
--
--   luajit mods/modern_spawns/tools/web/export.lua [game] [outdir]     (from the gen1recomp root)
--
-- game: red blue yellow gold silver crystal firered leafgreen ruby sapphire emerald (each
-- imported under <game>/ in the engine checkout), always with WoobleDex.
--
-- Loads the game headless with WoobleDex and WoobleSpawns (as the tests do) and writes:
--   <outdir>/<game>.lua            the snapshot tools/web/spawn_web.lua runs on: every wild
--                                  map's tables as the adapter hands them to the generator, its
--                                  name, the candidate pool as SpeciesPool.build leaves it, and
--                                  the species names
--   <outdir>/<game>_expected.txt   the real mod's exports.encounters for every map, over a grid
--                                  of seeds and settings, one line per Pokemon (Web.lines form)
-- It then runs spawn_web.lua on the snapshot under LuaJIT and compares, so a mismatch in the
-- mirror shows before the browser's Lua (tools/web/parity.mjs) is involved.
--
-- The snapshot is the game's own encounter data: keep it out of git (tools/web/out/ is ignored).
package.path = "./?.lua;./?/init.lua;" .. package.path

local GAME = arg[1] or "emerald"
local OUT = arg[2] or "mods/modern_spawns/tools/web/out"
local ROOT = "mods/modern_spawns"

local T = require("tests.modkit")
local H = dofile(ROOT .. "/tests/_helpers.lua")

local function readManifest(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text:match('"version"%s*:%s*"([^"]+)"')
end

-- ------------------------------------------------------------ load the game

local GENERATION = ({ red = 1, blue = 1, yellow = 1, gold = 2, silver = 2, crystal = 2,
  firered = 3, leafgreen = 3, ruby = 3, sapphire = 3, emerald = 3 })[GAME]
assert(GENERATION, "unknown game " .. tostring(GAME))
local cacheRoot, data
if GENERATION == 3 then
  cacheRoot = H.mountGen3(GAME)
  data = H.gen3Data(GAME)
elseif GENERATION == 2 then
  data = H.gen2Data(GAME)
else
  -- Data:load reads the unversioned cache (Red's); the cart's own wild data, map headers and
  -- town map are swapped in, as tests/yellow_test.lua does
  require("src.core.GameVersion").set(GAME)
  data = require("src.core.Data")
  data:load()
  local function cart(name) return dofile(GAME .. "/data/generated/" .. name .. ".lua") end
  data.encounters = cart("encounters")
  data.field = cart("field")
  data.maps = cart("maps")
  data.constants.mapOrder = cart("constants").mapOrder
end
local run = T.sdk.loadMods({ "mods/national_dex_gen3", ROOT }, { data = data, generation = GENERATION })
assert(#run.errors == 0, "mods failed to load: " .. tostring(run.errors[1]))
local loader = run.loader
loader.modSave.modern_spawns = { seed = "HOENN" }
loader.modOptions.modern_spawns = { enabled = "on", max_generation = "9" }
local set, game = H.manager(loader)
game.data = data
local ex = loader.exports.modern_spawns

-- the world exactly as src/runtime.lua builds it
local Config = H.module("src/config.lua")
local MapContext = H.module("src/map_context.lua")
local SpeciesPool = H.module("src/species_pool.lua")
local profiles = H.module("data/spawn_profiles.lua")
local timeData = H.module("data/time_of_day.lua")
-- (the records as the mod reads them: mod API 3's, through src/content.lua)
local Content = H.module("src/content.lua")({ generation = GENERATION, game = game,
  content = require("src.mods.UnifiedContent").new(loader, loader.mods.modern_spawns, loader.content) })
local reg = { get = Content.get, ids = Content.ids, speciesId = Content.speciesId }
local world = H.module("src/adapters/gen" .. GENERATION .. ".lua")(reg, MapContext, { game = game })
function world.species()
  local out = {}
  for _, id in ipairs(reg.ids("pokemon")) do
    local record = reg.get("pokemon", id)
    if type(record) == "table" then
      if record.id == nil then
        local c = {}
        for k, v in pairs(record) do c[k] = v end
        c.id = id
        record = c
      end
      out[#out + 1] = record
    end
  end
  return out
end
local dex = loader.exports.national_dex_gen3
world.evolutionOf = dex and dex.evolutionsOf or nil
world.woobleDexForms = dex ~= nil
local pool = SpeciesPool.build(world, profiles, Config.generationOfDex, timeData)

-- ----------------------------------------------------------------- snapshot

local maps, mapList, seen = {}, {}, {}
for _, id in ipairs(world.mapOrder()) do
  if not seen[id] then seen[id] = true; mapList[#mapList + 1] = id end
end
-- maps with only rods or Rock Smash (no land or water table: not in mapOrder)
local rest = {}
local candidates = {}
for _, name in ipairs({ "encounters", "maps" }) do
  for _, id in ipairs(reg.ids(name)) do candidates[#candidates + 1] = id end
end
if data.gen2Maps then for id in pairs(data.gen2Maps) do candidates[#candidates + 1] = id end end
for _, alias in ipairs(candidates) do
  local id = world.canonicalMap and world.canonicalMap(alias) or alias
  if type(id) == "string" and not seen[id] then
    seen[id] = true
    local okT, t = pcall(world.tables, id)
    local okF, f = pcall(world.fixedTables, id)
    if (okT and t and #t > 0) or (okF and f and #f > 0) then rest[#rest + 1] = id end
  end
end
table.sort(rest)
for _, id in ipairs(rest) do mapList[#mapList + 1] = id end
-- Copies of the game's own tables, taken before the mod is asked anything: live sync
-- (src/live_sync.lua) writes the generated species into the game's data, and on Gen 1/2 the
-- registry is that very data, so a later read would see a seed's picks instead of the cart's.
local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = deepCopy(x) end
  return out
end
local vanilla = {}
for _, id in ipairs(mapList) do
  vanilla[id] = { tables = deepCopy(world.tables(id)), fixed = deepCopy(world.fixedTables(id)) }
end

-- the page lists only maps a player can meet something on (Gen 2's rods need water on the
-- map), but every map stays in the snapshot: the generator draws for each one in map order,
-- shown or not, and those draws move its history
local allMaps = mapList
do
  local kept = {}
  for _, id in ipairs(mapList) do
    local enc = ex.encounters(id, { time = "all" })
    if enc and #enc.sections > 0 then kept[#kept + 1] = id end
  end
  mapList = kept
end
local function mapDef(id)
  local def = (data.maps and data.maps[id]) or reg.get("maps", id)
  if type(def) ~= "table" then
    -- an alias without a map record: the one sharing its mapGroup:mapNum
    local rec = reg.get("encounters", id)
    for _, other in ipairs(reg.ids("maps")) do
      local o = reg.get("maps", other)
      if rec and type(o) == "table" and o.mapGroup == rec.mapGroup and o.mapNum == rec.mapNum then return o end
    end
  end
  return type(def) == "table" and def or nil
end
-- the place each map is on, for the region map: Gen 3 its region map section, Gen 2 its
-- landmark, Gen 1 its town map location (numbered by name, below)
local landmarks = GENERATION == 2 and data.gen2Landmarks and data.gen2Landmarks.landmarks or nil
local townMap = GENERATION == 1 and data.field and data.field.townMap or nil
local locationIds = {}
if townMap then
  local names = {}
  for _, loc in pairs(townMap.locations) do names[loc.name] = true end
  local list = {}
  for name in pairs(names) do list[#list + 1] = name end
  table.sort(list)
  for i, name in ipairs(list) do locationIds[name] = i end
end
local function sectionOf(id)
  if GENERATION == 3 then
    local def = mapDef(id)
    return def and tonumber(def.regionMapSectionId) or nil
  elseif GENERATION == 2 then
    local m = data.gen2Maps[id]
    local lm = m and tonumber(m.landmark)
    return lm and lm > 0 and lm or nil
  end
  local loc = townMap and townMap.locations[id]
  return loc and locationIds[loc.name] or nil
end
-- the map record as the generator reads it (MapContext: tileset and environment only; Gen 1/2
-- records also carry the whole block layout, which the page has no use for)
local function infoOf(id)
  local info = world.mapInfo(id)
  if type(info) ~= "table" then return nil end
  return { tileset = info.tileset, environment = info.environment }
end
for _, id in ipairs(allMaps) do
  maps[id] = { name = ex.areaName(id), info = infoOf(id), tables = vanilla[id].tables,
               fixed = vanilla[id].fixed, section = sectionOf(id),
               noWater = world.hasWater and not world.hasWater(id) or nil }
end
-- a name several maps share (a cave's floors on Gen 1/2) becomes the map's own id, so each
-- area in the list can be told apart
do
  local count = {}
  for _, m in pairs(maps) do count[m.name] = (count[m.name] or 0) + 1 end
  for id, m in pairs(maps) do
    if count[m.name] > 1 then m.name = (id:gsub("^%u%u_", ""):gsub("_", " ")) end
  end
end

-- The region map, for the page to draw its own (never the game's picture). Every game comes
-- out the same shape:
--   region = { name, panels = { { name, width, height, layout = rows of section ids, -1 = none } },
--              sections = { [id] = { name, kind = "town"?, panel, x, y, dungeon = true? } } }
-- x, y is where a section's marker goes, in cells. A section with cells is clicked on them; a
-- dungeon (no cells of its own: it sits inside a route's) is a marker on its spot.
--   Hoenn (R/S/E): the Pokenav map's 28 x 15 layout; dungeons at their region map rectangle.
--   Kanto + Sevii (FR/LG): the four region map layouts, and their dungeon grids.
--   Gen 1 / Gen 2: the town map (Pokegear map) has one point per place, so the outdoor places
--   (towns and routes: the maps with connections) get a cell at their point and each connection
--   is drawn as a line of cells between two of them; everything else is a dungeon marker.
local NONE = -1
local wildSections = {}
for _, m in pairs(maps) do if m.section then wildSections[m.section] = true end end
local function isTown(name)
  name = tostring(name or ""):gsub("\n", " ")
  return name:match("TOWN$") or name:match("CITY$") or name:match("PLATEAU$") or name:match(" ISLAND$")
end

-- the cell of a section nearest its cells' middle: where its marker goes
local function finish(region, nameOf, townOf, dungeonAt)
  local cells = {}
  for p, panel in ipairs(region.panels) do
    for y, row in ipairs(panel.layout) do
      for x, sec in ipairs(row) do
        if sec ~= NONE then
          local l = cells[sec] or {}
          cells[sec] = l
          l[#l + 1] = { p, x - 1, y - 1 }
        end
      end
    end
  end
  local sections, missing = {}, {}
  for sec, list in pairs(cells) do
    local p, sx, sy, n = list[1][1], 0, 0, 0
    for _, c in ipairs(list) do if c[1] == p then sx, sy, n = sx + c[2], sy + c[3], n + 1 end end
    local cx, cy, best, bx, by = sx / n, sy / n, math.huge, nil, nil
    for _, c in ipairs(list) do
      local d = c[1] == p and (c[2] - cx) ^ 2 + (c[3] - cy) ^ 2 or math.huge
      if d < best then best, bx, by = d, c[2], c[3] end
    end
    sections[sec] = { name = nameOf(sec), kind = townOf(sec) and "town" or nil, panel = p, x = bx + 0.5, y = by + 0.5 }
  end
  for sec in pairs(wildSections) do
    if not sections[sec] then
      local at = dungeonAt(sec)
      if at then
        sections[sec] = { name = nameOf(sec), panel = at[1], x = at[2], y = at[3], dungeon = true }
      else
        missing[#missing + 1] = tostring(nameOf(sec) or sec)
      end
    end
  end
  region.sections = sections
  if #missing > 0 then print("  no place on the map for: " .. table.concat(missing, ", ")) end
  return region
end

local function regionHoenn()
  local okM, man = pcall(dofile, cacheRoot .. "/rse/region_map/manifest.lua")
  local okS, pack = pcall(dofile, cacheRoot .. "/region_map/map_sections.lua")
  if not (okM and okS and type(man) == "table" and type(pack) == "table" and man.layout) then return nil end
  local none = man.mapsecs and man.mapsecs.NONE
  local layout = {}
  for y, row in ipairs(man.layout) do
    layout[y] = {}
    for x, sec in ipairs(row) do layout[y][x] = sec == none and NONE or sec end
  end
  local first, last = man.mapsecs.LITTLEROOT_TOWN, man.mapsecs.EVER_GRANDE_CITY
  local function rect(sec) return pack.sections[sec] end
  return finish({ name = "HOENN", panels = { { name = "HOENN", width = #layout[1], height = #layout, layout = layout } } },
    function(sec) local s = rect(sec); return s and s.name or nil end,
    function(sec) return first and sec >= first and sec <= last end,
    function(sec)
      local s = rect(sec)
      return s and { 1, s.x + s.width / 2, s.y + s.height / 2 } or nil
    end)
end

local function regionSevii()
  local okL, L = pcall(dofile, cacheRoot .. "/region_map/layouts.lua")
  local okS, pack = pcall(dofile, cacheRoot .. "/region_map/map_sections.lua")
  if not (okL and okS and type(L) == "table" and type(pack) == "table" and L[0]) then return nil end
  local function known(sec) return pack.sections[sec] ~= nil end
  local LABEL = { kanto = "KANTO", sevii123 = "SEVII 1-3", sevii45 = "SEVII 4-5", sevii67 = "SEVII 6-7" }
  local panels, dungeons = {}, {}
  for i = 0, 3 do
    local l = L[i]
    if l then
      local layout = {}
      for y, row in ipairs(l.map) do
        layout[y] = {}
        for x, sec in ipairs(row) do layout[y][x] = known(sec) and sec or NONE end
      end
      panels[#panels + 1] = { name = LABEL[l.name] or l.name:upper(), width = #layout[1], height = #layout, layout = layout }
      for y, row in ipairs(l.dungeon or {}) do
        for x, sec in ipairs(row) do
          if known(sec) and not dungeons[sec] then dungeons[sec] = { #panels, x - 0.5, y - 0.5 } end
        end
      end
    end
  end
  -- places the region map has no spot for, put where they are in the game: the seven Tanoby
  -- chambers west to east along Tanoby Ruins, the S.S. Anne at Vermilion's harbour, Altering
  -- Cave on Outcast Island
  local function cellsNamed(name)
    for p, panel in ipairs(panels) do
      local list = {}
      for y, row in ipairs(panel.layout) do
        for x, sec in ipairs(row) do
          if sec ~= NONE and pack.sections[sec] and pack.sections[sec].name == name then list[#list + 1] = { p, x - 0.5, y - 0.5 } end
        end
      end
      if #list > 0 then
        table.sort(list, function(a, b) return a[2] < b[2] end)
        return list
      end
    end
    return nil
  end
  local HOST = { ["S.S. ANNE"] = "VERMILION CITY", ["ALTERING CAVE"] = "OUTCAST ISLAND" }
  local CHAMBERS = { "MONEAN CHAMBER", "LIPTOO CHAMBER", "WEEPTH CHAMBER", "DILFORD CHAMBER",
                     "SCUFIB CHAMBER", "RIXY CHAMBER", "VIAPOIS CHAMBER" }
  local function hosted(sec)
    local name = pack.sections[sec] and pack.sections[sec].name
    for i, chamber in ipairs(CHAMBERS) do
      if name == chamber then
        local ruins = cellsNamed("TANOBY RUINS")
        return ruins and ruins[math.min(i, #ruins)] or nil
      end
    end
    local host = HOST[name] and cellsNamed(HOST[name])
    return host and host[1] or nil
  end
  return finish({ name = "KANTO", panels = panels },
    function(sec) return pack.sections[sec] and pack.sections[sec].name or nil end,
    function(sec) return pack.sections[sec] and isTown(pack.sections[sec].name) end,
    function(sec) return dungeons[sec] or hosted(sec) end)
end

-- Gen 1 / Gen 2: points joined by their connections
local function regionPoints()
  local nodes = {}        -- section -> { panel, x, y, name, outdoor }
  local mapsOf = {}       -- map id -> section (every map with a place)
  local panelsInfo, connections = {}, {}
  if GENERATION == 1 then
    panelsInfo = { { name = "KANTO" } }
    for id, m in pairs(data.maps) do
      local loc = townMap.locations[id]
      if type(m) == "table" and loc then
        local sec = locationIds[loc.name]
        mapsOf[id] = sec
        local outdoor = type(m.connections) == "table" and next(m.connections) ~= nil
        local n = nodes[sec] or { panel = 1, x = loc.x, y = loc.y, name = loc.name }
        nodes[sec] = n
        n.outdoor = n.outdoor or outdoor
        for _, c in pairs(m.connections or {}) do
          if type(c) == "table" and c.map then connections[#connections + 1] = { id, c.map } end
        end
      end
    end
  else
    -- Johto's landmarks come first; Kanto's start at Pallet Town (the Fast Ship, last, is Johto's)
    local byIndex, kantoFirst = {}, math.huge
    for _, lm in pairs(landmarks) do byIndex[lm.index] = lm end
    if landmarks.LANDMARK_PALLET_TOWN then kantoFirst = landmarks.LANDMARK_PALLET_TOWN.index end
    local fastShip = landmarks.LANDMARK_FAST_SHIP and landmarks.LANDMARK_FAST_SHIP.index
    panelsInfo = { { name = "JOHTO" }, { name = "KANTO" } }
    for id, m in pairs(data.gen2Maps) do
      local idx = type(m) == "table" and tonumber(m.landmark)
      local lm = idx and idx > 0 and byIndex[idx]
      if lm then
        mapsOf[id] = idx
        local outdoor = type(m.connections) == "table" and next(m.connections) ~= nil
        local panel = (idx >= kantoFirst and idx ~= fastShip) and 2 or 1
        local n = nodes[idx] or { panel = panel, x = lm.x / 8, y = lm.y / 8, name = lm.name:gsub("\n", " ") }
        nodes[idx] = n
        n.outdoor = n.outdoor or outdoor
        for _, c in pairs(m.connections or {}) do
          if type(c) == "table" and c.mapId then connections[#connections + 1] = { id, c.mapId } end
        end
      end
    end
  end
  -- grids: each outdoor place a cell at its point (the nearest free one if two meet)
  local grids, sizes = {}, {}
  for p in ipairs(panelsInfo) do grids[p], sizes[p] = {}, { w = 0, h = 0 } end
  local function at(p, x, y) return grids[p][y] and grids[p][y][x] end
  local function put(p, x, y, sec)
    grids[p][y] = grids[p][y] or {}
    grids[p][y][x] = sec
    if x + 1 > sizes[p].w then sizes[p].w = x + 1 end
    if y + 1 > sizes[p].h then sizes[p].h = y + 1 end
  end
  local cellOf = {}
  local order = {}
  for sec in pairs(nodes) do order[#order + 1] = sec end
  table.sort(order)
  for _, sec in ipairs(order) do
    local n = nodes[sec]
    if n.outdoor then
      local x, y = math.floor(n.x), math.floor(n.y)
      local done = false
      for r = 0, 2 do
        for dy = -r, r do
          for dx = -r, r do
            if not done and math.max(math.abs(dx), math.abs(dy)) == r and x + dx >= 0 and y + dy >= 0
              and not at(n.panel, x + dx, y + dy) then
              put(n.panel, x + dx, y + dy, sec)
              cellOf[sec] = { x + dx, y + dy }
              done = true
            end
          end
        end
      end
    end
  end
  -- each connection a line of cells: a route keeps the cells between it and a town; two
  -- routes (or towns) share them half and half
  table.sort(connections, function(a, b) return a[1] .. a[2] < b[1] .. b[2] end)
  for _, c in ipairs(connections) do
    local sa, sb = mapsOf[c[1]], mapsOf[c[2]]
    local na, nb = sa and nodes[sa], sb and nodes[sb]
    if na and nb and sa ~= sb and na.panel == nb.panel and cellOf[sa] and cellOf[sb] then
      local x0, y0 = cellOf[sa][1], cellOf[sa][2]
      local x1, y1 = cellOf[sb][1], cellOf[sb][2]
      local steps = math.max(math.abs(x1 - x0), math.abs(y1 - y0))
      local ta, tb = isTown(na.name), isTown(nb.name)
      for k = 1, steps - 1 do
        local x = math.floor(x0 + (x1 - x0) * k / steps + 0.5)
        local y = math.floor(y0 + (y1 - y0) * k / steps + 0.5)
        if not at(na.panel, x, y) then
          local owner
          if ta and not tb then owner = sb elseif tb and not ta then owner = sa
          else owner = k <= steps / 2 and sa or sb end
          put(na.panel, x, y, owner)
        end
      end
    end
  end
  local panels = {}
  for p, info in ipairs(panelsInfo) do
    local layout = {}
    for y = 0, sizes[p].h - 1 do
      local row = {}
      for x = 0, sizes[p].w - 1 do row[x + 1] = at(p, x, y) or NONE end
      layout[y + 1] = row
    end
    panels[p] = { name = info.name, width = sizes[p].w, height = sizes[p].h, layout = layout }
  end
  return finish({ name = GENERATION == 1 and "KANTO" or "JOHTO", panels = panels },
    function(sec) return nodes[sec] and nodes[sec].name or nil end,
    function(sec) return nodes[sec] and isTown(nodes[sec].name) end,
    function(sec)
      local n = nodes[sec]
      return n and { n.panel, n.x + (GENERATION == 1 and 0.5 or 0), n.y + (GENERATION == 1 and 0.5 or 0) } or nil
    end)
end

local region
if GENERATION == 3 then region = regionHoenn() or regionSevii() else region = regionPoints() end
if not region then print("no region map for " .. GAME .. ": the page shows the list only") end

local registered, names = {}, {}
for _, id in ipairs(reg.ids("pokemon")) do
  registered[id] = true
  local rec = reg.get("pokemon", id)
  names[id] = type(rec) == "table" and (rec.name or rec.speciesName) or id
end

-- Gen 2: each species' habit on the cart's own clock (world.timeOf), which the generator reads
local timeOf
if world.timeOf then
  timeOf = {}
  for _, c in ipairs(pool.list) do timeOf[c.id] = world.timeOf(c.id) end
end

local snapshot = {
  game = GAME, generation = GENERATION, timeOf = timeOf,
  modVersion = readManifest(ROOT .. "/manifest.json"),
  dexVersion = readManifest("mods/national_dex_gen3/manifest.json"),
  dataVersion = profiles.version or 0, todVersion = timeData and timeData.version or 0,
  mapOrder = world.mapOrder(), mapList = mapList, maps = maps,
  pool = pool.list, registered = registered, names = names, region = region,
}

local RESERVED = {}
for w in ("and break do else elseif end false for function goto if in local nil not or repeat "
          .. "return then true until while"):gmatch("%a+") do RESERVED[w] = true end

local function ser(v)
  local t = type(v)
  if t == "string" then return string.format("%q", v) end
  if t == "boolean" then return tostring(v) end
  if t == "number" then
    if v ~= v then return "0/0" end
    if v == math.huge then return "1/0" end
    if v == -math.huge then return "-1/0" end
    if v == math.floor(v) and math.abs(v) < 2 ^ 53 then return string.format("%d", v) end
    return string.format("%.17g", v)
  end
  if t ~= "table" then error("cannot write a " .. t) end
  local n, count, isArray = #v, 0, true
  for k in pairs(v) do
    count = count + 1
    if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then isArray = false end
  end
  local parts = {}
  if isArray and count == n then
    for i = 1, n do parts[i] = ser(v[i]) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    if type(a) == type(b) then return a < b end
    return type(a) == "number"
  end)
  for _, k in ipairs(keys) do
    local key = type(k) == "string" and k:match("^[%a_][%w_]*$") and not RESERVED[k] and k
      or "[" .. ser(k) .. "]"
    parts[#parts + 1] = key .. "=" .. ser(v[k])
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

if package.config:sub(1, 1) == "\\" then
  os.execute('if not exist "' .. OUT:gsub("/", "\\") .. '" mkdir "' .. OUT:gsub("/", "\\") .. '"')
else
  os.execute('mkdir -p "' .. OUT .. '"')
end
local snapPath = OUT .. "/" .. GAME .. ".lua"
local f = assert(io.open(snapPath, "wb"))
f:write("-- WoobleSpawns web snapshot: ", GAME, " (generated by tools/web/export.lua; the game's own data)\n")
f:write("return ", ser(snapshot), "\n")
f:close()

-- ----------------------------------------------------------------- expected

-- the grid every parity check runs: seeds x SPAWN MODE x GENERATIONS x TIME OF DAY.
-- gen is "N" (GEN 1-N) or a list: "9,10" is GEN 1-9 with GENERATION X, "1,3,6" CUSTOM
local SEEDS = { "HOENN", "WOOBLE", "QZXJKMPA" }
local CASES = {}
for _, seed in ipairs(SEEDS) do
  for _, mode in ipairs({ "complete", "randomized", "seeded" }) do
    for _, gen in ipairs({ "9", "3", "9,10", "1,3,6" }) do
      CASES[#CASES + 1] = { seed = seed, mode = mode, gen = gen, tod = "off" }
    end
    CASES[#CASES + 1] = { seed = seed, mode = mode, gen = "9", tod = "strict", period = "day" }
    CASES[#CASES + 1] = { seed = seed, mode = mode, gen = "9", tod = "prefer", period = "night" }
  end
end
snapshot.cases = CASES

-- the generations a case's gen names, as the page passes them
local function caseGens(gen)
  local list = {}
  if gen:find(",") then
    for g in gen:gmatch("%d+") do list[#list + 1] = tonumber(g) end
  else
    for g = 1, tonumber(gen) do list[#list + 1] = g end
  end
  return list
end

local function caseKey(c)
  return table.concat({ c.seed, c.mode, c.gen, c.tod, c.period or "-" }, ":")
end

local expected = {}
for _, c in ipairs(CASES) do
  set("seed", c.seed)
  set("spawn_mode", c.mode)
  local list = caseGens(c.gen)
  local genX, custom = false, c.gen:find(",") ~= nil
  for _, g in ipairs(list) do if g == 10 then genX = true end end
  if genX and #list == 10 then custom = false end
  set("max_generation", custom and "custom" or tostring(math.min(#list, 9)))
  for g = 1, 9 do set("gen_" .. g, false) end
  for _, g in ipairs(list) do if g <= 9 then set("gen_" .. g, true) end end
  set("gen_x", genX)
  set("time_of_day", c.tod)
  local prefix = caseKey(c)
  for _, mapId in ipairs(mapList) do
    local enc = ex.encounters(mapId, { period = c.period, time = "all" })
    assert(enc and enc.active, "inactive at " .. tostring(mapId))
    for _, sec in ipairs(enc.sections) do
      for _, m in ipairs(sec.mons) do
        expected[#expected + 1] = table.concat({ prefix, mapId, sec.method, sec.time or "-", m.id,
          string.format("%.6f", m.chance), string.format("%d", m.minLevel or 0),
          string.format("%d", m.maxLevel or 0) }, "|")
      end
    end
  end
end
f = assert(io.open(OUT .. "/" .. GAME .. "_expected.txt", "wb"))
f:write(table.concat(expected, "\n"), "\n")
f:close()

-- rewrite the snapshot with the grid, so the browser check runs the same cases
f = assert(io.open(snapPath, "wb"))
f:write("-- WoobleSpawns web snapshot: ", GAME, " (generated by tools/web/export.lua; the game's own data)\n")
f:write("return ", ser(snapshot), "\n")
f:close()
run.release()

-- ------------------------------------------------- the mirror, under LuaJIT

local snap = dofile(snapPath)
local makeWeb = dofile(ROOT .. "/tools/web/spawn_web.lua")
local Web = makeWeb({ Config = H.module("src/config.lua"), Rng = H.module("src/rng.lua"),
                      MapContext = H.module("src/map_context.lua"),
                      Generator = H.module("src/generator.lua"), Rates = H.module("src/rates.lua") }, snap)
local got = {}
for _, c in ipairs(snap.cases) do
  local B = assert(Web.build({ seed = c.seed, mode = c.mode, generations = caseGens(c.gen), timeOfDay = c.tod }))
  for _, line in ipairs(Web.lines(B, c.period, caseKey(c))) do got[#got + 1] = line end
end
local bad = 0
for i = 1, math.max(#got, #expected) do
  if got[i] ~= expected[i] then
    bad = bad + 1
    if bad <= 5 then print("  differs at line " .. i .. ":\n    game " .. tostring(expected[i])
      .. "\n    web  " .. tostring(got[i])) end
  end
end
print(string.format("%s: %d maps, %d candidates, %d cases, %d lines; LuaJIT mirror: %s",
  GAME, #mapList, #snap.pool, #snap.cases, #expected, bad == 0 and "identical" or (bad .. " lines differ")))
print("wrote " .. snapPath)
-- out/ must stay out of the mod's package (modkit skips exact paths only)
if not os.execute('node "' .. ROOT .. '/tools/web/ignore.mjs"') then
  print("couldn't run tools/web/ignore.mjs: run it before packing the mod")
end
