-- TRAINER TEAMS on FireRed, LeafGreen, Ruby, Sapphire and Emerald (story
-- trainers; the facilities are src/facilities_gen3.lua).
--
-- The hook gets (trainer class number, trainer id, the party with species,
-- moves and held items as names -- Gen3Compat.partyNames). A changed row gets
-- the new species' numeric slot, no moves (the engine teaches the moves it
-- knows at that level) or a built set where the game gave it custom moves,
-- and an item in both `heldItem` and `item` (the battle reads `item`). Only
-- story trainers: a trainer id the trainers pack knows, never 0 (Trainer
-- Tower), 1024 (secret bases) or nil (Frontier, Trainer Hill, link battles).

return function(reg, mod, world)
  local A = { generation = 3, cartGeneration = 3 }

  local function engine(name)
    local ok, module = pcall(require, name)
    return ok and type(module) == "table" and module or nil
  end

  -- by trainer name, for LEADER / ELITE FOUR / CHAMPION
  A.GYM_TYPES = {
    BROCK = "ROCK", MISTY = "WATER", ["LT. SURGE"] = "ELECTRIC", ERIKA = "GRASS", KOGA = "POISON",
    SABRINA = "PSYCHIC", BLAINE = "FIRE", GIOVANNI = "GROUND",
    LORELEI = "ICE", BRUNO = "FIGHTING", AGATHA = "GHOST", LANCE = "DRAGON",
    ROXANNE = "ROCK", BRAWLY = "FIGHTING", WATTSON = "ELECTRIC", FLANNERY = "FIRE", NORMAN = "NORMAL",
    WINONA = "FLYING", ["TATE&LIZA"] = "PSYCHIC", JUAN = "WATER", WALLACE = "WATER",
    SIDNEY = "DARK", PHOEBE = "GHOST", GLACIA = "ICE", DRAKE = "DRAGON",
  }
  local TYPED = { LEADER = true, ["ELITE FOUR"] = true, CHAMPION = true }
  local BOSS = { LEADER = true, ["ELITE FOUR"] = true, CHAMPION = true, RIVAL = true,
                 ["AQUA LEADER"] = true, ["MAGMA LEADER"] = true }

  local function pack()
    local Trainers = engine("src.core.game3.scripting.trainers")
    local ok, p = pcall(function() return Trainers and Trainers.pack() end)
    return ok and type(p) == "table" and p or nil
  end

  -- The cart's own names, by trainer number: who is who is told by them (LEADER, BROCK), and a
  -- translation mod changes both the names and the class names in the pack. The engine reads the
  -- cart's pack again for this, once; its own (merged) pack is put back.
  local cartOf, cartFor
  local function cartRow(id, p)
    if cartFor ~= p then
      cartOf, cartFor = nil, p
      local Trainers = engine("src.core.game3.scripting.trainers")
      local kept = Trainers and Trainers._pack
      if kept then
        Trainers._pack = nil
        local ok, raw = pcall(Trainers.pack)
        Trainers._pack = kept
        if ok and type(raw) == "table" and type(raw.trainers) == "table" then
          cartOf = {}
          for n, t in pairs(raw.trainers) do
            cartOf[n] = { name = t.name, class = t.class,
                          className = t.className or (raw.classNames and raw.classNames[t.class]) }
          end
        end
      end
    end
    return cartOf and cartOf[id]
  end

  local RSE_RIVALS = { MAY = true, BRENDAN = true }
  -- BOSS POWER-UPS' villain roles (src/trainer_power.lua). Read by nothing else: teams and
  -- items stay as they are. FireRed / LeafGreen's Giovanni is class BOSS in the Rocket Hideout
  -- and Silph Co. (never his last: that is his Gym, class LEADER).
  local VILLAIN = { ["MAGMA LEADER"] = "leader", ["AQUA LEADER"] = "leader", BOSS = "leader",
                    ["MAGMA ADMIN"] = "admin", ["AQUA ADMIN"] = "admin" }
  -- a Mega Stone or Z-Crystal is held like any item
  A.powerItems = true
  local rivalNames
  local function classify(id, p)
    local row = cartRow(id, p) or p.trainers[id]
    local className = tostring(row.className or (p.classNames and p.classNames[row.class]) or "")
    local name = tostring(row.name or "?")
    if not rivalNames then
      rivalNames = {}
      for n, own in pairs(p.trainers or {}) do
        local t = cartRow(n, p) or own
        local cn = t.className or (p.classNames and p.classNames[t.class])
        if cn == "RIVAL" and t.name then rivalNames[t.name] = true end
      end
    end
    -- FireRed's rival keeps one name across the RIVAL and CHAMPION classes
    local identity = className .. ":" .. name
    if (className == "RIVAL" or className == "CHAMPION") and rivalNames[name] then identity = "rival" end
    local gymType = TYPED[className] and A.GYM_TYPES[name] or nil
    local boss = BOSS[className] == true or className:find("TRAINER", 1, true) ~= nil and name ~= "?"
    -- Ruby, Sapphire and Emerald's rival is May or Brendan (POKéMON TRAINER)
    local rival = identity == "rival" or (className:find("TRAINER", 1, true) ~= nil and RSE_RIVALS[name] == true)
    -- the Elite Four and the champion: every Pokemon may hold an item (ON + ITEMS)
    local elite = className == "ELITE FOUR" or className == "CHAMPION"
    -- Team Magma and Team Aqua keep their element (Planner.TEAM_THEMES)
    local team = className:find("MAGMA", 1, true) and "MAGMA" or className:find("AQUA", 1, true) and "AQUA" or nil
    -- (a villain: its leader or an admin; FireRed's Rocket Admins are TEAM ROCKET "ADMIN")
    local villain = VILLAIN[className] or (className == "TEAM ROCKET" and name == "ADMIN" and "admin")
      or (className == "LEADER" and name == "GIOVANNI" and "leader") or nil
    local villainFinale = className ~= "BOSS"
    -- (a story boss for BOSS POWER-UPS: `boss` also takes in every COOLTRAINER, whose name
    -- holds "TRAINER", for held items; power-ups only POKéMON TRAINER May, Brendan, Wally...)
    local story = BOSS[className] == true or (className:find("^POK") ~= nil and className:find("TRAINER", 1, true) ~= nil
      and name ~= "?" and name ~= "")
    return identity, gymType, boss, rival, elite, team, villain, villainFinale, story
  end

  -- the registry id for a numeric species slot (the cart's own and modded)
  local idOfSlot
  local function speciesIdOf(slot)
    if not idOfSlot then
      idOfSlot = {}
      for _, id in ipairs(reg.ids("pokemon")) do
        local rec = reg.get("pokemon", id)
        local index = type(rec) == "table" and tonumber(rec.index)
        -- a form shares nothing here: the base species keeps its own slot
        if index and not (rec.form or rec.baseSpecies) then idOfSlot[index] = idOfSlot[index] or id end
      end
    end
    return idOfSlot[tonumber(slot) or -1]
  end
  A.speciesIdOf = speciesIdOf

  function A.identities()
    local p = pack()
    local out = {}
    for id, row in pairs(p and p.trainers or {}) do
      local identity, gymType, boss, rival, _, team = classify(id, p)
      local info = out[identity] or { appearances = {}, gymType = gymType, boss = boss, rival = rival, team = team }
      out[identity] = info
      -- the lowest and highest of its battles' top levels: the rival's first
      -- and final battle (ON + ITEMS)
      local top
      for _, m in ipairs(row.party or {}) do
        local id = speciesIdOf(m.species)
        local level = tonumber(m.level) or 5
        if id then info.appearances[#info.appearances + 1] = { species = id, level = level } end
        top = math.max(top or level, level)
      end
      if top then
        info.firstTop = math.min(info.firstTop or top, top)
        info.lastTop = math.max(info.lastTop or top, top)
      end
    end
    return out
  end

  function A.read(_, trainerId, party)
    trainerId = tonumber(trainerId)
    if not trainerId or trainerId <= 0 or trainerId == 1024 or type(party) ~= "table" or #party == 0 then
      return nil
    end
    local p = pack()
    local own = p and p.trainers and p.trainers[trainerId]
    if not own then return nil end
    local identity, gymType, boss, rival, elite, team, villain, villainFinale, story = classify(trainerId, p)
    local rows = {}
    for i, row in ipairs(party) do
      if type(row) ~= "table" then return nil end
      local id = reg.speciesId and reg.speciesId(row.species) or row.species
      -- a two-opponent battle merges two trainers' parties: each row is its own trainer's
      local rowOwner = tonumber((row.native or row).trainerId)
      local rowIdentity
      if rowOwner and rowOwner ~= trainerId and p.trainers[rowOwner] then
        rowIdentity = (classify(rowOwner, p))
      end
      local item = row.item
      if item == "NONE" or item == "ITEM_NONE" then item = nil end
      rows[i] = { species = id, level = tonumber(row.level) or 5, item = item,
                  customMoves = type(row.moves) == "table" and #row.moves > 0,
                  identity = rowIdentity }
    end
    return { identity = identity, key = "trainer:" .. trainerId, gymType = gymType, boss = boss,
             rival = rival, elite = elite, team = team, villain = villain, story = story,
             villainFinale = villain == "leader" and villainFinale or nil, rows = rows }
  end

  -- the battle WoobleDex asks about (its trainer planner's question) as read's key
  function A.keyOf(info)
    local id = type(info) == "table" and tonumber(info.trainerId)
    return id and ("trainer:" .. id) or nil
  end

  -- ------------------------------------------------------------ moves

  local TYPE_NAMES
  local function typeName(t)
    if type(t) == "string" then return (t:gsub("_TYPE$", ""):gsub("^TYPE_", "")) end
    if not TYPE_NAMES then
      TYPE_NAMES = {}
      local Types = engine("src.core.game3.battle.types")
      for name, id in pairs(Types and Types.ID or {}) do TYPE_NAMES[id] = name end
    end
    return TYPE_NAMES[tonumber(t) or -1]
  end

  -- WoobleDex's MOVE SPLIT (option, off by default): physical or special by the move itself, as
  -- its battles then resolve every hit. Its hub (Types.__ndxSplit, installed once per engine)
  -- answers nil while the option is off, and for a move with no class; the engine's own class,
  -- by type, then stands. Choice Band / Choice Specs follow it (src/trainer_items.lua).
  local function splitCategory(num)
    local Types = engine("src.core.game3.battle.types")
    local hub = Types and Types.__ndxSplit
    if type(hub) ~= "table" or type(hub.categoryOf) ~= "function" then return nil end
    local ok, c = pcall(hub.categoryOf, tonumber(num))
    return ok and (c == "physical" or c == "special") and c or nil
  end

  local function moveInfo(num)
    local Moves = engine("src.core.game3.battle.moves")
    local ok, m = pcall(function() return Moves.get(num) end)
    if not ok or type(m) ~= "table" then return nil end
    return { name = m.id, type = typeName(m.type), power = m.power, accuracy = m.accuracy, pp = m.pp,
             category = splitCategory(num) or (m.category ~= "status" and m.category or nil) }
  end

  local function slotOf(id)
    local rec = reg.get("pokemon", id)
    return type(rec) == "table" and tonumber(rec.index) or nil
  end
  A.slotOf = slotOf
  A.moveInfo = moveInfo

  local function learnset(id)
    local Pokemon = engine("src.core.game3.pokemon")
    local slot = slotOf(id)
    local out = {}
    if not (Pokemon and slot) then return out end
    for _, r in ipairs(Pokemon.learnset(slot) or {}) do
      out[#out + 1] = { level = tonumber(r.level or r[1]) or 1, move = tonumber(r.move or r[2]) }
    end
    return out
  end

  local function typesOf(id)
    local rec = reg.get("pokemon", id)
    local set = {}
    for _, t in ipairs(type(rec) == "table" and rec.types or {}) do
      local n = typeName(t)
      if n then set[n] = true end
    end
    return set
  end

  function A.builtSet(Planner, id, level)
    return Planner.buildSet(learnset(id), level, typesOf(id), moveInfo)
  end

  function A.movesFor(id, level)
    local out = {}
    for _, num in ipairs(A.Planner and A.builtSet(A.Planner, id, level) or {}) do
      local m = moveInfo(num)
      if m then out[#out + 1] = m end
    end
    return out
  end

  function A.statsOf(id)
    local rec = reg.get("pokemon", id)
    local b = type(rec) == "table" and rec.baseStats or {}
    return { hp = b.hp, attack = b.attack, defense = b.defense, speed = b.speed,
             spAttack = b.spAttack or b.specialAttack, spDefense = b.spDefense or b.specialDefense }
  end

  -- the engine teaches what it knows at that level, and errors on nothing
  function A.canShow(id, level)
    for _, r in ipairs(learnset(id)) do
      if r.level <= (level or 100) and r.move and r.move > 0 then return true end
    end
    return false
  end

  -- ------------------------------------------------------------ items

  local function wooble()
    local ok, dex = pcall(function() return mod:find("national_dex_gen3") end)
    local held = ok and dex and dex.exports and dex.exports._held
    return type(held) == "table" and type(held.state) == "table" and held.state.byId or nil
  end

  -- the item's number, when the game has it AND it does something held
  function A.itemNumber(name)
    local byId = wooble()
    if byId and byId[name] and tonumber(byId[name].index) then return tonumber(byId[name].index) end
    local ItemsData = engine("src.core.game3.items_data")
    local HeldItems = engine("src.core.game3.battle.held_items")
    local ok, num = pcall(function() return ItemsData.toNumericId(name) end)
    if not (ok and tonumber(num)) then return nil end
    local okE, effect = pcall(function() return HeldItems.effectOf(num) end)
    if okE and tonumber(effect) and effect ~= 0 then return tonumber(num) end
    return nil
  end

  function A.itemAvailable(name) return A.itemNumber(name) ~= nil end

  -- a BOSS POWER-UPS item's number (WoobleDex's Mega Stones and Z-Crystals), or nil
  function A.powerItemNumber(name)
    local ItemsData = engine("src.core.game3.items_data")
    local ok, num = pcall(function() return ItemsData.toNumericId(name) end)
    return ok and tonumber(num) or nil
  end

  -- TRAINER LEVELS: the player's party levels (eggs left out)
  function A.playerLevels(game)
    local out = {}
    local party = game and game.session and game.session.party
    for _, mon in ipairs(type(party) == "table" and party or {}) do
      local sp = type(mon) == "table" and tonumber(mon.species or mon.speciesId) or 0
      local level = type(mon) == "table" and tonumber(mon.level)
      if level and sp ~= 0 and sp ~= 412 and not mon.isEgg and not mon.egg then out[#out + 1] = level end
    end
    return out
  end

  -- ------------------------------------------------------------ write

  -- A new species' old moves go before the party is handed on: mod API 3 cannot swap one move of
  -- a Gen 3 trainer's for another (it finds no PP for a move it knows by name), only add them to
  -- a Pokemon with none. The engine teaches a Pokemon left with none the moves it knows.
  local function changes(battle, species, i)
    return species[i] and species[i] ~= battle.rows[i].species and slotOf(species[i]) or nil
  end
  function A.clearMoves(party, battle, species)
    for i, row in ipairs(party) do
      if changes(battle, species, i) then row.moves = {} end
    end
  end

  -- Each changed row (this battle's own copy) with its new species, level and item, by number (by
  -- name a form and its species can be one: see gen3.lua hookId).
  function A.write(party, battle, species, items)
    for i, row in ipairs(party) do
      local newId = species[i]
      local level = battle.levels and battle.levels[i] or battle.rows[i].level
      if battle.levels and battle.levels[i] then row.level = level end
      local slot = changes(battle, species, i)
      if slot then
        row.species = tostring(slot)
        if row.nickname then row.nickname = (reg.get("pokemon", newId) or {}).name end
        local moves = {}
        if battle.rows[i].customMoves and A.Planner then
          for _, num in ipairs(A.builtSet(A.Planner, newId, level) or {}) do
            local m = moveInfo(num)
            if m then moves[#moves + 1] = { id = tostring(num), pp = m.pp, maxPp = m.pp } end
          end
        end
        row.moves = moves
      end
      local item = items and items[i]
      -- (a BOSS POWER-UPS Mega Stone or Z-Crystal: an item with no held effect of its own)
      local num = item and (A.itemNumber(item) or A.powerItemNumber(item))
      if num then row.item = tostring(num) end
    end
    return party
  end

  return A
end
