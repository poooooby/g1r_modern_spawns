-- The engine's own services on Red to Emerald, whatever mod API the manifest names.
--
-- HeartGold and SoulSilver need `"api": 3`, and an API 3 mod is handed portable services on every
-- game: records and hook payloads converted to one shape for all of them. The adapters for Gen 1
-- to 3 read each engine's own shapes (kind-first tables, aliases, numeric slots), and those shapes
-- are what every seed's tables are drawn from. So there, `mod.content`, `mod.events` and
-- `mod.hooks` are the engine's own registries and buses again, exactly what API 2 gives; anything
-- else is the mod object's. On Gen 4 the mod object is used as it is.
--
-- The buses are src/mods/Runtime.lua's (the live loader's); the registries are the loader's, which
-- `mods.loaded` names and `mod.game.mods` holds. Nothing here is read before they are up: every
-- registry read is made when a table is first asked for.

return function(mod)
  if (tonumber(mod.generation) or 1) > 3 or (tonumber(mod.manifest and mod.manifest.api) or 1) < 3 then
    return mod
  end
  local ok, Runtime = pcall(require, "src.mods.Runtime")
  local events, hooks = ok and Runtime.events, ok and Runtime.hooks
  if not (events and events.on and hooks and hooks.wrap) then return nil end
  local id, loader = mod.id, nil

  local function live()
    if not loader then
      local okG, mods = pcall(function() return mod.game.mods end)
      if okG and type(mods) == "table" and type(mods.content) == "table" then loader = mods end
    end
    return loader
  end
  events:on("mods.loaded", function(ev)
    if type(ev) == "table" and type(ev.loader) == "table" and ev.loader.content then loader = ev.loader end
  end, 1000, id)

  local content = setmetatable({}, { __index = function(t, name)
    local handle = {}
    local function registry()
      local from = live()
      return from and from.content[name]
    end
    function handle.get(_, key)
      local r = registry()
      return r and r:get(key)
    end
    function handle.each()
      local r = registry()
      if not r then return function() end end
      return r:each()
    end
    rawset(t, name, handle)
    return handle
  end })

  local own = {
    content = content,
    events = {
      on = function(_, name, fn, priority) return events:on(name, fn, priority, id) end,
      once = function(_, name, fn, priority) return events:once(name, fn, priority, id) end,
      -- (the mod object's: it holds a mod to its own prefix)
      emit = function(_, name, payload) return mod.events:emit(name, payload) end,
    },
    hooks = { wrap = function(_, name, fn, priority) return hooks:wrap(name, fn, priority, id) end },
  }
  return setmetatable({}, {
    __index = function(_, key)
      local value = own[key]
      if value ~= nil then return value end
      return mod[key]
    end,
    __newindex = function(_, key, value) mod[key] = value end,
  })
end
