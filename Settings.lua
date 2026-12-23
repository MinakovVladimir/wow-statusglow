-- StatusGlow: страницы настроек (Esc → Настройки → Модификации → StatusGlow, подстраницы «PvP» и «Баффы»;
-- также /statusglow). Пока страница модуля открыта, модуль показывает пример.
local _, ns = ...

local mainCategory, legacyMain
local refreshers = {} -- по странице: функции обновления элементов

local COLORS = {
  { "Фиолетовый", 0.64, 0.21, 0.93 },
  { "Пурпурный", 1.00, 0.25, 0.85 },
  { "Бирюзовый", 0.10, 0.90, 0.90 },
  { "Жёлтый", 1.00, 0.85, 0.10 },
  { "Белый", 1.00, 1.00, 1.00 },
}

local THRESHOLDS = { 30, 60, 90, 120, 180, 300 }

local function same(a, b) return math.abs(a - b) < 0.01 end

local function setColor(r, g, b)
  local d = ns.db()
  d.r, d.g, d.b = r, g, b
  ns.apply()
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

-- ---------------------------------------------------------------- элементы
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

local function newPage(name, titleText, subText)
  local panel = CreateFrame("Frame")
  panel.name = name
  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText(titleText)
  local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
  sub:SetJustifyH("LEFT")
  sub:SetText(subText)
  refreshers[panel] = {}
  return panel, sub
end

local function onRefresh(panel, fn) local t = refreshers[panel]; t[#t + 1] = fn end

local function label(panel, anchor, text, dy)
  local l = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  l:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, dy or -20)
  l:SetWidth(90)
  l:SetJustifyH("LEFT")
  l:SetText(text)
  return l
end

-- [-] значение [+]
local function stepper(panel, anchor, text, get, set, fmt)
  local l = label(panel, anchor, text)
  local minus = button(panel, "-", 26)
  minus:SetPoint("LEFT", l, "RIGHT", 0, 0)
  local value = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  value:SetPoint("LEFT", minus, "RIGHT", 4, 0)
  value:SetWidth(56)
  local plus = button(panel, "+", 26)
  plus:SetPoint("LEFT", value, "RIGHT", 4, 0)
  minus:SetScript("OnClick", function() set(-1); ns.apply() end)
  plus:SetScript("OnClick", function() set(1); ns.apply() end)
  onRefresh(panel, function() value:SetText(fmt(get())) end)
  return l
end

local function checkbox(panel, anchor, key, text, tip, first)
  local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", first and -4 or 0, first and -16 or -2)
  cb.text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  cb.text:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  cb.text:SetText(text)
  cb:SetHitRectInsets(0, -(cb.text:GetStringWidth() + 4), 0, 0) -- подпись тоже кликается и даёт подсказку
  cb:SetScript("OnClick", function(self)
    ns.db()[key] = self:GetChecked() and true or false
    ns.apply()
  end)
  if tip then tooltip(cb, tip) end
  onRefresh(panel, function(d) cb:SetChecked(d[key] and true or false) end)
  return cb
end

-- выбор звука в строке галочки cb: [<] название [>] [Прослушать]; при смене — сразу проиграть
local function soundPicker(panel, cb, key)
  local function step(dir)
    local list = ns.SOUNDS
    local i = (ns.soundIndex(ns.db()[key]) - 1 + dir) % #list + 1
    ns.db()[key] = list[i].key
    ns.playSound(list[i].key)
    ns.apply()
  end
  local prevS = button(panel, "<", 24)
  prevS:SetPoint("LEFT", cb.text, "RIGHT", 12, 0)
  local name = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  name:SetPoint("LEFT", prevS, "RIGHT", 4, 0)
  name:SetWidth(150)
  local nextS = button(panel, ">", 24)
  nextS:SetPoint("LEFT", name, "RIGHT", 4, 0)
  local listen = button(panel, "Прослушать", 100)
  listen:SetPoint("LEFT", nextS, "RIGHT", 8, 0)
  prevS:SetScript("OnClick", function() step(-1) end)
  nextS:SetScript("OnClick", function() step(1) end)
  listen:SetScript("OnClick", function() ns.playSound(ns.db()[key]) end)
  onRefresh(panel, function(d) name:SetText(ns.SOUNDS[ns.soundIndex(d[key])].label) end)
end

local function finish(panel, page)
  local function refresh()
    local d = ns.db()
    for _, f in ipairs(refreshers[panel]) do f(d) end
  end
  panel.refresh = refresh
  panel:SetScript("OnShow", function()
    refresh()
    if page then ns.setPreview(page, true) end
  end)
  panel:SetScript("OnHide", function() if page then ns.setPreview(page, false) end end)
  panel:Hide() -- скрыта до открытия: первое открытие точно вызовет OnShow
  return panel
end

-- ---------------------------------------------------------------- главная
local function buildMain()
  local panel, sub = newPage("StatusGlow", "StatusGlow",
    "Состояния персонажа, которые легко прозевать.\n\n"
    .. "|cffffd100PvP|r — рамка по краю экрана, пока включён PvP, таймер до снятия флага,\n"
    .. "предупреждение перед действием, которое включит PvP.\n\n"
    .. "|cffffd100Баффы|r — значок сверху по центру, когда свой долгий бафф заканчивается или пропал.\n"
    .. "Клик по значку накладывает бафф заново (вне боя).\n\n"
    .. "Команды: /statusglow (/sglow) — эти настройки; test — показать всё на 5 секунд;\n"
    .. "debug — значения API в чат; forget — забыть запомненные баффы.")
  local test = button(panel, "Проверить", 120)
  test:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -20)
  test:SetScript("OnClick", function() SlashCmdList.STATUSGLOW("test") end)
  tooltip(test, "Рамка PvP со вспышкой и значки баффов на 5 секунд, со звуком.")
  local reset = button(panel, "Сбросить", 120)
  reset:SetPoint("LEFT", test, "RIGHT", 8, 0)
  reset:SetScript("OnClick", function()
    local d = ns.db()
    for k, v in pairs(ns.DEFAULTS) do d[k] = v end
    ns.apply()
  end)
  tooltip(reset, "Вернуть все настройки по умолчанию (запомненные баффы остаются).")
  return finish(panel)
end

-- ---------------------------------------------------------------- PvP
local function buildPvP()
  local panel, sub = newPage("PvP", "PvP",
    "Рамка по краю экрана, пока включён PvP. На полях боя и аренах не показывается.\n"
    .. "Пока эта страница открыта, рамка видна для примера.")

  local colorLabel = label(panel, sub, "Цвет")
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
    onRefresh(panel, function(d) sel:SetShown(same(d.r, r) and same(d.g, g) and same(d.b, b)) end)
    prev = sw
  end
  local other = button(panel, "Другой…", 90)
  other:SetPoint("LEFT", prev, "RIGHT", 12, 0)
  other:SetScript("OnClick", pickColor)

  local brightness = stepper(panel, colorLabel, "Яркость",
    function() return ns.db().alpha end,
    function(dir)
      local d = ns.db()
      d.alpha = math.max(0.2, math.min(1, math.floor((d.alpha + dir * 0.1) * 10 + 0.5) / 10))
    end,
    function(v) return math.floor(v * 100 + 0.5) .. "%" end)
  local thickness = stepper(panel, brightness, "Толщина",
    function() return ns.db().thickness end,
    function(dir)
      local d = ns.db()
      d.thickness = math.max(1, math.min(6, d.thickness + dir))
    end,
    function(v) return v .. " пикс." end)
  local glow = stepper(panel, thickness, "Размытие",
    function() return ns.db().glow end,
    function(dir)
      local d = ns.db()
      d.glow = math.max(0, math.min(48, d.glow + dir * 4))
    end,
    function(v) return v > 0 and (v .. " пикс.") or "нет" end)

  local a = checkbox(panel, glow, "sound", "Звук при включении PvP", nil, true)
  soundPicker(panel, a, "pvpSoundKey")
  a = checkbox(panel, a, "timer", "Таймер сверху по центру: «PvP 4:32»",
    "Сколько осталось до снятия флага (5 минут после боя).\nЕсли PvP включён вручную (/pvp) — просто «PvP».")
  a = checkbox(panel, a, "warnAttack", "Предупреждать: «Атака включит PvP»",
    "У цели включён PvP, у вас нет: стражник, NPC другой фракции, игрок Орды с PvP.")
  a = checkbox(panel, a, "warnAssist", "Предупреждать: «Помощь включит PvP»",
    "Цель — игрок своей фракции с включённым PvP.\nЛечение или бафф включит PvP и вам.")
  checkbox(panel, a, "plateMarks", "Метка «PvP» над головой — без выбора цели",
    "Над полоской здоровья тех, кого отмечают две галочки выше.\n"
    .. "Рядом с квестовым значком (меч, мешочек), если он есть.\n"
    .. "Вне боя видна, только если в настройках игры включено\n«Всегда показывать индикаторы здоровья».")
  return finish(panel, "pvp")
end

-- ---------------------------------------------------------------- Баффы
local LIST_ROWS = 10

local function buildBuffs()
  local panel, sub = newPage("Баффы", "Баффы",
    "Значок сверху по центру, когда свой долгий бафф заканчивается или пропал. Клик по значку — наложить заново\n"
    .. "(вне боя). Баффы запоминаются сами: наложите на себя свой бафф на 5 минут и дольше.\n"
    .. "Пока эта страница открыта, значки видны для примера.")

  local a = checkbox(panel, sub, "buffs", "Напоминать о своих баффах", nil, true)
  local thr = stepper(panel, a, "Напомнить за",
    function() return ns.db().buffThreshold end,
    function(dir)
      local d = ns.db()
      local idx = 1
      for i, v in ipairs(THRESHOLDS) do if v <= d.buffThreshold then idx = i end end
      idx = math.max(1, math.min(#THRESHOLDS, idx + dir))
      d.buffThreshold = THRESHOLDS[idx]
    end,
    function(v) return ns.fmtTime(v) end)
  thr:ClearAllPoints()
  thr:SetPoint("TOPLEFT", a, "BOTTOMLEFT", 4, -12)
  a = checkbox(panel, thr, "buffMissing", "Показывать и пропавшие баффы",
    "Бафф уже спал или персонаж умер — серый значок с надписью «нет», пока не наложите заново.", true)
  a = checkbox(panel, a, "buffSound", "Звук, когда бафф пора обновить")

  soundPicker(panel, a, "buffSoundKey")

  local move = button(panel, "Переместить значки", 160)
  move:SetPoint("TOPLEFT", a, "BOTTOMLEFT", 4, -12)
  move:SetScript("OnClick", function() if ns.moveBuffs then ns.moveBuffs(true) end end)
  tooltip(move, "Настройки закроются, над значками появится рамка: тяните её мышью.\n"
    .. "Правая кнопка мыши по рамке — готово. То же — команда /sglow move.")
  local home = button(panel, "На место", 100)
  home:SetPoint("LEFT", move, "RIGHT", 8, 0)
  home:SetScript("OnClick", function() if ns.resetBuffPos then ns.resetBuffPos() end end)
  tooltip(home, "Вернуть значки сверху по центру, под таймер PvP.")
  onRefresh(panel, function(d) home:SetEnabled(type(d.buffPos) == "table") end)

  local head = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  head:SetPoint("TOPLEFT", move, "BOTTOMLEFT", 0, -16)
  head:SetText("Баффы этого персонажа")
  local empty = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  empty:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -8)
  empty:SetJustifyH("LEFT")
  empty:SetText("Пока ни одного. Наложите на себя свой долгий бафф — он появится здесь.")

  local rows = {}
  local prevRow = head
  for i = 1, LIST_ROWS do
    local r = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    r:SetSize(24, 24)
    r:SetPoint("TOPLEFT", prevRow, "BOTTOMLEFT", i == 1 and -2 or 0, i == 1 and -6 or 0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(18, 18)
    r.icon:SetPoint("LEFT", r, "RIGHT", 2, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.text = r:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.forget = button(panel, "Забыть", 70)
    r.forget:SetHeight(20)
    r.forget:SetPoint("LEFT", r, "RIGHT", 260, 0)
    r:SetScript("OnClick", function(self)
      local e = self.name and ns.char().known[self.name]
      if e then e.off = not self:GetChecked() or nil end
      ns.apply()
    end)
    r.forget:SetScript("OnClick", function() if r.name then ns.forgetBuff(r.name) end end)
    tooltip(r.forget, "Убрать из списка. Если наложить бафф снова, он запомнится заново.")
    rows[i] = r
    prevRow = r
  end

  local more = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
  more:SetPoint("TOPLEFT", prevRow, "BOTTOMLEFT", 4, -4)
  onRefresh(panel, function()
    local list = ns.knownBuffs and ns.knownBuffs() or {}
    empty:SetShown(#list == 0)
    more:SetShown(#list > LIST_ROWS)
    more:SetText("и ещё " .. (#list - LIST_ROWS) .. " — забудьте ненужные, чтобы увидеть остальные")
    for i, r in ipairs(rows) do
      local it = list[i]
      r.name = it and it.name
      r:SetShown(it ~= nil)
      r.forget:SetShown(it ~= nil)
      if it then
        r:SetChecked(not it.e.off)
        r.icon:SetTexture(it.e.icon)
        r.text:SetText(it.name)
      end
    end
  end)
  return finish(panel, "buffs")
end

-- ---------------------------------------------------------------- регистрация
local pages = {}

ns.settingsRefresh = function()
  for _, p in ipairs(pages) do if p:IsVisible() then p.refresh() end end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event)
  if event == "PLAYER_REGEN_ENABLED" then -- /statusglow в бою: открыть после боя
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    if ns.openSettings then ns.openSettings() end
    return
  end
  self:UnregisterEvent("PLAYER_LOGIN")
  local S = _G.Settings
  if S and S.RegisterCanvasLayoutCategory and S.RegisterAddOnCategory then
    local ok = pcall(function()
      local main = buildMain()
      pages[#pages + 1] = main
      mainCategory = S.RegisterCanvasLayoutCategory(main, "StatusGlow")
      for _, build in ipairs({ buildPvP, buildBuffs }) do
        local p = build()
        pages[#pages + 1] = p
        if S.RegisterCanvasLayoutSubcategory then
          S.RegisterCanvasLayoutSubcategory(mainCategory, p, p.name)
        end
      end
      S.RegisterAddOnCategory(mainCategory)
    end)
    if not ok then mainCategory = nil end
  elseif InterfaceOptions_AddCategory then
    legacyMain = buildMain()
    pages[#pages + 1] = legacyMain
    InterfaceOptions_AddCategory(legacyMain)
    for _, build in ipairs({ buildPvP, buildBuffs }) do
      local p = build()
      p.parent = "StatusGlow"
      pages[#pages + 1] = p
      InterfaceOptions_AddCategory(p)
    end
  end
end)

-- открыть настройки; false — страницы нет (нет API или регистрация не удалась)
ns.openSettings = function()
  if InCombatLockdown and InCombatLockdown() and (mainCategory or legacyMain) then
    ns.say("настройки откроются после боя")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    return true
  end
  local S = _G.Settings
  if mainCategory and S and S.OpenToCategory then
    S.OpenToCategory(mainCategory:GetID())
    return true
  end
  if legacyMain and InterfaceOptionsFrame_OpenToCategory then
    InterfaceOptionsFrame_OpenToCategory(legacyMain)
    InterfaceOptionsFrame_OpenToCategory(legacyMain) -- старый клиент с первого раза не прокручивает к странице
    return true
  end
  return false
end
