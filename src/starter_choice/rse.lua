-- STARTER CHOICE on Ruby, Sapphire and Emerald: Birch's bag (the engine's
-- src/ui/game3/rse/starter_choose.lua, pokeemerald/src/starter_choose.c). Left / right pick a
-- ball as in the cart; up / down (free on that screen) cycle the hovered ball's species through
-- the regions, and its label (category + name) follows. After A the cart's own circle, picture,
-- cry and YES/NO show the pick.
--
-- Everything that asks "which species is ball n" goes through StarterChoose.species (the label,
-- the picture, Emerald's FieldRse.giveStarter, IsStarterInParty, the credits), so that is the
-- one seam; Ruby/Sapphire's gift names its species outright (natives_rs.lua), so the gift
-- itself is swapped once, right as the screen hands its choice back.

return function(S, deps)
  local H = {}
  local mod = deps.mod

  local SEL_BALL = { [0] = "grass", [1] = "fire", [2] = "water" } -- Treecko, Torchic, Mudkip
  local BALL_SEL = { grass = 0, fire = 1, water = 2 }

  local Choose = S.engine("src.ui.game3.rse.starter_choose")
  local Party = S.engine("src.core.game3.party")
  local Audio = S.engine("src.core.game3.audio")
  if not (Choose and Party) then return H end

  local cur -- { screen, pickers = { [ball] = picker }, lists = { [ball] = { list, start } }, any }
  local Pokemon = S.engine("src.core.game3.pokemon")

  -- the saved pick's species for one ball, or nil
  local function savedFor(ball)
    local p = S.pick()
    if not (p and p.ball == ball) then return nil end
    local id = S.speciesOfDex(p.dex)
    return id and S.engineSpecies(id) or nil
  end

  -- ------------------------------------------------------------- the seams

  -- installed once per engine module (it outlives a mod reload), re-pointed on every load
  local slot = Choose.__modernSpawnsStarter
  if not slot then
    slot = { species = Choose.species, frame = Choose.frame, open = Choose.open,
             give = Party.giveMonToPlayer }
    Choose.__modernSpawnsStarter = slot
    Choose.species = function(man, selection)
      local sp = slot.species(man, selection)
      local fn = slot.speciesFor
      if fn then
        local ok, r = pcall(fn, tonumber(selection) or 0, sp)
        if ok and r then return r end
      end
      return sp
    end
    Choose.frame = function(self, inp)
      local fn = slot.beforeFrame
      if fn then
        local ok, err = pcall(fn, self, inp)
        if not ok then slot.beforeFrame = nil end
      end
      return slot.frame(self, inp)
    end
    Choose.open = function(opts)
      local fn = slot.wrapOpen
      if fn then
        local ok, o = pcall(fn, opts)
        if ok and type(o) == "table" then opts = o end
      end
      local screen = slot.open(opts)
      if slot.opened then pcall(slot.opened, screen) end
      return screen
    end
    Party.giveMonToPlayer = function(sess, species, ...)
      local armed = slot.armed
      if armed and tonumber(species) == armed.from then
        slot.armed = nil
        species = armed.to
      end
      return slot.give(sess, species, ...)
    end
  end

  -- The label's category ("WOOD GECKO POKéMON") comes from the cart's Pokedex file, which ends
  -- at #386: a starter from a later region is labelled from its WoobleDex record instead.
  if not slot.createLabel and type(Choose._createLabel) == "function" then
    slot.createLabel = Choose._createLabel
    Choose._createLabel = function(self, ...)
      local r = slot.createLabel(self, ...)
      local fn = slot.afterLabel
      if fn then pcall(fn, self) end
      return r
    end
  end

  local CART_DEX = 386
  local Strings = S.engine("src.core.Strings")
  local RomText = S.engine("src.core.game3.rom_text")

  -- the list entry (or the saved pick) a species number stands for, or nil
  local function entryOf(sp)
    sp = tonumber(sp)
    if not sp then return nil end
    for _, l in pairs(cur and cur.lists or {}) do
      for _, e in ipairs(l.list or {}) do
        if e.species == sp then return e end
      end
    end
    local species, id, p = S.pickSpecies()
    if species == sp then return { id = id, dex = p.dex } end
    return nil
  end

  slot.afterLabel = function(screen)
    local label = type(screen) == "table" and screen.label
    if type(label) ~= "table" then return end
    local e = entryOf(Choose.species(screen.man, screen.selection))
    if not (e and tonumber(e.dex) and tonumber(e.dex) > CART_DEX) then return end
    local rec = S.recordOf(e.id)
    local kind = rec and type(rec.dexEntry) == "table" and rec.dexEntry.kind
    if type(kind) ~= "string" or kind == "" then return end
    local category = Strings and Strings(kind) or kind
    local pokemon = RomText and RomText.plain(screen.policy and screen.policy.categoryKey or "gText_Pokemon")
    if screen.policy and screen.policy.categoryText then
      label.category = screen.policy.categoryText(category, pokemon)
    else
      label.category = category .. " " .. tostring(pokemon or "POKéMON")
    end
  end

  -- ------------------------------------------------------------- the pickers

  local function pickerFor(ball)
    if not cur then return nil end
    local p = cur.pickers[ball]
    if p == nil then
      p = S.open(ball, H.host) or false
      cur.pickers[ball] = p
    end
    if p then S.active = p end
    return p or nil
  end

  H.host = {}
  function H.host.apply(p, entry)
    local screen = cur and cur.screen
    if screen and screen.label then
      screen:_clearLabel()
      screen:_createLabel()
    end
  end
  function H.host.cry(p, entry)
    if Audio and Audio.playCry then pcall(Audio.playCry, entry.species) end
  end

  slot.speciesFor = function(sel, original)
    local ball = SEL_BALL[sel]
    if not ball then return nil end
    local p = cur and cur.pickers[ball]
    if p then return p:entry().species end
    return savedFor(ball)
  end

  local new, held = { up = false, down = false }, { up = false, down = false }
  -- the entry a ball shows: its picker's, else where its list opens, else the cart's own
  local own = { {}, {}, {} }
  local function entryOf(sel)
    local ball = SEL_BALL[sel]
    local p = cur and cur.pickers[ball]
    if p then return p:entry(), p end
    local l = cur and cur.lists[ball]
    if l then return l.list[l.start], nil end
    local e = own[sel + 1]
    e.species = slot.species(nil, sel)
    e.gen = S.cartRegion()
    local okN, name = pcall(function() return Pokemon and Pokemon.name(e.species) end)
    e.name = okN and name or ""
    e.ball = ball
    return e, nil
  end

  local function measureCards()
    if not (S.View and S.Omni and S.Omni.drawing() and Pokemon) then return end
    for sel = 0, 2 do
      local e = entryOf(sel)
      if e and e.species then
        local ok, pic = pcall(Pokemon.frontPic, e.species, nil, false, 0x8000, "overworld")
        if ok and type(pic) == "table" and pic.image then S.View.measure(pic.image, e.species) end
      end
    end
  end

  slot.beforeFrame = function(screen, inp)
    if not (cur and cur.screen == screen) then return end
    measureCards()
    if screen.mon and S.View and Pokemon then
      local ok, pic = pcall(Pokemon.frontPic, screen.mon.species, nil, nil, nil, "overworld")
      if ok and type(pic) == "table" and pic.image then S.View.measure(pic.image, screen.mon.species) end
    end
    local ball = SEL_BALL[screen.selection]
    local p = ball and pickerFor(ball)
    if not p then return end
    if screen.state ~= "input" or not inp then return end
    local n, h = inp.new or {}, inp.held or {}
    new.up, new.down = n.up == true, n.down == true
    held.up, held.down = h.up == true, h.down == true
    p:tick(new, held)
  end

  slot.wrapOpen = function(opts)
    if not S.enabled() then return nil end
    local o = {}
    for k, v in pairs(opts or {}) do o[k] = v end
    cur = { pickers = {}, lists = {}, any = false }
    for _, ball in pairs(SEL_BALL) do
      local list, start = S.list(ball)
      if list then
        cur.lists[ball] = { list = list, start = start }
        cur.any = true
      end
    end
    if not cur.any then
      cur = nil
      return nil
    end
    local userDone = o.onDone
    o.onDone = function(selection)
      local ball = SEL_BALL[tonumber(selection) or -1]
      local p = cur and ball and cur.pickers[ball]
      local entry = p and p:entry()
      for _, q in pairs(cur and cur.pickers or {}) do
        if q then q:close() end
      end
      cur = nil
      if entry then
        S.record(entry)
        local from = slot.species(nil, selection)
        if tonumber(from) and tonumber(from) ~= entry.species then
          slot.armed = { from = tonumber(from), to = entry.species }
        end
      end
      local ok, err = pcall(function() if userDone then userDone(selection) end end)
      slot.armed = nil
      if not ok then error(err, 0) end
    end
    return o
  end
  slot.opened = function(screen)
    if cur and not cur.screen then cur.screen = screen end
  end

  -- ------------------------------------------------------------- the card

  -- the hovered ball's label in the box, the keys inside its right end (beside it they would cover a
  -- ball); after A the box over the Pokemon's
  -- circle (120,64), clear of the YES/NO and the message
  local LABEL_BOX, LABEL_KEYS = { x = 0, y = 0, w = 0, h = 40 }, { x = 0, cy = 0, size = 15, gap = 2.5 }
  local LAYOUT_LABEL = { ui = { w = 240, h = 160 }, unit = 1, box = LABEL_BOX, keys = LABEL_KEYS }
  local PIC = { cx = 120, cy = 54, scale = 1 }
  local LAYOUT_MON = { ui = { w = 240, h = 160 }, unit = 1, box = { x = 79, y = 13, w = 82, h = 94 },
                       pic = PIC, nameY = 92, ticksY = 100, fade = 0.08 }

  -- OmniUI's page for the bag (src/starter_choice/omni.lua)
  local model = { cards = { {}, {}, {} }, hints = "bag" }
  function H.omniModel(state)
    local screen = cur and cur.screen
    if not (screen and type(state) == "table") then return nil end
    if state ~= screen and state._screen ~= screen then return nil end
    if screen.done then return nil end
    local locked = screen.state ~= "input" and screen.state ~= "create_label" and screen.state ~= "choose"
    for sel = 0, 2 do
      local card = model.cards[sel + 1]
      local e, p = entryOf(sel)
      card.ball, card.entry, card.picker = SEL_BALL[sel], e, p
      card.selected = screen.selection == sel
      card.locked = locked
    end
    model.confirm = screen.state == "confirm" and screen.confirm and tonumber(screen.confirm.cursor) or nil
    return model
  end

  function H.layout(p)
    local screen = cur and cur.screen
    if not (screen and Choose.active and Choose.active() == screen) then return nil end
    if S.Omni and S.Omni.drawing() then return nil end
    if screen.state == "input" and screen.label then
      local l, t, r = screen:labelRect()
      if not l then return nil end
      local b, k = LABEL_BOX, LABEL_KEYS
      b.x, b.y, b.w = l, t - 4, r - l
      LAYOUT_LABEL.textW = b.w - k.size - 5
      LAYOUT_LABEL.kind = screen.label.category
      LAYOUT_LABEL.kindY, LAYOUT_LABEL.nameY, LAYOUT_LABEL.ticksY = b.y + 13, b.y + 24, b.y + 33
      k.x, k.cy = l + b.w - k.size - 6, b.y + b.h / 2
      return LAYOUT_LABEL
    end
    if screen.mon and (screen.state == "ask" or screen.state == "confirm") then
      local ok, pic = pcall(Pokemon.frontPic, screen.mon.species, nil, nil, nil, "overworld")
      PIC.img, PIC.key = ok and type(pic) == "table" and pic.image or nil, screen.mon.species
      PIC.scale = PIC.img and 64 / math.max(PIC.img:getDimensions()) or 1
      if LAYOUT_MON.of ~= screen.mon then LAYOUT_MON.of, LAYOUT_MON.since = screen.mon, S.now() end
      return LAYOUT_MON
    end
    return nil
  end

  function H.canStep(p)
    local screen = cur and cur.screen
    return screen ~= nil and screen.state == "input"
  end

  function H.install() end

  -- ------------------------------------------------ after the pick (while one is saved)
  -- Littleroot's type lesson: "For example, your TREECKO is a GRASS type." Emerald asks
  -- IsStarterInParty through StarterChoose.species (the pick already); Ruby/Sapphire check the
  -- three Hoenn starters by name, so the answer is redone here. Either way the line names the
  -- cart's own starter, so it gets the pick's name (the type is the ball's, the same).
  -- The line is known by the script having asked IsStarterInParty first (`askedId`, until the
  -- script ends), whatever language it is in: with a translation mod it reads "ton ARCKO". In
  -- English "your TREECKO" is enough by itself.
  local LINE_KEY = "modern_spawns:starter_line"
  local unwrapScript
  local inPartyId
  local askedId, asked

  local function pickInParty(species)
    local Rse = S.engine("src.core.game3.rse.init")
    local ok, sess = pcall(function() return Rse and Rse.session() end)
    local party = ok and type(sess) == "table" and sess.party or {}
    for _, mon in ipairs(party) do
      local sp = tonumber(type(mon) == "table" and (mon.species or mon.speciesId))
      if sp == species and not (mon.isEgg or mon.egg) then return true end
    end
    return false
  end

  local function afterPick(nextFn, modCtx, op, row)
    if type(row) ~= "table" then return nextFn(modCtx, op, row) end
    if op == "specialvar" and askedId and tonumber(row[2]) == askedId then asked = true
    elseif op == "end" then asked = nil end
    if op == "specialvar" and inPartyId and tonumber(row[2]) == inPartyId then
      local r = nextFn(modCtx, op, row)
      local species = S.pickSpecies()
      local var = tonumber(row[1] or row.var)
      if species and var and pickInParty(species) then
        nextFn(modCtx, "setvar", { op = "setvar", var, 1, var = var, value = 1 })
      end
      return r
    elseif op == "loadword" then
      local key = row.value or row[2]
      local vm = type(modCtx) == "table" and (modCtx.vm or modCtx.runner)
      local _, id, p = S.pickSpecies()
      local own = p and S.cartStarter(p.ball)
      if vm and id and own and type(key) == "string" then
        local name, to = S.nameOf(own), S.nameOf(id)
        local from = name:upper()
        local swapped = S.swapText(vm, key, from, to, LINE_KEY, "your " .. from)
          or asked and (S.swapText(vm, key, from, to, LINE_KEY) or S.swapText(vm, key, name, to, LINE_KEY))
        if swapped then
          local r2 = {}
          for k, v in pairs(row) do r2[k] = v end
          r2.value, r2[2] = swapped, swapped
          return nextFn(modCtx, op, r2)
        end
      end
    end
    return nextFn(modCtx, op, row)
  end

  -- wrapped only while the save holds a pick from another region
  function H.sync()
    local want = S.pick() ~= nil
    if want and not unwrapScript then
      local v = S.version()
      askedId, asked = S.specialId("IsStarterInParty"), nil
      inPartyId = (v == "ruby" or v == "sapphire") and askedId or nil
      unwrapScript = mod.hooks:wrap("script.command", function(nextFn, modCtx, op, row, ...)
        return afterPick(nextFn, modCtx, op, row)
      end)
    elseif not want and unwrapScript then
      pcall(unwrapScript)
      unwrapScript = nil
    end
  end

  -- for tests
  H.SEL_BALL, H.BALL_SEL = SEL_BALL, BALL_SEL
  function H.current() return cur end

  return H
end
