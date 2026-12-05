-- Bounty Master - Core utilities, WoW: Forever 1.60.1 safe identity, events, formatting
local ADDON, BM = ...
_G.BountyMaster = BM

BM.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "1.0.0"
BM.MEDIA = "Interface\\AddOns\\BountyMaster\\Media\\"
BM.TAG = "|cFFD4A84BBounty|r |cFFEFE8DAMaster|r"
BM.DAY = 86400
BM.HOUR = 3600
BM.GITHUB_USER = "warlordsw"
BM.REPO_URL = "https://github.com/warlordsw/BountyMaster"
BM.SITE_URL = "https://warlordsw.github.io/BountyMaster/"
BM.DOWNLOAD_URL = "https://warlordsw.github.io/BountyMaster/#download"
-- Feature flag: auto-enabled when Live Sync Companion is connected (cross-faction 2x Rep betrayal contracts)
BM.ALLOW_SAME_FACTION = false

BM.CLASSES = {
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue",
    PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock",
    DRUID = "Druid", DEATHKNIGHT = "Death Knight", MONK = "Monk", DEMONHUNTER = "Demon Hunter",
    EVOKER = "Evoker",
}

BM.CLASS_BY_NAME = {}
for token, label in pairs(BM.CLASSES) do
    BM.CLASS_BY_NAME[label:lower()] = token
    BM.CLASS_BY_NAME[token:lower()] = token
end

-- ---------------------------------------------------------------------------
-- Secret-value guard (WoW: Forever 1.60.1 restricts identity inside instances/BGs)
-- ---------------------------------------------------------------------------
function BM.IsSecret(v)
    if not issecretvalue then return false end
    local ok, secret = pcall(issecretvalue, v)
    return (not ok) or (secret and true or false)
end

-- ---------------------------------------------------------------------------
-- Event dispatcher & internal pub/sub bus
-- ---------------------------------------------------------------------------
local eventHandlers = {}
local callbacks = {}
local eventFrame = CreateFrame("Frame", "BountyMasterEventFrame")
BM.eventFrame = eventFrame
eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and BM.debug then
            print(BM.TAG .. " |cFFFF4444[" .. event .. "]|r " .. tostring(err))
        end
    end
end)

function BM.On(event, fn)
    if not eventHandlers[event] then
        eventHandlers[event] = {}
        pcall(eventFrame.RegisterEvent, eventFrame, event)
    end
    eventHandlers[event][#eventHandlers[event] + 1] = fn
end

function BM.Listen(name, fn)
    callbacks[name] = callbacks[name] or {}
    callbacks[name][#callbacks[name] + 1] = fn
end

function BM.Fire(name, ...)
    local list = callbacks[name]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and BM.debug then
            print(BM.TAG .. " |cFFFF4444[" .. name .. "]|r " .. tostring(err))
        end
    end
end

local debounces = {}
function BM.Debounce(key, delay, fn)
    if debounces[key] then debounces[key]:Cancel() end
    debounces[key] = C_Timer.NewTimer(delay, function()
        debounces[key] = nil
        fn()
    end)
end

-- ---------------------------------------------------------------------------
-- Sanitization & string safety
-- ---------------------------------------------------------------------------
function BM.Sanitize(s, maxLen)
    if BM.IsSecret(s) then return "" end
    s = tostring(s or "")
    s = s:gsub("%c", " "):gsub("|", "/"):gsub(";", ",")
    s = strtrim(s)
    maxLen = tonumber(maxLen) or 120
    if #s > maxLen then
        s = s:sub(1, maxLen)
        local i = #s
        while i > 0 do
            local b = s:byte(i)
            if b < 0x80 or b >= 0xC0 then break end
            i = i - 1
        end
        local lead = i > 0 and s:byte(i) or 0
        if lead >= 0xC0 then
            local need = (lead >= 0xF0 and 4) or (lead >= 0xE0 and 3) or 2
            if #s - i + 1 < need then s = s:sub(1, i - 1) end
        end
    end
    return s
end

function BM.PlainName(key)
    if BM.IsSecret(key) or type(key) ~= "string" then return nil end
    key = strtrim(key)
    if key == "" then return nil end
    local stripped = key:gsub("%-[^%-]+$", "")
    return strtrim(stripped)
end

function BM.SamePlayer(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    local pa = (BM.PlainName(a) or ""):lower()
    local pb = (BM.PlainName(b) or ""):lower()
    if pa == "" or pb == "" then return false end
    if pa == pb then return true end
    local fa = pa:match("^[^ ]+") or pa
    local fb = pb:match("^[^ ]+") or pb
    if fa == fb and (pa == fa or pb == fb) then return true end
    return false
end

-- ---------------------------------------------------------------------------
-- WoW: Forever 1.60.1 Identity (regional unique "First Last" names + surnames)
-- ---------------------------------------------------------------------------
local function SurnameSep()
    local c = Constants and Constants.CharacterNameSeparatorConsts
    return (c and type(c.CHARACTERNAME_SURNAME_SEPARATOR) == "string") and c.CHARACTERNAME_SURNAME_SEPARATOR or " "
end

local function NormalizeRealm(r)
    return (tostring(r or ""):gsub("[%s%-']", "")):lower()
end

function BM.UnitKey(unit)
    unit = unit or "player"
    if not UnitExists(unit) then return nil end
    local getter = UnitNameUnmodified or UnitName
    local ok, name, second = pcall(getter, unit)
    if not ok or BM.IsSecret(name) or BM.IsSecret(second) then return nil end
    if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT then return nil end
    if type(second) ~= "string" or second == "" then return strtrim(name) end

    -- If `second` matches our realm name, it's a realm suffix (strip it)
    local ourRealm = NormalizeRealm((GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or "")
    local secNorm = NormalizeRealm(second)
    if ourRealm ~= "" and secNorm == ourRealm then
        return strtrim(name)
    end
    -- On WoW: Forever (regional unique names), `second` is the character's surname ("First Last")
    if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
        return strtrim(name .. SurnameSep() .. second)
    end
    if UnitRealmRelationship then
        local okRel, rel = pcall(UnitRealmRelationship, unit)
        if okRel and type(rel) == "number" and rel == (LE_REALM_RELATION_SAME or 1) then
            return strtrim(name .. SurnameSep() .. second)
        end
    end
    return strtrim(name)
end

local cachedMe
function BM.Me()
    if cachedMe then return cachedMe end
    local key = BM.UnitKey("player")
    if key and key ~= "" then cachedMe = key end
    return key
end

function BM.IsMe(name)
    local me = BM.Me()
    return me ~= nil and BM.SamePlayer(me, name)
end

function BM.ShortDisplay(name)
    if not name or name == "" then return "?" end
    local plain = BM.PlainName(name) or name
    if C_PlayerInfo and C_PlayerInfo.ShouldDisplaySurname and not C_PlayerInfo.ShouldDisplaySurname() then
        return plain:match("^[^ ]+") or plain
    end
    return plain
end

function BM.WhisperTarget(name)
    return BM.PlainName(name) or name
end

function BM.InOpenWorld()
    local inInstance, instType = IsInInstance()
    if not inInstance then return true end
    return instType == "none"
end

-- ---------------------------------------------------------------------------
-- Zone & map helpers
-- ---------------------------------------------------------------------------
function BM.CurrentZone()
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or nil
    local name
    if mapID and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(mapID)
        if info and type(info.name) == "string" and info.name ~= "" then
            name = info.name
        end
    end
    if not name or name == "" then
        local rz = GetRealZoneText and GetRealZoneText()
        if not BM.IsSecret(rz) and type(rz) == "string" and rz ~= "" then name = rz end
    end
    if not name or name == "" then
        local z = GetZoneText and GetZoneText()
        if not BM.IsSecret(z) and type(z) == "string" and z ~= "" then name = z end
    end
    local sub = GetSubZoneText and GetSubZoneText()
    if BM.IsSecret(sub) or type(sub) ~= "string" then sub = "" end
    return name or "Unknown Zone", mapID or 0, sub
end

function BM.PlayerCoords()
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapID or not C_Map.GetPlayerMapPosition then return nil, nil, nil end
    local pos = C_Map.GetPlayerMapPosition(mapID, "player")
    if not pos then return mapID, nil, nil end
    local x, y = pos:GetXY()
    if not x or not y or (x == 0 and y == 0) then return mapID, nil, nil end
    return mapID, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
end

-- ---------------------------------------------------------------------------
-- Class colors, validation, money & time formatting
-- ---------------------------------------------------------------------------
function BM.ValidClass(c)
    if BM.IsSecret(c) or type(c) ~= "string" then return nil end
    local up = c:upper()
    if BM.CLASSES[up] then return up end
    return BM.CLASS_BY_NAME[c:lower()]
end

function BM.ValidLevel(l)
    if BM.IsSecret(l) then return nil end
    local n = tonumber(l)
    if not n then return nil end
    n = math.floor(n)
    if n == -1 then return -1 end
    if n >= 1 and n <= 100 then return n end
    return nil
end

function BM.ValidSide(s)
    if s == "friendly" or s == "f" then return "friendly" end
    return "enemy"
end

function BM.ClassColorRGB(classToken)
    local c = classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]
    if c then return c.r, c.g, c.b end
    return 0.94, 0.91, 0.85
end

function BM.ClassHex(classToken)
    local r, g, b = BM.ClassColorRGB(classToken)
    return ("ff%02x%02x%02x"):format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end

function BM.ColorName(name, classToken)
    return "|c" .. BM.ClassHex(classToken) .. BM.ShortDisplay(name) .. "|r"
end

function BM.MoneyText(copper, compact)
    copper = math.max(0, math.floor(tonumber(copper) or 0))
    if copper == 0 then return compact and "Honor" or "No Gold (Honor)" end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = ("|cFFF2CE74%dg|r"):format(g) end
    if s > 0 then parts[#parts + 1] = ("|cFFD0D4DC%ds|r"):format(s) end
    if c > 0 and g == 0 then parts[#parts + 1] = ("|cFFD48B57%dc|r"):format(c) end
    return table.concat(parts, " ")
end

function BM.MoneyPlain(copper)
    copper = math.max(0, math.floor(tonumber(copper) or 0))
    if copper == 0 then return "Honor" end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    if g > 0 and s > 0 then return ("%dg %ds"):format(g, s) end
    if g > 0 then return ("%dg"):format(g) end
    if s > 0 then return ("%ds"):format(s) end
    return ("%dc"):format(copper)
end

function BM.ParseMoney(text)
    if type(text) ~= "string" then return 0 end
    local low = text:lower()
    if low:find("honor", 1, true) then return 0 end
    local g = tonumber(low:match("(%d+)%s*g")) or 0
    local s = tonumber(low:match("(%d+)%s*s")) or 0
    local c = tonumber(low:match("(%d+)%s*c")) or 0
    return math.min(g * 10000 + s * 100 + c, 10000 * 10000)
end

function BM.TimeAgo(ts)
    if not ts then return "just now" end
    local diff = math.max(0, time() - ts)
    if diff < 60 then return "just now" end
    if diff < 3600 then return ("%dm ago"):format(math.floor(diff / 60)) end
    if diff < 86400 then return ("%dh ago"):format(math.floor(diff / 3600)) end
    return ("%dd ago"):format(math.floor(diff / 86400))
end
BM.Ago = BM.TimeAgo

function BM.TimeLeft(exp)
    if not exp then return "" end
    local left = exp - time()
    if left <= 0 then return "expired" end
    if left < 3600 then return ("%dm left"):format(math.max(1, math.floor(left / 60))) end
    if left < 86400 then return ("%dh left"):format(math.floor(left / 3600)) end
    local d = math.floor(left / 86400)
    local h = math.floor((left % 86400) / 3600)
    return ("%dd %dh left"):format(d, h)
end

function BM.PlaySFX(kind)
    if not (BM.db and BM.db.sound) then return end
    if not PlaySound then return end
    if kind == "wanted" then
        -- Unmistakable multi-hit danger alarm when a bounty is placed on YOUR head!
        local k1 = (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959
        local k2 = (SOUNDKIT and (SOUNDKIT.PVP_THROUGH_QUEUE or SOUNDKIT.READY_CHECK)) or 8459
        local k3 = (SOUNDKIT and (SOUNDKIT.ALARM_CLOCK_WARNING_3 or SOUNDKIT.READY_CHECK)) or 8960
        pcall(PlaySound, k1, "Master")
        if C_Timer and C_Timer.After then
            C_Timer.After(0.32, function() pcall(PlaySound, k2, "Master") end)
            C_Timer.After(0.72, function() pcall(PlaySound, k3, "Master") end)
        end
        return
    elseif kind == "job_taken" then
        -- Crisp war-drum + gold coin clink when a Bounty Hunter accepts YOUR contract!
        local k1 = (SOUNDKIT and (SOUNDKIT.PVP_ENTER_QUEUE or SOUNDKIT.IG_QUEST_LIST_COMPLETE)) or 8458
        local k2 = (SOUNDKIT and (SOUNDKIT.LOOT_WINDOW_COIN_SOUND or SOUNDKIT.MONEY_FRAME_OPEN)) or 120
        pcall(PlaySound, k1, "Master")
        if C_Timer and C_Timer.After then
            C_Timer.After(0.22, function() pcall(PlaySound, k2, "Master") end)
        end
        return
    end
    local kit
    if kind == "new" or kind == "friendly" then
        kit = (SOUNDKIT and (SOUNDKIT.IG_QUEST_LOG_OPEN or SOUNDKIT.MONEY_FRAME_OPEN)) or 844
    elseif kind == "near" or kind == "group" then
        kit = (SOUNDKIT and (SOUNDKIT.READY_CHECK or SOUNDKIT.RAID_WARNING)) or 8960
    elseif kind == "claim" then
        kit = (SOUNDKIT and (SOUNDKIT.UI_EPICLOOT_TOAST or SOUNDKIT.IG_QUEST_LIST_COMPLETE)) or 31578
    elseif kind == "note" then
        -- Soft, distinct whisper chime — clearly gentler than urgent bounty alerts
        kit = (SOUNDKIT and (SOUNDKIT.TELL_MESSAGE or SOUNDKIT.IG_QUEST_LOG_OPEN)) or 3081
    elseif kind == "click" then
        kit = (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856
    end
    if kit then pcall(PlaySound, kit, "Master") end
end

function BM.Print(msg)
    print(BM.TAG .. ": " .. tostring(msg))
end
