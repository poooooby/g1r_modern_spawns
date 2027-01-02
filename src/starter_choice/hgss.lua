-- STARTER CHOICE on HeartGold and SoulSilver: Elm's machine (src/core/game4/Starter.lua). Left and
-- right turn it to another ball, as in the game; up and down cycle the ball in front through its
-- type's starters while its Pokemon is shown.
--
-- The screen names the cart's three species itself (its picture, cry and message bank 190), so its
-- draw and update run with those three answers swapped for the pick's. The gift goes through the
-- engine's own event (pokemon.before_give); the ball picked stays p.starter, so the story, the rival
-- and every script read what the cart expects. Elm's script then sets p.starter from the species of the
-- first Pokemon in the party, and the game refuses to save with anything but one of its three there: the
-- ball goes back in as the script ends.

return function(S, deps)
  local mod = deps.mod
  local H = {}

  local BALLS = { "grass", "fire", "water" }        -- game.choice
  local OWN = { 152, 155, 158 }                      -- the cart's Pokemon in each
  local Screen = S.engine("src.core.game4.Starter")
  local Portrait = S.engine("src.core.game4.battle.Portrait")
  local Sound = S.engine("src.core.game4.field.Sound")
  local Input = S.engine("src.core.Input")

  local cur -- { screen, choice, picker }

  -- the picture of a species as the game draws it now (a sprite mod's frames move)
  local function picture(game, species)
    local ok, img = pcall(H.portrait, game.cart, species)
    return ok and img or nil
  end

  local host = {}
  function host.cry(_, entry)
    if cur then pcall(H.playCry, cur.screen.game, entry.species) end
  end
  function host.apply(p, _, prev)
    local game = cur and cur.screen.game
    p.prevImg = game and prev and picture(game, prev.species) or nil
  end

  -- ------------------------------------------------------------- the words

  -- Bank 190's lines name the ball's Pokemon in capitals: 1-3 the question, 4-6 the ball's line.
  local function rename(screen, choice, entry)
    local own = S.cartStarter(BALLS[choice])
    for _, id in ipairs({ choice, choice + 3 }) do
      local original = screen.__msMessages and screen.__msMessages[id]
      if original then
        local text = original
        if entry and own and entry.id ~= own then
          local from = S.nameOf(own):upper():gsub("%p", "%%%0")
          text = original:gsub(from, (entry.name:upper():gsub("%%", "%%%%")))
        end
        screen.messages[id] = text
      end
    end
  end

  local function words(screen)
    if screen.__msMessages or not screen.messages[6] then return end
    screen.__msMessages = {}
    for id = 1, 6 do screen.__msMessages[id] = screen.messages[id] end
  end

  -- ------------------------------------------------------------- the picker

  local function close()
    if not cur then return end
    if cur.picker then cur.picker:close() end
    cur = nil
  end

  -- the ball in front with its Pokemon shown has a picker; another ball or a closed screen has not
  local function follow(screen)
    local game = screen.game
    local choice = game and game.choice
    if not (screen.state and choice and screen.shown) then return close() end
    words(screen)
    if not (cur and cur.screen == screen and cur.choice == choice) then
      close()
      local p = S.open(BALLS[choice], host)
      if not p then return rename(screen, choice, nil) end
      cur = { screen = screen, choice = choice, picker = p }
    end
    rename(screen, choice, cur.picker:entry())
    -- the question is about the one shown: no more changing it
    cur.picker.locked = screen.phase ~= "inspect"
  end

  function H.canStep(p)
    return cur ~= nil and cur.picker == p and not (p.closed or p.locked)
      and cur.screen.state == "ready" and not cur.screen.path
  end

  local new, held = { up = false, down = false }, { up = false, down = false }
  local function keys()
    if not (cur and Input) then return end
    local live = H.canStep(cur.picker)
    new.up, new.down = live and Input:wasPressed("up"), live and Input:wasPressed("down")
    held.up, held.down = live and Input:isDown("up"), live and Input:isDown("down")
    cur.picker:tick(new, held)
  end

  -- what the ball in front gives now, in place of the cart's own (`species` when it is that)
  local function shownFor(species)
    if cur and species == OWN[cur.choice] then return cur.picker:entry().species end
    return species
  end

  -- ------------------------------------------------------------- the engine's screen

  -- runs `fn` with the cart's three standing for the picks
  local function swapped(fn, ...)
    local get, cry = Portrait.get, Sound.cry
    H.portrait, H.playCry = get, cry
    Portrait.get = function(cart, species, ...) return get(cart, shownFor(species), ...) end
    Sound.cry = function(game, species, ...)
      -- (the machine turned: the ball's last look is up again)
      local choice = game and game.choice
      if not (cur and cur.choice == choice) and choice and species == OWN[choice] then
        follow(H.running)
      end
      return cry(game, shownFor(species), ...)
    end
    local ok, a = pcall(fn, ...)
    Portrait.get, Sound.cry = get, cry
    if not ok then error(a, 0) end
    return a
  end

  local function update(original, screen, dt)
    if not screen.state then return original(screen, dt) end
    H.running = screen
    H.giving = cur
    local r = swapped(original, screen, dt)
    H.giving = nil
    follow(screen)
    keys()
    if cur and S.View then
      local img = picture(screen.game, cur.picker:entry().species)
      if img then S.View.measure(img) end
    end
    return r
  end

  local function draw(original, screen, game)
    if not screen.state then return original(screen, game) end
    H.running = screen
    return swapped(original, screen, game)
  end

  -- once per engine module, re-pointed on every load
  local function wrap()
    if not (Screen and Portrait and Sound) then return end
    H.portrait, H.playCry = Portrait.get, Sound.cry
    local slot = Screen.__modernSpawnsStarter
    if not slot then
      slot = { update = Screen.update, draw = Screen.draw }
      Screen.__modernSpawnsStarter = slot
      for _, name in ipairs({ "update", "draw" }) do
        Screen[name] = function(...)
          local fn = slot.on and slot.on[name]
          if fn then return fn(slot[name], ...) end
          return slot[name](...)
        end
      end
    end
    slot.on = { update = update, draw = draw }
    mod.events:on("session.ending", function()
      close()
      slot.on, H.picked = nil, nil
    end)
  end

  -- ------------------------------------------------------------- the box

  local PIC = {}
  -- one screen: over the machine's own little window, its keys beside it ; two: on the upper one
  local ONE = { ui = { w = 256, h = 192 }, unit = 1, box = { x = 4, y = 9, w = 98, h = 94 }, pic = PIC,
                nameY = 88, ticksY = 97, keys = { x = 106, cy = 56, size = 18 } }
  local TWO = { ui = { w = 256, h = 192 }, unit = 1, box = { x = 73, y = 22, w = 110, h = 118 }, pic = PIC,
                nameY = 122, ticksY = 133, keys = { x = 189, cy = 80, size = 20 } }
  H.ONE, H.TWO = ONE, TWO

  function H.layout(p, game)
    if not (cur and cur.picker == p and not p.closed and cur.screen.state) then return nil end
    -- gone with the screen's own fade (16 of its ticks, 30 a second)
    local alpha = 1
    if cur.screen.state == "leave" then
      cur.leftAt = cur.leftAt or S.now()
      alpha = math.max(0, 1 - (S.now() - cur.leftAt) * 30 / 16)
    end
    local two = game.dualScreen and true or false
    PIC.img, PIC.prevImg = picture(game, p:entry().species), p.prevImg
    PIC.scale, PIC.cx, PIC.cy = 1, two and 128 or 53, two and 73 or 50
    PIC.room = two and 80 or 66
    local lay = two and TWO or ONE
    lay.alpha = alpha
    return lay
  end

  -- ------------------------------------------------------------- the gift

  function H.install()
    wrap()
    mod.events:on("pokemon.before_give", function(ev)
      local c = H.giving
      if not (c and type(ev) == "table" and not ev.isEgg) then return end
      local entry = c.picker:entry()
      if entry.id ~= S.cartStarter(BALLS[c.choice]) then ev.species = entry.id end
      H.giving = nil
      local game = c.screen.game
      H.picked = { game = game, player = game.player, ball = OWN[c.choice] }
      S.record(entry)
    end)
    mod.events:on("script.ended", function()
      local k = H.picked
      if k and k.game.player == k.player and k.player.starter ~= k.ball then k.player.starter = k.ball end
    end)
  end

  return H
end
