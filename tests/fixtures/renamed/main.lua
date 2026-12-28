-- The cart's species, moves, items and trainers renamed, as a translation mod does (the letters
-- turned round).
local mod = ...
local function all(reg, fn)
  local ids = {}
  for id in reg:each() do ids[#ids + 1] = id end
  for _, id in ipairs(ids) do
    local rec = reg:get(id)
    local change = type(rec) == "table" and fn(id, rec)
    if change then reg:patch(id, change) end
  end
end
local function turned(s) return "Z" .. s:gsub("[^%w]", ""):reverse() end
local function cart(rec, last) return rec.name and tonumber(rec.index) and rec.index <= last end
all(mod.content.pokemon, function(id, rec)
  return cart(rec, 411) and id:match("^[%u_]+$") and { name = turned(id):sub(1, 10) }
end)
all(mod.content.moves, function(_, rec) return cart(rec, 354) and { name = turned(rec.name):sub(1, 12) } end)
all(mod.content.items, function(_, rec) return cart(rec, 376) and { name = turned(rec.name):sub(1, 12) } end)
all(mod.content.trainers, function(_, rec)
  return rec.name and rec.name ~= "" and { name = turned(rec.name),
                                           className = rec.className and turned(rec.className) or nil }
end)
