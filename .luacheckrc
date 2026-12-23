-- luacheck: Lua 5.1 (как в WoW) + API клиента. Новая функция WoW API -> добавить в read_globals.
std = "lua51"
max_line_length = false
codes = true
exclude_files = { "tools/bin/**" }
globals = { "StatusGlowDB", "StatusGlowCharDB", "SLASH_STATUSGLOW1", "SLASH_STATUSGLOW2", SlashCmdList = { other_fields = true }, ColorPickerFrame = { other_fields = true } }
read_globals = {
  "CreateFrame", "UIParent", "DEFAULT_CHAT_FRAME", "GameTooltip", "GameFontNormal", "GetTime", "GetBuildInfo",
  "GetPhysicalScreenSize", "PlaySound", "SOUNDKIT", "TargetFrame", "ShowUIPanel",
  "InterfaceOptions_AddCategory", "InterfaceOptionsFrame_OpenToCategory",
  "UnitIsPVP", "UnitIsPVPFreeForAll", "UnitExists", "UnitIsUnit", "UnitIsDeadOrGhost", "UnitCanAttack",
  "UnitCanAssist", "UnitIsPlayer", "UnitName", "UnitFactionGroup",
  "GetPVPTimer", "IsPVPTimerRunning", "GetPVPDesired", "IsInInstance",
  "UIWidgetTopCenterContainerFrame", "issecretvalue", "C_Secrets", "InCombatLockdown", "CreateColor",
  "Enum", "C_SpellBook", "C_Spell", "IsPlayerSpell", "AuraUtil", "C_UnitAuras", "RegisterStateDriver", "C_NamePlate", "issecure", "C_CVar", "C_Timer", "SettingsPanel",
}
