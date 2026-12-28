-- Every cart species renamed, as a translation mod does (the letters turned round).
local mod = ...
local ids = {}
for id in mod.content.pokemon:each() do ids[#ids + 1] = id end
for _, id in ipairs(ids) do
  local rec = mod.content.pokemon:get(id)
  if rec and rec.index and rec.index <= 411 and id:match("^[%u_]+$") then
    mod.content.pokemon:patch(id, { name = "Z" .. id:gsub("_", ""):reverse():sub(1, 9) })
  end
end
