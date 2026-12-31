-- MODERN TRAINERS on Black and White (a preview, as the rest there): the trainer data, who is who,
-- and the trainer.party hook's shape.
--
-- A trainer is a number with one party, in a class that is a number too. The hook gets (class,
-- trainer id, the battle's freshly built Pokemon as mod API 3 records). Classes are told by number,
-- the same in every language. The Battle Subway builds its trainers itself and never comes here.
--
-- Two rivals: Cheren takes the starter that beats yours, Bianca the one yours beats.

return function(reg, mod)
  -- (powerItems: WoobleDex's Mega Stones and Z-Crystals can be held here)
  local A = { generation = 5, cartGeneration = 5, powerItems = true }

  -- Gym Leaders and the Elite Four keep their type, by class
  A.GYM_TYPES = {
    [10] = "FIRE", [11] = "GRASS", [12] = "WATER", [19] = "NORMAL", [20] = "BUG", [21] = "ELECTRIC",
    [22] = "GROUND", [23] = "FLYING", [54] = "ICE", [55] = "DRAGON", [56] = "DRAGON", -- Chili to Drayden
    [78] = "GHOST", [79] = "FIGHTING", [80] = "DARK", [81] = "PSYCHIC", -- Shauntal, Marshal, Grimsley, Caitlin
  }
  local CHEREN, BIANCA = 37, 38
  local RIVAL = { [CHEREN] = true, [BIANCA] = true }
  -- N as he travels, with Team Plasma, and in his castle
  local N = { [40] = true, [47] = true, [101] = true }
  -- bosses with no single type: the rivals, N, Ghetsis, Alder, Cynthia, Morimoto
  local BOSS = { [CHEREN] = true, [BIANCA] = true, [40] = true, [47] = true, [101] = true, [82] = true,
                 [89] = true, [97] = true, [100] = true }
  -- the last battles: every Pokemon may hold an item (ON + ITEMS)
  local ELITE = { [78] = true, [79] = true, [80] = true, [81] = true, [82] = true, [89] = true, [97] = true,
                  [100] = true, [101] = true }
  local VILLAIN = { [82] = "leader" }
  -- the Subway Bosses' stand-ins
  local OTHERS = { [88] = true, [102] = true }
  -- the dragon N comes with is the story's own
  local KEPT = { RESHIRAM = true, ZEKROM = true }

  -- every trainer once: [id] = { class, name, party }
  local trainers
  local function all()
    if trainers then return trainers end
    local out, any = {}, false
    for _, id in ipairs(reg.ids("trainers")) do
      local record = reg.get("trainers", id)
      local class = type(record) == "table" and type(record.native) == "table" and tonumber(record.native.class)
      if class and not OTHERS[class] and tostring(record.name or ""):find("%S") and record.parties and record.parties[1] then
        out[tonumber(id)] = { class = class, name = tostring(record.name or "?"), party = record.parties[1] }
        any = true
      end
    end
    if any then trainers = out end
    return out
  end

  local function identityOf(t)
    if t.class == CHEREN then return "rival" end
    if t.class == BIANCA then return "bianca" end
    if N[t.class] then return "n" end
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
                                      rival = RIVAL[t.class], easy = t.class == BIANCA or nil }
      out[identity] = info
      -- the lowest and highest of its battles' top levels: a rival's first and final battle
      local top
      for _, m in ipairs(t.party) do
        local level = tonumber(m.level) or 5
        -- (no plan for N's dragon: it stays)
        if not KEPT[m.species] then
          info.appearances[#info.appearances + 1] = { species = m.species, level = level }
        end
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

  -- Cheren fights beside the player once: the engine loads a partner's team without a hook, so his
  -- would be the only one with the game's own starter. Once per engine module, re-pointed on every
  -- load; every other partner is left alone.
  function A.install()
    local okF, Formation = pcall(require, "src.core.game5.battle.Formation")
    local okH, DSHooks = pcall(require, "src.mods.DSHooks")
    if not (okF and okH and type(Formation) == "table" and Formation.configure) then return end
    local slot = Formation.__modernSpawnsPartner
    if not slot then
      slot = { original = Formation.configure }
      Formation.__modernSpawnsPartner = slot
      Formation.configure = function(b, options)
        if slot.on then pcall(slot.on, b, options) end
        return slot.original(b, options)
      end
    end
    slot.on = function(b, options)
      if not (options.allyTrainerId and not options.allyTrainer and b.game == mod.game) then return end
      local partner = b.data:trainer(options.allyTrainerId)
      if not RIVAL[partner.class] then return end
      A.beside = true -- (on the player's side: no boss power-up, so no stone to hold either)
      local ok, party = pcall(DSHooks.trainerParty, b.game, partner.class, partner.id, partner.party)
      A.beside = nil
      if not ok then return end
      partner.party = party
      options.allyTrainer = partner
    end
    mod.events:on("session.ending", function() slot.on = nil end)
  end

  return A
end
