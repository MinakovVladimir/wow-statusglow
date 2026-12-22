-- StatusGlow: индикаторы состояния персонажа, которые легко прозевать.
-- Общее для модулей: настройки (StatusGlowDB — на аккаунт, StatusGlowCharDB — на персонажа),
-- сообщения в чат, место сверху по центру экрана, команда /statusglow.
local ADDON, ns = ...

ns.DEFAULTS = {}      -- модули добавляют свои поля через ns.defaults
ns.CHAR_DEFAULTS = {}

function ns.defaults(account, char)
  for k, v in pairs(account or {}) do ns.DEFAULTS[k] = v end
  for k, v in pairs(char or {}) do ns.CHAR_DEFAULTS[k] = v end
end

local function fill(t, defs)
  for k, v in pairs(defs) do
    if t[k] == nil then
      if type(v) == "table" then
        local copy = {}
        for k2, v2 in pairs(v) do copy[k2] = v2 end
        t[k] = copy
      else
        t[k] = v
      end
    end
  end
end

local db, cdb
-- до ADDON_LOADED сохранённых настроек ещё нет: модули читают их только из событий и команд
function ns.db()
  if not db then
    if type(StatusGlowDB) ~= "table" then StatusGlowDB = {} end
    db = StatusGlowDB
    fill(db, ns.DEFAULTS)
  end
  return db
end

function ns.char()
  if not cdb then
    if type(StatusGlowCharDB) ~= "table" then StatusGlowCharDB = {} end
    cdb = StatusGlowCharDB
    fill(cdb, ns.CHAR_DEFAULTS)
  end
  return cdb
end

function ns.ready() return db ~= nil end

function ns.say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffa335eeStatusGlow|r: " .. msg) end

-- значение секретное (движок Forever прячет часть данных) — проверять его на истинность нельзя
function ns.secret(v) return issecretvalue and issecretvalue(v) or false end

-- вызов функции API для диагностики: значения через запятую, ошибки и секреты — словами
function ns.call(f, ...)
  if type(f) == "string" then f = _G[f] end
  if type(f) ~= "function" then return "|cffff6060нет функции|r" end
  local res = { pcall(f, ...) }
  if not res[1] then return "|cffff6060ошибка|r " .. tostring(res[2]) end
  local out = {}
  for i = 2, #res do
    local ok, s = pcall(tostring, res[i])
    out[#out + 1] = ok and s or "(секрет)"
  end
  if #out == 0 then return "(ничего)" end
  return table.concat(out, ", ")
end

-- звуки на выбор для модулей: все есть в клиенте Forever (их играет интерфейс Blizzard);
-- от тихих к заметным
ns.SOUNDS = {
  { key = "MAP_PING", id = 3175, label = "Пинг карты" },
  { key = "TUTORIAL_POPUP", id = 7355, label = "Подсказка" },
  { key = "UI_BNET_TOAST", id = 18019, label = "Колокольчик" },
  { key = "UI_AUTO_QUEST_COMPLETE", id = 23404, label = "Мягкий сигнал" },
  { key = "UI_EVENT_SCHEDULER_CHIME", id = 278769, label = "Звон напоминания" },
  { key = "IG_PLAYER_INVITE", id = 880, label = "Приглашение" },
  { key = "ALARM_CLOCK_WARNING_2", id = 12867, label = "Будильник" },
  { key = "RAID_WARNING", id = 8959, label = "Рейдовое оповещение" },
}

function ns.soundIndex(key)
  for i, s in ipairs(ns.SOUNDS) do if s.key == key then return i end end
  return 1
end

function ns.playSound(key)
  local s = ns.SOUNDS[ns.soundIndex(key)]
  pcall(PlaySound, (SOUNDKIT and SOUNDKIT[s.key]) or s.id, "Master")
end

function ns.fmtTime(s)
  s = math.ceil(s)
  if s >= 60 then return string.format("%d:%02d", math.floor(s / 60), s % 60) end
  return tostring(s)
end

-- ---------------------------------------------------------------- модули
-- модуль: { name, apply(), setPreview(page, on), debug() }; apply — перечитать настройки
ns.modules = {}
function ns.module(m) ns.modules[#ns.modules + 1] = m; return m end

function ns.apply()
  for _, m in ipairs(ns.modules) do if m.apply then m.apply() end end
  if ns.settingsRefresh then ns.settingsRefresh() end
end

-- открыта страница настроек page ("pvp", "buffs") — модули показывают пример
function ns.setPreview(page, on)
  for _, m in ipairs(ns.modules) do if m.setPreview then m.setPreview(page, on) end end
end

-- ---------------------------------------------------------------- место сверху по центру
-- сверху по центру; если там виджет зоны (башни Восточных Чумных земель, Силитус) — под ним.
-- Модули вешают свои строки под ns.top друг за другом.
local top = CreateFrame("Frame", nil, UIParent)
top:SetSize(1, 1)
ns.top = top
local topUnder
local function placeTop()
  local w = UIWidgetTopCenterContainerFrame
  local under = (w and w:IsVisible() and (w:GetHeight() or 0) > 1) and w or nil
  if under == topUnder and top:GetNumPoints() > 0 then return end
  topUnder = under
  top:ClearAllPoints()
  if under then
    top:SetPoint("TOP", under, "BOTTOM", 0, -4)
  else
    top:SetPoint("TOP", UIParent, "TOP", 0, -8)
  end
end
ns.placeTop = placeTop

-- ---------------------------------------------------------------- загрузка
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, _, name)
  if name ~= ADDON then return end
  self:UnregisterEvent("ADDON_LOADED")
  ns.db()
  ns.char()
  placeTop()
  for _, m in ipairs(ns.modules) do if m.init then m.init() end end
end)

-- ---------------------------------------------------------------- /statusglow
-- команды модулей: ns.command("test", "описание", fn)
local commands, order = {}, {}
function ns.command(name, help, fn)
  commands[name] = { help = help, fn = fn }
  order[#order + 1] = name
end

local function help()
  local parts = { "/statusglow — настройки" }
  for _, name in ipairs(order) do parts[#parts + 1] = name .. " — " .. commands[name].help end
  ns.say(table.concat(parts, "; "))
end

ns.command("test", "показать рамку и напоминания на 5 секунд, со вспышкой и звуком", function()
  for _, m in ipairs(ns.modules) do if m.test then m.test() end end
end)

ns.command("debug", "значения API в чат", function()
  local version, build, _, toc = GetBuildInfo()
  ns.say(string.format("клиент %s (%s), interface %s", tostring(version), tostring(build), tostring(toc)))
  local cs = C_Secrets
  ns.say("C_Secrets.HasSecretRestrictions() = "
    .. ((cs and cs.HasSecretRestrictions) and ns.call(cs.HasSecretRestrictions) or "нет функции")
    .. "; issecretvalue: " .. (issecretvalue and "есть" or "нет")
    .. "; в бою: " .. ns.call("InCombatLockdown"))
  for _, m in ipairs(ns.modules) do if m.debug then m.debug() end end
end)

SLASH_STATUSGLOW1 = "/statusglow"
SLASH_STATUSGLOW2 = "/sglow"
SlashCmdList.STATUSGLOW = function(msg)
  local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "" or cmd == "config" then
    if not (ns.openSettings and ns.openSettings()) then help() end
  elseif commands[cmd] then
    commands[cmd].fn(rest)
  else
    help()
  end
end
