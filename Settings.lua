-- PvPGlow: страница настроек (Esc → Настройки → Модификации → PvPGlow; также /pvpglow).
-- Пока страница открыта, рамка видна для примера.
local _, ns = ...

local category, legacyPanel

local COLORS = {
  { "Фиолетовый", 0.64, 0.21, 0.93 },
  { "Пурпурный", 1.00, 0.25, 0.85 },
  { "Бирюзовый", 0.10, 0.90, 0.90 },
  { "Жёлтый", 1.00, 0.85, 0.10 },
  { "Белый", 1.00, 1.00, 1.00 },
}

local CHECKS = {
  { key = "sound", label = "Звук при включении PvP" },
  { key = "timer", label = "Таймер сверху по центру: «PvP 4:32»",
    tip = "Сколько осталось до снятия флага (5 минут после боя).\nЕсли PvP включён вручную (/pvp) — просто «PvP»." },
  { key = "warnAttack", label = "Предупреждать: «Атака включит PvP»",
    tip = "У цели включён PvP, у вас нет: стражник, NPC другой фракции, игрок Орды с PvP." },
  { key = "warnAssist", label = "Предупреждать: «Помощь включит PvP»",
    tip = "Цель — игрок своей фракции с включённым PvP.\nЛечение или бафф включит PvP и вам." },
}

local function same(a, b) return math.abs(a - b) < 0.01 end

local function setColor(r, g, b)
  local d = ns.db()
  d.r, d.g, d.b = r, g, b
  ns.apply()
  if ns.settingsRefresh then ns.settingsRefresh() end
end

-- стандартное окно выбора цвета: новый API (SetupColorPickerAndShow) и старый (поля func/cancelFunc)
local function pickColor()
  local cp = ColorPickerFrame
  if not cp then return end
  local d = ns.db()
  local r0, g0, b0 = d.r, d.g, d.b
  local function changed() setColor(cp:GetColorRGB()) end
  local function cancel() setColor(r0, g0, b0) end
  if cp.SetupColorPickerAndShow then
    cp:SetupColorPickerAndShow({ r = r0, g = g0, b = b0, hasOpacity = false, swatchFunc = changed, cancelFunc = cancel })
  else
    cp.hasOpacity = false
    cp.opacityFunc = nil
    cp.func = changed
    cp.cancelFunc = cancel
    cp.previousValues = { r0, g0, b0 }
    cp:SetColorRGB(r0, g0, b0)
    if ShowUIPanel then ShowUIPanel(cp) else cp:Show() end
  end
end

local function tooltip(frame, text)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, nil, nil, nil, nil, true)
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function button(parent, text, width)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  return b
end

local function build()
  local panel = CreateFrame("Frame")
  panel.name = "PvPGlow"
  local refreshers = {}

  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText("PvPGlow")

  local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
  sub:SetJustifyH("LEFT")
  sub:SetText("Рамка по краю экрана, пока включён PvP. На полях боя и аренах не показывается.\n"
    .. "Пока эта страница открыта, рамка видна для примера.")

  -- цвет: готовые образцы и «Другой…»
  local colorLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  colorLabel:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -20)
  colorLabel:SetWidth(80)
  colorLabel:SetJustifyH("LEFT")
  colorLabel:SetText("Цвет")
  local prev
  for _, c in ipairs(COLORS) do
    local name, r, g, b = c[1], c[2], c[3], c[4]
    local sw = CreateFrame("Button", nil, panel)
    sw:SetSize(22, 22)
    if prev then sw:SetPoint("LEFT", prev, "RIGHT", 8, 0) else sw:SetPoint("LEFT", colorLabel, "RIGHT", 0, 0) end
    local sel = sw:CreateTexture(nil, "BACKGROUND")
    sel:SetPoint("TOPLEFT", -3, 3)
    sel:SetPoint("BOTTOMRIGHT", 3, -3)
    sel:SetColorTexture(1, 1, 1, 1)
    local fill = sw:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints()
    fill:SetColorTexture(r, g, b, 1)
    sw:SetScript("OnClick", function() setColor(r, g, b) end)
    tooltip(sw, name)
    refreshers[#refreshers + 1] = function(d) sel:SetShown(same(d.r, r) and same(d.g, g) and same(d.b, b)) end
    prev = sw
  end
  local other = button(panel, "Другой…", 90)
  other:SetPoint("LEFT", prev, "RIGHT", 12, 0)
  other:SetScript("OnClick", pickColor)

  -- яркость и толщина: [-] значение [+]
  local function stepper(anchor, label, get, set, fmt)
    local l = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    l:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
    l:SetWidth(80)
    l:SetJustifyH("LEFT")
    l:SetText(label)
    local minus = button(panel, "-", 26)
    minus:SetPoint("LEFT", l, "RIGHT", 0, 0)
    local value = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    value:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    value:SetWidth(50)
    local plus = button(panel, "+", 26)
    plus:SetPoint("LEFT", value, "RIGHT", 4, 0)
    minus:SetScript("OnClick", function() set(-1); ns.apply(); ns.settingsRefresh() end)
    plus:SetScript("OnClick", function() set(1); ns.apply(); ns.settingsRefresh() end)
    refreshers[#refreshers + 1] = function() value:SetText(fmt(get())) end
    return l
  end

  local brightness = stepper(colorLabel, "Яркость",
    function() return ns.db().alpha end,
    function(dir)
      local d = ns.db()
      d.alpha = math.max(0.2, math.min(1, math.floor((d.alpha + dir * 0.1) * 10 + 0.5) / 10))
    end,
    function(v) return math.floor(v * 100 + 0.5) .. "%" end)

  local thickness = stepper(brightness, "Толщина",
    function() return ns.db().thickness end,
    function(dir)
      local d = ns.db()
      d.thickness = math.max(1, math.min(6, d.thickness + dir))
    end,
    function(v) return v .. " пикс." end)

  local glow = stepper(thickness, "Размытие",
    function() return ns.db().glow end,
    function(dir)
      local d = ns.db()
      d.glow = math.max(0, math.min(48, d.glow + dir * 4))
    end,
    function(v) return v > 0 and (v .. " пикс.") or "нет" end)

  -- галочки
  local anchor = glow
  for i, o in ipairs(CHECKS) do
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", i == 1 and -4 or 0, i == 1 and -16 or -2)
    cb.text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cb.text:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    cb.text:SetText(o.label)
    cb:SetHitRectInsets(0, -(cb.text:GetStringWidth() + 4), 0, 0) -- подпись тоже кликается и даёт подсказку
    cb:SetScript("OnClick", function(self)
      ns.db()[o.key] = self:GetChecked() and true or false
      ns.apply()
    end)
    if o.tip then tooltip(cb, o.tip) end
    refreshers[#refreshers + 1] = function(d) cb:SetChecked(d[o.key] and true or false) end
    anchor = cb
  end

  local test = button(panel, "Проверить", 120)
  test:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 4, -16)
  test:SetScript("OnClick", function() ns.test() end)
  tooltip(test, "Вспышка рамки и звук — как при включении PvP.")

  local reset = button(panel, "Сбросить", 120)
  reset:SetPoint("LEFT", test, "RIGHT", 8, 0)
  reset:SetScript("OnClick", function()
    local d = ns.db()
    for k, v in pairs(ns.DEFAULTS) do d[k] = v end
    ns.apply()
    ns.settingsRefresh()
  end)
  tooltip(reset, "Вернуть настройки по умолчанию.")

  local function refresh()
    local d = ns.db()
    for _, f in ipairs(refreshers) do f(d) end
  end
  ns.settingsRefresh = function() if panel:IsVisible() then refresh() end end

  panel:SetScript("OnShow", function()
    refresh()
    ns.setPreview(true)
  end)
  panel:SetScript("OnHide", function() ns.setPreview(false) end)
  panel:Hide() -- скрыта до открытия: первое открытие точно вызовет OnShow
  return panel
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event)
  if event == "PLAYER_REGEN_ENABLED" then -- /pvpglow в бою: открыть после боя
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    if ns.openSettings then ns.openSettings() end
    return
  end
  self:UnregisterEvent("PLAYER_LOGIN")
  local S = _G.Settings
  if S and S.RegisterCanvasLayoutCategory and S.RegisterAddOnCategory then
    local ok = pcall(function()
      category = S.RegisterCanvasLayoutCategory(build(), "PvPGlow")
      S.RegisterAddOnCategory(category)
    end)
    if not ok then category = nil end
  elseif InterfaceOptions_AddCategory then
    legacyPanel = build()
    InterfaceOptions_AddCategory(legacyPanel)
  end
end)

-- открыть страницу; false — страницы нет (нет API или регистрация не удалась)
ns.openSettings = function()
  if InCombatLockdown and InCombatLockdown() and (category or legacyPanel) then
    ns.say("настройки откроются после боя")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    return true
  end
  local S = _G.Settings
  if category and S and S.OpenToCategory then
    S.OpenToCategory(category:GetID())
    return true
  end
  if legacyPanel and InterfaceOptionsFrame_OpenToCategory then
    InterfaceOptionsFrame_OpenToCategory(legacyPanel)
    InterfaceOptionsFrame_OpenToCategory(legacyPanel) -- старый клиент с первого раза не прокручивает к странице
    return true
  end
  return false
end
