-- STARTER CHOICE on Black and White: Juniper's gift box (src/core/game5/Story.lua pickStarter). Left
-- and right go from ball to ball, as in the game; up and down cycle the ball looked at through its
-- type's starters, until the question is answered.
--
-- The box draws and cries the cart's three itself, so while it is open this game's own press, step
-- and cry are answered here first, and the big picture gives way to the picker's. The gift goes
-- through the engine's own event (pokemon.before_give); the ball picked stays p.starter, so the
-- story, both rivals and every script read what the cart expects.
--
-- Until Route 1 the story names the three by p.starter: Battle:name and the name screen answer the
-- pick's, and the ones Cheren and Bianca really come with.

return function(S, deps)
  local mod = deps.mod
  local H = {}

  local BALLS = { "grass", "fire", "water" } -- game.choice
  local OWN = { 495, 498, 501 }              -- the cart's Pokemon in each
  local OF = { [495] = 1, [498] = 2, [501] = 3 }
  local BEFORE_ROUTE_1 = 5                   -- p.stage when the story stops naming them
  local G = love and love.graphics

  local Story = S.engine("src.core.game5.Story")
  local Battle = S.engine("src.core.game5.Battle")
  local Naming = S.engine("src.core.game5.Naming")
  local DSHooks = S.engine("src.mods.DSHooks")
  local Input = S.engine("src.core.Input")

  local scene -- { game, press = { up, down } } while the box is open
  local cur   -- { choice, picker } while a ball is looked at

  -- ------------------------------------------------------------- the picture

  -- The game draws a Pokemon from an atlas of moving parts (or a sprite mod's picture): each one
  -- shown gets a small canvas, redrawn as it moves.
  local SIZE = 128
  local canvases = {}
  local function paint(game, species)
    if not G then return nil end
    local c = canvases[species]
    if not c then
      c = G.newCanvas(SIZE, SIZE, { dpiscale = 1 })
      c:setFilter("nearest", "nearest")
      canvases[species] = c
    end
    G.push("all")
    G.setCanvas(c)
    G.clear(0, 0, 0, 0)
    G.origin()
    G.setScissor()
    G.setShader()
    G.setBlendMode("alpha")
    G.setColor(1, 1, 1, 1)
    local ok = pcall(game.battle.sprite, game.battle, species, SIZE / 2, SIZE - 8, 1, S.now() - scene.since, false, true)
    G.pop()
    return ok and c or nil
  end
  local function forget()
    for _, c in pairs(canvases) do pcall(c.release, c) end
    canvases = {}
  end

  -- ------------------------------------------------------------- the picker

  local host = {}
  function host.cry(_, entry)
    if scene then scene.cry(scene.game.audio, entry.species) end
  end
  function host.moveSound()
    if scene then pcall(scene.game.audio.effect, scene.game.audio, 1352) end
  end

  local function close()
    if not cur then return end
    if scene then scene.last = { entry = cur.picker:entry(), choice = cur.choice } end
    cur.picker:close()
    cur = nil
  end

  -- the ball looked at has a picker; none before one is, nor once it is taken
  local function follow()
    local g = scene.game
    local choice = g.choice
    -- (while the ball is taken the upper screen keeps its picture; the only one turns to the box)
    local up = g.mode == "starter" or g.mode == "confirm" or g.mode == "takeball" and g.dualScreen
    if not (choice and up) then return close() end
    if not (cur and cur.choice == choice) then
      close()
      local p = S.open(BALLS[choice], host)
      if not p then return end
      cur = { choice = choice, picker = p }
    end
    -- the question is about the one shown: no more changing it
    cur.picker.locked = g.mode ~= "starter"
  end

  function H.canStep(p)
    return cur ~= nil and scene ~= nil and cur.picker == p and not (p.closed or p.locked)
      and scene.game.mode == "starter"
  end

  -- the big picture of the ball looked at is the picker's while there is one
  local function veil(gifts)
    if type(gifts) ~= "table" or gifts.__modernSpawns then return end
    gifts.__modernSpawns = true
    for i = 1, 3 do
      for _, name in ipairs({ "lit", "dim" }) do
        local original = gifts[i][name]
        gifts[i][name] = function(...)
          if cur and cur.choice == i then return end
          return original(...)
        end
      end
    end
  end

  local new, held = { up = false, down = false }, { up = false, down = false }
  local function tick()
    follow()
    veil(scene.game.gifts)
    if not cur then
      scene.press.up, scene.press.down = nil, nil
      return
    end
    local p = cur.picker
    local live = H.canStep(p)
    for _, key in ipairs({ "up", "down" }) do
      new[key] = live and scene.press[key] == true
      held[key] = live and Input ~= nil and Input:isDown(key) or false
      scene.press[key] = nil
    end
    p:tick(new, held)
    local species = p:entry().species
    cur.img = paint(scene.game, species)
    if cur.img and S.View then S.View.measure(cur.img, species) end
    if p.prev and p:slide() < 1 then
      cur.prevSpecies = p.prev.species
      cur.prevImg = paint(scene.game, cur.prevSpecies)
    else
      cur.prevImg = nil
    end
  end

  -- ------------------------------------------------------------- the scene

  local function leave()
    if not scene then return end
    local g = scene.game
    close()
    g.press, g.step, g.audio.cry = nil, nil, nil -- (the classes' own again)
    scene = nil
    forget()
  end

  local function enter(g)
    leave()
    scene = { game = g, press = {}, since = S.now(), cry = g.audio.cry }
    local press, step = g.press, g.step
    g.press = function(self, key, ...)
      if (key == "up" or key == "down") and scene and self.mode == "starter" and cur then
        scene.press[key] = true
        return
      end
      return press(self, key, ...)
    end
    g.step = function(self, ...)
      local a, b = step(self, ...)
      if scene and self.background ~= "starter" then leave() end
      if scene then
        local ok, err = pcall(tick)
        if not ok then
          mod.log:warn("starter choice: %s", tostring(err))
          leave()
        end
      end
      return a, b
    end
    g.audio.cry = function(self, species, ...)
      -- (the ball is opened: it cries as the one shown)
      if cur and species == OWN[cur.choice] then species = cur.picker:entry().species end
      return scene.cry(self, species, ...)
    end
  end

  -- (a coroutine of the game's: no pcall around what yields)
  local function pickStarter(original, g, ...)
    if not S.enabled() then return original(g, ...) end
    enter(g)
    local choice = original(g, ...)
    close() -- (the shot of the ball being taken may have closed it already)
    local last = scene and scene.last
    H.giving = last and last.choice == choice and last or nil
    leave()
    return choice
  end

  -- ------------------------------------------------------------- the words

  -- which Pokemon a friend's first battle brings, as the battle will have it
  local function friendSpecies(g, kind)
    local ok, species = pcall(function()
      local _, id, trainer = g.battle.data:rival(kind, g.player.starter)
      return DSHooks.trainerParty(g, trainer.class, id, trainer.party)[1].id
    end)
    return ok and species or nil
  end

  -- the species the story means by one of the cart's three, or nil: that one
  local function meant(g, id)
    local ball = OF[id]
    local p = g and g.player
    if not (ball and p and p.starter and (p.stage or 0) < BEFORE_ROUTE_1) or g.mode == "battle" then return nil end
    if id == p.starter then return (S.pickSpecies()) end
    -- (Cheren's beats yours: the next ball of the box)
    return friendSpecies(g, ball == OF[p.starter] % 3 + 1 and "cheren" or "bianca")
  end

  local function name(original, battle, id, form, ...)
    local g = battle.game or mod.game
    local species
    if scene and cur and id == OWN[cur.choice] then species = cur.picker:entry().species
    else species = meant(g, id) end
    if species and species ~= id then return original(battle, species, nil, ...) end
    return original(battle, id, form, ...)
  end

  local function begin(original, naming, p, nickname, box, mon, ...)
    if nickname and not mon and p and nickname == p.starter then
      local g = mod.game
      local species = g and g.player == p and meant(g, nickname)
      if species then nickname = species end
    end
    return original(naming, p, nickname, box, mon, ...)
  end

  -- ------------------------------------------------------------- install

  local on = {}
  -- once per engine module, re-pointed on every load
  local function wrap(module, method, fn)
    if not (module and module[method]) then return false end
    local slot = module.__modernSpawnsStarter
    if not slot then
      slot = { original = module[method] }
      module.__modernSpawnsStarter = slot
      module[method] = function(...)
        if slot.on then return slot.on(slot.original, ...) end
        return slot.original(...)
      end
    end
    slot.on = fn
    on[#on + 1] = slot
    return true
  end

  -- ------------------------------------------------------------- the box

  -- The box over the ball's own picture, its keys past the shape of the third ball's. With one screen
  -- it ends above the question's YES and NO.
  local PIC = {}
  local ONE = { ui = { w = 256, h = 192 }, unit = 1, box = { x = 76, y = 13, w = 104, h = 86 }, pic = PIC,
                nameY = 83, ticksY = 93, keys = { x = 230, cy = 60, size = 20 } }
  local TWO = { ui = { w = 256, h = 192 }, unit = 1, box = { x = 73, y = 20, w = 110, h = 112 }, pic = PIC,
                nameY = 113, ticksY = 124, keys = { x = 230, cy = 76, size = 20 } }
  H.ONE, H.TWO = ONE, TWO

  function H.layout(p)
    if not (cur and scene and cur.picker == p and not p.closed) then return nil end
    PIC.img, PIC.key = cur.img, p:entry().species
    PIC.prevImg, PIC.prevKey = cur.prevImg, cur.prevSpecies
    local g = scene.game
    local two = g.dualScreen and true or false
    PIC.scale, PIC.cx, PIC.cy, PIC.room = 1, 128, two and 68 or 48, two and 74 or 54
    local lay = two and TWO or ONE
    -- out with the screen's own fade to white (View.lua: from tick 57, an eighth every three)
    local gone = g.mode == "takeball" and math.floor(((g.time - g.since) * 60 - 57) / 3) or 0
    lay.alpha = 1 - math.max(0, math.min(8, gone)) / 8
    return lay
  end

  function H.install()
    if not wrap(Story, "pickStarter", pickStarter) then return end
    wrap(Battle, "name", name)
    wrap(Naming, "begin", begin)
    mod.events:on("session.ending", function()
      leave()
      for _, slot in ipairs(on) do slot.on = nil end
    end)
    mod.events:on("pokemon.before_give", function(ev)
      local c = H.giving
      H.giving = nil
      if not (c and type(ev) == "table" and not ev.isEgg) then return end
      if c.entry.id ~= S.cartStarter(BALLS[c.choice]) then ev.species = c.entry.id end
      S.record(c.entry)
    end)
  end

  return H
end
