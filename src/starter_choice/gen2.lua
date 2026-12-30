-- STARTER CHOICE on Gold, Silver and Crystal: Elm's Lab. A ball's script (the cart's own,
-- maps/ElmsLab.asm ElmsLabPokeBallScript) is `pokepic / cry / waitbutton / closepokepic /
-- writetext "You'll take CYNDAQUIL, the fire POKéMON?" / yesorno / ... getmonname / givepoke`.
-- The picture waits for A or B (World:pollWaitButton), so up/down cycle there; the picture is
-- the game's own window, its species swapped in place (World:showPokePic).

return function(S, deps)
  local mod = deps.mod
  local H = {}

  local BALL_OF = { [152] = "grass", [155] = "fire", [158] = "water" }
  -- src/world/gen2/World.lua POKEPIC: the window at tile (6,4), the 7x7 picture inside it
  local POKEPIC = { left = 6, top = 4, w = 9, h = 10, pad = { [7] = { 0, 0 }, [6] = { 1, 1 }, [5] = { 1, 2 } } }
  -- the window's white inside: 7 x 8 tiles (the cart seats its 7x7 picture at the top of it)
  local BOX = { top = (POKEPIC.top + 1) * 8, bottom = (POKEPIC.top + POKEPIC.h - 1) * 8, centre = true }
  local BOX_H = BOX.bottom - BOX.top

  local cur -- this ball's run: { ball, original, picker, entry, world, waited }

  local function game() return mod.game end

  local function nameByIndex(index)
    local g = game()
    for _, def in pairs(g and g.data and g.data.pokemon or {}) do
      if type(def) == "table" and def.index == index then return def.name end
    end
    return nil
  end

  local function inLab(ctx, after)
    if not (ctx and ctx.mapId == "ELMS_LAB") then return false end
    if after then return true end
    local g = game()
    local party = g and g.save and g.save.party
    return not (party and #party > 0)
  end

  -- where the window draws a picture (World:draw, engine/gfx/load_pics.asm PadFrontpic)
  -- WoobleSpritePack draws its own animated frame in the window, a new image each draw: those
  -- are centred by species (measured once), the game's own picture by itself
  local function place(img)
    local iw, ih = img:getDimensions()
    local pad = POKEPIC.pad[math.floor(iw / 8)] or POKEPIC.pad[7]
    local p = cur and cur.picker
    local w = cur and cur.world
    local key
    if p and img == p.prevImg then
      key = p.prevKey
    elseif w and img ~= w.pokePicImage then
      key = w.pokePicName
    end
    if key ~= nil then S.View.measure(img, key) end
    -- centred in the 7x7 box (the cart seats every picture on its floor)
    local x = (POKEPIC.left + 1 + pad[1]) * 8
    local y = BOX.top + math.floor((BOX_H - ih) / 2) + S.View.offsetOf(img, key)
    return x, y, 1, 1
  end

  -- ------------------------------------------------------------- the picture

  local World
  local function worldClass()
    World = World or S.engine("src.world.gen2.World")
    return World
  end

  -- The palette a picture of shades is coloured by, or nil (it is in true colour): the species' own,
  -- as its battle picture has, not the grey of the cart's window.
  local GbcPalette = S.engine("src.render.GbcPalette")
  local Palettes = S.engine("src.world.gen2.Palettes")
  local colorsFor = {}
  local function colorsOf(w)
    local p = cur and cur.picker
    local own = w.pokePicTrueColor
    if p and p.lastImg and p.lastTrue ~= nil then own = p.lastTrue end
    if own and GbcPalette and GbcPalette.mode == "gbc" then return nil end
    local id = w.pokePicName
    if id and colorsFor[id] == nil then
      local ok, c = pcall(function() return Palettes.monColors(w.palettes, id) end)
      colorsFor[id] = ok and c or false
    end
    return colorsFor[id] or w.pokePicColors
  end

  local host = {}
  function host.apply(p, entry)
    local w = cur and cur.world
    if not w then return end
    -- the outgoing picture is what was last drawn (the pack's frame, or the game's own)
    local last = p.lastImg or w.pokePic
    p.prevImg = last
    p.prevKey = last ~= w.pokePic and w.pokePicName or nil
    p.prevColors = colorsOf(w)
    local ok = pcall(w.showPokePic, w, entry.species)
    if not ok then p.prevImg = nil end
    w.pokePicImage = w.pokePic
    p.lastImg, p.lastTrue = nil, nil
    if S.View then S.View.measure(w.pokePic) end
  end
  function host.cry(p, entry)
    local w = cur and cur.world
    if w and w.playCry then pcall(w.playCry, w, entry.species) end
  end

  H.new, H.held = { up = false, down = false }, { up = false, down = false }

  local function attach(w)
    local W = worldClass()
    if not (W and cur and cur.picker) then return end
    cur.world = w
    local p = cur.picker
    w.pollWaitButton = function(self)
      local wb = self.waitButton
      if wb and not wb.fresh and not p.closed then
        local input = self.game and self.game.input
        if input then
          H.new.up, H.new.down = input:wasPressed("up"), input:wasPressed("down")
          H.held.up, H.held.down = input:isDown("up"), input:isDown("down")
          p:tick(H.new, H.held)
        end
      end
      return W.pollWaitButton(self)
    end
    -- whatever the window draws as its picture this frame (a sprite pack swaps in its own)
    w.pokePicImage = w.pokePic
    local function isPic(img)
      if img == nil or img ~= w.pokePic then return false end
      p.lastTrue = w.pokePicTrueColor and true or false -- (a sprite pack's frame may be, the cart's isn't)
      return true
    end
    w.draw = function(self, ...)
      return S.View.withSlide(p, isPic, BOX, place, W.draw, self, ...)
    end
  end

  local function detach()
    local w = cur and cur.world
    if w then
      w.pollWaitButton, w.draw, w.pokePicImage = nil, nil, nil
    end
  end

  -- ------------------------------------------------------------- the card

  -- over the picture's window (48..120, 32..112)
  local PIC = { cx = (POKEPIC.left + POKEPIC.w / 2) * 8, cy = 60, scale = 1 }
  H.LAYOUT = { ui = { w = 160, h = 144 }, unit = 0.8, box = { x = 47, y = 23, w = 74, h = 90 }, pic = PIC,
               nameY = 97, ticksY = 105, keys = { x = 124, cy = 66, size = 18 } }
  -- the cart's picture is shades, coloured by the species' palette as the window does (World:draw)
  local function paint(fn, colors)
    if colors and GbcPalette then GbcPalette.with(colors, fn) else fn() end
  end
  PIC.paint = paint

  function H.layout(p)
    local w = cur and cur.world
    if not (w and w.pokePic and (w.waitButton or p.locked)) then return nil end
    local img = p.lastImg or w.pokePic
    PIC.img, PIC.key = img, img ~= w.pokePicImage and w.pokePicName or nil
    PIC.prevImg, PIC.prevKey = p.prevImg, p.prevKey
    PIC.arg, PIC.prevArg = colorsOf(w), p.prevColors
    return H.LAYOUT
  end

  function H.canStep(p)
    local w = cur and cur.world
    return w ~= nil and w.waitButton ~= nil and not p.locked
  end

  -- ------------------------------------------------------------- the script

  local function changed()
    return cur and cur.entry and cur.entry.species ~= cur.original
  end

  -- The script's own species, as its commands hand it to the game (the picture, the name, the
  -- cry, the gift: src/script/gen2/Vm.lua), is the pick's while `run` goes: the cart's script
  -- row stays as it is.
  local GIVES = { "showPicFn", "getMonNameFn", "cryFn", "givePokeFn" }
  local function asPick(vm, entry, run)
    if type(vm) ~= "table" then return run() end
    local own = cur.original
    local kept = {}
    for _, key in ipairs(GIVES) do
      local fn = rawget(vm, key)
      if type(fn) == "function" then
        kept[key] = fn
        vm[key] = function(species, ...)
          return fn(tonumber(species) == own and entry.species or species, ...)
        end
      end
    end
    local ok, r = pcall(run)
    for key, fn in pairs(kept) do vm[key] = fn end
    if not ok then error(r, 0) end
    return r
  end

  -- the species a command names, as the cart's number (args[1] is its operand)
  local function speciesOf(cmd, args)
    return tonumber(cmd.species) or type(args) == "table" and tonumber(args[1]) or nil
  end

  local function onCommand(nextFn, ctx, name, args, cmd)
    if type(cmd) ~= "table" or not inLab(ctx, cur ~= nil and cur.given) then
      return nextFn(ctx, name, args, cmd)
    end
    local function run() return nextFn(ctx, name, args, cmd) end
    local species = speciesOf(cmd, args)
    if name == "pokepic" and BALL_OF[species] then
      detach()
      local p = S.open(BALL_OF[species], host)
      if not p then
        cur = nil
        return run()
      end
      cur = { ball = BALL_OF[species], original = species, picker = p, entry = p:entry() }
      local r = asPick(ctx.vm, p:entry(), run)
      local g = game()
      if g and g.world then
        attach(g.world)
        if S.View then S.View.measure(g.world.pokePic) end
      end
      return r
    end
    if not cur then return nextFn(ctx, name, args, cmd) end
    if cur.waited and not cur.picker.closed then
      local ok, r = pcall(nextFn, ctx, name, args, cmd)
      if name == "closepokepic" or not (cur.world and cur.world.pokePic) then
        cur.picker:close()
        detach()
      end
      if not ok then error(r, 0) end
      return r
    end
    if name == "waitbutton" and not cur.waited then
      cur.waited = true
      local ok, r = pcall(nextFn, ctx, name, args, cmd)
      cur.entry = cur.picker:entry()
      cur.picker:lock() -- (until the cart's window goes, the next command)
      if not ok then error(r, 0) end
      return r
    end
    if name == "cry" and not cur.waited and cur.picker then
      -- the opening cry is the shown Pokemon's
      return asPick(ctx.vm, cur.picker:entry(), run)
    end
    if not changed() then return nextFn(ctx, name, args, cmd) end
    if name == "writetext" and not cur.asked and cmd.text and ctx.vm and type(ctx.vm.text) == "table" then
      -- "You'll take CYNDAQUIL, the fire POKéMON?" with the pick's name, just for this box
      cur.asked = true
      local key, texts = cmd.text, ctx.vm.text
      local original = texts[key]
      local from, to = nameByIndex(cur.original), cur.entry.name
      if type(original) == "string" and from and to then
        texts[key] = original:gsub(from:gsub("%p", "%%%0"), (to:gsub("%%", "%%%%")))
        local ok, r = pcall(nextFn, ctx, name, args, cmd)
        texts[key] = original
        if not ok then error(r, 0) end
        return r
      end
    elseif (name == "getmonname" or name == "givepoke") and species == cur.original then
      local entry = cur.entry
      if name == "givepoke" then
        cur.given = true
        S.record(entry)
      end
      local r = asPick(ctx.vm, entry, run)
      if name == "givepoke" then cur = nil end
      return r
    end
    return nextFn(ctx, name, args, cmd)
  end

  function H.install()
    mod.hooks:wrap("script.command", function(nextFn, ctx, name, args, cmd, ...)
      return onCommand(nextFn, ctx, name, args, cmd)
    end)
  end

  return H
end
