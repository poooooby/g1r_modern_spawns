-- The DS games have no Mod Manager in the game, so the WOOBLESPAWNS row on their OPTIONS
-- screen opens a page of its own there, drawn by the game like its Speed or Video page
-- (src/core/ds/Recomp.lua: a stack of pages, each an OptionsMenu over a row list). The rows are the
-- Mod Manager's own (ManagerState:buildOptionRows / setOption over options.lua, the one schema), so
-- an option reads, writes, saves and is announced (mod.options_changed) exactly as on Red to Emerald.
-- Every engine module is used at open time and guarded: on any failure the launcher still has the
-- settings.
--
--   local P = make({ mod, Config, schema }) ; P.install() ; P.open(game) -> page | nil (tests)

return function(deps)
  local mod, Config = deps.mod, deps.Config
  local P = {}

  local function engine(name)
    local ok, module = pcall(require, name)
    return ok and type(module) == "table" and module or nil
  end

  -- the options these games have so far
  local schema = {}
  for _, row in ipairs(deps.schema or {}) do
    if Config.optionHere(row.key, tonumber(mod.generation)) then schema[#schema + 1] = row end
  end
  P.schema = schema
  -- names too long for the game's label column
  local SHORT = { time_of_day = "TIME OF DAY" }

  -- SEED through the game's own naming screen; an empty name keeps the seed
  local function typeSeed(game, row, done)
    if tonumber(mod.generation) == 5 then return P.typeOnBlack(game, row, done) end
    local screen
    game:naming("rival", nil, function(name)
      if screen and table.concat(screen.name or {}):find("%S") then done(name) end
    end)
    screen = game.namingScreen
    if screen then
      -- (a plain icon, this row's name for the question, the row's length)
      screen.kind, screen.prompt, screen.max = "box", row.label, row.maxLen or 10
    end
  end

  -- two or three short choices stand side by side, as the game's own do (the room each has, pixels)
  local ROOM = { [2] = 42, [3] = 32 }
  local function sideBySide(game, row)
    local list = row.type == "toggle" and { { "ON", true }, { "OFF", false } }
      or row.type == "choice" and row.key ~= "reroll_seed" and row.choices or nil
    if not list or #list < 2 or #list > 3 then return nil end
    local labels = {}
    for i, c in ipairs(list) do
      local ok, w = pcall(function() return game.font:width(c[1]) end)
      if not ok or w > ROOM[#list] then return nil end
      labels[i] = c[1]
    end
    return labels, list
  end

  -- Black's own name screen, over the OPTIONS it was opened from: the page is put aside, and what
  -- the screen answers comes here instead of to the menu waiting underneath
  function P.typeOnBlack(game, row, done)
    local naming, page, mode = game.naming, game.menu.recomp, game.mode
    naming:begin(game.player, nil, { value = "", prompt = 2 })
    naming.limit, naming.prompt = math.min(row.maxLen or 10, 10), row.label
    game.menu.recomp, game.mode = nil, "name"
    game.acceptName = function(_, finished, name)
      if not finished then return end
      game.acceptName = nil -- (the class's own again)
      game.menu.recomp, game.mode = page, mode
      if type(name) == "string" and name:find("%S") then done(name) end
    end
  end

  -- `parent`: the OPTIONS page it opens from, whose moving about the new page shares (its class is
  -- the engine's OptionsMenu, which a mod can't load there)
  function P.page(game, parent)
    local ManagerState, host = engine("src.mods.ManagerState"), parent.game
    if not (ManagerState and type(parent.update) == "function") then return nil end
    local byKey = {}
    for _, row in ipairs(schema) do byKey[row.key] = row end

    -- the Manager's rows need the options table, the loader and a way to write the file
    local quiet, dirty = false, false
    local function write()
      if quiet then dirty = true else host:writeOptions() end
    end
    local manager = setmetatable({
      game = { save = { options = host.options or game.options }, mods = game.mods, writeOptions = write },
      cursor = 1,
    }, { __index = ManagerState })

    local page
    function manager.notify(_, text) if page then page.footer = text end end

    local dress
    -- after a change: the rows as they are now (CUSTOM shows its nine), the cursor kept
    local function sync()
      if page.source ~= manager.optionRows then
        page.source = manager.optionRows
        page.rows = dress(manager.optionRows)
        page.view = page.rows
      end
      page.index = math.max(1, math.min(manager.cursor or 1, #page.rows + 1))
    end

    function dress(rows)
      local out = {}
      for i, row in ipairs(rows) do
        local def = byKey[row.id]
        local shown = { id = row.id, label = SHORT[row.id] or row.label, value = row.value }
        if def and def.type == "text" then
          shown.activate = function()
            typeSeed(game, def, function(name) manager:setOption(mod.id, def.key, name) end)
          end
        elseif row.activate then
          shown.activate = function()
            manager.cursor = i
            quiet, dirty = true, false
            local ok, err = pcall(row.activate)
            quiet = false
            if dirty then host:writeOptions() end
            if not ok then error(err, 0) end
            sync()
          end
        else
          -- (the write is the Manager's own: nothing for the page to save again)
          shown.step = function(_, dir)
            manager.cursor = i
            row.step(game, dir)
            sync()
            return false
          end
          local labels, list
          if def then labels, list = sideBySide(game, def) end
          if labels then
            shown.choices = labels
            shown.get = function()
              local now = manager:optionValue(mod.id, def)
              for j, c in ipairs(list) do if c[2] == now then return j end end
              return 1
            end
            shown.set = function(j)
              manager.cursor = i
              if list[j] and list[j][2] ~= manager:optionValue(mod.id, def) then
                manager:setOption(mod.id, def.key, list[j][2])
              end
              sync()
            end
          end
        end
        out[i] = shown
      end
      return out
    end

    manager.optionRows = manager:buildOptionRows({ id = mod.id }, schema)
    local rows = dress(manager.optionRows)
    page = setmetatable({ game = host, rows = rows, view = rows, index = 1, scroll = 0, sub = true,
      source = manager.optionRows, title = "WOOBLESPAWNS" }, { __index = function(_, key)
        local v = parent[key]
        return type(v) == "function" and key ~= "onCancel" and v or nil
      end })
    function page.update(self, dt)
      self.footer = nil
      return parent.update(self, dt)
    end
    return page
  end

  function P.open(game)
    local ok, result = pcall(function()
      local screen = game and game.menu and game.menu.recomp
      local top = screen and screen:top()
      local page = top and P.page(game, top)
      if page then screen:push(page) end
      return page
    end)
    if not ok then mod.log:warn("OPTIONS page: %s", tostring(result)) return nil end
    return result
  end

  function P.install()
    mod.hooks:wrap("ui.options.rows", function(nextFn, game, rows)
      local out = nextFn(game, rows)
      if type(out) ~= "table" then return out end
      out[#out + 1] = {
        id = mod.id .. ":settings",
        label = "WOOBLESPAWNS",
        value = function() return "OPEN" end,
        activate = function(g) P.open(g) end,
      }
      return out
    end)
  end

  return P
end
