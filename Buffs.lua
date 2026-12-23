-- StatusGlow, модуль баффов: свой долгий бафф заканчивается или пропал — значок сверху по центру,
-- клик по значку накладывает бафф заново.
--
-- Баффы запоминаются сами: аура на персонаже, наложенная им самим, длительностью от 5 минут,
-- из заклинания в его книге (еда, эликсиры и свитки не попадают). Список — на персонажа.
--
-- Движок Forever в бою может прятать данные аур (секретные значения). Поэтому ауры читаются
-- только вне боя, а в бою отсчёт идёт по запомненному времени окончания. Кнопки для клика —
-- защищённые (SecureActionButton): двигать их можно только вне боя, в бою они скрыты.
local _, ns = ...

ns.defaults(
  { buffs = true, buffThreshold = 60, buffMissing = true, buffSound = true, buffSoundKey = "MAP_PING",
    buffPos = false }, -- { x, y }: верх ряда значков от центра экрана; false — сверху по центру, под таймером PvP
  { known = {}, knownOrder = 0 })

local MIN_DURATION = 300  -- баффы короче не запоминаем
local ICON = 32
local GAP = 8
local MAX = 10            -- кнопок в пуле
local TICK = 0.25
local RESCAN = 2          -- вне боя: перечитать ауры не реже раза в 2 с (на случай пропущенного UNIT_AURA)
local QUIET_AFTER_LOAD = 5
local TIMER_GAP = 20      -- отступ под таймером PvP, если он показан

local say, secret = ns.say, ns.secret

-- ---------------------------------------------------------------- заклинания
local BANK = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
local SPELL_ITEM = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell or 1

-- знает ли персонаж заклинание (любой ранг в книге)
local function knows(id)
  if not id or secret(id) then return false end
  local sb = C_SpellBook
  local f = sb and (sb.IsSpellKnownOrInSpellBook or sb.IsSpellKnown)
  if f then
    local ok, res = pcall(f, id, BANK, false)
    return ok and res and true or false
  end
  if IsPlayerSpell then return IsPlayerSpell(id) and true or false end
  return true
end

-- название → ID старшего изученного ранга; один проход по книге заклинаний на все баффы
local function highestRanks(names)
  local res = {}
  local sb = C_SpellBook
  if not (sb and sb.GetNumSpellBookSkillLines and sb.GetSpellBookSkillLineInfo and sb.GetSpellBookItemType
    and sb.GetSpellBookItemName) then
    return res
  end
  pcall(function()
    for line = 1, sb.GetNumSpellBookSkillLines() do
      local li = sb.GetSpellBookSkillLineInfo(line)
      if li and not li.isGuild then
        for slot = li.itemIndexOffset + 1, li.itemIndexOffset + li.numSpellBookItems do
          local itemType, _, sid = sb.GetSpellBookItemType(slot, BANK)
          if itemType == SPELL_ITEM and sid then
            local name = sb.GetSpellBookItemName(slot, BANK)
            if name and names[name] and not res[name]
              and not (sb.IsSpellBookItemLowRank and sb.IsSpellBookItemLowRank(slot, BANK)) then
              res[name] = sid
            end
          end
        end
      end
    end
  end)
  return res
end

-- ---------------------------------------------------------------- ауры
local function aurasSecret()
  local cs = C_Secrets
  if not (cs and cs.HasSecretRestrictions and cs.HasSecretRestrictions()) then return false end
  return cs.ShouldAurasBeSecret and cs.ShouldAurasBeSecret() or false
end

local function forEachBuff(fn)
  if AuraUtil and AuraUtil.ForEachAura then
    AuraUtil.ForEachAura("player", "HELPFUL", nil, function(a) fn(a) end, true)
  elseif C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    for i = 1, 255 do
      local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
      if not a then break end
      fn(a)
    end
  end
end

local seen = {}  -- название → { exp, dur, mod } по последнему удачному чтению аур
local scanned    -- хотя бы одно удачное чтение было: до него «пропавших» не показываем
local lastScan = 0
local rt = {}    -- название → { usable, castId } — по книге заклинаний, не сохраняется
local dirty = true -- надо переложить кнопки для клика (вне боя)
local spellsDirty = true -- пересчитать rt на ближайшем тике (SPELLS_CHANGED бывает часто)
local ignore = {} -- «Забыть», пока висит та же аура: название → её exp; не запоминать заново до нового наложения

local function learn(name, sid, icon)
  local c = ns.char()
  c.knownOrder = c.knownOrder + 1
  c.known[name] = { id = sid, icon = icon, order = c.knownOrder }
  spellsDirty = true
  say("запомнил бафф «" .. name .. "» — напомню, когда будет заканчиваться")
  if ns.settingsRefresh then ns.settingsRefresh() end
end

local scanInfo = "ещё не было" -- итог последнего чтения, для /sglow debug

-- прочитать ауры игрока; false — данные сейчас скрыты (тогда остаётся прошлое чтение).
-- Отдельная аура может быть секретной всегда (так помечены некоторые заклинания) — из-за неё
-- не бросаем всё чтение: для такой ауры оставляем прошлые данные.
local function scan()
  if aurasSecret() then
    scanInfo = "ауры скрыты (ShouldAurasBeSecret)"
    return false
  end
  local found, toLearn = {}, {}
  local hidden = 0 -- аур, у которых не прочитать даже название
  local canLearn = ns.db().buffs and not InCombatLockdown()
  local ok, err = pcall(forEachBuff, function(a)
    local name = a.name
    if secret(name) then hidden = hidden + 1; return end
    if not name then return end
    local exp, dur, src, sid, mod = a.expirationTime, a.duration, a.sourceUnit, a.spellId, a.timeMod
    if secret(exp) or secret(dur) or secret(mod) then
      found[name] = seen[name] or { exp = 0, dur = 0, mod = 1 } -- бафф есть, срок не прочитать
      return
    end
    found[name] = { exp = exp or 0, dur = dur or 0, mod = (mod and mod > 0) and mod or 1 }
    if canLearn and not secret(src) and not secret(sid) and src == "player" and dur and dur >= MIN_DURATION
      and sid and not ns.char().known[name] and ignore[name] ~= (exp or 0) and knows(sid) then
      toLearn[#toLearn + 1] = { name, sid, a.icon }
    end
  end)
  if not ok then
    scanInfo = "ошибка: " .. tostring(err)
    return false
  end
  -- есть ауры без названия: запомненный бафф может быть среди них — не объявлять его пропавшим
  if hidden > 0 then
    for name in pairs(ns.char().known) do
      if not found[name] and seen[name] then found[name] = seen[name] end
    end
  end
  seen = found
  scanned = true
  lastScan = GetTime()
  local n = 0
  for _ in pairs(found) do n = n + 1 end
  scanInfo = string.format("успешно, аур %d%s", n, hidden > 0 and (", скрытых " .. hidden) or "")
  -- «Забыть» действует, пока висит та же аура; новое наложение (другой exp) или её конец снимают запрет
  for name, exp in pairs(ignore) do
    if not found[name] or found[name].exp ~= exp then ignore[name] = nil end
  end
  for _, l in ipairs(toLearn) do learn(l[1], l[2], l[3]) end
  return true
end

-- знает ли персонаж каждый запомненный бафф и каким рангом его кастовать
local function refreshSpells()
  local names = {}
  for name in pairs(ns.char().known) do names[name] = true end
  local ranks = highestRanks(names)
  rt = {}
  for name, e in pairs(ns.char().known) do
    rt[name] = { usable = knows(e.id) or ranks[name] ~= nil, castId = ranks[name] or e.id }
  end
  spellsDirty = false
  dirty = true
end

local function ordered()
  local list = {}
  for name, e in pairs(ns.char().known) do list[#list + 1] = { name = name, e = e } end
  table.sort(list, function(a, b) return (a.e.order or 0) < (b.e.order or 0) end)
  return list
end
ns.knownBuffs = ordered

-- состояние баффа: nil — всё в порядке; "low", секунд — заканчивается; "missing" — нет
local function state(name, now, thr)
  local a = seen[name]
  if not a then return "missing" end
  if a.exp == 0 then return nil end
  local left = (a.exp - now) / a.mod
  if left <= 0 then return "missing" end -- закончился, пока ауры не читались (в бою)
  -- порог не больше половины полной длительности: иначе 5-минутный бафф «заканчивается» сразу после наложения
  if a.dur > 0 then thr = math.min(thr, a.dur / 2) end
  if left < thr then return "low", left end
end

-- ---------------------------------------------------------------- значки (обычные фреймы)
local row = CreateFrame("Frame", nil, UIParent)
row:SetSize(1, ICON)
row:SetFrameStrata("HIGH")
row:EnableMouse(false)

local icons = {}
local function iconFrame(i)
  local f = icons[i]
  if f then return f end
  f = CreateFrame("Frame", nil, row)
  f:SetSize(ICON, ICON)
  f:EnableMouse(false)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", -1, 1)
  bg:SetPoint("BOTTOMRIGHT", 1, -1)
  bg:SetColorTexture(0, 0, 0, 0.85)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetAllPoints()
  f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.text:SetPoint("TOP", f, "BOTTOM", 0, -2)
  local font = GameFontNormal and GameFontNormal:GetFont()
  if font then f.text:SetFont(font, 12, "OUTLINE") end
  icons[i] = f
  return f
end

-- ---------------------------------------------------------------- кнопки для клика (защищённые)
-- Контейнер скрывает драйвер видимости: в бою кнопок нет (там их нельзя двигать), вне боя — есть.
-- Кнопки якорятся к UIParent по координатам значков, а не к самим значкам: иначе значки
-- тоже стали бы защищёнными и не могли бы сдвигаться в бою.
local clicks, overlays, overlaysTried
local layoutSig, appliedSig

local function tooltipFor(btn)
  local name = btn.sgName
  if not name then return end
  local e = ns.char().known[name]
  GameTooltip:SetOwner(btn, "ANCHOR_BOTTOM")
  local r = rt[name]
  local id = (r and r.castId) or (e and e.id) -- ранг, который кастует клик
  local ok = id and GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, id)
  if not ok then GameTooltip:SetText(name) end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Клик — наложить заново", 0.5, 1, 0.5)
  GameTooltip:Show()
end

local function buildOverlays()
  clicks = CreateFrame("Frame", "StatusGlowBuffClicks", UIParent, "SecureHandlerStateTemplate")
  clicks:SetAllPoints(UIParent)
  clicks:SetFrameStrata("HIGH")
  RegisterStateDriver(clicks, "visibility", "[combat] hide; show")
  overlays = {}
  for i = 1, MAX do
    local b = CreateFrame("Button", "StatusGlowBuffClick" .. i, clicks, "SecureActionButtonTemplate")
    b:SetSize(ICON, ICON)
    b:SetFrameLevel(row:GetFrameLevel() + 10)
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false) -- каст на отпускание, что бы ни стояло в ActionButtonUseKeyDown
    b:SetAttribute("type", "spell")
    b:SetAttribute("unit", "player")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.25)
    b:SetScript("OnEnter", tooltipFor)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    overlays[i] = b
  end
end

-- шаблоны защищённых кнопок могут отличаться в Forever: без кнопок значки всё равно работают
local function createOverlays()
  if overlaysTried or InCombatLockdown() then return end
  overlaysTried = true
  local ok, err = pcall(buildOverlays)
  if not ok then
    overlays = nil
    say("кнопки для клика не созданы: " .. tostring(err))
  end
end

-- переложить кнопки под показанные значки; только вне боя
local function applyOverlays(shown)
  if not overlays or InCombatLockdown() then return end
  local scale = UIParent:GetEffectiveScale()
  local w, h = UIParent:GetWidth(), UIParent:GetHeight()
  local complete = true
  for i, b in ipairs(overlays) do
    local item = shown[i]
    local f = icons[i]
    local cx, cy
    if item and f and not item.noClick then cx, cy = f:GetCenter() end
    if cx then
      local s = f:GetEffectiveScale() / scale
      b:ClearAllPoints()
      -- от верха по центру, как и значки: при смене ширины окна кнопки едут вместе с ними
      b:SetPoint("CENTER", UIParent, "TOP", cx * s - w / 2, cy * s - h)
      b.sgName = item.name
      local r = rt[item.name]
      b:SetAttribute("spell", (r and r.castId) or item.name)
      b:Show()
    else
      if item and not item.noClick then complete = false end -- значок ещё не разложен: попробуем на следующем тике
      b.sgName = nil
      b:Hide()
    end
  end
  if not complete then return end
  appliedSig = layoutSig
  dirty = false
end

-- ---------------------------------------------------------------- перемещение ряда
-- /sglow move или кнопка в настройках: рамка-ручка поверх ряда, тянуть мышью, ПКМ — готово. Только вне боя.
local moving
local mover = CreateFrame("Frame", nil, UIParent)
mover:SetFrameStrata("DIALOG")
mover:SetSize(220, ICON + 20)
mover:SetMovable(true)
mover:SetClampedToScreen(true)
mover:EnableMouse(true)
mover:RegisterForDrag("LeftButton")
mover:Hide()
do
  local bg = mover:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.64, 0.21, 0.93, 0.3)
  local hint = mover:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  hint:SetPoint("TOP", mover, "BOTTOM", 0, -4) -- под рамкой: у верхнего края над ней не видно
  hint:SetText("Значки баффов: тяните мышью. ПКМ — готово")
end

local function timerOffset()
  return (ns.pvpTimer and ns.pvpTimer:IsShown()) and -TIMER_GAP or 0
end

-- после смены разрешения или масштаба ряд не должен уйти за край экрана
local function rowAnchor(off)
  local pos = ns.db().buffPos
  if type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" then
    local hw, hh = UIParent:GetWidth() / 2, UIParent:GetHeight() / 2
    local x = math.max(-hw + ICON, math.min(hw - ICON, pos.x))
    local y = math.max(-hh + ICON + 20, math.min(hh, pos.y))
    return "TOP", UIParent, "CENTER", x, y
  end
  return "TOP", ns.top, "TOP", 0, off
end

local function placeMover()
  mover:ClearAllPoints()
  mover:SetPoint(rowAnchor(timerOffset()))
end

local update -- ниже

function ns.moveBuffs(on)
  if on and InCombatLockdown() then
    say("в бою значки не двигаются — после боя")
    return
  end
  moving = on and true or nil
  if moving then
    placeMover()
    -- настройки закрываем штатно (с вопросом о неприменённых изменениях игры); рамка и так поверх них
    if SettingsPanel and SettingsPanel:IsShown() and SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel, true) end
  end
  mover:SetShown(moving == true)
  dirty = true
  update()
end

function ns.resetBuffPos()
  ns.db().buffPos = false
  if moving then placeMover() end
  dirty = true
  update()
  if ns.settingsRefresh then ns.settingsRefresh() end
end

local function dragDone(self)
  if not self.dragging then return end
  self.dragging = nil
  self:StopMovingOrSizing()
  local cx, cy = UIParent:GetCenter()
  local x, top = self:GetCenter(), self:GetTop()
  if x and top and cx then
    local k = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
    ns.db().buffPos = { x = math.floor(x * k - cx + 0.5), y = math.floor(top * k - cy + 0.5) }
  end
  placeMover()
  dirty = true
  update()
  if ns.settingsRefresh then ns.settingsRefresh() end
end

mover:SetScript("OnDragStart", function(self) self.dragging = true; self:StartMoving() end)
mover:SetScript("OnDragStop", dragDone)
mover:SetScript("OnHide", dragDone) -- бой начался посреди перетаскивания: отпустить и запомнить место
mover:SetScript("OnMouseUp", function(_, btn) if btn == "RightButton" then ns.moveBuffs(false) end end)

-- ---------------------------------------------------------------- обновление
local preview, previewUntil
local quietUntil = math.huge
local prev = {} -- название → прошлое состояние (для сигнала)

function update()
  if not ns.ready() then return end
  local db = ns.db()
  local now = GetTime()
  if previewUntil and now >= previewUntil then previewUntil = nil end
  local inCombat = InCombatLockdown()
  if spellsDirty then refreshSpells() end
  -- ауры читаем и в бою: если движок их прячет, scan() вернёт false и останется прошлое чтение
  if now - lastScan >= RESCAN then scan() end

  local shown = {}
  local thr = db.buffThreshold
  local sample = preview or previewUntil or moving
  local alertNow = false
  if (db.buffs or moving) and (scanned or sample) and not UnitIsDeadOrGhost("player") then
    for _, it in ipairs(ordered()) do
      local r = rt[it.name]
      if not it.e.off and (not r or r.usable) and #shown < MAX then
        local st, left
        if sample then
          st, left = "low", 45
        else
          st, left = state(it.name, now, thr)
          if st == "missing" and not db.buffMissing then st = nil end
        end
        -- пример (настройки, test) не кликается: иначе клик по примеру по-настоящему кастует бафф
        if st then shown[#shown + 1] = { name = it.name, icon = it.e.icon, st = st, left = left, noClick = sample } end
        if not sample then
          if st and not prev[it.name] and now >= quietUntil then alertNow = true end
          prev[it.name] = st
        end
      end
    end
  end
  if moving and #shown == 0 then -- нечего показать для примера — знак вопроса, чтобы было что двигать
    shown[1] = { name = "?", icon = 134400, st = "low", left = 45, noClick = true }
  end
  if alertNow and db.buffSound then ns.playSound(ns.db().buffSoundKey) end

  -- ряд значков: куда переместили, иначе под таймером PvP (если он показан), по центру
  local off = timerOffset()
  if #shown > 0 then ns.placeTop() end
  row:ClearAllPoints()
  if moving then row:SetPoint("TOP", mover, "TOP", 0, 0) else row:SetPoint(rowAnchor(off)) end
  local total = #shown * ICON + math.max(0, #shown - 1) * GAP
  if moving then mover:SetWidth(math.max(220, total + 16)) end
  local pos = db.buffPos
  local parts = { off, sample and "s" or "", type(pos) == "table" and ((pos.x or 0) .. "," .. (pos.y or 0)) or "-" }
  for i, item in ipairs(shown) do
    local f = iconFrame(i)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", row, "TOP", -total / 2 + (i - 1) * (ICON + GAP), 0)
    f.icon:SetTexture(item.icon)
    f.icon:SetDesaturated(item.st == "missing")
    f.icon:SetAlpha(item.st == "missing" and 0.75 or 1)
    if item.st == "missing" then
      f.text:SetText("нет")
      f.text:SetTextColor(1, 0.45, 0.45)
    else
      f.text:SetText(ns.fmtTime(item.left))
      f.text:SetTextColor(1, 0.85, 0.35)
    end
    f:Show()
    parts[#parts + 1] = item.name
  end
  for i = #shown + 1, #icons do icons[i]:Hide() end
  row:SetShown(#shown > 0)

  local _, topY = ns.top:GetCenter()
  parts[#parts + 1] = math.floor((topY or 0) + 0.5)
  parts[#parts + 1] = math.floor(UIParent:GetWidth() + 0.5) .. "x" .. math.floor(UIParent:GetHeight() + 0.5)
  layoutSig = table.concat(parts, "|")
  if not inCombat and (dirty or layoutSig ~= appliedSig) then applyOverlays(shown) end
end

-- ---------------------------------------------------------------- диагностика
local call = ns.call

local function dump()
  local cs = C_Secrets
  say("Баффы: ауры секретны сейчас = " .. tostring(aurasSecret())
    .. "; ShouldAurasBeSecret() = " .. ((cs and cs.ShouldAurasBeSecret) and call(cs.ShouldAurasBeSecret) or "нет функции")
    .. "; AuraUtil.ForEachAura: " .. ((AuraUtil and AuraUtil.ForEachAura) and "есть" or "нет")
    .. "; последнее чтение: " .. scanInfo .. string.format(" (%.0f с назад)", GetTime() - lastScan)
    .. "; кнопки: " .. (overlays and "есть" or "нет"))
  local now, thr = GetTime(), ns.db().buffThreshold
  local list = ordered()
  if #list == 0 then say("запомненных баффов нет") end
  for _, it in ipairs(list) do
    local r = rt[it.name] or {}
    local a = seen[it.name]
    local st = state(it.name, now, thr)
    say(string.format("«%s» id %s → каст %s, знаю: %s%s; осталось: %s; состояние: %s",
      it.name, tostring(it.e.id), tostring(r.castId), tostring(r.usable), it.e.off and " (выкл)" or "",
      a and (a.exp == 0 and "без срока" or ns.fmtTime(math.max(0, (a.exp - now) / a.mod))) or "нет",
      tostring(st or "ок")))
    if C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
      local ok, d = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", it.name, "HELPFUL")
      local txt = not ok and ("ошибка " .. tostring(d)) or not d and "нет"
        or (secret(d.expirationTime) and "срок секретный")
        or (d.expirationTime == 0 and "без срока" or ns.fmtTime(math.max(0, d.expirationTime - now)))
      say("   напрямую из API: " .. txt)
    end
  end
end

-- ---------------------------------------------------------------- модуль
local function init()
  createOverlays()
  refreshSpells()
  scan()
end

ns.module({
  name = "buffs",
  init = init,
  apply = function()
    if moving then placeMover() end -- «Сбросить» в настройках во время перемещения
    dirty = true
    update()
  end,
  setPreview = function(page, on)
    if page ~= "buffs" then return end
    preview = on and true or nil
    dirty = true
    update()
  end,
  test = function()
    previewUntil = GetTime() + 5
    if ns.db().buffSound then ns.playSound(ns.db().buffSoundKey) end
    dirty = true
    update()
  end,
  debug = dump,
})

-- забыть один бафф (из настроек) или все (/statusglow forget)
function ns.forgetBuff(name)
  local c = ns.char()
  if name then
    ignore[name] = seen[name] and seen[name].exp or nil
    c.known[name] = nil
    rt[name], prev[name] = nil, nil
  else
    for n in pairs(c.known) do ignore[n] = seen[n] and seen[n].exp or nil end
    c.known = {}
    rt, prev = {}, {}
  end
  dirty = true
  update()
  if ns.settingsRefresh then ns.settingsRefresh() end
end

ns.command("move", "переместить значки баффов мышью (ПКМ — готово); move reset — на место", function(arg)
  if arg == "reset" then
    ns.resetBuffPos()
    say("значки баффов — снова сверху по центру")
  else
    ns.moveBuffs(not moving)
  end
end)

ns.command("forget", "забыть все запомненные баффы этого персонажа", function()
  ns.forgetBuff()
  say("запомненные баффы забыты: наложите бафф заново, и он снова появится в списке")
end)

-- ---------------------------------------------------------------- события и опрос
local driver = CreateFrame("Frame")
local acc = 0
driver:SetScript("OnUpdate", function(_, elapsed)
  acc = acc + elapsed
  if acc >= TICK then
    acc = 0
    update()
  end
end)

driver:SetScript("OnEvent", function(_, event, unit)
  if not ns.ready() then return end
  if event == "UNIT_AURA" and unit ~= "player" then return end
  if event == "PLAYER_LEAVING_WORLD" then
    quietUntil = math.huge
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then
    quietUntil = GetTime() + QUIET_AFTER_LOAD
  end
  if event == "PLAYER_REGEN_DISABLED" then
    if moving then ns.moveBuffs(false) end -- бой: ручку убираем
    return
  end
  if event == "PLAYER_REGEN_ENABLED" then
    createOverlays() -- если вход в игру пришёлся на бой
    dirty = true
  end
  if event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_SKILL_LINE" or event == "PLAYER_ENTERING_WORLD" then
    spellsDirty = true -- пересчёт на ближайшем тике: SPELLS_CHANGED бывает пачками
  end
  if event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then dirty = true end
  scan()
  update()
end)

for _, e in ipairs({
  "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "SPELLS_CHANGED",
  "LEARNED_SPELL_IN_SKILL_LINE", "ADDON_RESTRICTION_STATE_CHANGED", "PLAYER_DEAD", "PLAYER_UNGHOST", "PLAYER_ALIVE",
  "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED",
}) do
  pcall(driver.RegisterEvent, driver, e)
end
if not pcall(driver.RegisterUnitEvent, driver, "UNIT_AURA", "player") then
  pcall(driver.RegisterEvent, driver, "UNIT_AURA")
end
