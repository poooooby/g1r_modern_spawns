-- FIRST-RUN SETUP: on a new save, the first time the player is free in the overworld, a guided
-- setup of WoobleSpawns' key options opens over the field: a welcome, one page per option (its
-- choices from options.lua, one line on what the shown choice does), and a summary. Left/right
-- change, A next, B back; taps on the arrows and the button chips work too. DONE writes what
-- changed through the Mod Manager's own setOption, so it is saved and every module reacts
-- exactly as it would to the Manager. An existing save never sees it.
--
--   Setup = make({ mod, Config, T, schema, load })
--   Setup.pending() / Setup.arm()       the save's "show the setup" mark (save.created arms it)
--   Setup.open() -> session | nil       (tests and the probe; the hook opens it by itself)
--   Setup.session                        the open one: :change(dir) :next() :back() :jump(i)
--                                        :page() :pages() :value(key) :finish()
--
-- Module map: init.lua (the pages, the session, applying, the trigger), view.lua (the look),
-- host.lua (the game's screen stack and input, per generation).

return function(deps)
  local mod, Config, T, load = deps.mod, deps.Config, deps.T, deps.load
  local log = mod.log

  local Setup = { T = T }
  local PENDING = "setup_pending"
  Setup.generation = tonumber(mod.generation) or 1

  local function engine(name)
    local ok, module = pcall(require, name)
    return ok and type(module) == "table" and module or nil
  end
  Setup.engine = engine

  local GV = engine("src.core.GameVersion")
  function Setup.version()
    local ok, v = pcall(function() return GV and GV.get() end)
    return ok and v or nil
  end

  -- ------------------------------------------------------------- the pages

  -- the options the setup walks through, in order
  Setup.KEYS = { "max_generation", "spawn_mode", "time_of_day", "starter_choice", "starter_rival",
                 "trainer_teams", "trainer_levels", "boss_power" }

  local rows = {}
  for _, row in ipairs(deps.schema or {}) do
    if type(row) == "table" and type(row.key) == "string" then rows[row.key] = row end
  end
  Setup.rows = rows

  local function raw(key)
    local ok, v = pcall(function() return mod.options:get(key) end)
    if not ok or v == nil then v = rows[key] and rows[key].default end
    if v == true then v = "on" elseif v == false then v = "off" end
    return v ~= nil and tostring(v) or nil
  end

  -- a page's choices: { { label, value }, ... } (GENERATIONS' CUSTOM only while it is already
  -- CUSTOM: its picks live in the Mod Manager)
  local function choicesOf(key, current)
    local row = rows[key]
    local out = {}
    for _, c in ipairs(row and row.choices or {}) do
      if not (key == "max_generation" and c[2] == "custom" and current ~= "custom") then
        out[#out + 1] = { label = c[1], value = tostring(c[2]) }
      end
    end
    return out
  end

  -- the option pages this game shows (Yellow keeps its Pikachu and the rival's Eevee)
  local function keysHere()
    local yellow = Setup.version() == "yellow"
    local out = {}
    for _, key in ipairs(Setup.KEYS) do
      if rows[key] and not (yellow and (key == "starter_choice" or key == "starter_rival")) then
        out[#out + 1] = key
      end
    end
    return out
  end

  -- ------------------------------------------------------------- the session

  local Session = {}
  Session.__index = Session

  local function now()
    local ok, t = pcall(function() return love.timer.getTime() end)
    return ok and t or os.clock()
  end
  local clock = now
  function Setup.setClock(fn) clock = fn or now end
  function Setup.now() return clock() end

  local function newSession()
    local s = setmetatable({ values = {}, initial = {}, choices = {}, keys = keysHere(),
      at = 1, openedAt = clock(), changedAt = -10, pageAt = -10, dir = 1, pageDir = 1,
      press = { left = -10, right = -10 }, cursor = nil, closing = nil, done = false }, Session)
    for _, key in ipairs(s.keys) do
      local v = raw(key)
      s.choices[key] = choicesOf(key, v)
      local found = false
      for _, c in ipairs(s.choices[key]) do
        if c.value == v then found = true end
      end
      if not found and s.choices[key][1] then v = s.choices[key][1].value end
      s.values[key], s.initial[key] = v, v
    end
    return s
  end

  -- the pages in force: "welcome", the option keys (BOSS POWER-UPS only with MODERN TRAINERS),
  -- "summary"
  function Session:pages()
    local list = { "welcome" }
    for _, key in ipairs(self.keys) do
      if not (key == "boss_power" and self.values.trainer_teams == "off") then list[#list + 1] = key end
    end
    list[#list + 1] = "summary"
    return list
  end

  function Session:page() return self:pages()[self.at] end
  function Session:count() return #self:pages() end
  function Session:value(key) return self.values[key] end

  -- the index of the shown choice on an option page
  function Session:choiceIndex(key)
    for i, c in ipairs(self.choices[key] or {}) do
      if c.value == self.values[key] then return i end
    end
    return 1
  end

  -- a choice's words: the Mod Manager's label (so it reads the same there), a region in the
  -- player's LANGUAGE
  function Session:labelOf(key, value)
    value = value or self.values[key]
    if key == "starter_rival" and tonumber(value) and T then
      local k = "starter.region." .. value
      local w = T(k)
      if w ~= k then return w end
    end
    for _, c in ipairs(self.choices[key] or {}) do
      if c.value == value then return c.label end
    end
    return tostring(value)
  end

  -- left (-1) / right (+1) on an option page: the next choice, wrapping
  function Session:change(dir)
    local key = self:page()
    local list = self.choices[key]
    if not list or #list < 2 then return false end
    local i = self:choiceIndex(key)
    self.prevValue = self.values[key]
    self.values[key] = list[(i - 1 + dir) % #list + 1].value
    self.dir, self.changedAt = dir, clock()
    self.press[dir < 0 and "left" or "right"] = clock()
    return true
  end

  -- a choice picked by itself (its key tapped)
  function Session:choose(value)
    local key = self:page()
    if value == self.values[key] then return false end
    for i, c in ipairs(self.choices[key] or {}) do
      if c.value == value then
        self.dir = i < self:choiceIndex(key) and -1 or 1
        self.prevValue, self.values[key], self.changedAt = self.values[key], value, clock()
        return true
      end
    end
    return false
  end

  -- up / down on an option page whose keys stand in rows (`cols` across, view.lua's): the row over / under
  function Session:moveRow(dir)
    local key = self:page()
    local list, cols = self.choices[key], self.cols or 0
    if not list or cols < 2 or cols >= #list then return false end
    local at, n = self:choiceIndex(key), #list
    local i = at + dir * cols
    -- (a last row that is shorter: its last key)
    if i > n and math.ceil(at / cols) < math.ceil(n / cols) then i = n end
    local to = list[i]
    return to ~= nil and self:choose(to.value)
  end

  local function turn(self, to, dir)
    self.cols = nil
    self.prevPage = self:page()
    self.press[dir < 0 and "back" or "next"] = clock()
    self.at = to
    self.pageDir, self.pageAt = dir, clock()
    self.changedAt = -10
  end

  -- A: the next page (from a page the summary jumped to, back to the summary)
  function Session:next()
    local pages = self:pages()
    if pages[self.at] == "summary" then
      local c = self.cursor or (#pages - 1)
      if c >= #pages - 1 then return self:finish() end
      self.back2summary = true
      turn(self, c + 1, 1)
      return true
    end
    if self.back2summary then
      self.back2summary = nil
      self.cursor = self.at - 1
      turn(self, #pages, 1)
      return true
    end
    turn(self, math.min(#pages, self.at + 1), 1)
    if self:page() == "summary" then self.cursor = #pages - 1 end
    return true
  end

  -- B: the page before (the welcome page has none)
  function Session:back()
    if self.at <= 1 then return false end
    if self.back2summary then
      self.back2summary = nil
      self.cursor = self.at - 1
      turn(self, #self:pages(), -1)
      return true
    end
    turn(self, self.at - 1, -1)
    return true
  end

  -- up / down on the summary: the row (1..#options) or DONE (#options + 1)
  function Session:moveCursor(dir)
    if self:page() ~= "summary" then return false end
    local n = #self:pages() - 1 -- the option rows and DONE
    self.cursor = ((self.cursor or n) - 1 + dir) % n + 1
    self.cursorAt = clock()
    return true
  end

  -- 0..1 through the last page turn / value change
  local TURN, SWIPE = 0.24, 0.18
  function Session:turnT()
    local t = (clock() - self.pageAt) / TURN
    return t >= 1 and 1 or (t <= 0 and 0 or t)
  end
  function Session:swipeT()
    local t = (clock() - self.changedAt) / SWIPE
    return t >= 1 and 1 or (t <= 0 and 0 or t)
  end

  -- the changed options ({ { key, value } }, in page order)
  function Session:changes()
    local out = {}
    for _, key in ipairs(self.keys) do
      if self.values[key] ~= self.initial[key] then out[#out + 1] = { key = key, value = self.values[key] } end
    end
    return out
  end

  -- DONE: write what changed, clear the save's mark, close
  function Session:finish()
    if self.done then return true end
    self.done = true
    self.press.next = clock()
    for _, ch in ipairs(self:changes()) do Setup.write(ch.key, ch.value) end
    pcall(function() mod.save:set(PENDING, nil) end)
    self.closing = clock()
    if Setup.Host and Setup.Host.sound then pcall(Setup.Host.sound, "done") end
    return true
  end

  -- ------------------------------------------------------------- writing

  -- An option written exactly as the Mod Manager writes it (ManagerState:setOption: both option
  -- buckets, persisted, mod.options_changed raised), so every module reacts as it would there.
  -- Gen 3's Manager hands setOption the game's own options table as `save.options`; on HeartGold
  -- (no Manager there) `save` is the method that saves, and the options are the game's own too.
  local ManagerState = engine("src.mods.ManagerState")
  function Setup.write(key, value)
    local game = mod.game
    local ok, err = false, "no Mod Manager"
    if ManagerState and ManagerState.setOption and type(game) == "table" then
      local proxy = game
      if Setup.generation >= 3 then
        proxy = setmetatable({ save = type(game.options) == "table" and { options = game.options } or game.save },
          { __index = game })
      end
      local self_ = setmetatable({ game = proxy, notify = function() end }, { __index = ManagerState })
      ok, err = pcall(ManagerState.setOption, self_, mod.id, key, value)
    end
    if not ok then
      log:warn("setup: %s through the Mod Manager failed (%s); writing it directly", key, tostring(err))
      pcall(Config.write, mod, game, key, value)
    end
  end

  -- ------------------------------------------------------------- the mark

  function Setup.pending()
    local ok, v = pcall(function() return mod.save:get(PENDING) end)
    return ok and v == true
  end
  function Setup.arm()
    pcall(function() mod.save:set(PENDING, true) end)
  end

  -- ------------------------------------------------------------- open / close

  function Setup.open()
    if Setup.session then return Setup.session end
    local s = newSession()
    Setup.session = s
    if Setup.Host and Setup.Host.push then
      local ok, err = pcall(Setup.Host.push, s)
      if not ok then
        log:warn("setup: could not open (%s)", tostring(err))
        Setup.session = nil
        return nil
      end
    end
    if Setup.View and Setup.View.attach then pcall(Setup.View.attach) end
    return s
  end

  -- the close animation has run: off the screen stack
  function Setup.close()
    local s = Setup.session
    Setup.session = nil
    if Setup.Host and Setup.Host.pop then pcall(Setup.Host.pop, s) end
    if Setup.View and Setup.View.detach then pcall(Setup.View.detach) end
    Setup.syncTrigger()
  end

  local BUTTONS = { "a", "b", "start", "up", "down", "left", "right" }
  -- one tick of the open session's input: `pressed(button)` -> true for a fresh press
  function Setup.input(pressed)
    local s = Setup.session
    if not s or s.closing then return end
    -- (the press the player was making as it opened doesn't count)
    if clock() - s.openedAt < 0.35 then return end
    local Host = Setup.Host
    local function snd(name) if Host and Host.sound then pcall(Host.sound, name) end end
    local page = s:page()
    for _, b in ipairs(BUTTONS) do if pressed(b) then Setup.buttonsUsed = true end end
    if pressed("a") or pressed("start") then
      if s:next() then snd(s.closing and "done" or "next") end
    elseif pressed("b") then
      if s:back() then snd("back") end
    elseif pressed("left") or pressed("right") then
      if page ~= "welcome" and page ~= "summary" and s:change(pressed("left") and -1 or 1) then snd("move") end
    elseif pressed("up") or pressed("down") then
      local dir = pressed("up") and -1 or 1
      if s:moveCursor(dir) or s:moveRow(dir) then snd("move") end
    end
  end

  -- ------------------------------------------------------------- the trigger

  -- While the save's mark is set, the HUD hook watches for the player being free in the field
  -- (FREE_FOR seconds in a row, so it doesn't open on the frame a fade ends); otherwise no hook.
  local FREE_FOR = 0.6
  local freeSince
  local unwrapWatch

  local function watch(nextFn, game, vp)
    local r = nextFn(game, vp)
    if Setup.session or not Setup.Host then return r end
    local ok, free = pcall(Setup.Host.free, game)
    if ok and free then
      freeSince = freeSince or clock()
      if clock() - freeSince >= FREE_FOR and Setup.pending() then
        freeSince = nil
        Setup.open()
      end
    else
      freeSince = nil
    end
    return r
  end

  function Setup.syncTrigger()
    local want = Setup.pending() and Setup.session == nil and Setup.Host ~= nil
    if want and not unwrapWatch then
      freeSince = nil
      unwrapWatch = mod.hooks:wrap("render.hud", watch, 105)
    elseif not want and unwrapWatch then
      pcall(unwrapWatch)
      unwrapWatch = nil
    end
  end

  mod.events:on("save.created", function()
    if Setup.session then Setup.close() end
    Setup.arm()
    Setup.syncTrigger()
  end)
  for _, name in ipairs({ "save.loaded", "checkpoint.restored" }) do
    mod.events:on(name, function()
      if Setup.session then Setup.close() end
      Setup.syncTrigger()
    end)
  end

  -- ------------------------------------------------------------- the parts

  local function part(name)
    local make = load and load("src/setup/" .. name .. ".lua")
    if not make then return nil end
    local ok, result = pcall(make, Setup, deps)
    if not ok then
      log:warn("setup: %s is off (%s)", name, tostring(result))
      return nil
    end
    return result
  end
  Setup.View = part("view")
  Setup.Host = part("host")
  Setup.syncTrigger()

  return Setup
end
