-- Driver: HeartGold / SoulSilver's first-run setup and OPTIONS page in the running game. Starts a new
-- adventure, waits for the setup to open by itself, walks its pages, DONE, then opens OPTIONS >
-- WOOBLESPAWNS, steps a few rows and types a seed. Run it on a sandbox: it writes options.
--   SHOT_DIR=<dir> POKEPORT_GAME=heartgold POKEPORT_VERSION=heartgold \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/settings_ds_probe.lua love .
-- DS_DUAL=1: both screens; DS_SIZE=720x1280: that window
return function(game)
  local dir = assert(os.getenv("SHOT_DIR"), "SHOT_DIR")
  local U = dofile("tests/drivers/util.lua")
  local out = assert(io.open(dir .. "/driver.log", "w"))
  local function log(...)
    local t = { ... }
    for i = 1, select("#", ...) do t[i] = tostring(t[i]) end
    out:write(table.concat(t, " "), "\n")
    out:flush()
  end
  local function rt(sec)
    local t0 = love.timer.getTime()
    repeat U.wait(1) until love.timer.getTime() - t0 >= sec
  end
  local n = 0
  local function shot(name)
    n = n + 1
    U.shot(game, ("%s/%02d_%s.png"):format(dir, n, name))
  end
  local ok, err = xpcall(function()
    local w, h = (os.getenv("DS_SIZE") or ""):match("^(%d+)x(%d+)$")
    if w then
      love.window.setMode(tonumber(w), tonumber(h), { resizable = true })
      if love.resize then love.resize(tonumber(w), tonumber(h)) end
    end
    U.wait(20)
    local loader = game.mods
    local api = loader and loader.exports and loader.exports.modern_spawns
    if not api then return log("FAIL WoobleSpawns is not loaded") end
    local own = function(k) return (loader.modOptions.modern_spawns or {})[k] end
    game.options.dualScreen, game.options.screensPicked = os.getenv("DS_DUAL") == "1", true
    game:applyOptions()
    game.title = nil
    game:newGame(0, "Ethan")
    local Setup = api._setup
    log("pending", Setup.pending(), "seed", api.seed())
    for i = 1, 3000 do
      U.wait(1)
      if Setup.session then log("setup opened after", i, "frames") break end
      if i % 40 == 0 then U.tap(game, "b") end
    end
    local s = Setup.session
    if not s then shot("never") log("why", game.events and game.events.thread, game.dialog) return log("FAIL the setup never opened") end
    rt(1.2)
    shot("welcome")
    -- a click on START, then on the shown page's right half (NEXT), as the window gets it
    local K = Setup.View.kit
    local function click(ux, uy) game:mousepressed(K.X(ux), K.Y(uy), 1) game:mousereleased(K.X(ux), K.Y(uy), 1) end
    click(100, 114) rt(0.6)
    log("clicked START", s:page())
    click(20, 114) rt(0.6)
    log("clicked BACK", s:page())
    while s:page() ~= "summary" do
      U.tap(game, "a")
      rt(0.6)
      if s:page() == "spawn_mode" then U.tap(game, "left") rt(0.4) end
      shot("setup_" .. s:page())
    end
    local x, z = game.player.x, game.player.z
    U.tap(game, "a")
    rt(0.8)
    log("closed", Setup.session == nil, "pending", Setup.pending(), "spawn_mode", own("spawn_mode"), "moved", game.player.x ~= x or game.player.z ~= z)
    shot("field")
    -- OPTIONS > WOOBLESPAWNS
    U.tap(game, "start")
    rt(0.5)
    game.menu:choose(game, 7)
    rt(0.6)
    local screen = game.menu.recomp
    local root = screen:top()
    for i, row in ipairs(root.view) do if row.id == "modern_spawns:settings" then root.index = i end end
    rt(0.2)
    shot("options")
    U.tap(game, "a")
    rt(0.3)
    local page = screen:top()
    log("page", page.title, #page.view)
    shot("page")
    local function go(id) for i, row in ipairs(page.view) do if row.id == id then page.index = i return row end end end
    -- a click on MODERN SPAWNS' OFF, and back
    local P = require("src.core.game4.Preferences")
    local function pick(x, y)
      local l, t, scale = P.lower()
      if not game.dualScreen then l, t, scale = P.viewport(false) scale = 512 * scale end
      game:mousepressed(l + x / 256 * scale, t + y / 256 * scale, 1)
    end
    pick(220, 34) rt(0.2)
    log("clicked OFF", own("enabled"))
    pick(140, 34) rt(0.2)
    log("clicked ON", own("enabled"))
    go("spawn_mode") U.tap(game, "right") rt(0.2)
    log("spawn_mode", own("spawn_mode"))
    go("trainer_levels") rt(0.2) shot("page_2")
    go("max_generation") U.tap(game, "right") rt(0.2)
    log("max_generation", own("max_generation"), #page.view)
    shot("custom")
    U.tap(game, "left") rt(0.2)
    go("seed") rt(0.2) shot("page_3")
    U.tap(game, "a") rt(0.4)
    local naming = game.namingScreen
    log("naming", naming ~= nil)
    for _, k in ipairs({ "a", "right", "a", "down", "a" }) do U.tap(game, k) rt(0.1) end
    shot("seed")
    local typed = table.concat(naming.name)
    U.tap(game, "start") U.tap(game, "a") rt(0.4)
    log("typed", typed, "seed", api.seed(), "row", go("seed").value())
    shot("page_seed")
    U.tap(game, "b") rt(0.3)
    log("back on OPTIONS", screen:top() == root)
    U.tap(game, "b") rt(0.6) U.tap(game, "b") rt(0.6)
    log("menu closed", game.menu == nil)
    log("DONE")
  end, debug.traceback)
  if not ok then log("DRIVER ERROR", err) end
  out:close()
  love.event.quit()
end
