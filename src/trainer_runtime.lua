-- TRAINER TEAMS wiring (MODERN TRAINERS in the options): the option, the generation cap, the
-- save's seed, the trainer.party hook and the facility wrappers; and TRAINER LEVELS, which
-- raises a story trainer's levels to the player's party (with MODERN TRAINERS on or off).
--
-- Independent of MODERN SPAWNS (the wild tables): it follows GENERATIONS and
-- the save's seed only. The hook is wrapped only while TRAINER TEAMS is ON,
-- and unwrapped when it goes OFF: on Gen 3 any wrapper at all routes every
-- battle through the engine's mod path, so OFF must leave no wrapper behind.
-- Plans are kept per (seed, cap, data version) and drawn per identity the
-- first time one of its battles starts.

return function(deps)
  local mod, Config, Rng, Runtime, Planner, Items, adapter =
    deps.mod, deps.Config, deps.Rng, deps.Runtime, deps.Planner, deps.Items, deps.adapter
  local facilities = deps.facilities
  local Starters = deps.Starters -- STARTER CHOICE's lines (src/starters.lua), optional
  local Power = deps.Power -- BOSS POWER-UPS (src/trainer_power.lua), optional
  local log = mod.log
  local HOOK_PRIORITY = -100
  local ALGO = 4 -- bump when a change would hand existing saves different teams

  local TR = {}
  local unwrap
  local cache = { key = nil }
  local identities -- the cart's trainer data, read once

  local function mode() return Config.trainerTeams(mod) end
  local function levelsMode() return Config.trainerLevels(mod) end
  local own = { key = nil } -- TRAINER LEVELS with MODERN TRAINERS off: the cart's own families
  local swap = { key = nil } -- STARTER CHOICE with MODERN TRAINERS off: every registered family

  -- The generations in force (a Config.genSet), or nil (OFF, no species at
  -- all, or none of the picked generations registered). MODERN SPAWNS
  -- doesn't matter. Its key is "N" for Gen 1-N, as the old single cap.
  function TR.generations()
    if mode() == "off" then return nil end
    return Runtime.registeredGenerations()
  end

  -- The highest generation in force, or nil.
  function TR.cap()
    local gs = TR.generations()
    return gs and gs.max or nil
  end

  function TR.invalidate()
    cache = { key = nil }
    own = { key = nil }
    swap = { key = nil }
  end

  local function state()
    local gs = TR.generations()
    if not gs then return nil end
    local seed = Runtime.seed()
    local key = table.concat({ seed, gs.key, Runtime.dataVersion(), ALGO }, ":")
    if cache.key == key then return cache end
    local pool = Runtime.pool()
    -- cap carries the key into every RNG hash ("N" hashes as the number did)
    local ctx = { pool = pool, cap = gs.key, gens = gs.has, maxGen = gs.max, seed = seed, Rng = Rng,
                  config = Config.TrainerConfig, canShow = adapter.canShow }
    cache = { key = key, ctx = ctx, ix = Planner.index(pool, gs.key, gs.has), plans = {}, facilityMaps = {},
              power = {} }
    return cache
  end
  TR.state = state

  local function identityInfo(identity)
    if not identities then
      local ok, result = pcall(adapter.identities)
      identities = ok and result or {}
      if not ok then log:warn("trainer teams: the trainer data could not be read (%s)", tostring(result)) end
    end
    return identities[identity]
  end

  -- RIVAL STARTER (with STARTER CHOICE's pick): the region the rival's starter line comes
  -- from, and the cart's own region, or nil (the rival exactly as before). Set by
  -- src/starter_choice/init.lua (S.rivalRegion).
  local rivalSource = function() return nil end
  function TR.setRivalSource(fn)
    rivalSource = type(fn) == "function" and fn or function() return nil end
  end
  local function rivalRegion()
    local ok, r, cart = pcall(rivalSource)
    r = ok and tonumber(r) or nil
    if not (r and Starters and Starters.LINES[r]) then return nil end
    return r, tonumber(cart)
  end

  local function isRival(identity, fallback)
    local info = identityInfo(identity) or fallback
    return identity == "rival" or (info and info.rival == true) or false
  end

  local function planFor(st, identity, fallback)
    -- the rival's line from RIVAL STARTER's region (MODERN TRAINERS' fair rule: yours beats
    -- the rival's); nil, the plan is exactly as before
    local region = rivalRegion()
    local hint
    if region and isRival(identity, fallback) then
      local line = Starters.LINES[region]
      hint = function(weaker) return line[tostring(weaker):lower()] end
    end
    local key = hint and (identity .. ":rival:" .. region) or identity
    local plan = st.plans[key]
    if plan then return plan end
    local info = identityInfo(identity) or fallback
    plan = Planner.planIdentity(st.ctx, st.ix, identity, info.appearances, info.gymType,
                                info.easy and "easy" or identity == "rival" or info.rival == true,
                                info.team and Planner.TEAM_THEMES[info.team] or nil, hint)
    st.plans[key] = plan
    return plan
  end

  -- How far into the game a battle is, by its ace's level (Config items):
  -- "early", "mid" or "late".
  local function stageOf(level)
    local rules = Config.TrainerConfig.items
    if level >= rules.late_level then return "late" end
    if level >= rules.mid_level then return "mid" end
    return "early"
  end

  -- Who holds an item in a battle (ON + ITEMS), scaled to how far into the
  -- game it is and how big a battle it is: { [slot] = { role, strong } }.
  -- The Elite Four, champions and the rival's final battle: everyone, any
  -- item. Another major battle (a boss): its ace always, its others by
  -- chance. An ordinary trainer: none early, then one or two. The rival's
  -- first battle: none. Seeded per battle, so a battle always looks the same.
  local function holdersOf(st, battle, ace, aceLevel)
    local rules = Config.TrainerConfig.items
    local stage = stageOf(aceLevel)
    local rng = Rng.new(Rng.hash(st.ctx.seed, st.ctx.cap, "trainers", "items", battle.key, "held"))
    local info = identityInfo(battle.identity)
    local rival = battle.identity == "rival" or battle.rival or (info and info.rival)
    local full = battle.elite == true
    if rival and info and info.firstTop and info.lastTop and info.firstTop < info.lastTop then
      if aceLevel <= info.firstTop then return {} end
      if aceLevel >= info.lastTop then full = true end
    end
    local out = {}
    if full then
      for i in ipairs(battle.rows) do out[i] = { role = i == ace and "ace" or "boss", strong = true } end
      return out
    end
    if battle.boss then
      out[ace] = { role = stage == "early" and "basic" or "ace", strong = stage == "late" }
      for i in ipairs(battle.rows) do
        if i ~= ace and rng:next() < (rules.others[stage] or 0) then
          out[i] = { role = "boss", strong = stage == "late" }
        end
      end
      return out
    end
    -- an ordinary trainer: a few items at most, its strongest Pokemon first;
    -- the ones it already held in the game count
    local want = rules.ordinary[stage] or 0
    local count = math.floor(want)
    if rng:next() < want - count then count = count + 1 end
    local order = {}
    for i in ipairs(battle.rows) do order[#order + 1] = i end
    table.sort(order, function(a, b)
      if battle.rows[a].level ~= battle.rows[b].level then return battle.rows[a].level > battle.rows[b].level end
      return a < b
    end)
    for _, i in ipairs(order) do
      if battle.rows[i].item then count = count - 1 end
    end
    for _, i in ipairs(order) do
      if count <= 0 then break end
      if not battle.rows[i].item then
        out[i] = { role = "basic", strong = false }
        count = count - 1
      end
    end
    return out
  end

  -- ON + ITEMS: one item name (or nil) per slot. The game's own held items
  -- are kept (nil); a battle's highest-level Pokemon is its ace.
  local function itemsFor(st, battle, species)
    if mode() ~= "items" or not adapter.itemAvailable then return nil end
    local ace, aceLevel = nil, -1
    for i, row in ipairs(battle.rows) do
      if row.level >= aceLevel then ace, aceLevel = i, row.level end
    end
    local holders = holdersOf(st, battle, ace, aceLevel)
    -- items of the generations in force, and always the cart's own
    local cartGen = adapter.cartGeneration or 1
    local gens = {}
    for g in pairs(st.ctx.gens) do gens[g] = true end
    for g = 1, cartGen do gens[g] = true end
    local maxGen = math.max(st.ctx.maxGen, cartGen)
    -- no two of an item on one team, by the game's item number where it has one:
    -- two names can be one item (Gen 2's MIRACLEBERRY is Emerald's Lum Berry)
    local function itemKey(name)
      local num = adapter.itemNumber and adapter.itemNumber(name)
      return num or name
    end
    local used, taken, out = {}, {}, {}
    for i, row in ipairs(battle.rows) do
      if row.item then
        used[row.item] = true
        taken[itemKey(row.item)] = true
      end
    end
    local function available(name)
      return not taken[itemKey(name)] and adapter.itemAvailable(name)
    end
    for i, row in ipairs(battle.rows) do
      local holder = holders[i]
      if holder and not row.item then
        local c = st.ix.byId[species[i]]
        if c then
          local canEvolve = #st.ix.next(c.id) > 0
          local name = Items.choose({
            role = holder.role, strong = holder.strong, slot = i,
            mon = { types = c.types, canEvolve = canEvolve,
                    moves = adapter.movesFor and adapter.movesFor(c.id, row.level) or {} },
            stats = adapter.statsOf and adapter.statsOf(c.id) or {},
            maxGen = maxGen, gens = gens, available = available, used = used,
            rng = Rng.new(Rng.hash(st.ctx.seed, st.ctx.cap, "trainers", "items", battle.key, i)),
          })
          if name then
            used[name] = true
            taken[itemKey(name)] = true
            out[i] = name
          end
        end
      end
    end
    return out
  end

  -- WoobleDex's battle gimmicks (exports.gimmicks, version 2 for trainers), or nil
  local function dexGimmicks()
    local ok, dex = pcall(function() return mod:find("national_dex_gen3") end)
    local g = ok and dex and dex.exports and dex.exports.gimmicks
    if type(g) ~= "table" or (tonumber(g.version) or 0) < 2 then return nil end
    return g
  end

  -- BOSS POWER-UPS: the battle's plan (src/trainer_power.lua), or nil. Each kind needs
  -- WoobleDex's say (its option on, the player owns the key item) and its generation in force.
  local function powerFor(st, battle, species, levels)
    if not (Power and Config.bossPowerUps(mod)) then return nil end
    -- (WoobleDex asks for one trainer a battle: whoever fights beside them, or beside the player, gets
    -- no plan, so no stone or crystal it would never use)
    local beside = adapter.beside
    if beside == true or beside and beside[battle.key] then return nil end
    local api = dexGimmicks()
    if not api then return nil end
    local allowed, any = {}, false
    for kind, gen in pairs(Power.GENERATION) do
      allowed[kind] = st.ctx.gens[gen] == true and api.foeAllowed(kind) == true
      any = any or allowed[kind]
    end
    if not any then return nil end
    local word = Rng.hash(st.ctx.seed, st.ctx.cap, "trainers", "power", battle.key)
    -- (Gym Leaders with neighbouring numbers draw nearly the same first number from that: whole
    -- Leagues with a power-up or without. Hashed once more they are independent; Red to Emerald keep
    -- the first way, so a save's bosses stay as they are)
    if (tonumber(adapter.generation) or 1) >= 4 then word = Rng.hash(word) end
    return Power.plan({
      battle = battle, info = identityInfo(battle.identity), species = species,
      typesOf = function(sid)
        local c = st.ix.byId[sid]
        return c and c.typeList or {}
      end,
      movesOf = adapter.movesAt and function(sid, level, slot)
        return adapter.movesAt(battle, slot, sid, levels and levels[slot] or level)
      end or adapter.movesFor,
      allowed = allowed, items = adapter.powerItems == true,
      megaStonesFor = api.megaStonesFor, zCrystalFor = api.zCrystalFor, themes = Planner.TEAM_THEMES,
      rng = Rng.new(word),
      config = Config.TrainerConfig.power,
    })
  end

  -- WoobleDex asks as the battle starts, just after its party was made here
  function TR.powerAsked(info)
    local key = adapter.keyOf and adapter.keyOf(info)
    local p = key and cache.power and cache.power[key]
    if not p then return nil end
    return { slot = p.slot, kind = p.kind, teraType = p.teraType }
  end
  local function offerPlanner()
    local api = dexGimmicks()
    if api and api.setTrainerPlanner then pcall(api.setTrainerPlanner, TR.powerAsked) end
  end

  -- ------------------------------------------------------- TRAINER LEVELS

  -- The player's party average level (eggs left out), or nil.
  local function playerAverage()
    if not adapter.playerLevels then return nil end
    local ok, levels = pcall(adapter.playerLevels, mod.game)
    if not ok or type(levels) ~= "table" or #levels == 0 then return nil end
    local sum = 0
    for _, l in ipairs(levels) do sum = sum + l end
    return sum / #levels
  end
  TR.playerAverage = playerAverage

  -- How many levels above the player's average a battle aims under TOUGH: the Elite Four, the
  -- Champion and the rival's last battle `elite`; a Gym Leader, the rival, a villain leader or
  -- another story boss `boss`; everyone else 0.
  local function bonusOf(battle)
    local rules = Config.TrainerConfig.levels.tough
    local info = identityInfo(battle.identity)
    local rival = battle.identity == "rival" or battle.rival or (info and info.rival)
    if battle.elite then return rules.elite end
    if rival and info and info.lastTop then
      local top = 0
      for _, row in ipairs(battle.rows) do top = math.max(top, row.level) end
      if top >= info.lastTop then return rules.elite end
    end
    -- (Gen 3 `story`: its `boss` also takes in every COOLTRAINER)
    local boss
    if battle.story ~= nil then boss = battle.story else boss = battle.boss end
    if boss or rival or battle.gymType or battle.villain == "leader" then return rules.boss end
    return 0
  end

  -- TRAINER LEVELS: the battle's new level per row ({ [i] = level }), or nil to keep the game's
  -- own. The team is raised by one amount for every Pokemon, so its spread stays, until its
  -- average meets the player's (plus TOUGH's bonus); never lowered.
  local function levelsFor(battle)
    local lm = levelsMode()
    if lm == "off" then return nil end
    local avg = playerAverage()
    if not avg then return nil end
    local sum = 0
    for _, row in ipairs(battle.rows) do sum = sum + row.level end
    local target = avg + (lm == "tough" and bonusOf(battle) or 0)
    local raise = math.floor(target - sum / #battle.rows + 0.5)
    if raise <= 0 then return nil end
    local cap = Config.TrainerConfig.levels.max_level
    local out = {}
    for i, row in ipairs(battle.rows) do out[i] = math.min(cap, row.level + raise) end
    return out
  end
  TR.levelsFor = levelsFor

  -- MODERN TRAINERS off: the cart's own species and generations (Golbat becomes Crobat on Gold,
  -- never on Red), for evolving a raised Pokemon.
  local function ownState()
    local pool = Runtime.pool()
    if not pool then return nil end
    local seed = Runtime.seed()
    local cart = adapter.cartGeneration or 1
    local key = table.concat({ seed, cart, Runtime.dataVersion(), ALGO }, ":")
    if own.key == key then return own end
    local gens = {}
    for g = 1, cart do gens[g] = true end
    own = { key = key, seed = seed, ix = Planner.index(pool, tostring(cart), gens) }
    return own
  end

  -- The game's own Pokemon at their new levels: each evolves as far as its level reaches (a
  -- branching one, Eevee, the same way for one trainer every time).
  local function evolveOwn(battle, levels)
    local os_ = ownState()
    local species = {}
    for i, row in ipairs(battle.rows) do
      local c = os_ and os_.ix.byId[row.species]
      local newId
      if c then
        local identity = row.identity or battle.identity
        local function branch(nodeId, n)
          local rng = Rng.new(Rng.hash(os_.seed, "trainers", "levels", identity, "branch", nodeId))
          return rng:int(1, n)
        end
        newId = Planner.stageFor(os_.ix, Config.TrainerConfig, c.id, levels[i], c.stage or 1, branch)
      end
      species[i] = newId or row.species
    end
    return species
  end

  -- STARTER CHOICE with MODERN TRAINERS off: every species registered, so the rival can take
  -- the counter line of any region (`swap`, declared above).
  local function swapIndex()
    local pool = Runtime.pool()
    if not pool then return nil end
    local key = Runtime.dataVersion()
    if swap.key == key then return swap.ix end
    local gens = {}
    for _, c in ipairs(pool.list) do gens[c.gen] = true end
    swap = { key = key, ix = Planner.index(pool, "starter", gens) }
    return swap.ix
  end

  -- The rival's starter lines move to RIVAL STARTER's region, each keeping its type and its
  -- stage (Charmeleon becomes Quilava), in place in `species`. With MODERN TRAINERS off that
  -- keeps the game's own rule (the rival's starter beats yours); on, the planner's fair line
  -- already comes from that region where GENERATIONS has it, and this moves it where it doesn't.
  -- Returns true when a Pokemon changed.
  local function rivalSwap(battle, species)
    local region = rivalRegion()
    if not region then return false end
    if not isRival(battle.identity, { rival = battle.rival }) then return false end
    local ix = swapIndex()
    if not ix then return false end
    local line = Starters.LINES[region]
    -- the region's line of an element, as a root of the index
    local rootOf = {}
    for _, r in ipairs(ix.roots) do
      local c = ix.byId[r]
      if c then
        for e, dex in pairs(line) do
          if c.dex == dex then rootOf[e] = r end
        end
      end
    end
    local seed = Runtime.seed()
    local function branch(nodeId, n)
      return Rng.new(Rng.hash(seed, "trainers", "starter", nodeId)):int(1, n)
    end
    local changed = false
    local function elementOf(id)
      local c = ix.byId[id]
      local rc = c and ix.byId[ix.root[c.id]]
      local _, e = Starters.lineOf(rc and rc.dex or -1)
      return e
    end
    for i, row in ipairs(battle.rows) do
      -- only where the game's own team has its starter line (not a line the plan gave in
      -- place of another Pokemon)
      local e = elementOf(row.species) and elementOf(species[i])
      local toRoot = e and rootOf[e]
      if toRoot and not (row.identity and row.identity ~= battle.identity) then
        local new = Planner.starterSwap(ix, Config.TrainerConfig, species[i], toRoot, branch)
        if new then
          species[i] = new
          changed = true
        end
      end
    end
    return changed
  end
  TR.rivalSwap = rivalSwap

  -- The new party for a battle, or nil to leave it as it is.
  -- `pass` (the hook's): hands the party on and answers what comes back, once everything about
  -- the battle has been read.
  function TR.party(class, id, party, pass)
    local battle = adapter.read(class, id, party)
    if not battle then return nil end
    local function write(species, items)
      if adapter.clearMoves then adapter.clearMoves(party, battle, species) end
      return adapter.write(pass and pass() or party, battle, species, items)
    end
    local levels = levelsFor(battle)
    local st = state()
    if not st then
      -- MODERN TRAINERS off (or nothing to draw from): TRAINER LEVELS and STARTER CHOICE's rival
      local species
      if levels then
        species = evolveOwn(battle, levels)
      else
        species = {}
        for i, row in ipairs(battle.rows) do species[i] = row.species end
      end
      local swapped = rivalSwap(battle, species)
      if not levels and not swapped then return nil end
      battle.levels = levels
      return write(species)
    end
    -- the rows the team is planned at: raised ones evolve by their new level
    local rows = battle.rows
    if levels then
      rows = {}
      for i, row in ipairs(battle.rows) do
        local r = {}
        for k, v in pairs(row) do r[k] = v end
        r.level, r.raised = levels[i], levels[i] ~= row.level or nil
        rows[i] = r
      end
    end
    local plan = planFor(st, battle.identity,
      { appearances = battle.rows, gymType = battle.gymType, rival = battle.rival, team = battle.team })
    local species = Planner.team(st.ctx, st.ix, plan, rows)
    -- a two-opponent battle: a row of the other trainer follows that trainer's plan
    for i, row in ipairs(battle.rows) do
      if row.identity and row.identity ~= battle.identity then
        local other = planFor(st, row.identity, { appearances = { row } })
        species[i] = Planner.team(st.ctx, st.ix, other, { rows[i] })[1]
      end
    end
    -- RIVAL STARTER's region where the plan couldn't take it (outside GENERATIONS)
    rivalSwap(battle, species)
    local items = itemsFor(st, battle, species)
    local okP, power = pcall(powerFor, st, battle, species, levels)
    if not okP then
      log:warn("boss power-ups: %s", tostring(power))
      power = nil
    end
    st.power[battle.key] = power or false
    if power then
      -- (a Mega Stone or Z-Crystal takes the Pokemon's held item)
      if power.item then
        items = items or {}
        items[power.slot] = power.item
      end
      offerPlanner()
    end
    battle.levels = levels
    return write(species, items)
  end

  -- the moves a species' held item is chosen by (exports._trainerMovesFor)
  function TR.movesFor(id, level)
    return adapter.movesFor and adapter.movesFor(id, level) or nil
  end

  -- who a battle's trainer is (rematches share one identity), or nil
  function TR.identity(class, id, party)
    local battle = adapter.read(class, id, party)
    return battle and battle.identity or nil
  end

  -- a facility's species map ({ [original] = replacement }), or nil
  function TR.facilitySpecies(name)
    if not (facilities and facilities.species) or not state() then return nil end
    return facilities.species(name)
  end

  local function onParty(nextFn, class, id, party, ...)
    local extra, out = { n = select("#", ...), ... }, nil
    local function pass()
      if out == nil then out = nextFn(class, id, party, unpack(extra, 1, extra.n)) or party end
      return out
    end
    local ok, replaced = pcall(TR.party, class, id, party, pass)
    out = pass()
    if ok and type(replaced) == "table" and #replaced > 0 then return replaced end
    if not ok then
      log:warn("trainer teams: %s %s keeps its own team (%s)", tostring(class), tostring(id),
        tostring(replaced))
    end
    return out
  end

  -- Wrap the hook while MODERN TRAINERS or TRAINER LEVELS is on, unwrap it while both are OFF;
  -- the facilities follow MODERN TRAINERS only (TRAINER LEVELS leaves them alone).
  function TR.sync()
    local on = mode() ~= "off"
    -- RIVAL STARTER: only a region other than the game's own changes anything with MODERN
    -- TRAINERS off
    local region, cart = rivalRegion()
    local hooked = on or levelsMode() ~= "off" or (region ~= nil and region ~= cart)
    if hooked and not unwrap then
      unwrap = mod.hooks:wrap("trainer.party", onParty, HOOK_PRIORITY)
    elseif not hooked and unwrap then
      pcall(unwrap)
      unwrap = nil
    end
    if facilities then pcall(facilities.sync, on) end
  end

  function TR.install()
    TR.sync()
    if adapter.install then
      local ok, err = pcall(adapter.install)
      if not ok then log:warn("trainer teams: %s", tostring(err)) end
    end
    Runtime.onInvalidate(TR.invalidate)
    -- a STARTER CHOICE pick and RIVAL STARTER's RANDOM live in the save: another save may need
    -- the hook (or not)
    for _, name in ipairs({ "save.loaded", "save.created", "checkpoint.restored" }) do
      mod.events:on(name, function() TR.sync() end)
    end
    mod.events:on("mod.options_changed", function(ev)
      if type(ev) == "table" and ev.mod == mod.id then
        TR.invalidate()
        TR.sync()
      end
    end)
  end

  return TR
end
