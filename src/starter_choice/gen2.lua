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

  local function copy(t)
    local out = {}
    for k, v in pairs(t or {}) do out[k] = v end
    return out
  end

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

  local host = {}
  function host.apply(p, entry)
    local w = cur and cur.world
    if not w then return end
    -- the outgoing picture is what was last drawn (the pack's frame, or the game's own)
    local last = p.lastImg or w.pokePic
    p.prevImg = last
    p.prevKey = last ~= w.pokePic and w.pokePicName or nil
    local ok = pcall(w.showPokePic, w, entry.species)
    if not ok then p.prevImg = nil end
    w.pokePicImage = w.pokePic
    p.lastImg = nil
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
    local function isPic(img) return img ~= nil and img == w.pokePic end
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

  H.LAYOUT = { ui = { w = 160, h = 144 }, style = "gb",
               card = { cx = (POKEPIC.left + POKEPIC.w / 2) * 8, bottom = POKEPIC.top * 8 - 2, minW = 48 },
               column = { x = (POKEPIC.left + POKEPIC.w) * 8 + 2, cy = (POKEPIC.top + POKEPIC.h / 2) * 8 } }

  function H.layout(p)
    local w = cur and cur.world
    if not (w and w.pokePic and w.waitButton) then return nil end
    return H.LAYOUT
  end

  function H.canStep(p)
    local w = cur and cur.world
    return w ~= nil and w.waitButton ~= nil
  end

  -- ------------------------------------------------------------- the script

  local function changed()
    return cur and cur.entry and cur.entry.species ~= cur.original
  end

  local function onCommand(nextFn, ctx, name, args, cmd)
    if type(cmd) ~= "table" or not inLab(ctx, cur ~= nil and cur.given) then
      return nextFn(ctx, name, args, cmd)
    end
    local species = cmd.species
    if name == "pokepic" and BALL_OF[species] then
      detach()
      local p = S.open(BALL_OF[species], host)
      if not p then
        cur = nil
        return nextFn(ctx, name, args, cmd)
      end
      cur = { ball = BALL_OF[species], original = species, picker = p, entry = p:entry() }
      local row = copy(cmd)
      local idx = p:entry().species
      row.species, row.object, row.args = idx, idx, { idx }
      local r = nextFn(ctx, name, row.args, row)
      local g = game()
      if g and g.world then
        attach(g.world)
        if S.View then S.View.measure(g.world.pokePic) end
      end
      return r
    end
    if not cur then return nextFn(ctx, name, args, cmd) end
    if name == "waitbutton" and not cur.waited then
      cur.waited = true
      local ok, r = pcall(nextFn, ctx, name, args, cmd)
      cur.entry = cur.picker:entry()
      cur.picker:close()
      detach()
      if not ok then error(r, 0) end
      return r
    end
    if name == "cry" and not cur.waited and cur.picker then
      -- the opening cry is the shown Pokemon's
      local row = copy(cmd)
      row.id = cur.picker:entry().species
      return nextFn(ctx, name, args, row)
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
      local row = copy(cmd)
      row.species = cur.entry.species
      if type(row.args) == "table" then
        row.args = copy(row.args)
        row.args[1] = cur.entry.species
      end
      if name == "givepoke" then
        cur.given = true
        S.record(cur.entry)
        local entry = cur.entry
        local r = nextFn(ctx, name, row.args or args, row)
        cur = nil
        return r
      end
      return nextFn(ctx, name, row.args or args, row)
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
