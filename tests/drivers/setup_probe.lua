-- Driver: the first-run setup in the running game. Gets to the field (Gen 3: a NEW GAME), marks
-- the save, waits for the setup to open by itself, then walks every page with a change or two,
-- shooting each one (and a frame mid-slide), the summary, an edit from the summary, and DONE.
-- Writes are logged, never made: the options file is never touched.
--   SHOT_DIR=<dir> POKEPORT_GAME=red POKEPORT_VERSION=red \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/setup_probe.lua love .
-- SETUP_THEME, SETUP_SIZE: below. SETUP_LANG=de: the setup's words in that language (in memory).

local function body(game, log, dir)
  local U = require("tests.drivers.util")
  local loader = game.mods
  local ex = loader and loader.exports and loader.exports.modern_spawns
  local Setup = ex and ex._setup
  if not Setup then log("FAIL no setup") return end
  -- the performance monitor's overlay (a dev mod) off: it polls F3 being held
  if loader.mods and loader.mods.performance_monitor then
    local isDown = love.keyboard.isDown
    love.keyboard.isDown = function(k, ...) if k == "f3" then return true end return isDown(k, ...) end
    U.wait(3)
    love.keyboard.isDown = isDown
    U.wait(2)
  end
  Setup.write = function(key, value) log("write", key, tostring(value)) end
  local lang = os.getenv("SETUP_LANG")
  if lang and Setup.T then Setup.T.set(lang) end
  -- SETUP_THEME=dark: that WoobOS theme, whatever the player's ; SETUP_SIZE=720x1280: that window
  local theme = os.getenv("SETUP_THEME")
  if theme then Setup.View.look.theme = function() return theme end end
  local ww, wh = (os.getenv("SETUP_SIZE") or ""):match("^(%d+)x(%d+)$")
  if ww then love.window.setMode(tonumber(ww), tonumber(wh), { resizable = true }) if love.resize then love.resize(tonumber(ww), tonumber(wh)) end end

  -- frames step faster than the clock here: the setup's motion runs on real time
  local function rt(sec)
    local t0 = love.timer.getTime()
    repeat U.wait(1) until love.timer.getTime() - t0 >= sec
  end
  if Setup.generation == 1 then
    -- a fresh save, as NEW GAME makes it (save.created marks it), straight into the bedroom
    U.wait(30)
    game:startNewGame({ intro = false })
  elseif Setup.generation == 2 then
    U.wait(45)
    Setup.arm()
    game.world:setMap("PLAYERS_HOUSE_2F", 3, 3, "down")
  else
    for _ = 1, 900 do
      if game.phase == "boot" and game.boot then break end
      U.wait(1)
    end
    game:_handleBootAction({ action = "new_game", name = "RED" })
  end
  Setup.syncTrigger()
  log("pending", tostring(Setup.pending()))
  for i = 1, 6000 do
    U.wait(1)
    if Setup.session then log("opened after", i, "frames") break end
    -- the intro's text: press on until the player is free
    if i % 40 == 0 then U.tap(game, "b") end
  end
  local s = Setup.session
  if not s then
    U.shot(game, dir .. "/00_never.png")
    log("FAIL the setup never opened")
    return
  end
  rt(0.6)
  U.shot(game, dir .. "/01_welcome.png")
  -- SETUP_CHECK=1: a phone three pixels to a unit (drawn to a canvas of its own), taps, the draw's cost
  if os.getenv("SETUP_CHECK") == "1" then
    local V, G = Setup.View, love.graphics
    log("theme", tostring(V.look.theme()))
    local vp = { width = 400, height = 866, gameX = 0, gameY = 190, gameWidth = 400, gameHeight = 267 }
    local c = G.newCanvas(400, 866, { dpiscale = 3 })
    local function shot(name)
      G.push("all") G.setCanvas(c) G.clear(0.1, 0.2, 0.15, 1) V.draw(game, vp) G.setCanvas() G.pop()
      local f = io.open(dir .. "/" .. name .. ".png", "wb")
      f:write(c:newImageData():encode("png"):getString()) f:close()
    end
    -- (taps by the kit's own units, as the finger would land)
    local function tap(ux, uy) return V.tap(V.kit.X(ux), V.kit.Y(uy)) end
    shot("dpi_welcome")
    log("tap start", tap(95, 113), s:page())
    rt(0.5) shot("dpi_generations")
    log("tap arrow", tap(165, 46), s.values.max_generation)
    log("tap next", tap(130, 113), s:page())
    rt(0.5) shot("dpi_mode")
    log("tap LIMITED", tap(50, 42), s.values.spawn_mode, "again", tostring(s:choose("seeded")))
    log("down", tostring(s:moveRow(1)), s.values.spawn_mode, "down", tostring(s:moveRow(1)), "up", tostring(s:moveRow(-1)), s.values.spawn_mode)
    log("tap back", tap(30, 113), s:page())
    log("tap outside", tostring(tap(-3, -30)))
    rt(1.5)
    shot("dpi_back")
    collectgarbage() collectgarbage("stop")
    local kb, t0 = collectgarbage("count"), love.timer.getTime()
    G.push("all") G.setCanvas(c)
    for _ = 1, 300 do V.draw(game, vp) end
    G.setCanvas() G.pop()
    log(string.format("draw %.2f ms, %.2f KB a frame", (love.timer.getTime() - t0) / 300 * 1000, (collectgarbage("count") - kb) / 300))
    collectgarbage("restart")
    log("closed", "check") log("DONE")
    return
  end
  local n = 1
  local function page(name)
    n = n + 1
    U.shot(game, string.format("%s/%02d_%s.png", dir, n, name))
  end
  U.tap(game, "a")
  rt(0.1)
  page("slide")
  rt(0.4)
  page(s:page())
  -- one change per option page, shot mid-swipe on the first
  local first = true
  while s:page() ~= "summary" do
    U.tap(game, "right")
    if first then
      rt(0.07)
      page("swipe")
      first = false
    end
    rt(0.35)
    page(s:page() .. "_changed")
    U.tap(game, "a")
    rt(0.4)
    if s:page() ~= "summary" then page(s:page()) end
  end
  page("summary")
  U.tap(game, "up")
  rt(0.1)
  U.tap(game, "up")
  rt(0.3)
  page("summary_cursor")
  U.tap(game, "a")
  rt(0.4)
  page("edit_" .. s:page())
  U.tap(game, "a")
  rt(0.4)
  page("summary_back")
  for _ = 1, 2 do U.tap(game, "down") rt(0.1) end
  rt(0.3)
  page("summary_done")
  U.tap(game, "a")
  rt(0.08)
  page("closing")
  rt(0.6)
  page("after")
  log("closed", tostring(Setup.session == nil), "pending", tostring(Setup.pending()))
  log("DONE")
end

-- Gold/Silver/Crystal's Game2 has no visible / focus handlers: a window event would end the run
if os.getenv("POKEPORT_GAME") and os.getenv("POKEPORT_GAME"):match("^[gsc]") then
  function love.visible() end
  function love.focus() end
end

return function(game)
  local dir = os.getenv("SHOT_DIR") or "/tmp/setup"
  os.execute('mkdir -p "' .. dir .. '" 2>/dev/null')
  local logFile = io.open(dir .. "/driver.log", "w")
  local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local line = table.concat(parts, " ")
    print("[driver]", line)
    if logFile then logFile:write(line, "\n"); logFile:flush() end
  end
  local ok, err = xpcall(function() body(game, log, dir) end, debug.traceback)
  if not ok then log("DRIVER ERROR:", tostring(err)) end
  if logFile then logFile:close() end
  love.event.quit()
end
