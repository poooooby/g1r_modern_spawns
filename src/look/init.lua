-- The look every WoobleSpawns pop-up shares: one kit (src/look/kit.lua), the theme it draws in and
-- the elements' colours and scenes.
--   theme   Red to Crystal: Retro; the Gen 3 games: the modern look. Light or dark as the player has
--           WoobOS (LIGHT without it; OLED stays OLED on Gen 3)

return function(deps)
  local mod = deps.mod
  local L = {}

  -- the box's edge, its live scene and the scene's two colours
  L.ELEMENT = {
    grass = { edge = { 34, 168, 70 }, scene = "grass", c1 = { 96, 196, 72 }, c2 = { 30, 128, 64 } },
    fire = { edge = { 236, 62, 48 }, scene = "flame", c1 = { 255, 176, 40 }, c2 = { 232, 74, 32 } },
    water = { edge = { 20, 142, 226 }, scene = "water", c1 = { 90, 190, 250 }, c2 = { 26, 104, 206 } },
  }
  L.GREY = { 88, 100, 128 }

  -- the player's theme in WoobOS: what it draws with, else its option; nil without WoobOS
  function L.woobOS()
    local okF, wos = pcall(function() return mod:find("woob_os") end)
    if not (okF and wos) then return nil end
    local okK, name = pcall(function() return wos.exports._test.kit.themeName() end)
    if okK and type(name) == "string" then return name end
    local game = mod.game
    local opts = type(game) == "table" and (game.options or type(game.save) == "table" and game.save.options)
    local own = type(opts) == "table" and type(opts.modOptions) == "table" and opts.modOptions.woob_os
    return type(own) == "table" and own.theme or nil
  end

  function L.theme()
    local name = L.woobOS()
    local dark = name == "dark" or name == "oled" or name == "retroDark"
    if (tonumber(mod.generation) or 1) < 3 then return dark and "retroDark" or "retro" end
    if name == "oled" then return name end
    return dark and "dark" or "light"
  end

  local K, tried
  function L.kit()
    if tried then return K end
    tried = true
    local make = love and love.graphics and deps.load("src/look/kit.lua")
    if not make then return nil end
    K = make({ read = function(rel) return mod:read(rel) end, load = deps.load,
      log = function(fmt, ...) mod.log:warn(fmt, ...) end, theme = function() return L.theme() end })
    return K
  end

  return L
end
