-- WoobNav: how one species is met on a map, at every time of day: a row per method, the same odds and
-- levels at several times in one row. Read only (exports.encounters). Shared by the Kanto Gear app
-- (init.lua) and the WoobPad app (pad.lua).
--
--   hereOf = makeHere({ mod, encounters = fn(mapId, opts), tod = fn() -> "off" | "prefer" | "strict" })
--   hereOf(id, mapId, now) -> { { method, chance, minLevel, maxLevel, rare?, odds?, times? = { "MORN", ... } } }
--     now  the map's encounters right now (used where nothing changes with the time)

return function(deps)
  local mod, encounters, tod = deps.mod, deps.encounters, deps.tod

  return function(id, mapId, now)
    local out = {}
    -- `which`: "timed" / "untimed" sections only (nil: all)
    local function add(enc, period, which)
      for _, s in ipairs(enc and enc.sections or {}) do
        if which == nil or (which == "timed") == (s.time ~= nil) then
          for _, m in ipairs(s.mons or {}) do
            if m.id == id then
              out[#out + 1] = { method = s.method, time = s.time or period, chance = m.chance,
                                minLevel = m.minLevel, maxLevel = m.maxLevel, of = s.time and 3 or 2 }
            end
          end
        end
      end
      for _, r in ipairs(which ~= "timed" and enc and enc.rare or {}) do
        if r.id == id then out[#out + 1] = { method = r.method, rare = true, odds = r.odds, time = period, of = 2 } end
      end
    end
    local function read(opts)
      local ok, enc = pcall(encounters, mapId, opts)
      return ok and enc or nil
    end
    local gen = tonumber(mod.generation) or 1
    if gen == 2 then
      add(read({ time = "all" }), nil)
    elseif tod() ~= "off" then
      local day, night = read({ period = "day", time = "all" }), read({ period = "night", time = "all" })
      -- (HeartGold / SoulSilver's grass has its three lists; the water and the rods have day and night)
      if gen == 4 then add(day, nil, "timed") end
      local which = gen == 4 and "untimed" or nil
      local before = #out
      add(day, "DAY", which)
      local dayRows = #out - before
      add(night, "NITE", which)
      -- the same at both times: one row, no time on it
      if dayRows * 2 == #out - before then
        local same = true
        for i = before + 1, before + dayRows do
          local a, b = out[i], out[i + dayRows]
          if a.method ~= b.method or math.abs((a.chance or 0) - (b.chance or 0)) > 0.01 then same = false end
        end
        if same then
          for i = #out, before + dayRows + 1, -1 do table.remove(out, i) end
          for i = before + 1, before + dayRows do out[i].time = nil end
        end
      end
    elseif gen == 4 then
      add(read({ time = "all" }), nil)
    else
      add(now, nil)
    end
    -- the same odds and levels at several times of day: one row with each time's icon
    local merged, byKey = {}, {}
    for _, h in ipairs(out) do
      local key = table.concat({ h.method, tostring(h.rare), ("%.3f"):format(h.chance or 0),
                                 tostring(h.minLevel), tostring(h.maxLevel) }, "|")
      local m = byKey[key]
      if m and h.time and m.times then
        m.times[#m.times + 1] = h.time
      else
        h.times = h.time and { h.time } or nil
        byKey[key] = h
        merged[#merged + 1] = h
      end
    end
    for _, h in ipairs(merged) do
      -- every time of day: no time to show
      if h.times and #h.times >= h.of then h.times = nil end
      h.time, h.of = nil, nil
    end
    return merged
  end
end
