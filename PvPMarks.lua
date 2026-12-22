-- StatusGlow, метки «PvP» над головами: на полоске здоровья (табличке) моба или игрока, удар по которому
-- (или помощь которому) включит PvP. Видно заранее, без выбора цели.
-- Рядом с квестовым значком (меч / мешочек QuestList, CatQuest Codex: 20×20, BOTTOM к TOP таблички) — справа от него;
-- значка нет — по центру над табличкой.
-- Правила: таблички игры только читаем, метка — наш кадр с родителем-табличкой; запретные таблички не трогаем;
-- у игрока PvP уже включён или идёт поле боя / арена — меток нет. Видно, только пока видны таблички:
-- вне боя — при включённой настройке игры «Всегда показывать индикаторы здоровья».
local _, ns = ...

ns.defaults({
  plateMarks = true, -- метка «PvP» над мобами и игроками; что метить — те же галочки warnAttack / warnAssist
})

local TICK = 0.3      -- опрос видимых табличек: флаг моба, свой флаг, квестовый значок рядом
local MAX_PLATES = 40
local LIFT = 2        -- над верхним краем таблички, как у квестовых значков
local QUEST_ICON = 20 -- высота квестового значка, по ней выравниваем по вертикали
local PREPARE = 8     -- кадров заранее, вне боя

local secret = ns.secret

-- ---------------------------------------------------------------- что метить
-- true — метить; false/nil — нет; второе значение — секретный флаг (метка показывается через SetAlphaFromBoolean)
local function want(unit)
  local d = ns.db()
  local dead = UnitIsDeadOrGhost(unit)
  if secret(dead) or dead then return end
  local attack = UnitCanAttack("player", unit)
  if secret(attack) then return end
  if attack then
    if not d.warnAttack then return end
  else
    if not d.warnAssist then return end
    local isPlayer, assist = UnitIsPlayer(unit), UnitCanAssist("player", unit)
    if secret(isPlayer) or secret(assist) or not (isPlayer and assist) then return end
  end
  local pvp = UnitIsPVP(unit)
  if secret(pvp) then return true, pvp end
  if pvp then return true end
  local ffa = UnitIsPVPFreeForAll and UnitIsPVPFreeForAll(unit)
  if secret(ffa) then return end
  return ffa and true or nil
end

-- ---------------------------------------------------------------- метки
local pool, marks = {}, {} -- свободные кадры; [табличка] = метка

local function color()
  local d = ns.db()
  return d.r + (1 - d.r) * 0.35, d.g + (1 - d.g) * 0.35, d.b + (1 - d.b) * 0.35 -- как текст таймера
end

local function newMark()
  local f = CreateFrame("Frame")
  f:EnableMouse(false) -- клик по мобу не съедаем
  f:Hide()
  local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  local font = GameFontNormal and GameFontNormal:GetFont()
  if font then t:SetFont(font, 12, "OUTLINE") end
  t:SetText("PvP")
  t:SetPoint("CENTER")
  f.text = t
  f:SetSize(math.max(t:GetStringWidth(), 20) + 2, 14)
  return f
end

-- квестовый значок другого аддона на этой табличке: показан, одна точка BOTTOM → TOP таблички
-- (дети таблички, их видимость и точки бывают секретными — такого ребёнка пропускаем)
local function isQuestIcon(c, plate, own)
  if secret(c) or c == own then return false end
  local shown = c:IsShown()
  if secret(shown) or not shown then return false end
  local n = c:GetNumPoints()
  if secret(n) or n ~= 1 then return false end
  local p, rel, rp = c:GetPoint(1)
  if secret(p) or secret(rel) or secret(rp) then return false end
  return p == "BOTTOM" and rel == plate and rp == "TOP"
end

local function questIcon(plate, own)
  local ok, kids = pcall(function() return { plate:GetChildren() } end)
  if not ok then return end
  for _, c in ipairs(kids) do
    local okC, yes = pcall(isQuestIcon, c, plate, own)
    if okC and yes then return c end
  end
end

local function place(f, plate)
  local icon = questIcon(plate, f)
  local okW, w = pcall(function() return icon and icon:GetWidth() or 0 end)
  if not okW or secret(w) then w = QUEST_ICON end
  local key = icon and w or 0
  if f.placed == key then return end
  f.placed = key
  f:ClearAllPoints()
  if icon then
    f:SetPoint("BOTTOMLEFT", plate, "TOP", w / 2 + 2, LIFT + (QUEST_ICON - f:GetHeight()) / 2)
  else
    f:SetPoint("BOTTOM", plate, "TOP", 0, LIFT)
  end
end

local function attach(plate, hidden)
  local f = marks[plate]
  if not f then
    f = table.remove(pool) or newMark()
    marks[plate] = f
    f:SetParent(plate)
    f.placed = nil
  end
  f.text:SetTextColor(color())
  if hidden ~= nil then
    -- флаг моба скрыт движком: показ решает движок; не вышло — не показываем
    if not pcall(f.text.SetAlphaFromBoolean, f.text, hidden, 1, 0) then f.text:SetAlpha(0) end
  else
    f.text:SetAlpha(1)
  end
  place(f, plate)
  f:Show()
end

local function detach(plate)
  local f = marks[plate]
  if not f then return end
  marks[plate] = nil
  f:Hide()
  f:ClearAllPoints()
  f:SetParent(UIParent)
  pool[#pool + 1] = f
end

-- табличка юнита; запретные не берём
local function plateOf(unit)
  local NP = C_NamePlate
  if not (NP and NP.GetNamePlateForUnit) then return end
  local ok, plate = pcall(NP.GetNamePlateForUnit, unit, issecure and issecure() or false)
  if not ok or type(plate) ~= "table" or secret(plate) then return end
  local okF, forbidden = pcall(function() return plate.IsForbidden and plate:IsForbidden() end)
  if not okF or secret(forbidden) or forbidden then return end
  return plate
end

local function update()
  if not ns.ready() then return end
  local seen = {}
  local okOff, off = pcall(ns.pvpMarksOff)
  if ns.db().plateMarks and okOff and not off then
    for i = 1, MAX_PLATES do
      local unit = "nameplate" .. i
      local ok, exists = pcall(UnitExists, unit)
      if ok and exists == true then
        local plate = plateOf(unit)
        if plate then
          local okW, on, hidden = pcall(want, unit)
          if okW and on then
            seen[plate] = true
            local okA, err = pcall(attach, plate, hidden) -- сбой на одной табличке не мешает остальным
            if not okA then ns.pvpMarksError = err end
          end
        end
      end
    end
  end
  for plate in pairs(marks) do
    if not seen[plate] then detach(plate) end
  end
end

-- ---------------------------------------------------------------- модуль
local function dump()
  local n = 0
  for _ in pairs(marks) do n = n + 1 end
  local CV = C_CVar and C_CVar.GetCVar
  ns.say("метки PvP: " .. (ns.db().plateMarks and "вкл" or "выкл") .. "; показано " .. n
    .. "; nameplateShowAll = " .. (CV and ns.call(CV, "nameplateShowAll") or "?")
    .. "; nameplateShowEnemies = " .. (CV and ns.call(CV, "nameplateShowEnemies") or "?")
    .. "; nameplateShowFriends = " .. (CV and ns.call(CV, "nameplateShowFriends") or "?"))
  if ns.pvpMarksError then ns.say("последняя ошибка меток: " .. tostring(ns.pvpMarksError)) end
  if UnitExists("target") then
    ns.say("цель: UnitIsPVP = " .. ns.call("UnitIsPVP", "target")
      .. "; метка: " .. ns.call(want, "target"))
  end
  for i = 1, MAX_PLATES do
    local u = "nameplate" .. i
    if UnitExists(u) == true then
      local okS, hidden = pcall(function() return C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret(u) end)
      ns.say(u .. " " .. ns.call("UnitName", u) .. ": UnitIsPVP = " .. ns.call("UnitIsPVP", u)
        .. "; секретная личность = " .. (okS and tostring(hidden) or "?")
        .. "; метка: " .. ns.call(want, u))
    end
  end
end

local function safeUpdate()
  local ok, err = pcall(update)
  if not ok then ns.pvpMarksError = err end
end

ns.module({
  name = "pvpmarks",
  apply = safeUpdate,
  debug = dump,
})

local driver = CreateFrame("Frame")
local acc = 0
driver:SetScript("OnUpdate", function(_, elapsed)
  acc = acc + elapsed
  if acc >= TICK then
    acc = 0
    safeUpdate()
  end
end)
-- квестовые аддоны ставят и снимают свой значок через 0,3 с после события — сдвигаемся следом
local pending
local QUEST_EVENTS = { QUEST_LOG_UPDATE = true, UNIT_QUEST_LOG_CHANGED = true, QUEST_WATCH_UPDATE = true }
driver:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    for _ = #pool + 1, PREPARE do pool[#pool + 1] = newMark() end
  end
  if (QUEST_EVENTS[event] or event == "NAME_PLATE_UNIT_ADDED") and not pending and C_Timer then
    pending = true
    C_Timer.After(0.35, function() pending = false; safeUpdate() end)
  end
  safeUpdate()
end)
for _, e in ipairs({ "PLAYER_LOGIN", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
  "QUEST_LOG_UPDATE", "UNIT_QUEST_LOG_CHANGED", "QUEST_WATCH_UPDATE" }) do
  pcall(driver.RegisterEvent, driver, e)
end
