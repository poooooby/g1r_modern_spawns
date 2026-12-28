-- STARTER CHOICE under OmniUI (omni_ui, third-party: its public API only). OmniUI dresses the
-- game's full screens in its own pages; for Birch's bag (Ruby/Sapphire/Emerald) and Red/Blue's
-- Pokedex page its page knows only the cart's three starters. While the picker is up we register
-- a page of our own (PublicApi.registerScreen, which OmniUI picks over its own kinds), drawn in
-- the theme it hands us: a card per ball with the region, the Pokemon (its animated pack picture
-- where there is one), the arrows and the dots, and the YES/NO once a ball is taken. The game's
-- own screen keeps every button underneath, so its flow is the cart's.
--
-- Host contract: S.Host.omniModel(state) -> nil, or a model (reused table):
--   { cards = { { ball, entry, picker?, img?, selected }... }, confirm = nil | cursor 0/1,
--     hints = "bag" | "page" }

return function(S, deps)
  local mod = deps.mod
  local O = {}
  local G = love and love.graphics
  local V = S.View
  if not (G and V) then return O end

  local registered = false
  local function api() return S.Compat and S.Compat.omniApi() end

  function O.match(state)
    if not (S.Host and S.Host.omniModel) then return false end
    local ok, model = pcall(S.Host.omniModel, state)
    return ok and model ~= nil
  end

  -- ------------------------------------------------------------- drawing

  local function col(c, a)
    if type(c) ~= "table" then c = { 1, 1, 1, 1 } end
    G.setColor(c[1] or 1, c[2] or 1, c[3] or 1, (c[4] or 1) * (a or 1))
  end

  local function colorsOf(theme)
    local c = type(theme) == "table" and type(theme.colors) == "table" and theme.colors or {}
    return c
  end

  local function text(s, x, y, k, colr, a)
    local f = V.getFont and V.getFont()
    if not f then return end
    local old = G.getFont()
    G.setFont(f)
    col(colr, a)
    G.print(s, math.floor(x), math.floor(y), 0, k, k)
    G.setFont(old)
  end
  local function textW(s, k) return V.textWidth(s) * k end

  local function tri(cx, cy, size, up)
    if up then
      G.polygon("fill", cx - size, cy + size * 0.6, cx + size, cy + size * 0.6, cx, cy - size * 0.6)
    else
      G.polygon("fill", cx - size, cy - size * 0.6, cx + size, cy - size * 0.6, cx, cy + size * 0.6)
    end
  end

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

  local function drawCard(card, x, y, w, h, k, c, now)
    local accent = V.ACCENT[card.ball] or c.accent
    local sel = card.selected
    local r = 8
    -- body
    col(c.surface or { 0.11, 0.13, 0.16, 0.96 })
    G.rectangle("fill", x, y, w, h, r, r)
    if sel then
      col(accent, 0.12)
      G.rectangle("fill", x, y, w, h, r, r)
    end
    G.setLineWidth(sel and 2 or 1)
    col(sel and accent or (c.border or { 1, 1, 1, 0.3 }))
    G.rectangle("line", x, y, w, h, r, r)
    G.setLineWidth(1)
    -- the type stripe
    col(accent)
    G.rectangle("fill", x + r, y + 3, w - 2 * r, 3, 1.5, 1.5)

    local entry = card.entry
    if not entry then return end
    local pad = 6 * k
    -- the region, a pill
    local region = V.regionName(entry.gen)
    local rw = textW(region, k) + 8 * k
    col(c.raised or { 0.16, 0.19, 0.23, 1 })
    G.rectangle("fill", x + (w - rw) / 2, y + pad + 2, rw, 13 * k, 6 * k, 6 * k)
    text(region, x + (w - textW(region, k)) / 2, y + pad + 2 + 1 * k, k, sel and accent or c.textDim)

    -- the picture, centred (sliding the way the list moved, while it moves)
    local img = pictureOf(card)
    local box = math.min(w - 2 * pad, h * 0.5)
    local bx, by = x + (w - box) / 2, y + pad + 16 * k
    if img then
      local iw, ih = img:getDimensions()
      local s = box / math.max(iw, ih)
      local dy = V.offsetOf(img, entry.species) * s
      local p = card.picker
      local slide = 0
      if p and sel and p.changedAt then
        local t = p:slide()
        if t < 1 then slide = (1 - V.outCubic(t)) * (p.dir >= 0 and 1 or -1) * box * 0.35 end
      end
      local a = 1 - math.abs(slide) / (box * 0.35) * 0.9
      G.setColor(1, 1, 1, a)
      if card.mirror then
        G.draw(img, bx + (box + iw * s) / 2, by + (box - ih * s) / 2 + dy + slide, 0, -s, s)
      else
        G.draw(img, bx + (box - iw * s) / 2, by + (box - ih * s) / 2 + dy + slide, 0, s, s)
      end
    end

    -- the name
    local nk = k * 2
    local name = entry.name or ""
    while nk > k and textW(name, nk) > w - 2 * pad do nk = nk - 1 end
    text(name, x + (w - textW(name, nk)) / 2, by + box + 4 * k, nk, c.heading)

    -- the arrows and the dots (the ball in hand)
    local p = card.picker
    if sel and p and not card.locked then
      local n = p:count()
      local gap = math.min(7 * k, (w - 2 * pad - 30 * k) / math.max(1, n - 1))
      local dy = by + box + 4 * k + 11 * nk + 6 * k
      local x0 = x + w / 2 - gap * (n - 1) / 2
      for i = 1, n do
        local on = i == p.idx
        col(on and accent or c.textMuted, on and 1 or 0.6)
        G.circle("fill", x0 + (i - 1) * gap, dy, on and 2.5 * k or 1.5 * k)
      end
      local bob = math.sin(now * 3) * k
      local nudgeU = math.max(0, 1 - (now - (p.press.up or -10)) / 0.2) * 2 * k
      local nudgeD = math.max(0, 1 - (now - (p.press.down or -10)) / 0.2) * 2 * k
      col(nudgeU > 0 and accent or c.text)
      tri(x + w - pad - 5 * k, by + 8 * k - bob - nudgeU, 4 * k, true)
      col(nudgeD > 0 and accent or c.text)
      tri(x + w - pad - 5 * k, by + box - 8 * k + bob + nudgeD, 4 * k, false)
    end
  end

  -- a key cap ("lr": left/right, "ud": up/down, else a letter), then the word
  local function capWidth(glyph, k)
    if glyph == "lr" or glyph == "ud" then return 18 * k end
    return textW(glyph, k) + 8 * k
  end
  local function hintWidth(word, glyph, k)
    return capWidth(glyph, k) + 4 * k + textW(word, k) + 12 * k
  end
  local function hint(word, glyph, x, y, k, c)
    local gw = capWidth(glyph, k)
    col(c.raised or { 0.16, 0.19, 0.23, 1 })
    G.rectangle("fill", x, y, gw, 12 * k, 3 * k, 3 * k)
    col(c.text)
    local my = y + 6 * k
    if glyph == "lr" then
      G.polygon("fill", x + 3 * k, my, x + 7 * k, my - 3 * k, x + 7 * k, my + 3 * k)
      G.polygon("fill", x + gw - 3 * k, my, x + gw - 7 * k, my - 3 * k, x + gw - 7 * k, my + 3 * k)
    elseif glyph == "ud" then
      tri(x + 5.5 * k, my, 2.5 * k, true)
      tri(x + gw - 5.5 * k, my, 2.5 * k, false)
    else
      text(glyph, x + 4 * k, y + 1 * k, k, c.text)
    end
    text(word, x + gw + 4 * k, y + 1 * k, k, c.textDim)
    return hintWidth(word, glyph, k)
  end

  local HINTS_BAG = { { "", "lr" }, { "", "ud" }, { "", "A" } }
  local HINTS_PAGE = { { "", "ud" }, { "", "A" } }
  local YESNO = { "", "" }

  function O.draw(game, state, w, h, theme, subState, animP)
    local ok, model = pcall(S.Host.omniModel, state)
    if not (ok and model) then return end
    local c = colorsOf(theme)
    local now = S.now()
    local n = #model.cards
    local k = math.max(1, math.floor(math.min(w / 320, h / 220)))
    local gap = 10 * k
    local cw = math.min(n == 1 and 220 * k or 150 * k, (w - gap * (n + 1)) / n)
    local ch = math.min(h - 48 * k, 190 * k)
    local x0 = (w - (cw * n + gap * (n - 1))) / 2
    local y0 = (h - ch - 24 * k) / 2
    for i, card in ipairs(model.cards) do
      drawCard(card, x0 + (i - 1) * (cw + gap), y0, cw, ch, k, c, now)
    end

    local T = S.T or function(key) return key end
    local barY = y0 + ch + 8 * k
    -- the bar's own plate, so the game's text under the dim never shows through
    col(c.surface or { 0.11, 0.13, 0.16, 0.96 })
    G.rectangle("fill", x0, barY - 4 * k, cw * n + gap * (n - 1), 20 * k, 6 * k, 6 * k)
    col(c.border or { 1, 1, 1, 0.3 })
    G.rectangle("line", x0, barY - 4 * k, cw * n + gap * (n - 1), 20 * k, 6 * k, 6 * k)
    if model.confirm ~= nil then
      -- the question and YES / NO, under the cards
      local sel
      for _, card in ipairs(model.cards) do if card.selected then sel = card end end
      local name = sel and sel.entry and sel.entry.name or ""
      local q = string.format(T("starter.take"), name)
      local yes, no = T("starter.yes"), T("starter.no")
      local bw = math.max(textW(yes, k), textW(no, k)) + 16 * k
      local qw = textW(q, k)
      local total = qw + 12 * k + bw * 2 + 6 * k
      local x = (w - total) / 2
      text(q, x, barY + 2 * k, k, c.heading)
      x = x + qw + 12 * k
      YESNO[1], YESNO[2] = yes, no
      for i, word in ipairs(YESNO) do
        local on = (model.confirm == 0) == (i == 1)
        col(on and (c.accent or { 0.3, 0.64, 0.94, 1 }) or (c.raised or { 0.16, 0.19, 0.23, 1 }))
        G.rectangle("fill", x, barY, bw, 14 * k, 4 * k, 4 * k)
        text(word, x + (bw - textW(word, k)) / 2, barY + 2 * k, k, on and (c.textInverse or { 0, 0, 0, 1 }) or c.text)
        x = x + bw + 6 * k
      end
    else
      local x = w / 2
      local words = model.hints == "bag"
        and HINTS_BAG or HINTS_PAGE
      HINTS_BAG[1][1], HINTS_BAG[2][1], HINTS_BAG[3][1] = T("starter.hint.ball"), T("starter.hint.region"), T("starter.hint.choose")
      HINTS_PAGE[1][1], HINTS_PAGE[2][1] = T("starter.hint.region"), T("starter.hint.choose")
      -- measure, then draw centred
      local total = 0
      for _, wd in ipairs(words) do total = total + hintWidth(wd[1], wd[2], k) end
      x = (w - total + 12 * k) / 2
      for _, wd in ipairs(words) do x = x + hint(wd[1], wd[2], x, barY, k, c) end
    end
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
