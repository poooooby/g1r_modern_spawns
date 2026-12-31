-- Driver: BOSS POWER-UPS in a real battle on HeartGold / SoulSilver / Black / White, with WoobleDex.
-- Finds a boss whose plan is KIND (mega | z | tera), fights it with a level 100 Pokemon that knocks
-- out all but the ace, then Splashes until the ace has used it. Saves nothing; run it on a sandbox.
-- PAIR=733,734,736 (Gen 4: first, second, the player's partner): that battle of two trainers instead,
-- in a save (seed) where the first one's plan is KIND.
--   KIND=mega SHOT_DIR=<dir> POKEPORT_GAME=black POKEPORT_VERSION=black \
--   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/power_ds_probe.lua love .
return function(game)
  local dir, kind = assert(os.getenv("SHOT_DIR"), "SHOT_DIR"), os.getenv("KIND") or "mega"
  local out = assert(io.open(dir .. "/driver.log", "w"))
  local function log(...)
    local t = { ... }
    for i = 1, select("#", ...) do t[i] = tostring(t[i]) end
    out:write(table.concat(t, " "), "\n") out:flush()
  end
  local function check(ok, ...) log(ok and "ok" or "FAIL", ...) return ok end
  local function wait(n) for _ = 1, n do coroutine.yield() end end
  local function shot(name)
    love.graphics.captureScreenshot(function(d)
      local f = io.open(dir .. "/" .. name .. ".png", "wb")
      if f then f:write(d:encode("png"):getString()) f:close() end
    end)
    wait(2)
  end
  local SWIFT, SPLASH = 129, 150
  local ok, err = xpcall(function()
    wait(40)
    local gen = (os.getenv("POKEPORT_VERSION") == "black" or os.getenv("POKEPORT_VERSION") == "white") and 5 or 4
    local loader = game.mods
    local api, dex = loader.exports.modern_spawns, loader.exports.national_dex_gen3
    if not (api and dex) then return log("FAIL both mods are needed") end
    local opts = loader.modOptions.modern_spawns or {}
    loader.modOptions.modern_spawns = opts
    opts.enabled, opts.max_generation, opts.trainer_teams, opts.trainer_levels, opts.boss_power = "on", "9", "items", "off", "on"
    local Records = require("src.mods.DSRecords")
    local C = require("src.mods.DSContent")
    local ids = C.ids("trainers")(game.data[C.NAMES.trainers])
    local p, G, load, start
    if gen == 5 then
      game.writeOptions = function() return true end
      local Identity = require("src.core.game5.Identity")
      p = require("src.core.game5.Profile").new(game.version)
      p.name, p.stage, p.starter, p.postgame, p.nationalDex = "Hilbert", 65, 495, true, true
      p.map, p.x, p.y, p.dir = "zone:41", 10, 5, "up"
      p.badges = { true, true, true, true, true, true, true, true }
      local m = Identity.wild(game.battle, p, 143, 100, nil, { lead = {} })
      m.moves = { { id = SWIFT, pp = 60 }, { id = SPLASH, pp = 60 } }
      require("src.core.game5.Party").register(p, m)
      p.party = { m }
      game.player, game.continue = p, nil
      game:scene("field") wait(40)
      G = require("src.core.game5.Battle").__ndxPower.on.G
      load = function(id)
        local t = game.battle.data:trainer(id)
        t.party = require("src.mods.DSHooks").trainerParty(game, t.class, t.id, t.party)
        return t
      end
      start = function(id)
        game.script = coroutine.create(function() game:fight("trainer", { trainerId = id }) end)
        assert(coroutine.resume(game.script))
      end
    else
      for _ = 1, 600 do if game.title then break end wait(1) end
      game.title = nil
      game:newGame(0, "GOLD") wait(60)
      p = game.player
      local Roster = require("src.core.game4.battle.Roster")
      p.dex, p.bag, p.nationalDex, p.badges = true, true, true, 8
      p.party = { { species = 143, level = 100, moves = { SWIFT, SPLASH }, pp = { [tostring(SWIFT)] = 20, [tostring(SPLASH)] = 40 } } }
      Roster.prepare(game.cart, p)
      G = require("src.core.game4.battle.Battle").__ndxPower.on.G
      load = function(id) return require("src.core.game4.battle.Trainer").load(game.cart, p, id) end
      start = function(id, second)
        game.battle = require("src.core.game4.battle.Encounter").trainer(game.cart, p, id, function() end, second)
        game.mode = "battle"
      end
    end
    require("src.mods.Runtime").emit("save.loaded", { game = game })
    check(not dex.gimmicks.foeAllowed(kind), "not allowed before the key item")
    for _ = 1, 3 do local got = G.hand() log("handed", got and got.id) end
    check(dex.gimmicks.foeAllowed(kind), "allowed with it")
    api.invalidate()

    -- the boss with this kind of plan and the fewest Pokemon
    local best, second
    local one, two, ally = (os.getenv("PAIR") or ""):match("^(%d+),(%d+),(%d+)$")
    if one then
      one, second = tonumber(one), { trainer = tonumber(two), partner = tonumber(ally), beside = false }
      for s = 1, 80 do
        api.setSeed(("PAIR" .. string.char(65 + s % 26, 65 + math.floor(s / 26))))
        local t = load(one)
        local pw = api._trainerPower({ trainerId = one })
        if pw and pw.kind == kind then best = { id = one, size = #t.party, pw = pw } break end
      end
      ids = {}
    end
    for _, id in ipairs(ids) do
      local n = tonumber(id)
      local okL, t = pcall(load, n)
      local pw = okL and api._trainerPower({ trainerId = n })
      if pw and pw.kind == kind and #t.party > 1 and not t.double and (t.format or 0) == 0
        and (not best or #t.party < best.size) then best = { id = n, size = #t.party, pw = pw } end
    end
    if not check(best ~= nil, "a boss with", kind) then return end
    local function name(n, what) return Records.id(n, what or "species", gen, game.data) end
    start(best.id, second)
    for _ = 1, 3000 do if gen == 5 and game.mode == "battle" and game.battle.foe or gen == 4 and game.battle.foe then break end wait(1) end
    local b = game.battle
    local trainer = gen == 5 and b.opponent or b.trainer
    local team = {}
    -- (of two trainers' Pokemon, the ace is counted in the first one's own)
    local ace, own = nil, 0
    for i, m in ipairs(trainer.party) do
      local at = not trainer.owner and i or trainer.owner[i] == 1 and own + 1 or 0
      own = math.max(own, at)
      if at == best.pw.slot then ace = m end
      team[i] = name(gen == 5 and m.id or m.species) .. " L" .. m.level .. (m.item and m.item ~= 0 and " @" .. tostring(name(m.item, "item")) or "")
      if at ~= best.pw.slot then m.hp = 1 end
    end
    log("trainer", best.id, "slot", best.pw.slot, best.pw.teraType or "", table.concat(team, ", "))
    if second then
      local mates = {}
      for _, m in ipairs(b.partner.party) do mates[#mates + 1] = name(m.species) .. " L" .. m.level .. (m.item and m.item ~= 0 and " @" .. tostring(name(m.item, "item")) or "") end
      log("owners", table.concat(trainer.owner, " "), "partner", table.concat(mates, ", "))
    end
    local function out(mon)
      if b.foe == mon then return true end
      for _, f in pairs(b.foes or {}) do if f == mon and (f.hp or 0) > 0 and b.double then return b:position(f) ~= nil end end
      return false
    end
    local before = gen == 5 and ace.id or ace.species
    local function mine() return gen == 5 and b.hero or b.ally end
    local function choosing() if gen == 5 then return b.mode == "commands" or b.mode == "moves" end return b.phase == "choose" and not b.transition and not b.anim and not b.panel end
    local function press()
      if gen == 5 then game:press("a") else
        game:keypressed("z", false, "z") wait(2) if game.keyreleased then pcall(game.keyreleased, game, "z") end end
    end
    local function used()
      -- (what each side has used, by side 0 and 1: WoobleDex's src/gimmicks/core.lua)
      local uses = b.ndxPower and b.ndxPower.uses
      return uses and uses[1] and uses[1][kind] == true or false
    end
    local first, shots, till = true, 0, love.timer.getTime() + 75
    local seen
    while love.timer.getTime() < till do
      if out(ace) then
        if first then
          first = false
          log("the ace is out", name(before), "holds", ace.item and ace.item ~= 0 and name(ace.item, "item") or "-")
          -- (a Z-Move waits for the move its crystal fits, and the game's trainers pick their strongest: the
          -- moves it can't be are taken away here)
          if second and kind == "z" then
            local fits = (G.can(b, ace, "z") or {}).moves or {}
            local keep = {}
            for _, m in ipairs(ace.moves) do if fits[m.id] and not fits[m.id].status then keep[#keep + 1] = m end end
            if #keep > 0 then for i = #ace.moves, 1, -1 do ace.moves[i] = keep[i] end end
          end
          local mv = {}
          for _, m in ipairs(ace.moves) do mv[#mv + 1] = tostring(name(m.id, "move")) end
          log("its moves", table.concat(mv, ", "))
          log("can", (G.can(b, ace, kind) or {}).kind, "phase", b.phase or b.mode)
          shot("01_ace")
        end
        local mv = mine().moves
        if mv[1].id == SWIFT then mv[1], mv[2] = mv[2], mv[1] end
      end
      if used() and not seen then seen = love.timer.getTime() log("used at turn", b.turn or b.turns) end
      if seen then
        shots = shots + 1
        if shots <= 24 then shot(("10_scene_%02d"):format(shots)) end
        if love.timer.getTime() - seen > 9 then break end
        wait(8)
      end
      if b.result then log("over:", b.result, "turn", b.turn or b.turns) break end
      if not seen or choosing() == false then press() end
      wait(8)
    end
    check(not first, "the ace came out")
    check(seen ~= nil, "it used its", kind)
    local after = gen == 5 and ace.id or ace.species
    if kind == "mega" then check(after ~= before, name(before), "became", name(after))
    elseif kind == "tera" then
      local what, type_ = G.markOf(b, ace)
      check(what == "tera" and type_ == best.pw.teraType, "Tera Type", type_)
    end
    shot("20_after")
    log("done")
  end, debug.traceback)
  if not ok then log("FAIL", err) end
  out:close()
  love.event.quit()
end
