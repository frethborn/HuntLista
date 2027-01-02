-- ============================================================
-- Hunt Lista - Core
-- ============================================================

local addonName, ns = ...
HuntLista = HuntLista or {}
local HL = HuntLista

HL.version = "1.3.16"
HL.dataVersion = (HuntLista_Data and HuntLista_Data.version) or "brak"

local defaults = {
    enabled = true,
    sound = true,
    soundPreset = "raid",
    alertOnNameplate = true,
    alertOnTarget = true,
    alertOnMouseover = true,
    showIcon = true,
    minimapButton = true,
    testMode = false,
    debug = false,
    deathPopup = true,
    guildKillAlerts = true,
}

HL.SoundPresets = {
    raid = { label = "Raid Warning", ids = { 8959 }, files = { "Sound\\Interface\\RaidWarning.ogg" } },
    alarm = { label = "Alarm", ids = { 12889, 12867, 8475 }, files = { "Sound\\Interface\\AlarmClockWarning3.ogg", "Sound\\Interface\\igQuestFailed.ogg" } },
    bell = { label = "Bell", ids = { 6594, 6595, 6660 }, files = { "Sound\\Doodad\\BellTollHorde.ogg", "Sound\\Doodad\\BellTollAlliance.ogg" } },
    tell = { label = "Whisper", ids = { 3081, 3093, 876 }, files = { "Sound\\Interface\\iTellMessage.ogg", "Sound\\Interface\\FriendJoin.ogg" } },
    map = { label = "Map Ping", ids = { 3175, 1115 }, files = { "Sound\\Interface\\MapPing.ogg", "Sound\\Interface\\MagicClick.ogg" } },
    level = { label = "Level Up", ids = { 888, 5274 }, files = { "Sound\\Spells\\LevelUp.ogg", "Sound\\Interface\\igQuestListComplete.ogg" } },
    aggro = { label = "Quest / Fanfare", ids = { 878, 880 }, files = { "Sound\\Interface\\iQuestComplete.ogg", "Sound\\Interface\\igQuestListComplete.ogg" } },
    pvp = { label = "PVP Flag", ids = { 8174, 8192 }, files = { "Sound\\Interface\\PVPFlagTakenHorde.ogg", "Sound\\Interface\\PVPFlagTakenAlliance.ogg" } },
    gong = {
        label = "Gong",
        ids = { 47355, 47345, 1489 },
        files = {
            "Sound\\Doodad\\G_GongTroll01.ogg",
            "Sound\\Doodad\\G_GongTroll02.ogg",
            "Sound\\Doodad\\IronForgeBell.ogg",
            "Sound\\Spells\\ShaysBell.ogg",
            "Sound\\Doodad\\BellTollHorde.ogg",
        },
    },
}

function HL:PlayHuntSound()
    if not HuntListaDB or HuntListaDB.sound == false then return end
    local key = HuntListaDB.soundPreset or "raid"
    local preset = HL.SoundPresets[key] or HL.SoundPresets.raid
    if preset.ids and PlaySound then
        for _, id in ipairs(preset.ids) do
            local ok, played = pcall(PlaySound, id, "Master")
            if ok and played == true then return end
        end
        for _, id in ipairs(preset.ids) do
            local ok, played = pcall(PlaySound, id)
            if ok and played == true then return end
        end
    end
    if preset.files and PlaySoundFile then
        for _, path in ipairs(preset.files) do
            local ok, played = pcall(PlaySoundFile, path, "Master")
            if ok and played == true then return end
        end
    end
end

local function InitDB()
    if not HuntListaDB then HuntListaDB = {} end
    for k, v in pairs(defaults) do
        if HuntListaDB[k] == nil then HuntListaDB[k] = v end
    end
    if not HuntListaDB.kills then HuntListaDB.kills = {} end
end

-- strlower changes only ASCII letters, while the bot compares names with Unicode rules.
-- Latin and Cyrillic letters are mapped here so both sides treat the same nick as equal.
local lowerLetters = {}
do
    local function utf8Char(code)
        return string.char(192 + math.floor(code / 64), 128 + code % 64)
    end
    local function add(first, last, offset, step)
        for code = first, last, step or 1 do lowerLetters[utf8Char(code)] = utf8Char(code + offset) end
    end
    add(0xC0, 0xD6, 32)
    add(0xD8, 0xDE, 32)
    add(0x100, 0x12E, 1, 2)
    add(0x132, 0x136, 1, 2)
    add(0x139, 0x147, 1, 2)
    add(0x14A, 0x176, 1, 2)
    add(0x178, 0x178, -121)
    add(0x179, 0x17D, 1, 2)
    add(0x400, 0x40F, 80)
    add(0x410, 0x42F, 32)
    add(0x460, 0x480, 1, 2)
    add(0x48A, 0x4BE, 1, 2)
end

function HL:LowerName(name)
    return (strlower(name):gsub("[\195-\210][\128-\191]", lowerLetters))
end

-- Text typed on Discord must be shown literally, never as WoW textures, links or colors.
function HL:EscapeText(text)
    return ((text or ""):gsub("|", "||"))
end

local ALERT_REASON_LIMIT = 80

local function ShortenText(text, limit)
    local count = 0
    -- Count UTF-8 characters by skipping continuation bytes.
    for position in text:gmatch("()[^\128-\191]") do
        count = count + 1
        if count > limit then return text:sub(1, position - 1) .. "..." end
    end
    return text
end

local function RebuildLookup()
    wipe(HuntLista_Lookup)
    if not HuntLista_Data or not HuntLista_Data.players then return end
    for name, info in pairs(HuntLista_Data.players) do
        local key = HL:LowerName(strtrim(name))
        HuntLista_Lookup[key] = {
            name = name,
            ambiguousName = HuntLista_Lookup[key] ~= nil,
            reason = HL:EscapeText(info.reason),
            alertReason = HL:EscapeText(ShortenText(info.reason or "", ALERT_REASON_LIMIT)),
            addedBy = HL:EscapeText(info.addedBy),
            addedAt = HL:EscapeText(info.addedAt),
            note = HL:EscapeText(info.note),
            kills = tonumber(info.kills) or 0,
            lastKillBy = HL:EscapeText(info.lastKillBy),
            lastKillAt = HL:EscapeText(info.lastKillAt),
        }
    end
    HL.dataVersion = (HuntLista_Data and HuntLista_Data.version) or "brak"
end

function HL:NormalizeName(name)
    if issecretvalue and issecretvalue(name) then return nil end
    if type(name) ~= "string" then return nil end
    name = strtrim(name)
    if name == "" or name:find("[%c|]") then return nil end
    return name
end

-- Forever returns first name and surname separately. Never infer a surname
-- from the hunt list, or retry another API after receiving hidden identity.
function HL:GetUnitFullName(unit)
    if issecretvalue and issecretvalue(unit) then return nil end
    if type(unit) ~= "string" or unit == "" then return nil end
    local read = UnitNameUnmodified or UnitName
    if not read then return nil end
    local ok, first, surname = pcall(read, unit)
    if not ok then return nil end
    if issecretvalue and (issecretvalue(first) or issecretvalue(surname)) then return nil end
    if type(first) ~= "string" or first == "" then return nil end
    if surname ~= nil and type(surname) ~= "string" then return nil end
    if surname and surname ~= "" then
        local constants = Constants and Constants.CharacterNameSeparatorConsts
        first = first .. (constants and constants.CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
    end
    return HL:NormalizeName(first)
end

function HL:GetInfo(name)
    name = HL:NormalizeName(name)
    if not name then return nil end
    local key = HL:LowerName(name)
    local info = HuntLista_Lookup[key]
    if info and not info.ambiguousName then return info end
end

function HL:IsOnList(name) return HL:GetInfo(name) ~= nil end

function HL:GetPlayerCount()
    local count = 0
    for _ in pairs(HuntLista_Lookup) do count = count + 1 end
    return count
end

function HL:GetSharedKillCount(name)
    local info = HL:GetInfo(name)
    return (info and tonumber(info.kills)) or 0
end

function HL:GetSharedTotalKills()
    local n = 0
    for _, info in pairs(HuntLista_Lookup) do n = n + (tonumber(info.kills) or 0) end
    return n
end

-- Parse Data.lua lastUpdate ("2026-12-25 23:14") or version ("2026-12-25.1").
-- The bot writes lastUpdate in UTC; WoW time() treats the table as local time.
function HL:GetDataTime()
    local candidates = {}
    if HuntLista_Data then
        if type(HuntLista_Data.lastUpdate) == "string" then
            candidates[#candidates + 1] = HuntLista_Data.lastUpdate
        end
        if type(HuntLista_Data.version) == "string" then
            candidates[#candidates + 1] = HuntLista_Data.version
        end
    end
    if type(HL.dataVersion) == "string" then
        candidates[#candidates + 1] = HL.dataVersion
    end
    for _, s in ipairs(candidates) do
        local y, m, d, hh, mm = s:match("^(%d+)%-(%d+)%-(%d+)%s+(%d+):(%d+)")
        if not y then
            y, m, d = s:match("^(%d+)%-(%d+)%-(%d+)")
            hh, mm = "0", "0"
        end
        if y then
            y, m, d = tonumber(y), tonumber(m), tonumber(d)
            hh, mm = tonumber(hh) or 0, tonumber(mm) or 0
            if y and m and d and time then
                local ok, ts = pcall(time, { year = y, month = m, day = d, hour = hh, min = mm, sec = 0 })
                if ok and ts then
                    return ts, string.format("%02d.%02d %02d:%02d", d, m, hh, mm)
                end
            end
            return nil, string.format("%02d.%02d", d or 0, m or 0)
        end
    end
    return nil, nil
end

function HL:GetDataAgeText()
    local ts = HL:GetDataTime()
    if not ts or not time then return nil end
    local age = time() - ts
    if age < 0 then age = 0 end
    local hours = math.floor(age / 3600)
    local days = math.floor(hours / 24)
    if hours < 1 then return "przed chwila", "ff88ff88" end
    if hours < 6 then return hours .. "h temu", "ff88ff88" end
    if hours < 24 then return hours .. "h temu", "ffcccccc" end
    if days < 3 then return days .. "d temu", "ffffff66" end
    return days .. "d temu - stare dane", "ffff6666"
end

function HL:SettingOn(key)
    local value = HuntListaDB and HuntListaDB[key]
    if value == nil then value = defaults[key] end
    if defaults[key] == false then return value == true end
    return value ~= false
end

local function SafeCacheUnit(unit)
    if HL.CacheKillUnit then HL:CacheKillUnit(unit) end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
frame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")

frame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local loaded = ...
        if loaded == addonName then
            InitDB()
            RebuildLookup()
            if HL.MigrateLocalKills then HL:MigrateLocalKills() end
            print("|cff00ff00Hunt Lista|r zaladowane. Wersja: |cffffff00" .. HL.version .. "|r  dane: " .. HL.dataVersion .. " (" .. HL:GetPlayerCount() .. " graczy)")
            print("Komenda: |cffffff00/hl|r")
        end
    elseif event == "PLAYER_LOGIN" then
        RebuildLookup()
        if HL.InitKillDetection then HL:InitKillDetection() end
        if HL.InitDeathModule then pcall(function() HL:InitDeathModule() end) end
    elseif event == "PLAYER_TARGET_CHANGED" then
        SafeCacheUnit("target")
        HL:CheckUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        SafeCacheUnit("mouseover")
        HL:CheckUnit("mouseover")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local unit = ...
        SafeCacheUnit(unit)
        HL:CheckUnit(unit)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if HL.HideHuntIcon then HL:HideHuntIcon(...) end
    end
end)

SLASH_HUNTLISTA1 = "/hl"
SLASH_HUNTLISTA2 = "/huntlista"
SlashCmdList["HUNTLISTA"] = function(input)
    -- Match commands case-insensitively, but keep player names as typed.
    local raw = strtrim(input or "")
    local msg = strlower(raw)
    local arg = raw:match("^%S+%s+(.+)$")
    if not HuntListaDB then HuntListaDB = {} end

    if msg == "close" then
        if HL.HideKillerPopup then HL:HideKillerPopup() end
        return
    end

    if msg == "" or msg == "show" or msg == "lista" then
        HL:ToggleList()
    elseif msg == "status" then
        print("|cff00ff00Hunt Lista|r")
        print("  Wersja addona: " .. HL.version)
        print("  Wersja danych: " .. HL.dataVersion)
        print("  Graczy: " .. HL:GetPlayerCount())
        print("  Zabojstwa gildii: " .. HL:GetSharedTotalKills())
        print("  Zabojstwa lokalne (Ty): " .. (HL.GetTotalKills and HL:GetTotalKills() or 0))
        local ageText = HL:GetDataAgeText()
        print("  Wiek danych: " .. (ageText or "brak"))
        if HL.PrintKillDetectionStatus then HL:PrintKillDetectionStatus() end
        print("  Tryb testowy: " .. (HL:SettingOn("testMode") and "ON" or "OFF"))
        print("  Alerty: " .. (HL:SettingOn("enabled") and "ON" or "OFF")
            .. " (nameplate " .. (HL:SettingOn("alertOnNameplate") and "ON" or "OFF")
            .. ", target " .. (HL:SettingOn("alertOnTarget") and "ON" or "OFF")
            .. ", mouseover " .. (HL:SettingOn("alertOnMouseover") and "ON" or "OFF")
            .. ", ikona " .. (HL:SettingOn("showIcon") and "ON" or "OFF") .. ")")
        print("  Przycisk minimapy: " .. (HL:SettingOn("minimapButton") and "ON" or "OFF"))
        print("  Death popup: " .. (HL:SettingOn("deathPopup") and "ON" or "OFF"))
        print("  Sound: " .. (HL:SettingOn("sound") and "ON" or "OFF") .. " (" .. (HuntListaDB.soundPreset or "raid") .. ")")
        print("  Powiadomienia gildii: " .. (HL:SettingOn("guildKillAlerts") and "ON" or "OFF") .. " (" .. (HL.guildKillStatus or "?") .. ")")
    elseif msg == "guildkills" or msg == "guildkills on" then
        HuntListaDB.guildKillAlerts = true
        print("Powiadomienia gildii: ON")
    elseif msg == "guildkills off" then
        HuntListaDB.guildKillAlerts = false
        print("Powiadomienia gildii: OFF")
    elseif msg == "kills" or msg == "zabojstwa" then
        print("|cff00ff00Hunt Lista|r Ranking (z Data.lua / gildia):")
        local rows = {}
        for _, info in pairs(HuntLista_Lookup) do
            local k = tonumber(info.kills) or 0
            if k > 0 then table.insert(rows, { name = info.name, kills = k, by = info.lastKillBy }) end
        end
        table.sort(rows, function(a, b)
            if a.kills == b.kills then return a.name < b.name end
            return a.kills > b.kills
        end)
        if #rows == 0 then print("  (brak — na Discord: /hunt kill Nick)")
        else
            for i, r in ipairs(rows) do
                print("  " .. i .. ". |cffff6666" .. HL:EscapeText(r.name) .. "|r x" .. r.kills .. (r.by and r.by ~= "" and (" (" .. r.by .. ")") or ""))
            end
        end
        if HL.PrintKills then print("|cffaaaaaa--- lokalnie (wszystkie postacie na tym koncie) ---|r"); HL:PrintKills() end
    elseif msg == "reload" then
        print("Po aktualizacji Data.lua wpisz /reload, aby gra wczytala plik z dysku.")
    elseif msg == "killreset" or msg == "resetkills" then
        print("Uzyj /hl killreset Pelny Nick lub /hl killreset all confirm, aby wyzerowac wszystkie lokalne liczniki.")
    elseif msg == "killreset all confirm" or msg == "resetkills all confirm" then
        if HL.ResetKills then HL:ResetKills(nil) end
    elseif msg:match("^killreset%s+") or msg:match("^resetkills%s+") then
        if HL.ResetKills then HL:ResetKills(arg) end
    elseif msg:match("^kill%s+") then
        local who = arg
        if who and HL.RecordKill then
            if HL:RecordKill(who, "manual") then
                local info = HL:GetInfo(who)
                print("|cffaaaaaaZglos tez na Discord: /hunt kill " .. ((info and info.name) or who) .. "|r")
            else
                print("Nie naliczono zabojstwa. Podaj pelny, jednoznaczny nick z listy; nie powtarzaj w ciagu 3 sekund.")
            end
        end
    elseif msg == "test" or msg == "test on" then
        HuntListaDB.testMode = true
        print("TEST MODE: ON")
    elseif msg == "test off" then
        HuntListaDB.testMode = false
        print("TEST MODE: OFF")
    elseif msg == "death" or msg == "death on" then
        HuntListaDB.deathPopup = true
        print("death popup: ON")
    elseif msg == "death off" then
        HuntListaDB.deathPopup = false
        print("death popup: OFF")
    elseif msg == "killer" or msg:match("^killer%s+") then
        if not HL.ShowKillerPopup then print("|cffff0000Hunt Lista|r modul Death nie zaladowany."); return end
        local name = arg
        if name and name ~= "" then HL:ShowKillerPopup(name)
        elseif HL:GetUnitFullName("target") then HL:ShowKillerPopup(HL:GetUnitFullName("target"))
        else HL:ShowKillerPopup("Test Nick") end
    elseif msg == "check" then
        local found = false
        for _, unit in ipairs({"target", "mouseover"}) do
            if UnitExists(unit) then
                found = true
                SafeCacheUnit(unit)
                local full = HL:GetUnitFullName(unit)
                if not full then
                    print("  [" .. unit .. "] brak jawnego pelnego nicku")
                else
                    local shown = HL:EscapeText(full)
                    local info = HL:GetInfo(full)
                    if info then
                        local reason = (info.alertReason and info.alertReason ~= "") and (" - " .. info.alertReason) or ""
                        print("  [" .. unit .. "] " .. shown .. " — NA LISCIE" .. reason)
                    else
                        local key = HL:LowerName(full)
                        local listed = HuntLista_Lookup and HuntLista_Lookup[key]
                        if listed and listed.ambiguousName then
                            print("  [" .. unit .. "] " .. shown .. " — nick niejednoznaczny, pomijany")
                        else
                            print("  [" .. unit .. "] " .. shown .. " — nie na liscie")
                        end
                    end
                end
            end
        end
        if not found then
            print("  brak targetu i mouseover")
        end
    elseif msg == "debug" then
        HuntListaDB.debug = not HuntListaDB.debug
        print("debug: " .. (HuntListaDB.debug and "ON" or "OFF"))
    else
        print("|cff00ff00Hunt Lista|r: /hl  /hl kills  /hl kill Nick")
        print("  Discord sync: /hunt kill Nick  (potem Auto Updater)")
        print("  /hl status  /hl killer  /hl death  /hl test")
        print("  /hl guildkills on  /hl guildkills off")
        print("  ustawienia i dzwiek: w oknie /hl")
    end
end

ns.HL = HL
ns.RebuildLookup = RebuildLookup
