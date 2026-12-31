-- The game's records, read through mod API 3's `mod.content`, which gives every game's species,
-- trainers and wild tables in one shape. Two things are put back to the engine's own way, because
-- saves, seeds, this mod's exports and the live game's data all go by them:
--   * spelling: API 3 writes the cart's FARFETCH_D and MR__MIME as FARFETCHD and MR_MIME on Gold,
--     Silver and Crystal, and the type PSYCHIC as PSYCHIC_TYPE on Gen 3 (src/mods/UnifiedIds.lua;
--     its own function turns them back). The hooks and registries take either spelling;
--   * the fields a species mod adds to its records (WoobleDex's form, baseSpecies, baseDex), which
--     API 3 keeps under `native`, read beside the others again.
--
-- Every answer is a copy, never the game's data. Species are kept until `forget`.

return function(mod)
  local C = {}
  local generation = tonumber(mod.generation) or 1
  local okIds, Ids = pcall(require, "src.mods.UnifiedIds")
  if not (okIds and type(Ids) == "table" and Ids.native and Ids.record) then Ids = nil end

  -- a species id as the engine spells it
  function C.speciesId(id)
    if generation ~= 2 or not Ids or type(id) ~= "string" then return id end
    return Ids.native(id, "species", generation)
  end

  local function registry(name) return mod.content and mod.content[name] end

  -- WoobleDex's forms on a DS game: the engine's registry keeps none of a mod's own fields there, so
  -- a form reads like a species of its own. Its exports say which they are ({ [id] = row }).
  local forms
  local function formOf(id)
    if generation < 4 then return nil end
    if not forms then
      local ok, list = pcall(function() return mod:find("national_dex_gen3").exports.listForms() end)
      if not (ok and type(list) == "table") then return nil end
      forms = {}
      for _, row in ipairs(list) do forms[row.id] = row end
    end
    return forms[id]
  end

  local function species(rec, id)
    local form = formOf(id)
    if form then
      rec.id, rec.form, rec.baseSpecies = id, form.form, form.baseSpecies
      rec.baseDex = form.baseDex
    end
    for k, v in pairs(type(rec.native) == "table" and rec.native or {}) do
      if rec[k] == nil then rec[k] = v end
    end
    if generation == 3 and Ids and type(rec.types) == "table" then
      for i, t in ipairs(rec.types) do rec.types[i] = Ids.native(t, "type", generation) end
    end
    return rec
  end

  local kept = {}
  function C.get(name, id)
    local r = registry(name)
    if not r then return nil end
    local isSpecies = name == "pokemon"
    if isSpecies and kept[id] then return kept[id] end
    local ok, value = pcall(function() return r:get(id) end)
    if not ok or value == nil then return nil end
    if type(value) == "table" then
      if generation == 2 and Ids and (isSpecies or name == "encounters" or name == "trainers") then
        value = Ids.record(value, generation, true, nil, isSpecies)
      end
      if isSpecies then
        value = species(value, id)
        kept[id] = value
      end
    end
    return value
  end

  -- a registry's ids, sorted
  function C.ids(name)
    local r = registry(name)
    if not r then return {} end
    local out = {}
    local ok = pcall(function()
      for id in r:each() do out[#out + 1] = name == "pokemon" and C.speciesId(id) or id end
    end)
    return ok and out or {}
  end

  function C.forget() kept = {} end

  return C
end
