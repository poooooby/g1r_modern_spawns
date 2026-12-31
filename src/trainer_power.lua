-- BOSS POWER-UPS (TRAINER TEAMS + WoobleDex), pure: which boss's Pokemon Mega Evolves, uses a
-- Z-Move or Terastallizes. WoobleDex does it in battle (its exports.gimmicks, version 2: the foe
-- uses it as soon as that Pokemon is out and attacks); this only decides who and what.
--
-- The rules (the owner's, 2026-12-17):
--   * story bosses only, on their ace (the highest level, ties to the last), one a battle;
--   * three tiers: "finale" (the Elite Four, the champion, the rival's last battle, a villain
--     leader's last battle: always, when one fits), "boss" (Gym Leaders, the rival, villain
--     leaders' other battles: most battles) and "admin" (Team Magma / Aqua admins, Rocket
--     Admins and Executives: about half their battles, a Mega Evolution or Terastallization
--     only); never in the rival's first battle, never an ordinary trainer;
--   * never before the player could: WoobleDex's foeAllowed (its option on, the player owns
--     the key item) and the power-up's generation in GENERATIONS (Mega 6, Z-Moves 7, Tera 9);
--   * it fits who they are: a Gym's type, a villain team's element, else the ace's own type.
--     The team never changes for it: the power-up follows the team.
--
--   Power.plan(p) -> { slot, kind = "mega" | "z" | "tera", teraType, item } | nil
--   p = { battle (the adapter's read), info (its identity's appearances: firstTop / lastTop),
--         species = { [slot] = id }, typesOf = fn(id) -> { "FIRE", ... },
--         movesOf = fn(id, level, slot) -> { { type, power }, ... } | nil,
--         allowed = { mega = bool, z = bool, tera = bool }, items = bool (the game can hold
--         a stone or a crystal), megaStonesFor = fn(id) -> { { stone, form, move, gender } },
--         zCrystalFor = fn(type) -> id | nil, themes = Planner.TEAM_THEMES, rng = an Rng,
--         config = Config.TrainerConfig.power }
local Power = {}

Power.GENERATION = { mega = 6, z = 7, tera = 9 }
-- a starter line's element, for the rival (its ace is its starter, as a rule)
local STARTER = { GRASS = true, FIRE = true, WATER = true }
-- a team's element in order, when the ace has none of them (Magma: Fire before Ground)
local TEAM_ORDER = { MAGMA = { "FIRE", "GROUND" }, AQUA = { "WATER" } }

local function plain(t) return (tostring(t or ""):gsub("_TYPE$", "")) end

-- the battle's ace: its highest level, ties to the last (as ON + ITEMS' holders)
function Power.ace(rows)
  local ace, level = nil, -1
  for i, row in ipairs(rows or {}) do
    local l = tonumber(row.level) or 0
    if l >= level then ace, level = i, l end
  end
  return ace, level
end

-- "finale" | "boss" | "admin" | nil
function Power.tierOf(battle, info, aceLevel)
  local rival = battle.identity == "rival" or battle.rival == true or (info and info.rival == true)
  local first, last = info and info.firstTop, info and info.lastTop
  if rival and first and last and first < last then
    if aceLevel <= first then return nil end
    if aceLevel >= last then return "finale" end
    return "boss"
  end
  if battle.elite then return "finale" end
  if battle.villain == "leader" then
    -- (its last battle: the highest of its battles' top levels; one battle is its last.
    -- villainFinale = false: these battles are never its last, FireRed's Giovanni before his Gym)
    if battle.villainFinale ~= false and (last == nil or aceLevel >= last) then return "finale" end
    return "boss"
  end
  if battle.villain == "admin" then return "admin" end
  -- (story = false: a boss for held items only, not a story boss: Gen 3's COOLTRAINER)
  if battle.boss and battle.story ~= false then return "boss" end
  return nil
end

-- the type a battle's power-up leans on: a Gym's, a villain team's element (the ace's own of
-- them first), a rival's starter element, else the ace's first type
function Power.themeType(battle, aceTypes, themes)
  if battle.gymType then return plain(battle.gymType) end
  local own = {}
  for _, t in ipairs(aceTypes or {}) do own[#own + 1] = plain(t) end
  local theme = battle.team and themes and themes[battle.team]
  if theme and theme.types then
    for _, t in ipairs(own) do if theme.types[t] then return t end end
    for _, t in ipairs(TEAM_ORDER[battle.team] or {}) do if theme.types[t] then return t end end
  end
  local rival = battle.identity == "rival" or battle.rival == true
  if rival then
    for _, t in ipairs(own) do if STARTER[t] then return t end end
  end
  return own[1]
end

-- whether the Pokemon knows a damaging move of this type (as the planner builds its moves)
local function knowsType(moves, t)
  for _, m in ipairs(moves or {}) do
    if plain(m.type) == t and (tonumber(m.power) or 0) > 1 then return true end
  end
  return false
end

function Power.plan(p)
  local battle = p.battle
  if not (battle and battle.rows and p.species) then return nil end
  local ace, aceLevel = Power.ace(battle.rows)
  if not ace then return nil end
  local tier = Power.tierOf(battle, p.info, aceLevel)
  if not tier then return nil end
  local cfg = p.config or {}
  local rng = p.rng
  local chance = tier == "finale" and 1 or tier == "admin" and (cfg.admin_chance or 0.5) or (cfg.boss_chance or 0.75)
  -- (the roll is made either way, so the pick below never depends on what fits)
  local roll = rng and rng:next() or 0
  if roll >= chance then return nil end
  local id = p.species[ace]
  if not id then return nil end
  local allowed = p.allowed or {}
  local types = p.typesOf and p.typesOf(id) or {}
  local theme = Power.themeType(battle, types, p.themes)
  local options = {}
  if allowed.tera and theme then
    options[#options + 1] = { slot = ace, kind = "tera", teraType = theme }
  end
  if allowed.mega and p.items and p.megaStonesFor then
    local stones = {}
    for _, m in ipairs(p.megaStonesFor(id) or {}) do
      -- (by a held stone only: Rayquaza's needs Dragon Ascent, a gendered one the right Pokemon)
      if m.stone and not m.move and not m.gender then stones[#stones + 1] = m.stone end
    end
    if #stones > 0 then
      local pick = rng and stones[rng:int(1, #stones)] or stones[1]
      options[#options + 1] = { slot = ace, kind = "mega", item = pick }
    end
  end
  if allowed.z and tier ~= "admin" and p.items and p.zCrystalFor and p.movesOf then
    local moves = p.movesOf(id, aceLevel, ace)
    local t = theme
    if not (t and knowsType(moves, t)) then t = plain(types[1]) end
    local crystal = t and knowsType(moves, t) and p.zCrystalFor(t) or nil
    if crystal then options[#options + 1] = { slot = ace, kind = "z", item = crystal } end
  end
  if #options == 0 then return nil end
  local choice = rng and options[rng:int(1, #options)] or options[1]
  return choice
end

return Power
