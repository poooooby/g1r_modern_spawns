-- STARTER CHOICE under OmniUI (omni_ui, third-party: its public API only). OmniUI dresses the
-- game's full screens in its own pages; for Birch's bag (Ruby/Sapphire/Emerald) and Red/Blue's
-- Pokedex page its page knows only the cart's three starters. While the picker is up we register
-- a page of our own (PublicApi.registerScreen, which OmniUI picks over its own kinds), made of the
-- in-game card's parts (view.lua): a box per ball in its element with the region, the Pokemon (its
-- animated pack picture where there is one), its name, the ticks and keys on the ball in hand, and
-- YES / NO once a ball is taken. The game's own screen keeps every button underneath, so its flow
-- is the cart's.
--
-- Host contract: S.Host.omniModel(state) -> nil, or a model (reused table):
--   { cards = { { ball, entry, picker?, img?, selected }... }, confirm = nil | cursor 0/1,
--     hints = "bag" | "page" }

return function(S, deps)
  local mod = deps.mod
  local O = {}
  local G = love and love.graphics
  local V = S.View
  if not (G and V and deps.Look) then return O end

  local registered = false
  local function api() return S.Compat and S.Compat.omniApi() end

  function O.match(state)
    if not (S.Host and S.Host.omniModel) then return false end
    local ok, model = pcall(S.Host.omniModel, state)
    return ok and model ~= nil
  end

  -- ------------------------------------------------------------- drawing

  -- the picture of an entry: the host's (Red/Blue's page sprite), else the game's front picture
  local Pokemon = S.generation == 3 and S.engine("src.core.game3.pokemon") or nil
  local function pictureOf(card)
    if card.img then return card.img end
    if Pokemon and Pokemon.frontPic and card.entry then
      local ok, e = pcall(Pokemon.frontPic, card.entry.species, nil, false, 0x8000, "overworld")
      if ok and type(e) == "table" then return e.image end
    end
    return nil
  end

  local K
  local FOOT, GAP = 24, 24 -- (the gap holds the keys)
  local FKEY = { rad = 6 }

  -- how far each card stands forward (0 beside, 1 in hand), easing as the hand moves
  local lift, lastAt = {}, 0
  local function drawCard(i, card, x, y, w, h, now, dt)
    local el = V.element(card.ball)
    local c = el.edge
    local to = card.selected and 1 or 0
    lift[i] = lift[i] and lift[i] + (to - lift[i]) * math.min(1, dt * 14) or to
    local f = lift[i]
    local a = 1
    y = y + (1 - f) * 5
    V.box(x, y, w, h, el, a)
    local entry = card.entry
    if not entry then return end
    local p = card.picker
    local slide = p and card.selected and p:slide() or 1
    local e, dir = V.outCubic(slide), p and p.dir < 0 and -1 or 1

    local img = pictureOf(card)
    local top, bottom = y + 8, y + h - 27
    if img then
      local s = math.min(w - 12, bottom - top) * K.sc / math.max(img:getDimensions())
      local cx, cy = K.X(x + w / 2), K.Y((top + bottom) / 2)
      local off = (1 - e) * (bottom - top) * K.sc * dir
      V.picture(img, card.img and card.key or not card.img and entry.species or nil, cx, cy + off, s, card.mirror, K.Y(y + 3), K.Y(y + h - 2.6), a * e, card.paint, card.arg)
    end
    V.nameWord(entry.name or "", x + 4, y + h - 19, w - 8, c, a)
    if p then
      local n = p:count()
      local tw = math.min(6, (w - 20) / n - 1.6)
      K.ticks(x + (w + n * (tw + 1.6) - 1.6) / 2, y + h - 10, n, p.idx, c, a, tw)
    end
    if f < 0.99 then -- (the balls beside it stand in the shade)
      G.setColor(0, 0, 0, 0.42 * (1 - f))
      local r = K.retro() and 0 or 7 * K.sc
      G.rectangle("fill", K.X(x), K.Y(y), w * K.sc, (h + K.LIP) * K.sc, r, r)
    end
    V.plate(V.regionName(entry.gen), slide < 1 and p.prev and V.regionName(p.prev.gen) or nil, x + w / 2, y - 7, w - 4, c, dir, e, a)
    if card.selected and p and not card.locked then V.keys(p, x + w + 3, y + h / 2, 18, c, f, now) end
  end

  -- a hint: its buttons ("lr", "ud", else a letter), then what they do
  local function capWidth(glyph) return glyph:lower() == glyph and 15 or 10 end
  local function hintWidth(word, glyph) return capWidth(glyph) + 3 + K.width(word, 7.4) end
  local function hint(word, glyph, x, cy, c)
    local gw = capWidth(glyph)
    if glyph == "lr" or glyph == "ud" then
      K.arrow(x + 4, cy, 3, -1, c, 1, glyph == "ud")
      K.arrow(x + 11, cy, 3, 1, c, 1, glyph == "ud")
    else
      K.col(c, 1)
      if K.retro() then G.rectangle("fill", K.X(x - 0.8), K.Y(cy - 5.8), 11.6 * K.sc, 11.6 * K.sc)
      else G.circle("fill", K.X(x + 5), K.Y(cy), 5.8 * K.sc, 32) end
      K.cap(glyph, x + 5, cy, 4.6, 1)
    end
    K.text(word, x + gw + 3, cy - 4.6, 7.4, K.ink, nil, nil, 1)
  end

  local HINTS_BAG = { { "", "lr" }, { "", "ud" }, { "", "A" } }
  local HINTS_PAGE = { { "", "ud" }, { "", "A" } }
  local BAR = { bw = 2 }

  function O.draw(game, state, w, h)
    local ok, model = pcall(S.Host.omniModel, state)
    K = V.kit()
    if not (ok and model and K) then return end
    local now, n = S.now(), #model.cards
    local dt = math.max(0, math.min(0.1, now - lastAt))
    if now - lastAt > 0.5 then for i = 1, 3 do lift[i] = nil end end
    lastAt = now
    local cw, ch = n == 1 and 124 or 84, 118
    local total = cw * n + GAP * (n - 1)
    G.push("all")
    -- (OmniUI has scaled the drawing: the look works in the window's own pixels)
    local wx, wy = G.transformPoint(0, 0)
    local wx1, wy1 = G.transformPoint(w, h)
    G.origin()
    w, h = wx1 - wx, wy1 - wy
    G.setColor(0, 0, 0, 0.45) -- (the game's own label and message, out of the way)
    G.rectangle("fill", 0, 0, G.getDimensions())
    local sc = math.min(w / 330, h / 176)
    K.frame(sc, wx + (w - total * sc) / 2, wy + (h - (ch + FOOT + 8) * sc) / 2 + 6 * sc, now)

    local sel
    for i = 1, n do if model.cards[i].selected then sel = model.cards[i] end end
    local p = sel and sel.picker
    K.sweep = nil
    if p then V.light(p, now, wx, w) end
    for i = 1, n do
      local card = model.cards[i]
      drawCard(i, card, (i - 1) * (cw + GAP), 0, cw, ch, now, dt)
    end

    -- the foot: what the buttons do, or the question and its two keys
    local T = S.T or tostring
    local c = V.element(sel and sel.ball).edge
    local y, cy = ch + 11, ch + 11 + 10
    local bw = math.max(total, 190)
    local bx = (total - bw) / 2
    K.box(bx, y, bw, 20, 6, c, 1, BAR)
    if model.confirm ~= nil then
      local q = string.format(T("starter.take"), sel and sel.entry and sel.entry.name or "")
      local qw, kw = math.min(K.width(q, 8.4), bw - 110), 42
      local x = bx + (bw - qw - 8 - kw * 2 - 5) / 2
      K.bold(q, x, cy - 5.4, 8.4, K.ink, nil, nil, 1)
      x = x + qw + 8
      for i = 0, 1 do
        local on = model.confirm == i
        local shade = on and c or deps.Look.GREY
        FKEY.ring = on and 1 or 0
        K.key(x, y + 3.4, kw, 12, shade, FKEY)
        K.word(T(i == 0 and "starter.yes" or "starter.no"), x, cy - 0.6, 7.6, shade, "center", kw, kw - 6, false, 1)
        x = x + kw + 5
      end
    else
      local words = model.hints == "bag" and HINTS_BAG or HINTS_PAGE
      HINTS_BAG[1][1], HINTS_BAG[2][1], HINTS_BAG[3][1] = T("starter.hint.ball"), T("starter.hint.region"), T("starter.hint.choose")
      HINTS_PAGE[1][1], HINTS_PAGE[2][1] = T("starter.hint.region"), T("starter.hint.choose")
      local all = (#words - 1) * 16
      for i = 1, #words do all = all + hintWidth(words[i][1], words[i][2]) end
      local x = bx + (bw - all) / 2
      for i = 1, #words do
        hint(words[i][1], words[i][2], x, cy, c)
        x = x + hintWidth(words[i][1], words[i][2]) + 16
      end
    end
    G.pop()
    G.setColor(1, 1, 1, 1)
  end

  -- ------------------------------------------------------------- registration

  -- OmniUI may load after this mod: tried at load, on game.ready / save events, and whenever a
  -- picker opens
  function O.ensure()
    if registered then return true end
    local a = api()
    if not a then return false end
    local ok = pcall(a.registerScreen, "modern_spawns_starter", { match = O.match, draw = O.draw })
    registered = ok
    return ok
  end

  -- true while OmniUI is drawing our page (the in-game card and column stand down then)
  function O.drawing()
    return registered and S.Compat and S.Compat.omniActive() or false
  end

  function O.install()
    O.ensure()
    for _, name in ipairs({ "game.ready", "save.loaded", "save.created" }) do
      pcall(function() mod.events:on(name, O.ensure) end)
    end
  end

  return O
end
