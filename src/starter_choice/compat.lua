-- STARTER CHOICE alongside the display and UI mods:
--   WoobleView (gen3-hd-sprites)  Fill Screen moves and scales the game's UI picture (Birch's
--                                 Bag fills the window): uiMap() says where it went this frame.
--   WoobleSpritePack (g9-battle-sprites-gen3)  restBox(image): where the Pokemon stands in one
--                                 of its pictures, at rest.
--   OmniUI (omni_ui, third-party) dresses the game's own screens: only its public API is used.
--   WoobleOS (woob_os)            its scenes own the screen while they are up.

return function(S, deps)
  local mod = deps.mod
  local C = {}

  local function find(id)
    local ok, m = pcall(function() return mod:find(id) end)
    return ok and m or nil
  end

  local function exportsOf(id)
    local m = find(id)
    local ex = m and m.exports
    return type(ex) == "table" and ex or nil
  end

  -- ---------------------------------------------------------- WoobleView

  -- game pixel (x, y) of a uiW x uiH screen -> window x + x * k, y + y * k (a reused table)
  local m = { x = 0, y = 0, k = 1 }
  function C.mapper(game, vp, uiW, uiH)
    local ex = exportsOf("gen3-hd-sprites")
    if ex and type(ex.uiMap) == "function" then
      local ok, map = pcall(ex.uiMap)
      if ok and type(map) == "table" and tonumber(map.x) and tonumber(map.sx) then
        m.x, m.y, m.k = map.x, map.y, map.sx
        return m
      end
    end
    if type(vp) ~= "table" then return nil end
    local gw, gh = tonumber(vp.gameWidth), tonumber(vp.gameHeight)
    if not (gw and gh and gw > 0 and gh > 0) then return nil end
    local k = math.min(gw / uiW, gh / uiH)
    m.k = k
    m.x = (tonumber(vp.gameX) or 0) + (gw - uiW * k) / 2
    m.y = (tonumber(vp.gameY) or 0) + (gh - uiH * k) / 2
    return m
  end

  -- ---------------------------------------------------------- WoobleSpritePack

  -- the resting Pokemon's box in a picture the pack made (left, top, right, bottom in the image's
  -- own units), or nil: another picture, no pack, or one without the export
  function C.restBox(img)
    local ex = exportsOf("g9-battle-sprites-gen3")
    if not (ex and type(ex.restBox) == "function") then return nil end
    local ok, l, t, r, b = pcall(ex.restBox, img)
    if ok and tonumber(l) and tonumber(t) and tonumber(r) and tonumber(b) and b > t then return l, t, r, b end
    return nil
  end

  -- ---------------------------------------------------------- OmniUI

  -- OmniUI's modern overlay is drawing over the game's screens (it is on, and its overlay
  -- option isn't off)
  function C.omniActive()
    local om = find("omni_ui")
    if not om then return false end
    if om.state and om.state ~= "loaded" and om.state ~= "active" and om.state ~= "running" then
      return false
    end
    local opts = mod.game and mod.game.mods and mod.game.mods.modOptions
    local own = opts and opts.omni_ui
    if type(own) == "table" and own.overlay == false then return false end
    return true
  end

  -- OmniUI's public API (api/PublicApi.lua), or nil
  function C.omniApi()
    local ex = exportsOf("omni_ui")
    if not ex then return nil end
    if type(ex.registerScreen) == "function" then return ex end
    if type(ex.api) == "table" and type(ex.api.registerScreen) == "function" then return ex.api end
    return nil
  end

  -- ---------------------------------------------------------- WoobleOS

  -- one of WoobleOS's own layers is on top (its scenes and windows own the screen then)
  function C.woobBusy(game)
    if S.generation == 3 then
      local Stack = S.engine("src.ui.game3.stack")
      local ok, top = pcall(function() return Stack and Stack.top and Stack.top() end)
      local name = ok and (type(top) == "table" and (top.name or top.id) or top) or nil
      return name == "woob_os" or name == "woob_scene" or name == "woob_call"
    end
    local stack = game and game.stack
    local top = stack and stack.states and stack.states[#stack.states]
    return type(top) == "table" and rawget(top, "woobOs") ~= nil
  end

  return C
end
