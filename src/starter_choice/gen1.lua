-- STARTER CHOICE on Red and Blue: Oak's Lab. A ball's script (data/scripts/oaks_lab.lua
-- starterBall) shows the Pokedex page (push_screen DexEntryMenu), asks "So! You want the plant
-- POKéMON, BULBASAUR?", then gives it and names the rival's. The page reads only A and B, so
-- up/down cycle there; the page itself is the game's own, its species swapped in place.

return function(S, deps)
  local mod = deps.mod
  local H = {}

  local BALL_OF = { BULBASAUR = "grass", CHARMANDER = "fire", SQUIRTLE = "water" }
  local PIC = { x = 8, y = 8, w = 56, h = 56 } -- engine/menus/pokedex.asm:503

  local cur -- this ball's run: { ball, original, picker, entry, menu }
  local armed -- a starter's page is being pushed

  -- in Oak's Lab, before the starter (or, `after`, while this ball's run goes on: the rival
  -- takes his after EVENT_GOT_STARTER is set)
  local function inLab(ctx, after)
    local ow = ctx and ctx.overworld
    local map = ow and ow.map
    local id = map and (map.id or (map.def and map.def.label))
    if id ~= "OAKS_LAB" then return false end
    if after then return true end
    local flags = ctx and ctx.save and ctx.save.flags
    return not (flags and flags.EVENT_GOT_STARTER)
  end

  local function copy(t)
    local out = {}
    for k, v in pairs(t or {}) do out[k] = v end
    return out
  end

  local function pokemonDef(game, id)
    local data = game and game.data
    return data and data.pokemon and data.pokemon[id] or nil
  end

  local function nameOf(game, id)
    local def = pokemonDef(game, id)
    return def and def.name or S.nameOf(id)
  end

  -- ------------------------------------------------------------- the page

  local DEM -- src/ui/DexEntryMenu.lua
  local function dem()
    DEM = DEM or S.engine("src.ui.DexEntryMenu")
    return DEM
  end

  -- where the page draws a picture (pokedex.asm:503): mirrored, its right edge at x + w
  local function place(img)
    local w, h = img:getDimensions()
    local xv = 8 + math.max(0, 56 - math.floor((8 - w / 8) / 2) * 8 - w)
    local yv = 8 + (7 - h / 8) * 8
    return xv + w, yv, -1, 1
  end
  local BOX = { top = PIC.y, bottom = PIC.y + PIC.h }

  -- A sprite pack puts its own frame in `menu.sprite` as the page draws, a new image each time: those
  -- are centred by species, the cart's own picture by itself.
  local cartPic
  local function noted(menu)
    cartPic = menu.sprite
    if S.View then S.View.measure(cartPic) end
  end
  local function keyOf(menu)
    return menu.sprite ~= cartPic and menu.species or nil
  end

  local function swap(menu, entry)
    local D = dem()
    if not D then return end
    local fresh = D.new(menu.game, { species = entry.species, forceOwned = true }, menu.onDone)
    menu.def, menu.sprite, menu.spriteTrueColor = fresh.def, fresh.sprite, fresh.spriteTrueColor
    menu.pageCount, menu.species, menu.metricMasks = fresh.pageCount, fresh.species, fresh.metricMasks
    menu.page, menu.picDelay, menu.crySrc = 1, 0, nil
    noted(menu)
  end

  local G = love and love.graphics
  local FX = S.engine("src.render.PaletteFX")
  -- the palette a page's picture goes through, or nil (a true colour picture)
  local function colorsOf(menu)
    if menu.spriteTrueColor or not (FX and FX.monPal) then return nil end
    local ok, pal = pcall(FX.monPal, menu.game.data, menu.species)
    return ok and type(pal) == "table" and pal or nil
  end

  local host = {}
  function host.apply(p, entry, prev)
    local menu = cur and cur.menu
    if not menu then return end
    p.prevImg, p.prevKey, p.prevColors = menu.sprite, keyOf(menu), colorsOf(menu)
    swap(menu, entry)
  end
  function host.cry(p, entry)
    local menu = cur and cur.menu
    local Sound = S.engine("src.core.Sound")
    if not (menu and Sound and Sound.playCry) then return end
    local ok, src = pcall(Sound.playCry, menu.game.data, entry.species)
    if ok and src then menu.crySrc = src end
  end

  local function isTop(menu)
    local stack = menu and menu.game and menu.game.stack
    return stack and stack.states and stack.states[#stack.states] == menu
  end

  local function attach(menu)
    local D = dem()
    if not (D and cur and cur.picker) then return end
    cur.menu = menu
    local p = cur.picker
    noted(menu)
    menu.update = function(self, dt)
      local key = keyOf(self)
      if key and S.View then S.View.measure(self.sprite, key) end
      if not p.closed and (self.picDelay or 0) <= 0 and isTop(self) then
        local input = self.game.input
        local okN, nUp = pcall(input.wasPressed, input, "up")
        local _, nDown = pcall(input.wasPressed, input, "down")
        local _, hUp = pcall(input.isDown, input, "up")
        local _, hDown = pcall(input.isDown, input, "down")
        if okN then
          H.new.up, H.new.down, H.held.up, H.held.down = nUp, nDown, hUp, hDown
          p:tick(H.new, H.held)
        end
      end
      return D.update(self, dt)
    end
    menu.draw = function(self)
      return S.View.withSlide(p, self.sprite, BOX, place, D.draw, self)
    end
  end
  H.new, H.held = { up = false, down = false }, { up = false, down = false }

  -- ------------------------------------------------------------- the card

  -- OmniUI's page for the Pokedex entry (src/starter_choice/omni.lua)
  local model = { cards = { {} }, hints = "page" }
  function H.omniModel(state)
    local menu = cur and cur.menu
    if not (menu and state == menu and cur.picker and not cur.picker.closed) then return nil end
    local card = model.cards[1]
    card.ball, card.entry, card.picker = cur.ball, cur.picker:entry(), cur.picker
    card.img, card.mirror, card.selected, card.locked = menu.sprite, true, true, false
    card.key = keyOf(menu)
    card.paint, card.arg = H.LAYOUT.pic.paint, colorsOf(menu)
    return model
  end

  -- over the page's picture, clear of the number under it and the name column at 72
  local SHOW = { cx = 32, cy = 33.5, scale = 1, flip = true, room = 43 }
  H.LAYOUT = { ui = { w = 160, h = 144 }, unit = 0.8, box = { x = 3, y = 6, w = 66, h = 56 }, pic = SHOW,
               ticksY = 57, keys = { x = 61, cy = 36, size = 12 } }
  -- the cart's picture is shades, coloured by the species' palette as the page's zone is
  function SHOW.paint(fn, colors)
    local sh = colors and FX and FX.shader and FX.shader()
    if not sh then return fn() end
    FX.sendColors(sh, colors)
    G.setShader(sh)
    fn()
    G.setShader()
  end

  function H.layout(p, game)
    if S.Omni and S.Omni.drawing() then return nil end
    local menu = cur and cur.menu
    if not (menu and isTop(menu)) or (menu.picDelay or 0) > 0 then return nil end
    SHOW.img, SHOW.key, SHOW.prevImg, SHOW.prevKey = menu.sprite, keyOf(menu), p.prevImg, p.prevKey
    SHOW.arg, SHOW.prevArg = colorsOf(menu), p.prevColors
    return H.LAYOUT
  end

  function H.canStep(p)
    local menu = cur and cur.menu
    return menu and isTop(menu) and (menu.picDelay or 0) <= 0 or false
  end

  -- ------------------------------------------------------------- the script

  local function changed()
    return cur and cur.entry and cur.entry.species ~= cur.original
  end

  local function onCommand(nextFn, ctx, name, args)
    if type(args) ~= "table" or not inLab(ctx, cur ~= nil and cur.given) then return nextFn(ctx, name, args) end
    if name == "push_screen" and args[1] == "DexEntryMenu" and type(args[2]) == "table"
       and BALL_OF[args[2].species] then
      local ball, original = BALL_OF[args[2].species], args[2].species
      local p = S.open(ball, host)
      if not p then
        cur = nil
        return nextFn(ctx, name, args)
      end
      cur = { ball = ball, original = original, picker = p, entry = p:entry() }
      local opts = copy(args[2])
      opts.species = p:entry().species
      armed = true
      local a = copy(args)
      a[2] = opts
      local ok, r = pcall(nextFn, ctx, name, a)
      armed = false
      -- the page is closed: what it showed last is the pick on offer
      cur.entry = p:entry()
      p:close()
      cur.menu = nil
      if not ok then error(r, 0) end
      return r
    end
    if not changed() then return nextFn(ctx, name, args) end
    local game = ctx.game
    if name == "ask" and type(args[1]) == "string" then
      -- "So! You want the plant POKéMON, BULBASAUR?" with the pick's name
      local text = game.data.text and game.data.text[args[1]]
      if type(text) == "string" then
        local from, to = nameOf(game, cur.original), cur.entry.name or nameOf(game, cur.entry.species)
        local swapped = text:gsub(from:gsub("%p", "%%%0"), (to:gsub("%%", "%%%%")))
        local a = copy(args)
        a[1] = swapped
        return nextFn(ctx, name, a)
      end
    elseif name == "show_text" and args[1] == "_OaksLabReceivedMonText" then
      local a = copy(args)
      a[2] = copy(args[2])
      a[2].RAM = cur.entry.name or nameOf(game, cur.entry.species)
      return nextFn(ctx, name, a)
    elseif name == "give_pokemon" and args[1] == cur.original then
      local a = copy(args)
      a[1] = cur.entry.species
      cur.given = true
      S.record(cur.entry)
      return nextFn(ctx, name, a)
    end
    return nextFn(ctx, name, args)
  end

  -- "<RIVAL> received a CHARMANDER!": the rival's starter from RIVAL STARTER's region (with or
  -- without a pick from another region; the script names the ball he took)
  local function onRivalText(nextFn, ctx, name, args)
    cur = nil
    local rivalBall = type(args[2]) == "table" and BALL_OF[args[2].RAM]
    local yours = rivalBall and S.Starters.BEATS[rivalBall]
    local rival = yours and S.rivalSpecies(nil, yours)
    if not rival then return nextFn(ctx, name, args) end
    local a = copy(args)
    a[2] = copy(args[2])
    a[2].RAM = nameOf(ctx.game, rival)
    return nextFn(ctx, name, a)
  end

  -- the Champion's room: Oak names the starter you chose (Commands.load_player_starter_name)
  local function onStarterName(nextFn, ctx, name, args)
    local r = nextFn(ctx, name, args)
    if name == "load_player_starter_name" then
      local p = S.pick()
      local id = p and S.speciesOfDex(p.dex)
      if id and ctx and ctx.game then ctx.game.stringBuffer = nameOf(ctx.game, id) end
    end
    return r
  end

  function H.install()
    if S.version() == "yellow" then return end
    mod.hooks:wrap("script.command", function(nextFn, ctx, name, args, ...)
      if name == "load_player_starter_name" then return onStarterName(nextFn, ctx, name, args) end
      if name == "show_text" and type(args) == "table" and args[1] == "_OaksLabRivalReceivedMonText"
         and inLab(ctx, true) then
        return onRivalText(nextFn, ctx, name, args)
      end
      return onCommand(nextFn, ctx, name, args)
    end)
    mod.events:on("screen.pushed", function(ev)
      local st = type(ev) == "table" and ev.state
      if armed and cur and type(st) == "table" and st.forceOwned and st.species ~= nil then
        armed = false
        attach(st)
      end
    end)
  end

  return H
end
