-- TRAINER TEAMS on Red, Blue and Yellow: the trainer data, who is who, and the
-- trainer.party hook's shape.
--
-- Trainers are classes (OPP_BROCK) with parties ({ { species, level } }); the
-- hook gets (class, party index, the party's data rows) and must never change
-- those shared rows: it answers with new ones. Gym leaders' and the Elite
-- Four's signature moves (applySpecialMoves, after the hook) still apply: the
-- gym's type is kept, so they fit. Red/Blue/Yellow have no held items.

return function(reg)
  local A = { generation = 1, cartGeneration = 1 }

  -- Gym leaders and the Elite Four keep their type for every Pokemon
  A.GYM_TYPES = {
    OPP_BROCK = "ROCK", OPP_MISTY = "WATER", OPP_LT_SURGE = "ELECTRIC", OPP_ERIKA = "GRASS",
    OPP_KOGA = "POISON", OPP_SABRINA = "PSYCHIC", OPP_BLAINE = "FIRE", OPP_GIOVANNI = "GROUND",
    OPP_LORELEI = "ICE", OPP_BRUNO = "FIGHTING", OPP_AGATHA = "GHOST", OPP_LANCE = "DRAGON",
  }
  local RIVAL = { OPP_RIVAL1 = true, OPP_RIVAL2 = true, OPP_RIVAL3 = true }
  -- the Elite Four (BOSS POWER-UPS: always one, as on Gold and FireRed; the Champion is the
  -- rival's last battle)
  local ELITE = { OPP_LORELEI = true, OPP_BRUNO = true, OPP_AGATHA = true, OPP_LANCE = true }
  -- BOSS POWER-UPS' villain roles (src/trainer_power.lua): Giovanni leads Team Rocket (his
  -- Gym is his last battle). Read by nothing else: teams and items stay as they are.
  local VILLAIN = { OPP_GIOVANNI = "leader" }
  -- no held items here: a Mega Stone or Z-Crystal can't be handed over (Terastallization only)
  A.powerItems = false

  -- One identity per trainer that should look the same across fights: the
  -- rival (every fight, every starter), each gym leader / Elite Four member;
  -- everyone else is their own class and party.
  function A.identityOf(class, partyIndex)
    if RIVAL[class] then return "rival" end
    if A.GYM_TYPES[class] then return class end
    return class .. "#" .. tostring(partyIndex)
  end

  local function rowsOf(party)
    local rows = {}
    for i, slot in ipairs(party or {}) do
      if type(slot) ~= "table" or type(slot.species) ~= "string" then return nil end
      rows[i] = { species = slot.species, level = tonumber(slot.level) or 5 }
    end
    return #rows > 0 and rows or nil
  end

  -- Every identity's Pokemon over all its battles: { [identity] = {
  -- appearances = { {species, level} }, gymType, boss } }.
  function A.identities()
    local out = {}
    for _, class in ipairs(reg.ids("trainers")) do
      local record = reg.get("trainers", class)
      for i, party in ipairs(type(record) == "table" and record.parties or {}) do
        local rows = rowsOf(party)
        if rows then
          local id = A.identityOf(class, i)
          local info = out[id] or { appearances = {}, gymType = A.GYM_TYPES[class],
                                    boss = A.GYM_TYPES[class] ~= nil or RIVAL[class] == true }
          out[id] = info
          local top
          for _, r in ipairs(rows) do
            info.appearances[#info.appearances + 1] = r
            top = math.max(top or r.level, r.level)
          end
          -- the lowest and highest of its battles' top levels: the rival's first and final
          -- battle, a villain leader's last (BOSS POWER-UPS)
          if top then
            info.firstTop = math.min(info.firstTop or top, top)
            info.lastTop = math.max(info.lastTop or top, top)
          end
        end
      end
    end
    return out
  end

  -- This battle as the planner sees it, or nil (not a party this mod knows).
  function A.read(class, partyIndex, party)
    if type(class) ~= "string" then return nil end
    local rows = rowsOf(party)
    if not rows then return nil end
    return { identity = A.identityOf(class, partyIndex), key = class .. "#" .. tostring(partyIndex),
             gymType = A.GYM_TYPES[class], boss = A.GYM_TYPES[class] ~= nil or RIVAL[class] == true,
             elite = ELITE[class] == true, villain = VILLAIN[class], rows = rows }
  end

  -- the battle WoobleDex asks about (its trainer planner's question) as read's key
  function A.keyOf(info)
    if type(info) ~= "table" or type(info.trainerClass) ~= "string" then return nil end
    return info.trainerClass .. "#" .. tostring(info.trainerId or 1)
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

  -- A changed slot is a new row (the game's rows are its data, never changed); TRAINER LEVELS'
  -- new levels come in battle.levels.
  function A.write(party, battle, species)
    local out = {}
    for i, slot in ipairs(party) do
      local id, level = species[i] or slot.species, battle.levels and battle.levels[i] or slot.level
      if id == slot.species and level == slot.level then
        out[i] = slot
      else
        out[i] = { species = id, level = level, nickname = slot.nickname }
      end
    end
    return out
  end

  -- Pokemon.new needs the species' level-1 moves and learnset
  function A.canShow(id)
    local rec = reg.get("pokemon", id)
    return type(rec) == "table" and type(rec.level1Moves) == "table" and type(rec.learnset) == "table"
  end

  function A.itemAvailable() return false end

  return A
end
