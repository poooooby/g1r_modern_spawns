-- TRAINER TEAMS on Gold, Silver and Crystal: the trainer data, who is who,
-- and the trainer.party hook's shape.
--
-- Trainers are classes (FALKNER) holding named members (FALKNER1) with
-- parties ({ species, level, item?, moves? }). The hook gets (class, member
-- id, the battle's freshly built Pokemon); a changed slot is rebuilt the way
-- the game builds a trainer's Pokemon (Mon.new, fixed trainer DVs), so its
-- stats, moves and name are the new species'. The Battle Tower (member id 1)
-- and link battles (no class) are left alone here.

return function(reg, mod)
  local A = { generation = 2, cartGeneration = 2 }

  local function engine(name)
    local ok, module = pcall(require, name)
    return ok and type(module) == "table" and module or nil
  end

  -- Gym leaders, the Elite Four and the champion keep their type
  A.GYM_TYPES = {
    FALKNER = "FLYING", BUGSY = "BUG", WHITNEY = "NORMAL", MORTY = "GHOST", CHUCK = "FIGHTING",
    JASMINE = "STEEL", PRYCE = "ICE", CLAIR = "DRAGON",
    BROCK = "ROCK", MISTY = "WATER", LT_SURGE = "ELECTRIC", ERIKA = "GRASS", JANINE = "POISON",
    SABRINA = "PSYCHIC", BLAINE = "FIRE",
    WILL = "PSYCHIC", KOGA = "POISON", BRUNO = "FIGHTING", KAREN = "DARK", CHAMPION = "DRAGON",
  }
  -- bosses with no single type, and the rival
  local BOSS = { BLUE = true, RED = true, RIVAL1 = true, RIVAL2 = true }
  local RIVAL = { RIVAL1 = true, RIVAL2 = true }
  -- the Elite Four and the champion: every Pokemon may hold an item (ON + ITEMS)
  local ELITE = { WILL = true, KOGA = true, BRUNO = true, KAREN = true, CHAMPION = true }
  -- BOSS POWER-UPS' villain roles (src/trainer_power.lua): Team Rocket's Executives. Read by
  -- nothing else: teams and items stay as they are.
  local VILLAIN = { EXECUTIVEM = "admin", EXECUTIVEF = "admin" }
  -- a Mega Stone or Z-Crystal is held like any item
  A.powerItems = true

  -- A class's trainers: { id, name, party }. API 3 gives a class's parties in order; who each one
  -- is (the id the hook goes by) is only in the cart's own record, kept under `native`.
  local function membersOf(class)
    local record = reg.get("trainers", class)
    if type(record) ~= "table" then return {} end
    local own = type(record.native) == "table" and record.native.trainers or {}
    local out = {}
    for i, party in ipairs(record.parties or {}) do
      local who = own[i] or {}
      out[i] = { id = who.id, name = (record.partyNames or {})[i] or who.name, party = party }
    end
    return out
  end

  local members = {}
  local function memberOf(class, memberId)
    if not members[class] then
      members[class] = {}
      for _, member in ipairs(membersOf(class)) do
        if member.id and not members[class][member.id] then members[class][member.id] = member end
      end
    end
    return members[class][memberId]
  end

  function A.identityOf(class, member)
    if RIVAL[class] then return "rival" end
    return class .. ":" .. tostring(member and member.name or "?")
  end

  local function isBoss(class) return A.GYM_TYPES[class] ~= nil or BOSS[class] == true end

  function A.identities()
    local out = {}
    for _, class in ipairs(reg.ids("trainers")) do
      for _, member in ipairs(membersOf(class)) do
        local id = A.identityOf(class, member)
        local info = out[id] or { appearances = {}, gymType = A.GYM_TYPES[class], boss = isBoss(class) }
        out[id] = info
        -- the lowest and highest of its battles' top levels: the rival's
        -- first and final battle (ON + ITEMS)
        local top
        for _, row in ipairs(member.party or {}) do
          if type(row.species) == "string" then
            local level = tonumber(row.level) or 5
            info.appearances[#info.appearances + 1] = { species = row.species, level = level }
            top = math.max(top or level, level)
          end
        end
        if top then
          info.firstTop = math.min(info.firstTop or top, top)
          info.lastTop = math.max(info.lastTop or top, top)
        end
      end
    end
    return out
  end

  -- Only story trainers: a member id the data knows (the Battle Tower passes
  -- the number 1, link battles no class).
  function A.read(class, memberId, party)
    if type(class) ~= "string" or type(memberId) ~= "string" then return nil end
    local member = memberOf(class, memberId)
    if not member or type(party) ~= "table" or #party == 0 then return nil end
    local rows = {}
    for i, mon in ipairs(party) do
      if type(mon) ~= "table" or type(mon.species) ~= "string" then return nil end
      local own = member.party and member.party[i]
      rows[i] = { species = reg.speciesId(mon.species), level = tonumber(mon.level) or 5,
                  item = mon.item, customMoves = own and own.moves and #own.moves > 0 }
    end
    return { identity = A.identityOf(class, member), key = class .. ":" .. memberId,
             gymType = A.GYM_TYPES[class], boss = isBoss(class), elite = ELITE[class] == true,
             villain = VILLAIN[class], rows = rows }
  end

  -- the battle WoobleDex asks about (its trainer planner's question) as read's key
  function A.keyOf(info)
    if type(info) ~= "table" or type(info.trainerClass) ~= "string" or info.trainerId == nil then return nil end
    return info.trainerClass .. ":" .. tostring(info.trainerId)
  end

  local function data() return mod.game and mod.game.data end

  local function plainType(t) return t and (tostring(t):gsub("_TYPE$", "")) or nil end

  -- WoobleDex's MOVE SPLIT (option move_split, off by default; one setting for every game):
  -- physical or special by the move itself, as its battles then resolve every hit, from the
  -- move's damage class in today's games (its moveById export). nil while the option is off,
  -- for a status move, or without WoobleDex: the game's own split by type stands
  -- (src/trainer_items.lua). Choice Band / Choice Specs follow it.
  local function splitCategory(id)
    local okO, on = pcall(function()
      local options = mod.game.mods.modOptions
      return options and options.national_dex_gen3 and options.national_dex_gen3.move_split
    end)
    if not (okO and on == true) then return nil end
    local okF, dex = pcall(function() return mod:find("national_dex_gen3") end)
    local fn = okF and type(dex) == "table" and type(dex.exports) == "table" and dex.exports.moveById
    if type(fn) ~= "function" then return nil end
    local ok, rec = pcall(fn, id)
    local c = ok and type(rec) == "table" and rec.damageClass
    return (c == "physical" or c == "special") and c or nil
  end

  -- move -> { name, type (plain), power, accuracy, category? (MOVE SPLIT only) }
  local function moveInfo(id)
    local m = data() and data().moves and data().moves[id]
    if not m then return nil end
    return { name = m.id or id, type = plainType(m.type), power = m.power, accuracy = m.accuracy,
             category = splitCategory(id) }
  end

  local function typesOf(species)
    local def = data() and data().pokemon and data().pokemon[species]
    local set = {}
    for _, t in ipairs(def and def.types or {}) do set[plainType(t)] = true end
    return set
  end

  -- a built set (see src/trainers.lua buildSet), for the species' own moves
  function A.builtSet(Planner, species, level)
    local def = data() and data().pokemon and data().pokemon[species]
    if not def then return nil end
    return Planner.buildSet(def.levelMoves, level, typesOf(species), moveInfo)
  end

  -- the moves its item is chosen by (built set)
  function A.movesFor(species, level)
    local out = {}
    local Planner = A.Planner
    for _, id in ipairs(Planner and A.builtSet(Planner, species, level) or {}) do
      local m = moveInfo(id)
      if m then out[#out + 1] = m end
    end
    return out
  end

  function A.statsOf(species)
    local def = data() and data().pokemon and data().pokemon[species]
    local b = def and def.baseStats or {}
    return { hp = b.hp, attack = b.attack, defense = b.defense, speed = b.speed,
             spAttack = b.specialAttack, spDefense = b.specialDefense }
  end

  -- An item the game has AND can hold to some effect: the cart's own held
  -- effect, or one WoobleDex registered and runs (its newer held items).
  function A.itemAvailable(name)
    local items = data() and data().items
    local item = items and items[name]
    if not item then return false end
    if item.heldEffect and item.heldEffect ~= "HELD_NONE" then return true end
    local ok, dex = pcall(function() return mod:find("national_dex_gen3") end)
    local held = ok and dex and dex.exports and dex.exports._heldModern
    return type(held) == "table" and type(held.byId) == "table" and held.byId[name] ~= nil
  end

  -- TRAINER LEVELS: the player's party levels (eggs left out)
  function A.playerLevels(game)
    local out = {}
    for _, mon in ipairs(game and game.save and game.save.party or {}) do
      local level = type(mon) == "table" and not mon.isEgg and tonumber(mon.level)
      if level then out[#out + 1] = level end
    end
    return out
  end

  local TRAINER_DVS = { attack = 9, defense = 8, speed = 8, special = 8 }

  local STATS = { "hp", "attack", "defense", "speed", "specialAttack", "specialDefense" }

  -- The party with each changed slot's Pokemon (this battle's own, freshly built) given its new
  -- species, item or TRAINER LEVELS level: the numbers and moves are the ones the game builds a
  -- trainer's Pokemon with. The game itself follows with its name, types and gender.
  function A.write(party, battle, species, items)
    local Mon = engine("src.battle.gen2.Mon")
    local d = data()
    if not (Mon and d) then return nil end
    for i, mon in ipairs(party) do
      local own = battle.rows[i].species
      local newSpecies = species[i] or own
      local item = items and items[i]
      local level = battle.levels and battle.levels[i] or mon.level
      if newSpecies ~= own or level ~= mon.level then
        local dvs = {}
        for k, v in pairs(TRAINER_DVS) do dvs[k] = v end
        local built = Mon.new(d, newSpecies, level, { dvs = dvs })
        if built then
          local custom = battle.rows[i].customMoves
          if custom and newSpecies ~= own then
            custom = A.Planner and A.builtSet(A.Planner, newSpecies, level)
            if custom then
              built.moves = {}
              for j, id in ipairs(custom) do
                local pp = d.moves and d.moves[id] and d.moves[id].pp or 0
                built.moves[j] = { id = id, pp = pp, maxPp = pp }
              end
            end
            custom = false
          end
          -- (the game's own moves for its own Pokemon stay, at any level)
          if not custom then
            local moves = {}
            for j, m in ipairs(built.moves) do moves[j] = { id = m.id, pp = m.pp, maxPp = m.maxPp or m.pp } end
            mon.moves = moves
          end
          mon.species, mon.level = newSpecies, level
          for _, key in ipairs(STATS) do mon.stats[key] = built.stats[key] end
          mon.maxHp, mon.hp = built.maxHp, built.hp
        end
      end
      if item then mon.item = item end
    end
    return party
  end

  function A.canShow(id)
    local d = data()
    if d and d.pokemon then return d.pokemon[id] ~= nil end
    return reg.get("pokemon", id) ~= nil
  end

  return A
end
