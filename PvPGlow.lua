-- PvPGlow: тонкая рамка по краю экрана, пока на персонаже PvP-флаг; таймер до снятия флага;
-- предупреждение у рамки цели, если действие по ней включит PvP. На полях боя и аренах выключено.
-- /pvpglow — настройки, /pvpglow help — команды.
local ADDON, ns = ...

local DEFAULTS = {
  r = 0.64, g = 0.21, b = 0.93, -- фиолетовый, как у эпических предметов
  alpha = 1,          -- яркость рамки, 0.2..1
  thickness = 2,      -- толщина в физических пикселях экрана
  glow = 16,          -- размытие внутрь от линии, физические пиксели; 0 — без него
  sound = true,       -- сигнал при включении флага
  timer = true,       -- «PvP 4:32» сверху по центру
  warnAttack = true,  -- «Атака включит PvP»: враждебная цель с PvP, у игрока PvP нет
  warnAssist = true,  -- «Помощь включит PvP»: дружественный игрок с PvP
}
ns.DEFAULTS = DEFAULTS

local FLAG_MS = 300000       -- флаг спадает через 5 минут после боя
local QUIET_AFTER_LOAD = 3   -- секунд после экрана загрузки без вспышки и звука
local FLASH_TIME = 0.6       -- одна вспышка рамки при включении флага
local TICK = 0.2             -- период опроса состояния (события в Forever могут отличаться)
local ALERT_SOUND = 8959     -- SOUNDKIT.RAID_WARNING

local db
function ns.db()
  if not db then
    if type(PvPGlowDB) ~= "table" then PvPGlowDB = {} end
    db = PvPGlowDB
    for k, v in pairs(DEFAULTS) do
      if db[k] == nil then db[k] = v end
    end
  end
  return db
end

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffa335eePvPGlow|r: " .. msg) end
ns.say = say

-- ---------------------------------------------------------------- рамка
local border = CreateFrame("Frame", nil, UIParent)
border:SetAllPoints(UIParent)
border:SetFrameStrata("FULLSCREEN_DIALOG")
border:EnableMouse(false)
border:Hide()

-- 4 стороны без наложений (иначе полупрозрачные места пересечения ярче):
-- верх и низ во всю ширину, боковые — между ними
local P = {}
for _, k in ipairs({ "top", "bottom", "left", "right" }) do
  P[k] = border:CreateTexture(nil, "OVERLAY")
end

-- размытие: полосы градиента от внутреннего края линии к середине экрана (под линией)
local G = {}
for _, k in ipairs({ "top", "bottom", "left", "right" }) do
  G[k] = border:CreateTexture(nil, "ARTWORK")
  G[k]:SetColorTexture(1, 1, 1, 1)
end
local GLOW_ALPHA = 0.45 -- непрозрачность градиента у линии относительно яркости рамки

local function at(tex, p1, x1, y1, p2, x2, y2)
  tex:ClearAllPoints()
  tex:SetPoint(p1, border, p1, x1, y1)
  if p2 then tex:SetPoint(p2, border, p2, x2, y2) end
end

-- размер физического пикселя в единицах рамки
local function pixel()
  if GetPhysicalScreenSize then
    local _, h = GetPhysicalScreenSize()
    if h and h > 0 then return 768 / h / border:GetEffectiveScale() end
  end
  return 1
end

local function layout()
  local d = ns.db()
  local px = pixel()
  local t = d.thickness * px
  at(P.top, "TOPLEFT", 0, 0, "TOPRIGHT", 0, 0);            P.top:SetHeight(t)
  at(P.bottom, "BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", 0, 0);   P.bottom:SetHeight(t)
  at(P.left, "TOPLEFT", 0, -t, "BOTTOMLEFT", 0, t);        P.left:SetWidth(t)
  at(P.right, "TOPRIGHT", 0, -t, "BOTTOMRIGHT", 0, t);     P.right:SetWidth(t)
  local g = d.glow * px
  at(G.top, "TOPLEFT", 0, -t, "TOPRIGHT", 0, -t);          G.top:SetHeight(g)
  at(G.bottom, "BOTTOMLEFT", 0, t, "BOTTOMRIGHT", 0, t);    G.bottom:SetHeight(g)
  at(G.left, "TOPLEFT", t, 0, "BOTTOMLEFT", t, 0);          G.left:SetWidth(g)
  at(G.right, "TOPRIGHT", -t, 0, "BOTTOMRIGHT", -t, 0);     G.right:SetWidth(g)
  for _, tex in pairs(G) do tex:SetShown(d.glow > 0) end
end

-- ---------------------------------------------------------------- надписи
local texts = CreateFrame("Frame", nil, UIParent)
texts:SetAllPoints(UIParent)
texts:SetFrameStrata("HIGH")
texts:EnableMouse(false)

local timerText = texts:CreateFontString(nil, "OVERLAY", "GameFontNormal")
timerText:Hide()

-- сверху по центру; если там виджет зоны (башни Восточных Чумных земель, Силитус) — под ним
local timerUnder
local function placeTimer()
  local w = UIWidgetTopCenterContainerFrame
  local under = (w and w:IsVisible() and (w:GetHeight() or 0) > 1) and w or nil
  if under == timerUnder and timerText:GetNumPoints() > 0 then return end
  timerUnder = under
  timerText:ClearAllPoints()
  if under then
    timerText:SetPoint("TOP", under, "BOTTOM", 0, -4)
  else
    timerText:SetPoint("TOP", UIParent, "TOP", 0, -8)
  end
end

local warnText = texts:CreateFontString(nil, "OVERLAY", "GameFontNormal")
warnText:Hide()

do
  local font = GameFontNormal and GameFontNormal:GetFont()
  if font then
    timerText:SetFont(font, 14, "OUTLINE")
    warnText:SetFont(font, 13, "OUTLINE")
  end
end

-- градиент: новый API (SetGradient с объектами цвета) и старый (SetGradientAlpha)
local function gradient(tex, orient, a, b)
  if CreateColor and tex.SetGradient and pcall(tex.SetGradient, tex, orient,
    CreateColor(a[1], a[2], a[3], a[4]), CreateColor(b[1], b[2], b[3], b[4])) then return end
  if tex.SetGradientAlpha then
    tex:SetGradientAlpha(orient, a[1], a[2], a[3], a[4], b[1], b[2], b[3], b[4])
  end
end

local function paint()
  local d = ns.db()
  for _, tex in pairs(P) do tex:SetColorTexture(d.r, d.g, d.b, d.alpha) end
  -- VERTICAL: первый цвет — низ, второй — верх; HORIZONTAL: первый — лево
  local on, off = { d.r, d.g, d.b, d.alpha * GLOW_ALPHA }, { d.r, d.g, d.b, 0 }
  gradient(G.top, "VERTICAL", off, on)
  gradient(G.bottom, "VERTICAL", on, off)
  gradient(G.left, "HORIZONTAL", on, off)
  gradient(G.right, "HORIZONTAL", off, on)
  -- текст светлее рамки, чтобы читался на любом фоне
  local r, g, b = d.r + (1 - d.r) * 0.35, d.g + (1 - d.g) * 0.35, d.b + (1 - d.b) * 0.35
  timerText:SetTextColor(r, g, b)
  warnText:SetTextColor(r, g, b)
end

-- над рамкой цели; стандартная рамка цели стоит у верхнего края экрана — тогда справа от неё
local warnMode
local function placeWarning()
  local tf = TargetFrame
  local mode = "screen"
  if tf and tf:IsVisible() and tf:GetTop() then
    local room = UIParent:GetTop() * UIParent:GetEffectiveScale() - tf:GetTop() * tf:GetEffectiveScale()
    -- над рамкой — только если есть место и баффы цели не растут вверх (Edit Mode «Баффы сверху»)
    mode = (room >= 24 * UIParent:GetEffectiveScale() and not tf.buffsOnTop) and "above" or "right"
  end
  if mode == warnMode then return end
  warnMode = mode
  warnText:ClearAllPoints()
  if mode == "above" then
    warnText:SetPoint("BOTTOM", tf, "TOP", 0, 2)
  elseif mode == "right" then
    warnText:SetPoint("LEFT", tf, "RIGHT", 4, 0)
  else
    warnText:SetPoint("TOP", UIParent, "TOP", 0, -30)
  end
end

-- ---------------------------------------------------------------- состояние
local function isFFA(unit) return UnitIsPVPFreeForAll and UnitIsPVPFreeForAll(unit) and true or false end

-- флаг на игроке; второе значение — «все против всех»
local function playerFlag()
  local ffa = isFFA("player")
  return (UnitIsPVP("player") or ffa) and true or false, ffa
end

local function inPvPInstance()
  local inInstance, kind = IsInInstance()
  return (inInstance and (kind == "pvp" or kind == "arena")) and true or false
end

-- секунд до снятия флага; nil — таймер не идёт (флаг включён вручную, вражеская зона и т. п.)
local function secondsLeft()
  if not GetPVPTimer then return end
  if GetPVPDesired and GetPVPDesired() then return end
  if IsPVPTimerRunning and not IsPVPTimerRunning() then return end
  local ms = GetPVPTimer()
  if type(ms) ~= "number" or ms <= 0 or ms > FLAG_MS + 500 then return end
  return ms / 1000
end

local function timerString(ffa)
  if ffa then return "FFA PvP" end
  local s = secondsLeft()
  if not s then return "PvP" end
  s = math.ceil(s)
  return string.format("PvP %d:%02d", math.floor(s / 60), s % 60)
end

-- Forever — движок современного клиента: часть Unit-функций может вернуть «секретное» значение,
-- проверка которого на истинность — ошибка Lua. Такие цели пропускаем.
local function secret(v) return issecretvalue and issecretvalue(v) or false end

local function identityHidden(unit)
  local cs = C_Secrets
  return cs and cs.ShouldUnitIdentityBeSecret and cs.ShouldUnitIdentityBeSecret(unit) or false
end

-- текст предупреждения для текущей цели или nil (вызывать, когда у игрока флага нет)
local function warning()
  local d = ns.db()
  if not (d.warnAttack or d.warnAssist) then return end
  if not UnitExists("target") or identityHidden("target") then return end
  local me, dead, pvp = UnitIsUnit("target", "player"), UnitIsDeadOrGhost("target"), UnitIsPVP("target")
  if secret(me) or secret(dead) or secret(pvp) then return end
  if me or dead then return end
  if not (pvp or isFFA("target")) then return end
  if UnitCanAttack("player", "target") then
    return d.warnAttack and "Атака включит PvP" or nil
  end
  if UnitIsPlayer("target") and UnitCanAssist("player", "target") then
    return d.warnAssist and "Помощь включит PvP" or nil
  end
end

local active        -- рамка показана из-за флага
local loaded        -- первое обновление после входа уже было (при входе с флагом — без сигнала)
local preview       -- открыта страница настроек
local previewUntil  -- /pvpglow test
local quietUntil = math.huge -- до первого PLAYER_ENTERING_WORLD и на время экрана загрузки — без сигнала
local flashStart

local function alert()
  flashStart = GetTime()
  if ns.db().sound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or ALERT_SOUND, "Master") end
end

local function update()
  if not db then return end
  local now = GetTime()
  if previewUntil and now >= previewUntil then previewUntil = nil end
  local flagged, ffa = playerFlag()
  local suppressed = inPvPInstance()
  local on = flagged and not suppressed
  if on ~= active then
    if on and loaded and now >= quietUntil then alert() end
    active = on
    if ns.logging then say("рамка " .. (on and "включена" or "выключена")) end
  end
  loaded = true

  local showBorder = active or preview or previewUntil ~= nil
  border:SetShown(showBorder)

  if db.timer and showBorder then
    placeTimer()
    timerText:SetText(active and timerString(ffa) or "PvP 4:32")
    timerText:Show()
  else
    timerText:Hide()
  end

  -- pcall: если какая-то Unit-функция цели вернёт секретное значение, не сыпать ошибками каждые 0.2 с
  local w
  if not flagged and not suppressed then
    local ok, res = pcall(warning)
    w = ok and res or nil
  end
  if w then
    placeWarning()
    warnText:SetText(w)
    warnText:Show()
  else
    warnText:Hide()
  end
end

-- ---------------------------------------------------------------- для настроек
function ns.apply()
  layout()
  paint()
  update()
end

function ns.setPreview(on)
  preview = on and true or nil
  update()
end

function ns.test()
  previewUntil = GetTime() + 5
  alert()
  update()
end

-- ---------------------------------------------------------------- диагностика
local function call(name, ...)
  local f = _G[name]
  if type(f) ~= "function" then return "|cffff6060нет функции|r" end
  local res = { pcall(f, ...) }
  if not res[1] then return "|cffff6060ошибка|r " .. tostring(res[2]) end
  local out = {}
  for i = 2, #res do
    local okS, s = pcall(tostring, res[i])
    out[#out + 1] = okS and s or "(секрет)"
  end
  if #out == 0 then return "(ничего)" end
  return table.concat(out, ", ")
end

local function dump()
  local version, build, _, toc = GetBuildInfo()
  say(string.format("клиент %s (%s), interface %s", tostring(version), tostring(build), tostring(toc)))
  say("UnitIsPVP(player) = " .. call("UnitIsPVP", "player")
    .. "; UnitIsPVPFreeForAll(player) = " .. call("UnitIsPVPFreeForAll", "player"))
  say("GetPVPDesired() = " .. call("GetPVPDesired")
    .. "; GetPVPTimer() = " .. call("GetPVPTimer")
    .. "; IsPVPTimerRunning() = " .. call("IsPVPTimerRunning"))
  say("IsInInstance() = " .. call("IsInInstance")
    .. "; UnitFactionGroup(player) = " .. call("UnitFactionGroup", "player")
    .. "; GetPhysicalScreenSize() = " .. call("GetPhysicalScreenSize"))
  local cs = C_Secrets
  say("C_Secrets.HasSecretRestrictions() = "
    .. ((cs and cs.HasSecretRestrictions) and tostring(cs.HasSecretRestrictions()) or "нет функции")
    .. "; issecretvalue: " .. (issecretvalue and "есть" or "нет"))
  if UnitExists("target") then
    say("цель " .. call("UnitName", "target")
      .. ": UnitIsPVP = " .. call("UnitIsPVP", "target")
      .. "; FFA = " .. call("UnitIsPVPFreeForAll", "target")
      .. "; UnitCanAttack = " .. call("UnitCanAttack", "player", "target")
      .. "; UnitCanAssist = " .. call("UnitCanAssist", "player", "target")
      .. "; UnitIsPlayer = " .. call("UnitIsPlayer", "target"))
  else
    say("цели нет")
  end
  local tf = TargetFrame
  say("рамка: " .. tostring(active and true or false)
    .. "; таймер: " .. (active and timerString(select(2, playerFlag())) or "-")
    .. "; предупреждение: " .. tostring(select(2, pcall(warning)) or "-")
    .. "; TargetFrame: " .. (tf and (tf:IsVisible() and "виден" or "скрыт") or "нет")
    .. "; место надписи: " .. tostring(warnMode or "-"))
end

local LOG_EVENTS = { PLAYER_FLAGS_CHANGED = true, UNIT_FACTION = true, UNIT_FLAGS = true }

-- ---------------------------------------------------------------- события и опрос
local driver = CreateFrame("Frame")
local acc = 0

driver:SetScript("OnUpdate", function(_, elapsed)
  if flashStart then
    local p = (GetTime() - flashStart) / FLASH_TIME
    if p >= 1 then
      flashStart = nil
      border:SetAlpha(1)
    else
      border:SetAlpha(0.5 + 0.5 * math.cos(2 * math.pi * p)) -- 1 → 0 → 1
    end
  end
  acc = acc + elapsed
  if acc >= TICK then
    acc = 0
    update()
  end
end)

driver:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == ADDON then
      ns.db()
      layout()
      paint()
    end
    return
  end
  if (event == "PLAYER_FLAGS_CHANGED" or event == "UNIT_FACTION" or event == "UNIT_FLAGS")
    and arg1 ~= "player" and arg1 ~= "target" then
    return
  end
  if event == "PLAYER_LEAVING_WORLD" then
    quietUntil = math.huge
  elseif event == "PLAYER_ENTERING_WORLD" then
    quietUntil = GetTime() + QUIET_AFTER_LOAD
    if db then layout() end
  elseif (event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED") and db then
    layout()
  end
  if ns.logging and LOG_EVENTS[event] then
    say(event .. "(" .. tostring(arg1) .. "): UnitIsPVP = " .. call("UnitIsPVP", "player")
      .. "; GetPVPTimer = " .. call("GetPVPTimer") .. "; IsPVPTimerRunning = " .. call("IsPVPTimerRunning"))
  end
  update()
end)

-- в Forever набор событий может отличаться: незнакомое событие не должно ломать загрузку
for _, e in ipairs({
  "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_FLAGS_CHANGED", "UNIT_FACTION", "UNIT_FLAGS",
  "PLAYER_TARGET_CHANGED", "ZONE_CHANGED_NEW_AREA", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED",
}) do
  pcall(driver.RegisterEvent, driver, e)
end

-- ---------------------------------------------------------------- /pvpglow
local function toggle(key, label)
  local d = ns.db()
  d[key] = not d[key]
  say(label .. ": " .. (d[key] and "вкл" or "выкл"))
  if ns.settingsRefresh then ns.settingsRefresh() end
  update()
end

local function help()
  say("/pvpglow — настройки; test — показать рамку со вспышкой и звуком;"
    .. " sound — звук; timer — таймер; debug — значения API в чат; log — события флага в чат")
end

SLASH_PVPGLOW1 = "/pvpglow"
SlashCmdList.PVPGLOW = function(msg)
  local cmd = (msg or ""):lower():match("^%s*(%S*)")
  if cmd == "" or cmd == "config" then
    if not (ns.openSettings and ns.openSettings()) then help() end
  elseif cmd == "test" then
    ns.test()
  elseif cmd == "sound" then
    toggle("sound", "звук")
  elseif cmd == "timer" then
    toggle("timer", "таймер")
  elseif cmd == "debug" then
    dump()
  elseif cmd == "log" then
    ns.logging = not ns.logging or nil
    say("события флага в чат: " .. (ns.logging and "вкл" or "выкл"))
  else
    help()
  end
end
