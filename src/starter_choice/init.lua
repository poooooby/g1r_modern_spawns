-- STARTER CHOICE: the starter screen's region card and up/down arrows. Each ball keeps its
-- type and cycles that type's starter from every region GENERATIONS (and GENERATION X) allows,
-- always including the game's own. The game's own screen does the showing; this module only
-- swaps the species it shows and gives, and draws the card and arrows over it (view.lua).
--
-- Module map (all loaded through main.lua's loader; a failure leaves the game's own screen):
--   init.lua    the lists, the picker (selection, hold-to-repeat, the cry), the saved pick
--   view.lua    the box in the ball's element, its keys and the picture's slide
--   compat.lua  WoobleView (where the game picture sits), OmniUI and WoobleOS
--   gen1.lua    Red/Blue: Oak's Lab, the Pokedex page before the YES/NO
--   gen2.lua    Gold/Silver/Crystal: Elm's Lab, the picture before the YES/NO
--   frlg.lua    FireRed/LeafGreen: Oak's Lab, the picture before the YES/NO
--   rse.lua     Ruby/Sapphire/Emerald: Prof. Birch's Bag
--   hgss.lua    HeartGold/SoulSilver: the machine in Elm's Lab
--   bw.lua      Black/White: the gift box in the player's room
--
-- The pick is kept in the save (mod.save "starter" = { dex, gen, ball }), for the rival
-- (src/trainer_runtime.lua takes the line from the same region) and exports.starter().
-- No RNG anywhere: wild tables and trainer teams are untouched unless a pick from another
-- region was made.

return function(deps)
  local mod, Config, Runtime, Starters = deps.mod, deps.Config, deps.Runtime, deps.Starters
  local T, TR, load = deps.T, deps.Trainers, deps.load
  local log = mod.log

  local S = { Starters = Starters, T = T }
  local SAVE_KEY = "starter"

  local function engine(name)
    local ok, module = pcall(require, name)
    return ok and type(module) == "table" and module or nil
  end
  S.engine = engine

  -- ------------------------------------------------------------- the cart

  S.generation = tonumber(mod.generation) or 1
  local GV = engine("src.core.GameVersion")
  function S.version()
    local ok, v = pcall(function() return GV and GV.get() end)
    return ok and v or nil
  end
  -- the cart's own region: Kanto on Red/Blue/FireRed/LeafGreen, Johto on Gold/Silver/Crystal and
  -- HeartGold/SoulSilver, Hoenn on Ruby/Sapphire/Emerald, Unova on Black/White
  function S.cartRegion()
    if S.generation == 1 then return 1 end
    if S.generation == 2 or S.generation == 4 then return 2 end
    if S.generation == 5 then return 5 end
    local v = S.version()
    if v == "firered" or v == "leafgreen" then return 1 end
    return 3
  end

  function S.enabled()
    if S.version() == "yellow" then return false end
    return Config.starterChoice(mod)
  end

  -- ------------------------------------------------------------- the lists

  -- now, in seconds (tests pin it with S.setClock)
  local clock = function()
    local ok, t = pcall(function() return love.timer.getTime() end)
    return ok and t or os.clock()
  end
  function S.setClock(fn) clock = fn end
  function S.now() return clock() end

  -- a registered species' record, or nil
  local function recordOf(id)
    local ok, rec = pcall(Runtime.registry.get, "pokemon", id)
    return ok and type(rec) == "table" and rec or nil
  end
  S.recordOf = recordOf

  -- dex -> registered species id (no forms), from the candidate pool
  local byDex = { pool = nil, map = nil }
  local function speciesOfDex(dex)
    local pool = Runtime.pool()
    if not pool then return nil end
    if byDex.pool ~= pool then
      local map = {}
      for _, c in ipairs(pool.list) do
        if not (c.form or c.baseSpecies) and map[c.dex] == nil then map[c.dex] = c.id end
      end
      byDex = { pool = pool, map = map }
    end
    return byDex.map[dex]
  end
  S.speciesOfDex = speciesOfDex

  -- The engine's own handle for a species: the id string on Red/Blue, the species number on
  -- Gold/Silver/Crystal and every later game.
  function S.engineSpecies(id)
    if S.generation == 1 then return id end
    if S.generation > 3 then
      local Records, game = engine("src.mods.DSRecords"), mod.game
      if not (Records and game and game.data) then return nil end
      local ok, n = pcall(Records.number, id, "species", S.generation, game.data)
      return ok and tonumber(n) or nil
    end
    local rec = recordOf(id)
    return rec and tonumber(rec.index) or nil
  end

  function S.nameOf(id)
    local rec = recordOf(id)
    local name = rec and (rec.name or rec.displayName)
    return type(name) == "string" and name or tostring(id)
  end

  -- The list one ball cycles through ({ dex, gen, id, species, name }), and where it opens:
  -- nil while STARTER CHOICE is off or only the game's own starter is there.
  function S.list(ball)
    if not (S.enabled() and Starters.LINES[1][ball]) then return nil end
    local gs = Runtime.registeredGenerations()
    local list, start = Starters.candidates(ball, gs and gs.has or nil, S.cartRegion(), function(dex)
      local id = speciesOfDex(dex)
      return id and S.engineSpecies(id) ~= nil and id or nil
    end)
    if #list < 2 then return nil end
    for _, e in ipairs(list) do
      e.species = S.engineSpecies(e.id)
      e.name = S.nameOf(e.id)
      e.ball = ball
    end
    return list, start
  end

  -- the ball a first stage belongs to ("grass", "fire", "water"), by dex, or nil
  function S.ballOfDex(dex)
    local _, e = Starters.lineOf(tonumber(dex) or -1)
    return e
  end

  -- ------------------------------------------------------------- the picker

  -- the last region looked at on each ball (this session; a new save starts over)
  local memory = {}

  local Picker = {}
  Picker.__index = Picker

  local REPEAT_FIRST, REPEAT_NEXT = 0.35, 0.14
  local CRY_AFTER = 0.26 -- the cry once the cycling has settled

  function S.open(ball, host)
    local list, start = S.list(ball)
    if not list then return nil end
    local idx = memory[ball] or start
    if not list[idx] then idx = start end
    local now = clock()
    local p = setmetatable({ ball = ball, list = list, start = start, idx = idx, host = host or {},
      openedAt = now, changedAt = -10, dir = 0, prev = nil, cryDue = nil,
      press = { up = -10, down = -10 }, hold = { up = nil, down = nil }, closed = false }, Picker)
    S.active = p
    if S.View and S.View.attach then pcall(S.View.attach) end
    if S.Omni and S.Omni.ensure then pcall(S.Omni.ensure) end
    return p
  end

  function Picker:entry() return self.list[self.idx] end
  function Picker:own() return self.list[self.start] end
  function Picker:count() return #self.list end

  -- step one region down (+1) or up (-1), wrapping
  function Picker:step(dir)
    local n = #self.list
    self.prev = self.list[self.idx]
    self.idx = (self.idx - 1 + dir) % n + 1
    memory[self.ball] = self.idx
    local now = clock()
    self.dir, self.changedAt = dir, now
    self.press[dir < 0 and "up" or "down"] = now
    self.cryDue = now + CRY_AFTER
    if self.host.apply then
      local ok, err = pcall(self.host.apply, self, self:entry(), self.prev, dir)
      if not ok then log:warn("starter choice: %s", tostring(err)) end
    end
    if self.host.moveSound then pcall(self.host.moveSound, self) end
    return true
  end

  -- one game tick: `new` / `held` are { up = bool, down = bool }. Returns true when it moved.
  function Picker:tick(new, held)
    if self.closed or self.locked then return false end
    local now = clock()
    local moved = false
    for _, b in ipairs({ "up", "down" }) do
      local dir = b == "up" and -1 or 1
      if new and new[b] then
        self.hold[b] = now + REPEAT_FIRST
        moved = self:step(dir) or moved
      elseif held and held[b] and self.hold[b] and now >= self.hold[b] then
        self.hold[b] = now + REPEAT_NEXT
        moved = self:step(dir) or moved
      elseif not (held and held[b]) then
        self.hold[b] = nil
      end
    end
    -- the new Pokemon's cry, once the player stops on it (silent while holding)
    if self.cryDue and now >= self.cryDue and not (held and (held.up or held.down)) then
      self.cryDue = nil
      if self.host.cry then pcall(self.host.cry, self, self:entry()) end
    end
    return moved
  end

  -- 0..1 through the last change's slide (1 = settled)
  local SLIDE = 0.18
  S.SLIDE = SLIDE
  function Picker:slide()
    local t = (clock() - self.changedAt) / SLIDE
    if t >= 1 then return 1 end
    if t <= 0 then return 0 end
    return t
  end

  -- the choice is made (its question is up): the picture stays, the keys go
  function Picker:lock() self.locked = true end

  function Picker:close()
    self.closed = true
    if S.active == self then S.active = nil end
    if S.active == nil and S.View and S.View.detach then pcall(S.View.detach) end
  end

  -- -------------------------------------------------------------- the pick

  -- record what the player took: their own region's starter clears the record
  function S.record(entry)
    if type(entry) ~= "table" then return end
    if entry.gen == S.cartRegion() then
      mod.save:set(SAVE_KEY, nil)
    else
      mod.save:set(SAVE_KEY, { dex = entry.dex, gen = entry.gen, ball = entry.ball })
    end
    memory = {}
    if TR and TR.sync then pcall(TR.sync) end
    if S.syncHost then S.syncHost() end
    pcall(function() mod.events:emit("mod." .. mod.id .. ".starter_chosen",
      { dex = entry.dex, gen = entry.gen, ball = entry.ball }) end)
  end

  -- the saved pick from another region ({ dex, gen, ball }, a copy), or nil
  function S.pick()
    local ok, v = pcall(function() return mod.save:get(SAVE_KEY) end)
    if not ok or type(v) ~= "table" or not tonumber(v.dex) then return nil end
    if tonumber(v.gen) == S.cartRegion() then return nil end
    return { dex = tonumber(v.dex), gen = tonumber(v.gen), ball = v.ball }
  end

  -- ------------------------------------------------------------ the rival

  -- every starter of region `g` is registered (a region the game can give the rival)
  local function regionHas(g)
    local line = Starters.LINES[g]
    if not line then return false end
    for _, dex in pairs(line) do
      if not speciesOfDex(dex) then return false end
    end
    return true
  end

  -- RIVAL STARTER's RANDOM: one region per save, from its seed, among the regions STARTER
  -- CHOICE could list (the game's own and every one GENERATIONS allows); never a wild draw
  local function randomRegion()
    local gs = Runtime.registeredGenerations()
    local cart = S.cartRegion()
    local list = {}
    for _, g in ipairs(Starters.GENERATIONS) do
      if (g == cart or (gs and gs.has[g])) and regionHas(g) then list[#list + 1] = g end
    end
    if #list == 0 then return cart end
    local Rng = deps.Rng
    if not Rng then return list[1] end
    local seed = Runtime.seed and Runtime.seed() or ""
    return list[Rng.new(Rng.hash(tostring(seed), "starter_rival")):int(1, #list)]
  end

  -- The region the rival's starter comes from (RIVAL STARTER), and the cart's own region; nil
  -- leaves the rival exactly as the game has him. `entry` stands in for the saved pick (a list
  -- entry the player is looking at); without it, the saved pick.
  function S.rivalRegion(entry)
    if S.version() == "yellow" then return nil end
    local cart = S.cartRegion()
    local p
    if entry ~= nil then
      p = tonumber(entry.gen) ~= cart and entry or nil
    else
      p = S.pick()
    end
    local mode = Config.rivalStarter(mod)
    local r
    if mode == "original" then
      r = cart
    elseif mode == "random" then
      r = randomRegion()
    elseif mode ~= "same" then
      r = tonumber(mode)
      if not (r and regionHas(r)) then r = nil end
    end
    if r == nil and p then r = tonumber(p.gen) end
    return r, cart
  end

  -- The rival's first stage (dex) when the player's starter is of type `ball`: his line from
  -- RIVAL STARTER's region, by the game's own rule (his beats yours) or MODERN TRAINERS' fair
  -- one (yours beats his); nil when the rival stays the game's own.
  function S.rivalDex(ball, entry)
    local r = S.rivalRegion(entry)
    local line = r and Starters.LINES[r]
    if not (line and ball) then return nil end
    local fair = Config.trainerTeams(mod) ~= "off"
    local e = fair and Starters.BEATS[ball] or Starters.BEATEN_BY[ball]
    return e and line[e] or nil
  end

  -- the rival's species (registry id) against `entry` (a list entry, default the saved pick;
  -- `ball` the player's ball when there is no entry), or nil
  function S.rivalSpecies(entry, ball)
    local dex = S.rivalDex(ball or (entry and entry.ball), entry)
    return dex and speciesOfDex(dex) or nil
  end

  -- The saved pick as the engine knows it: its species handle, registry id and the pick
  -- itself, or nil (no pick from another region).
  function S.pickSpecies()
    local p = S.pick()
    local id = p and speciesOfDex(p.dex)
    if not id then return nil end
    return S.engineSpecies(id), id, p
  end

  -- the cart's own starter for a ball (registry id), or nil
  function S.cartStarter(ball)
    local line = Starters.LINES[S.cartRegion()]
    local dex = line and line[ball]
    return dex and speciesOfDex(dex) or nil
  end

  -- Gen 3 text `key` with the name `from` swapped for `to` in its text tokens, stored in the
  -- VM under `textKey` (returned); nil when the text doesn't hold `needle` (default `from`).
  -- A script variable, set where the script reads it (Gen 3). Under mod API 3 a script.command
  -- wrapper's `next` runs its command once, so no command of our own can be sent through it.
  function S.setVar(vm, id, value)
    local Flags = S.engine("src.core.game3.scripting.flags")
    return Flags ~= nil and vm ~= nil and pcall(Flags.setVar, vm.store, vm.ctx, id, value)
  end

  -- Runs a command with some of its row's fields changed, then puts them back: mod API 3 writes
  -- what `next` is handed into the game's own script row, which must read as before next time.
  function S.withRow(row, changes, run)
    local kept = {}
    for k, v in pairs(changes) do kept[k], row[k] = row[k], v end
    local ok, r = pcall(run)
    for k in pairs(changes) do row[k] = kept[k] end
    if not ok then error(r, 0) end
    return r
  end

  function S.swapText(vm, key, from, to, textKey, needle)
    if not (vm and vm.getText and type(from) == "string" and type(to) == "string") then return nil end
    local ok, original = pcall(vm.getText, vm, key)
    if not ok or type(original) ~= "table" then return nil end
    needle = needle or from
    local found = false
    for _, tok in ipairs(original) do
      if type(tok) == "table" and type(tok.s) == "string" and tok.s:find(needle, 1, true) then
        found = true
        break
      end
    end
    if not found then return nil end
    local pat = from:gsub("%p", "%%%0")
    local rep = to:gsub("%%", "%%%%")
    local out = {}
    for i, tok in ipairs(original) do
      if type(tok) == "table" and tok.t == "text" and type(tok.s) == "string" then
        local t = {}
        for k, v in pairs(tok) do t[k] = v end
        t.s = tok.s:gsub(pat, rep)
        out[i] = t
      else
        out[i] = tok
      end
    end
    vm.text[textKey] = out
    return textKey
  end

  -- Gen 3: the number of an engine special by name on this cart (Sapphire reads Ruby's
  -- table, LeafGreen FireRed's), or nil
  function S.specialId(name)
    if S.generation ~= 3 then return nil end
    local v = S.version()
    local set = (v == "sapphire" and "ruby") or (v == "leafgreen" and "firered") or v
    local t = S.engine("src.core.game3.constants." .. tostring(set) .. ".specials")
    return type(t) == "table" and type(t.byName) == "table" and tonumber(t.byName[name]) or nil
  end

  -- glue that only hooks the script while a pick from another region exists re-syncs here
  local function syncHost()
    if S.Host and S.Host.sync then pcall(S.Host.sync) end
  end
  S.syncHost = syncHost

  if TR and TR.setRivalSource then
    TR.setRivalSource(S.rivalRegion)
    if TR.sync then pcall(TR.sync) end
  end

  local function reset()
    memory = {}
    if S.active then S.active:close() end
    syncHost()
  end
  for _, name in ipairs({ "save.loaded", "save.created", "checkpoint.restored" }) do
    mod.events:on(name, reset)
  end

  -- ------------------------------------------------------------- the parts

  local function part(name)
    local make = load("src/starter_choice/" .. name .. ".lua")
    if not make then return nil end
    local ok, result = pcall(make, S, deps)
    if not ok then
      log:warn("starter choice: %s is off (%s)", name, tostring(result))
      return nil
    end
    return result
  end

  S.Compat = part("compat")
  S.View = part("view")
  S.Omni = part("omni")
  local glue
  if S.generation == 1 then glue = "gen1"
  elseif S.generation == 2 then glue = "gen2"
  elseif S.generation == 4 then glue = "hgss"
  elseif S.generation == 5 then glue = "bw"
  elseif S.cartRegion() == 1 then glue = "frlg"
  else glue = "rse" end
  S.Host = part(glue)
  if S.Host and S.Host.install then
    local ok, err = pcall(S.Host.install)
    if not ok then log:warn("starter choice: the %s screen is off (%s)", glue, tostring(err)) end
  end
  syncHost()
  if S.Omni and S.Omni.install then pcall(S.Omni.install) end
  if S.View and S.View.install then
    local ok, err = pcall(S.View.install)
    if not ok then log:warn("starter choice: the card is off (%s)", tostring(err)) end
  end

  return S
end
