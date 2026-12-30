-- STARTER CHOICE on FireRed and LeafGreen: Oak's Lab. A ball's script (the cart's own,
-- data/maps/PalletTown_ProfessorOaksLab/scripts.inc) sets VAR_TEMP_1 = the ball, VAR_TEMP_2 =
-- its species, VAR_TEMP_3 = the rival's, then `showmonpic VAR_TEMP_2, 10, 3`, the "So, you want
-- to go with the GRASS POKéMON BULBASAUR?" yes/no, and on YES `givemon VAR_TEMP_2` and
-- `bufferspeciesname STR_VAR_1, VAR_TEMP_2`. The picker holds the script right after the
-- picture opens (a native wait, as the engine's own waits do) and writes the two species
-- variables when the player presses A, so the gift, its text and the rival all follow.

return function(S, deps)
  local mod = deps.mod
  local H = {}

  local VAR_BALL, VAR_MON, VAR_RIVAL = 0x4001, 0x4002, 0x4003
  local BALL_OF = { [1] = "grass", [4] = "fire", [7] = "water" } -- the ball's own species
  local BALL_VAR = { grass = 0, water = 1, fire = 2 }             -- VAR_TEMP_1 per ball
  local TEXT_KEY = "modern_spawns:starter_confirm"

  local Flags = S.engine("src.core.game3.scripting.flags")
  local MonPic = S.engine("src.ui.game3.mon_pic")
  local Audio = S.engine("src.core.game3.audio")

  local cur -- { ball, original, picker, entry, given }
  local lab -- the ball the player is looking at ({ ball }), picker or not (RIVAL STARTER)

  local function copy(t)
    local out = {}
    for k, v in pairs(t or {}) do out[k] = v end
    return out
  end

  local function varOf(vm, id)
    if not (Flags and vm) then return nil end
    local ok, v = pcall(Flags.getVar, vm.store, vm.ctx, id)
    return ok and tonumber(v) or nil
  end

  local function partySize()
    local g = mod.game
    local s = g and (g.session or (g.save and g.save.session))
    local Runtime = S.engine("src.core.game3.runtime")
    if not s and Runtime and Runtime.getSession then
      local ok, sess = pcall(Runtime.getSession)
      s = ok and sess or nil
    end
    return type(s) == "table" and type(s.party) == "table" and #s.party or 0
  end

  -- the ball whose picture is opening, or nil when this isn't the starter table
  local function ballAt(vm, row)
    if tonumber(row[1] or row.species) ~= VAR_MON then return nil end
    local mon, ball = varOf(vm, VAR_MON), varOf(vm, VAR_BALL)
    local name = mon and BALL_OF[mon]
    if not (name and BALL_VAR[name] == ball and BALL_OF[varOf(vm, VAR_RIVAL) or -1]) then return nil end
    if partySize() > 0 then return nil end
    return name
  end

  -- ------------------------------------------------------------- the picture

  -- MonPic.draw (src/ui/game3/mon_pic.lua): the 64x64 picture centred in the window at tile
  -- (11,4), pokefirered/src/script_menu.c
  -- (centred: the cart seats every picture on the window's floor)
  local BOX = { top = 32, bottom = 96, centre = true }
  local function place(img)
    local iw, ih = img:getDimensions()
    local k = math.min(64 / iw, 64 / ih)
    local p = cur and cur.picker
    local key = (img == MonPic._img and MonPic.species) or (p and img == p.prevImg and p.prevKey) or nil
    return 120 - iw * k / 2, 64 - ih * k / 2 + S.View.offsetOf(img, key) * k, k, k
  end

  local host = {}
  function host.apply(p, entry)
    if not MonPic then return end
    p.prevImg, p.prevKey = MonPic._img, MonPic.species
    local ok = pcall(MonPic.show, entry.species, MonPic.left or 10, MonPic.top or 3, { noCry = true })
    if not ok then p.prevImg = nil end
    if S.View then S.View.measure(MonPic._img, MonPic.species) end
  end
  function host.cry(p, entry)
    if Audio and Audio.playCry then pcall(Audio.playCry, entry.species) end
  end

  -- install once per engine module, re-pointed on every load
  -- The current frame of the shown picture: MonPic asks for it once, but an animated sprite pack
  -- (WoobleDex's battle sprites) answers each call with that moment's frame, so asking again
  -- every draw is what plays its animation. The cart's own picture comes back the same each time.
  local Pokemon = S.engine("src.core.game3.pokemon")
  local function refresh()
    if not (Pokemon and Pokemon.frontPic and Pokemon.picSpecies) then return end
    local ok, entry = pcall(Pokemon.frontPic, Pokemon.picSpecies(MonPic.species, 0x8000), nil, false, 0x8000, "overworld")
    if ok and type(entry) == "table" and entry.image then
      MonPic._img, MonPic._w, MonPic._h = entry.image, entry.w or 64, entry.h or 64
    end
  end

  local function wrapDraw()
    if not MonPic then return end
    local slot = MonPic.__modernSpawnsStarter
    if not slot then
      slot = { original = MonPic.draw }
      MonPic.__modernSpawnsStarter = slot
      MonPic.draw = function(...)
        local fn = slot.draw
        if fn then
          local ok, r = pcall(fn, slot.original, ...)
          if ok then return r end
        end
        return slot.original(...)
      end
    end
    slot.draw = function(original, ...)
      local p = cur and cur.picker
      if not (p and MonPic.active and S.View) then return original(...) end
      refresh()
      S.View.measure(MonPic._img, MonPic.species)
      return S.View.withSlide(p, MonPic._img, BOX, place, original, ...)
    end
  end

  -- ------------------------------------------------------------- the card

  -- over the picture's window (80..160, 24..104), clear of the YES/NO at 160 and the message at 112
  local PIC = { cx = 120, cy = 54 }
  H.LAYOUT = { ui = { w = 240, h = 160 }, unit = 1, box = { x = 79, y = 13, w = 82, h = 94 }, pic = PIC,
               nameY = 92, ticksY = 100, keys = { x = 165, cy = 60, size = 18 } }

  function H.layout(p)
    if not (cur and cur.picker == p and not p.closed and MonPic and MonPic.active) then return nil end
    local img = MonPic._img
    PIC.img, PIC.key, PIC.prevImg, PIC.prevKey = img, MonPic.species, p.prevImg, p.prevKey
    PIC.scale = img and 64 / math.max(img:getDimensions()) or 1
    return H.LAYOUT
  end

  function H.canStep(p)
    return cur ~= nil and cur.picker == p and not (p.closed or p.locked)
  end

  -- ------------------------------------------------------------- the script

  local new, held = { up = false, down = false }, { up = false, down = false }

  -- hold the script at the picture until A (or B): up / down cycle
  local function hold(nextFn, modCtx, vm)
    local ctx = vm.ctx
    local p = cur.picker
    local fresh, done = true, false
    ctx.mode = "native"
    ctx.status = "waiting"
    ctx.nativePoll = function()
      if done then return true end
      if p.closed then return true end
      local g = mod.game
      local input = g and g.input
      if not input then return false end
      -- a WoobleOS layer on top has the buttons
      if S.Compat and S.Compat.woobBusy(g) then return false end
      if fresh then
        fresh = false
        return false
      end
      if input:wasPressed("a") or input:wasPressed("b") then
        local entry = p:entry()
        cur.entry = entry
        p:lock() -- (the picture stays up behind the question)
        if entry.species ~= cur.original then
          nextFn(modCtx, "setvar", { op = "setvar", VAR_MON, entry.species, var = VAR_MON, value = entry.species })
        end
        done = true
        return false -- the question opens next frame, so this press doesn't also hurry its text
      end
      new.up, new.down = input:wasPressed("up"), input:wasPressed("down")
      held.up, held.down = input:isDown("up"), input:isDown("down")
      p:tick(new, held)
      return false
    end
    return true
  end

  -- "So, <player>, you want to go with the GRASS POKéMON BULBASAUR?" with the pick's name: any
  -- text the ball's script loads that names the cart's own starter (no addresses, which differ
  -- between FireRed and LeafGreen)
  local function confirmText(vm, key)
    local from = cur.originalId and S.nameOf(cur.originalId)
    if not from then return nil end
    return S.swapText(vm, key, from:upper(), cur.entry.name, TEXT_KEY)
  end

  local specialIds = {}
  local function specialId(name)
    if specialIds[name] == nil then specialIds[name] = S.specialId(name) or false end
    return specialIds[name] or nil
  end

  -- RIVAL STARTER: VAR_TEMP_3 (his species for "<RIVAL> received the CHARMANDER") from the
  -- region he takes his starter from, once the player's starter is given
  local function rivalVar(nextFn, modCtx)
    local ball = lab and lab.ball
    lab = nil
    local rival = ball and S.rivalSpecies(nil, ball)
    local no = rival and S.engineSpecies(rival)
    if no then
      nextFn(modCtx, "setvar", { op = "setvar", VAR_RIVAL, no, var = VAR_RIVAL, value = no })
    end
  end

  local function onCommand(nextFn, modCtx, op, row)
    local vm = type(modCtx) == "table" and (modCtx.vm or modCtx.runner)
    if type(row) ~= "table" or not vm then return nextFn(modCtx, op, row) end
    if op == "showmonpic" then
      local ball = ballAt(vm, row)
      if not ball then return nextFn(modCtx, op, row) end
      lab = { ball = ball }
      local p = S.open(ball, host)
      if not p then
        cur = nil
        return nextFn(modCtx, op, row)
      end
      local original = varOf(vm, VAR_MON)
      cur = { ball = ball, original = original, picker = p, entry = p:entry() }
      for _, e in ipairs(p.list) do
        if e.species == original then cur.originalId = e.id end
      end
      if p:entry().species ~= original then
        nextFn(modCtx, "setvar", { op = "setvar", VAR_MON, p:entry().species, var = VAR_MON, value = p:entry().species })
      end
      local r = nextFn(modCtx, op, row)
      if S.View and MonPic then S.View.measure(MonPic._img, MonPic.species) end
      if r then return r end
      return hold(nextFn, modCtx, vm)
    end
    if op == "specialvar" and row[2] ~= nil and tonumber(row[2]) == specialId("GetStarterSpecies") then
      -- Oak in the Champion's room: "...since you first left with <starter>"
      local r = nextFn(modCtx, op, row)
      local species = S.pickSpecies()
      local var = tonumber(row[1] or row.var)
      if species and var then
        nextFn(modCtx, "setvar", { op = "setvar", var, species, var = var, value = species })
      end
      return r
    end
    if op == "givemon" and lab and not cur and tonumber(row[1] or row.species) == VAR_MON then
      local r = nextFn(modCtx, op, row)
      rivalVar(nextFn, modCtx)
      return r
    end
    if op == "release" then lab = nil end
    if not cur then return nextFn(modCtx, op, row) end
    if op == "loadword" and type(row.value or row[2]) == "string" and cur.entry
       and cur.entry.species ~= cur.original then
      local key = confirmText(vm, row.value or row[2])
      if key then
        local r2 = copy(row)
        r2.value, r2[2] = key, key
        return nextFn(modCtx, op, r2)
      end
    elseif op == "givemon" and tonumber(row[1] or row.species) == VAR_MON and cur.entry then
      local entry = cur.entry
      local r = nextFn(modCtx, op, row)
      S.record(entry)
      cur.picker:close()
      cur = nil
      rivalVar(nextFn, modCtx)
      return r
    elseif op == "release" then
      -- NO: the ball goes back on the table, the picture with it
      if cur.picker then cur.picker:close() end
      cur = nil
    end
    return nextFn(modCtx, op, row)
  end

  function H.install()
    wrapDraw()
    mod.hooks:wrap("script.command", function(nextFn, modCtx, op, row, ...)
      return onCommand(nextFn, modCtx, op, row)
    end)
  end

  return H
end
