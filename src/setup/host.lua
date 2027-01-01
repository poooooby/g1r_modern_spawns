-- FIRST-RUN SETUP, the game side: when the player is free in the field, and the screen the setup
-- sits on while it is open (it takes the buttons; the field stays drawn under it, paused).
--   Red/Blue/Yellow, Gold/Silver/Crystal: a state of ours on the game's own stack
--     (src/core/StateStack.lua: the top one updates, all draw bottom-up); not opaque
--   FireRed .. Emerald: a layer on the UI stack (src/ui/game3/stack.lua), which the HUD hands the
--     buttons to and which pauses the field like the START menu
--   the DS games: a state on the mods' own stack (src/mods/DSScreens.lua), which holds the
--     game while anything is on it; the card lies over both screens
-- The drawing is view.lua's, in render.hud, at window resolution.

return function(Setup, deps)
  local mod = deps.mod
  local H = {}
  local gen = Setup.generation
  local engine = Setup.engine

  -- ------------------------------------------------------------- free in the field

  -- Red/Blue/Yellow: the overworld on top, nothing moving, no script (the START button's test)
  local function free1(game)
    local stk = game.stack
    local top = stk and stk.top and stk:top() or nil
    local ow = game.overworld
    if type(ow) ~= "table" or top ~= ow then return false end
    if ow.transitioning or ow.flyAnim or ow.teleportOut or ow.engaging or ow.emote or ow.pikaHop
       or ow.healAnim then
      return false
    end
    local p = ow.player
    if type(p) == "table" and (p.moving or p.inputLocked) then return false end
    local r = ow.runner
    if type(r) == "table" and type(r.isRunning) == "function" then
      local ok, running = pcall(r.isRunning, r)
      if ok and running then return false end
    end
    return #(ow.scriptMoves or {}) == 0
  end

  -- Gold/Silver/Crystal: nothing on the stack (the World isn't on it) and the World taking menus
  local function free2(game)
    local stk = game.stack
    local top = stk and stk.top and stk:top() or nil
    local w = game.world
    if top ~= nil or type(w) ~= "table" then return false end
    if type(w.acceptsMenuInput) == "function" then
      local ok, yes = pcall(w.acceptsMenuInput, w)
      return ok and yes == true
    end
    return false
  end

  -- the Gen 3 games: the field running, no layer, message, choice, fade, battle, script or step
  local function free3()
    local Stack, Hud = engine("src.ui.game3.stack"), engine("src.ui.game3.hud")
    local Field = engine("src.core.game3.field")
    if not (Stack and Hud and Field) then return false end
    if not Field.running or Field.locked then return false end
    if Stack.depth() > 0 or Hud.busy() then return false end
    if Hud.startButtonAllowed and not Hud.startButtonAllowed() then return false end
    local P = engine("src.core.game3.player")
    if P and (P.moving or P.jumping) then return false end
    local Space = engine("src.core.game3.scripting.space")
    if not (Space and Space.active) then return false end
    return true
  end

  -- HeartGold/SoulSilver: an adventure running, nobody moving, talking or in a menu
  local function free4(game)
    local stk = game.stack
    if not (game.player and game.adopted and stk) or game.title or stk:top() then return false end
    if type(game.roaming) ~= "function" or not game:roaming() or game.motion then return false end
    return mod.world:isBusy() == false
  end

  -- Black/White: the field on screen, and the engine's own test for a quick save (no script, message, step or
  -- route). Not world:isBusy(): that one says busy until Route 1, and the gift box with the starters comes before it
  local function free5(game)
    local stk = game.stack
    if not (game.player and game.adopted and stk) or stk:top() then return false end
    if game.mode ~= "field" or game.background ~= "field" then return false end
    if game.credits or game.cruise or game.musical or game.castleDemo or game.cannonFlight or game.encounter then return false end
    return type(game.quickSaveAllowed) == "function" and game:quickSaveAllowed() == true
  end

  function H.free(game)
    if type(game) ~= "table" then return false end
    if gen == 4 then return free4(game) end
    if gen == 5 then return free5(game) end
    if game.phase ~= nil and game.phase ~= "play" and game.phase ~= "field" then return false end
    if gen == 1 then return free1(game) end
    if gen == 2 then return free2(game) end
    return free3()
  end

  -- ------------------------------------------------------------- input

  local function pressedOf(input)
    return function(b)
      local ok, v = pcall(input.wasPressed, input, b)
      return ok and v == true
    end
  end

  -- ------------------------------------------------------------- the screen

  local LAYER_ID = "modern_spawns_setup"

  -- Gen 1/2 and the DS games: our state (OmniUI writes a screenId on states it dresses: ours never takes one)
  local NO_ID = { __newindex = function(t, k, v) if k ~= "screenId" then rawset(t, k, v) end end }
  local state = setmetatable({ modernSpawnsSetup = true, isOpaque = false }, NO_ID)
  function state.update(self, dt)
    local s = Setup.session
    if not s then return end
    if s.closing then
      if Setup.now() - s.closing >= 0.22 then Setup.close() end
      return
    end
    local g = mod.game
    local input = g and g.input
    if input then Setup.input(pressedOf(input)) end
  end
  function state.draw() end

  -- Gen 3: a UI stack layer (the HUD calls update(dt) and handleInput(input) while it's on top)
  local layer = { isMenu = true }
  function layer.update()
    local s = Setup.session
    if s and s.closing and Setup.now() - s.closing >= 0.22 then Setup.close() end
  end
  function layer.handleInput(input)
    if input then Setup.input(pressedOf(input)) end
  end
  function layer.draw() end

  function H.push()
    if gen == 3 then
      local Stack = engine("src.ui.game3.stack")
      assert(Stack, "no UI stack")
      Stack.push(LAYER_ID, layer, { hideBelow = false, isMenu = true })
      return
    end
    local g = mod.game
    local stk = g and g.stack
    assert(stk and stk.push, "no screen stack")
    stk:push(state)
  end

  function H.pop()
    if gen == 3 then
      local Stack = engine("src.ui.game3.stack")
      if Stack and Stack.has(LAYER_ID) then Stack.pop(LAYER_ID) end
      return
    end
    local g = mod.game
    local stk = g and g.stack
    local list = stk and stk.states
    if type(list) ~= "table" then return end
    for i = #list, 1, -1 do
      if list[i] == state then
        if i == #list then pcall(stk.pop, stk) else table.remove(list, i) end
        return
      end
    end
  end

  -- the setup's screen is on top (it has the buttons)
  function H.isTop()
    if gen == 3 then
      local Stack = engine("src.ui.game3.stack")
      local top = Stack and Stack.top()
      return type(top) == "table" and top.id == LAYER_ID
    end
    local g = mod.game
    local list = g and g.stack and g.stack.states
    return type(list) == "table" and list[#list] == state
  end

  -- ------------------------------------------------------------- sounds

  -- the game's own menu sounds: a move, a confirm, a cancel
  local SOUNDS = {
    [1] = { move = "Press_AB", next = "Press_AB", back = "Press_AB", done = "Save" },
    [2] = { move = "Sfx_ReadText2", next = "Sfx_ReadText2", back = "Sfx_ReadText2", done = "Sfx_Save" },
  }
  function H.sound(name)
    if gen == 4 then
      local Sound, g = engine("src.core.game4.field.Sound"), mod.game
      if Sound and g and g.effect then pcall(g.effect, g, name == "back" and Sound.cancel or Sound.select) end
      return
    end
    if gen == 5 then
      -- (the OPTIONS screen's own: src/core/game5/Recomp.lua)
      local g = mod.game
      local id = name == "back" and 1361 or name == "move" and 1352 or 1356
      if g and g.audio then pcall(g.audio.effect, g.audio, id) end
      return
    end
    if gen == 3 then
      local Audio, SE = engine("src.core.game3.audio"), engine("src.core.game3.se_ids")
      if not (Audio and Audio.playSe and SE) then return end
      local id = name == "done" and SE.SE_SAVE or SE.SE_SELECT
      if id then pcall(Audio.playSe, id) end
      return
    end
    local Sound = engine("src.core.Sound")
    local g = mod.game
    local which = SOUNDS[gen] and SOUNDS[gen][name]
    if Sound and Sound.play and g and g.data and which then pcall(Sound.play, g.data, which) end
  end

  -- ------------------------------------------------------------- the look

  H.UI = gen >= 4 and { w = 256, h = 192, style = "ds" } or gen == 3 and { w = 240, h = 160, style = "gba" } or { w = 160, h = 144, style = "gb" }

  return H
end
