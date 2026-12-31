-- MODERN TRAINERS on HeartGold and SoulSilver (a preview, as the rest there): the trainer data,
-- who is who, and the trainer.party hook's shape.
--
-- A trainer is a number with one party, in a class that is a number too. The hook gets (class,
-- trainer id, the battle's freshly built Pokemon as mod API 3 records). Classes are told by number,
-- the same in every language. The Battle Frontier builds its trainers itself and never comes here.

return function(reg, mod)
  -- (powerItems: WoobleDex's Mega Stones and Z-Crystals can be held here)
  local A = { generation = 4, cartGeneration = 4, powerItems = true }

  -- Gym Leaders, the Elite Four and the Champion keep their type, by class
  A.GYM_TYPES = {
    [66] = "FLYING", [67] = "BUG", [70] = "NORMAL", [72] = "GHOST", [73] = "ICE", [74] = "STEEL",
    [75] = "FIGHTING", [76] = "DRAGON", -- Falkner to Clair
    [98] = "ROCK", [103] = "WATER", [104] = "ELECTRIC", [105] = "GRASS", [106] = "POISON",
    [107] = "PSYCHIC", [108] = "FIRE", -- Brock to Blaine
    [87] = "PSYCHIC", [88] = "DARK", [89] = "POISON", [112] = "FIGHTING", -- Will, Karen, Koga, Bruno
    [86] = "DRAGON", -- Lance
  }
  -- Silver, and the "???" of his first battle in Cherrygrove (class Passerby)
  local RIVAL = { [23] = true, [119] = true }
  -- bosses with no single type: Red, Blue, Giovanni and the rival
  local BOSS = { [109] = true, [110] = true, [124] = true, [23] = true, [119] = true }
  -- the Elite Four and the Champion: every Pokemon may hold an item (ON + ITEMS)
  local ELITE = { [86] = true, [87] = true, [88] = true, [89] = true, [112] = true }
  -- Team Rocket's Executives and Giovanni (as Gen 2 and 3 name them; read by BOSS POWER-UPS and TOUGH)
  local VILLAIN = { [114] = "admin", [116] = "admin", [117] = "admin", [118] = "admin", [124] = "leader" }
  -- left alone: those who fight beside the player (Cheryl, Riley, Marley, Buck, Mira; Lance in the
  -- Rocket hideout) and the Frontier Brains' stand-ins
  local OTHERS = { [90] = true, [91] = true, [92] = true, [93] = true, [94] = true, [123] = true,
                   [97] = true, [99] = true, [100] = true, [101] = true, [102] = true }

  -- every trainer once: [id] = { class, name, party }
  local trainers
  local function all()
    if trainers then return trainers end
    local out, any = {}, false
    for _, id in ipairs(reg.ids("trainers")) do
      local record = reg.get("trainers", id)
      local class = type(record) == "table" and type(record.native) == "table" and tonumber(record.native.class)
      if class and not OTHERS[class] and record.parties and record.parties[1] then
        out[tonumber(id)] = { class = class, name = tostring(record.name or "?"), party = record.parties[1] }
        any = true
      end
    end
    if any then trainers = out end
    return out
  end

  local function identityOf(t)
    if RIVAL[t.class] then return "rival" end
    return t.class .. ":" .. t.name
  end
  local function isBoss(class) return A.GYM_TYPES[class] ~= nil or BOSS[class] == true end

  function A.identities()
    local out, order = {}, {}
    for id in pairs(all()) do order[#order + 1] = id end
    table.sort(order)
    for _, id in ipairs(order) do
      local t = all()[id]
      local identity = identityOf(t)
      local info = out[identity] or { appearances = {}, gymType = A.GYM_TYPES[t.class], boss = isBoss(t.class),
                                      rival = RIVAL[t.class] }
      out[identity] = info
      -- the lowest and highest of its battles' top levels: the rival's first and final battle
      local top
      for _, m in ipairs(t.party) do
        local level = tonumber(m.level) or 5
        info.appearances[#info.appearances + 1] = { species = m.species, level = level }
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
    local id = tonumber(trainerId)
    local t = id and all()[id]
    if not t or type(party) ~= "table" or #party == 0 then return nil end
    local rows = {}
    for i, mon in ipairs(party) do
      if type(mon) ~= "table" or type(mon.species) ~= "string" then return nil end
      local own = t.party[i]
      local item = mon.item
      if item == "NONE" then item = nil end
      local moves = {}
      for j, m in ipairs(type(mon.moves) == "table" and mon.moves or {}) do moves[j] = type(m) == "table" and m.id or m end
      rows[i] = { species = mon.species, level = tonumber(mon.level) or 5, item = item, moves = moves,
                  customMoves = own and type(own.moves) == "table" and #own.moves > 0 }
    end
    return { identity = identityOf(t), key = "trainer:" .. id, gymType = A.GYM_TYPES[t.class],
             boss = isBoss(t.class), rival = RIVAL[t.class], elite = ELITE[t.class] == true,
             villain = VILLAIN[t.class], rows = rows }
  end

  function A.keyOf(info)
    local id = type(info) == "table" and tonumber(info.trainerId)
    return id and ("trainer:" .. id) or nil
  end

  -- ------------------------------------------------------------ moves

  -- move -> { name, type, power, accuracy, category }: physical or special is the move's own here
  local moves = {}
  local function moveInfo(id)
    if moves[id] == nil then
      local m = reg.get("moves", id)
      moves[id] = type(m) == "table" and { name = id, type = m.type and (tostring(m.type):gsub("_TYPE$", "")) or nil,
        power = m.power, accuracy = (tonumber(m.accuracy) or 0) > 0 and m.accuracy or nil,
        category = m.category ~= "status" and m.category or nil } or false
    end
    return moves[id] or nil
  end
  A.moveInfo = moveInfo

  -- { { level, move } } in the order it learns them
  local function learnset(species)
    local rec = reg.get("pokemon", species)
    local out = {}
    if type(rec) ~= "table" then return out end
    for _, move in ipairs(rec.level1Moves or {}) do out[#out + 1] = { level = 1, move = move } end
    for _, row in ipairs(rec.learnset or {}) do out[#out + 1] = { level = tonumber(row.level) or 1, move = row.move } end
    return out
  end

  -- the last four it knows at that level, as the game gives a Pokemon it builds
  local function levelMoves(species, level)
    local out = {}
    for _, row in ipairs(learnset(species)) do
      local known = false
      for _, m in ipairs(out) do known = known or m == row.move end
      if row.level <= level and not known then
        if #out == 4 then table.remove(out, 1) end
        out[#out + 1] = row.move
      end
    end
    return out
  end

  local function typesOf(species)
    local rec, set = reg.get("pokemon", species), {}
    for _, t in ipairs(type(rec) == "table" and rec.types or {}) do set[(tostring(t):gsub("_TYPE$", ""))] = true end
    return set
  end

  function A.builtSet(Planner, species, level)
    return Planner.buildSet(learnset(species), level, typesOf(species), moveInfo)
  end

  -- the moves a battle's Pokemon gets as `species` at `level`, or nil: it keeps its own
  local function newMoves(row, species, level)
    if species == row.species and (level == row.level or row.customMoves) then return nil end
    if not row.customMoves then return levelMoves(species, level) end
    return A.Planner and A.builtSet(A.Planner, species, level) or levelMoves(species, level)
  end

  -- what it knows in that battle (a Z-Crystal must fit one of them)
  function A.movesAt(battle, i, species, level)
    local out, row = {}, battle.rows[i]
    for _, id in ipairs(newMoves(row, species, level) or row.moves) do out[#out + 1] = moveInfo(id) end
    return out
  end

  -- the moves its item is chosen by
  function A.movesFor(species, level)
    local out = {}
    for _, id in ipairs(A.Planner and A.builtSet(A.Planner, species, level) or {}) do out[#out + 1] = moveInfo(id) end
    return out
  end

  function A.statsOf(species)
    local rec = reg.get("pokemon", species)
    local b = type(rec) == "table" and rec.baseStats or {}
    return { hp = b.hp, attack = b.attack, defense = b.defense, speed = b.speed,
             spAttack = b.specialAttack, spDefense = b.specialDefense }
  end

  function A.canShow(species, level) return #levelMoves(species, level or 100) > 0 end

  -- ------------------------------------------------------------ items and levels

  -- an item the game has and that does something held
  local items = {}
  function A.itemAvailable(name)
    if items[name] == nil then
      local item = reg.get("items", name)
      local effect = type(item) == "table" and type(item.native) == "table" and tonumber(item.native.holdEffect)
      items[name] = (effect or 0) ~= 0
    end
    return items[name]
  end

  -- TRAINER LEVELS: the player's party levels (eggs left out)
  function A.playerLevels(game)
    local out = {}
    for _, mon in ipairs(game and game.player and game.player.party or {}) do
      local level = type(mon) == "table" and not mon.egg and tonumber(mon.level)
      if level then out[#out + 1] = level end
    end
    return out
  end

  -- ------------------------------------------------------------ write

  -- Each changed Pokemon (this battle's own) with its new species, level, moves and item. The game
  -- works out its stats, ability, gender and name; it keeps the old moves, so they always go along.
  function A.write(party, battle, species, chosen)
    for i, mon in ipairs(party) do
      local row = battle.rows[i]
      local newSpecies = species[i] or row.species
      local level = battle.levels and battle.levels[i] or row.level
      local changed = newSpecies ~= row.species
      if changed or level ~= row.level then
        local set = newMoves(row, newSpecies, level)
        if changed then mon.species = newSpecies end
        mon.level = level
        if set and #set > 0 then
          local list = {}
          for j, id in ipairs(set) do list[j] = { id = id } end
          mon.moves = list
        end
      end
      if chosen and chosen[i] then mon.item = chosen[i] end
    end
    return party
  end

  -- Two trainers at once (Lance and Clair at the Dragon's Den) and a partner beside the player (Silver
  -- there): boss power-ups go to the first of the two, whose battle it is. Which ones are loaded beside
  -- them is only known where the battle is put together. Once per engine module, re-pointed on every load.
  function A.install()
    local ok, Modes = pcall(require, "src.core.game4.battle.Modes")
    if not (ok and type(Modes) == "table" and Modes.trainer) then return end
    local slot = Modes.__modernSpawnsPair
    if not slot then
      slot = { original = Modes.trainer }
      Modes.__modernSpawnsPair = slot
      Modes.trainer = function(cart, player, id, onEnd, second)
        if slot.on then slot.on(second) end
        local out = { pcall(slot.original, cart, player, id, onEnd, second) }
        if slot.on then slot.on(nil) end
        if not out[1] then error(out[2], 0) end
        return unpack(out, 2)
      end
    end
    slot.on = function(second)
      A.beside = nil
      if second == nil then return end
      local with = type(second) == "table" and second or { trainer = second }
      local set = {}
      for _, who in pairs({ with.trainer, with.partner }) do
        if tonumber(who) then set["trainer:" .. tonumber(who)] = true end
      end
      A.beside = set
    end
    mod.events:on("session.ending", function() slot.on = nil A.beside = nil end)
  end

  return A
end
