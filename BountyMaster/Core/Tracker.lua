-- Bounty Master - Dual-faction player sightings (Enemy & Same-Faction), PARTY_KILL claims,
-- Nameplate badges, Tooltips, Group-Join warnings, and Right-Click unit menus
local ADDON, BM = ...

local Tracker = {}
BM.Tracker = Tracker

local SEEN_TTL = 15 * 60
local ALERT_GAP = 90
local SHARE_GAP = 120
local MAX_SEEN = 180

local seen = {}           -- [name] = { name, guid, side, class, race, level, t, zone }
local seenByGuid = {}
local alertedAt = {}      -- [contractKey] = GetTime()
local sharedAt = {}       -- [contractKey] = GetTime()
local noteAlertedAt = {}  -- [noteKey] = GetTime()
local currentGroupMembers = {} -- [lowerPlainName] = true
local groupWarnedBounty = {}   -- [contractKey] = true (once per group stay)
local groupWarnedNote = {}     -- [noteKey] = true (once per group stay)
local groupCheckRetries = 0
local whoCache = {}       -- [lowerPlainName] = { online = bool, zone = str, level = num, t = GetTime() }
local pendingWho = nil    -- { key = lowerPlainName, name = plainName, at = GetTime() }
local whoQueue = {}       -- ordered list of { key = lowerPlainName, name = plainName } awaiting HW-event /who
local whoQueueSet = {}    -- [lowerPlainName] = true
local probePending = {}       -- [lowerPlainName] = { name = plainName, at = GetTime(), seq = num }
local probeSuppressUntil = {} -- [lowerPlainName] = GetTime() + 4.5 (hides ERR_CHAT_PLAYER_NOT_FOUND_S)
local probeSeq = 0
local probeFilterHooked = false
local WHO_CACHE_TTL = 180
local lastPassiveRefreshAt = 0
local worldMouseHooked = false
local activePlates = {}   -- [unit] = true
local plateBadges = {}    -- [plateFrame] = badgeFrame
local lastKiller = nil    -- { name, guid, side, class, race, level, t }
local lastRecapId = nil

function Tracker.LastKiller()
    if lastKiller and (GetTime() - (lastKiller.t or 0)) <= 30 * 60 then
        return lastKiller
    end
    return nil
end

local function MatchSeenPlayer(rawName, rawGuid)
    if rawGuid and seenByGuid[rawGuid] then return seenByGuid[rawGuid] end
    if type(rawName) ~= "string" or rawName == "" then return nil end
    local clean = BM.PlainName(rawName)
    if not clean then return nil end
    if seen[clean] then return seen[clean] end
    for _, s in pairs(seen) do
        if BM.SamePlayer(s.name, clean) then return s end
    end
    return nil
end

local function ResolveKillerFromDeath()
    if not BM.InOpenWorld() then return end
    local foundName, foundGuid

    -- 1. Try Blizzard Death Recap events
    if C_DeathRecap and C_DeathRecap.GetRecapEvents then
        for _, tryId in ipairs({ lastRecapId, false }) do
            local ok, events = pcall(C_DeathRecap.GetRecapEvents, tryId or nil)
            if ok and type(events) == "table" and not BM.IsSecret(events) then
                for i = #events, 1, -1 do
                    local ev = events[i]
                    if type(ev) == "table" then
                        local src = ev.sourceName
                        local g = ev.sourceGUID
                        if type(g) ~= "string" or BM.IsSecret(g) then g = nil end
                        if type(src) == "string" and not BM.IsSecret(src) and src ~= "" then
                            local matched = MatchSeenPlayer(src, g)
                            if matched then
                                foundName, foundGuid = matched.name, matched.guid
                                break
                            end
                        end
                    end
                end
            end
            if foundName then break end
        end
    end

    -- 2. Fallback: Blizzard built-in Damage Meter (readable out of combat right after death)
    if not foundName and C_DamageMeter and C_DamageMeter.GetCombatSessionSourceFromType and Enum and Enum.DamageMeterType and Enum.DamageMeterSessionType then
        local ok, src = pcall(C_DamageMeter.GetCombatSessionSourceFromType, Enum.DamageMeterSessionType.Current, Enum.DamageMeterType.DamageTaken, UnitGUID("player"))
        if ok and type(src) == "table" and not BM.IsSecret(src) and type(src.combatSpells) == "table" then
            for _, sp in ipairs(src.combatSpells) do
                if type(sp) == "table" then
                    local det = type(sp.combatSpellDetails) == "table" and sp.combatSpellDetails or nil
                    local who = (det and type(det.unitName) == "string" and not BM.IsSecret(det.unitName) and det.unitName)
                        or (type(sp.creatureName) == "string" and not BM.IsSecret(sp.creatureName) and sp.creatureName) or nil
                    if who then
                        local matched = MatchSeenPlayer(who, nil)
                        if matched then
                            foundName, foundGuid = matched.name, matched.guid
                            if not BM.IsSecret(sp.isDeadly) and sp.isDeadly then break end
                        end
                    end
                end
            end
        end
    end

    -- 3. Final fallback: if our current target at death was a hostile player, use them
    if not foundName then
        local tInfo = Tracker.ReadPlayerUnit("target")
        if tInfo and tInfo.side == "enemy" and tInfo.guid then
            foundName, foundGuid = tInfo.name, tInfo.guid
        end
    end

    local matched = MatchSeenPlayer(foundName, foundGuid)
    if matched and matched.guid then
        lastKiller = {
            name = matched.name,
            guid = matched.guid,
            side = matched.side or "enemy",
            class = matched.class,
            race = matched.race,
            level = matched.level,
            t = GetTime(),
        }
        BM.Fire("SLAIN_BY_PLAYER", lastKiller)
    end
    lastRecapId = nil
end

-- Reads ANY player unit (enemy faction OR same faction — excludes self)
function Tracker.ReadPlayerUnit(unit)
    if not UnitExists(unit) then return nil end
    if UnitIsUnit(unit, "player") then return nil end
    local ok, isPlayer = pcall(UnitIsPlayer, unit)
    if not ok or BM.IsSecret(isPlayer) or not isPlayer then return nil end

    local name = BM.UnitKey(unit)
    if not name or BM.IsMe(name) then return nil end

    local myFac, theirFac = UnitFactionGroup("player"), UnitFactionGroup(unit)
    local side = "enemy"
    if not BM.IsSecret(theirFac) and myFac and theirFac and theirFac == myFac then
        side = "friendly"
    end

    local guid = UnitGUID(unit)
    if BM.IsSecret(guid) or type(guid) ~= "string" then guid = nil end
    local clsName, clsToken = UnitClass(unit)
    local clsBase = UnitClassBase and UnitClassBase(unit) or nil
    local detectedClass = BM.ValidClass(clsToken) or BM.ValidClass(clsBase) or BM.ValidClass(clsName)
    local race = UnitRace(unit)
    local lvl = UnitLevel(unit)
    return {
        name = name,
        guid = guid,
        side = side,
        class = detectedClass,
        race = (not BM.IsSecret(race) and type(race) == "string") and BM.Sanitize(race, 24) or nil,
        level = BM.ValidLevel(lvl),
    }
end

function Tracker.RecentPlayers(maxCount)
    local now = GetTime()
    local list = {}
    for k, s in pairs(seen) do
        if now - s.t > SEEN_TTL then
            if s.guid and seenByGuid[s.guid] == s then seenByGuid[s.guid] = nil end
            seen[k] = nil
        else
            list[#list + 1] = s
        end
    end
    table.sort(list, function(a, b) return a.t > b.t end)
    if maxCount and #list > maxCount then
        for i = #list, maxCount + 1, -1 do list[i] = nil end
    end
    return list
end

-- ---------------------------------------------------------------------------
-- Nameplate Bounty Badges (supports BOTH enemy crimson & same-faction amber-violet)
-- ---------------------------------------------------------------------------
local function GetPlate(unit)
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        return C_NamePlate.GetNamePlateForUnit(unit)
    end
    return nil
end

local function HideBadge(unit)
    local plate = GetPlate(unit)
    if plate and plateBadges[plate] then
        plateBadges[plate]:Hide()
    end
end

local function ShowBadge(unit, contract)
    if not (BM.db and BM.db.plateBadges) then
        HideBadge(unit)
        return
    end
    local plate = GetPlate(unit)
    if not plate then return end
    local badge = plateBadges[plate]
    if not badge then
        badge = CreateFrame("Frame", nil, plate)
        badge:SetSize(96, 24)
        badge:EnableMouse(false)
        badge:SetPoint("BOTTOM", plate, "TOP", 0, 2)

        badge.bg = badge:CreateTexture(nil, "BACKGROUND")
        badge.bg:SetAllPoints()
        badge.bg:SetColorTexture(0.08, 0.06, 0.09, 0.90)

        badge.topLine = badge:CreateTexture(nil, "BORDER")
        badge.topLine:SetHeight(1)
        badge.topLine:SetPoint("TOPLEFT", 0, 0)
        badge.topLine:SetPoint("TOPRIGHT", 0, 0)

        badge.botLine = badge:CreateTexture(nil, "BORDER")
        badge.botLine:SetHeight(1)
        badge.botLine:SetPoint("BOTTOMLEFT", 0, 0)
        badge.botLine:SetPoint("BOTTOMRIGHT", 0, 0)

        badge.icon = badge:CreateTexture(nil, "ARTWORK")
        badge.icon:SetSize(20, 20)
        badge.icon:SetPoint("LEFT", 3, 0)

        badge.text = badge:CreateFontString(nil, "OVERLAY")
        badge.text:SetFont("Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
        badge.text:SetPoint("LEFT", badge.icon, "RIGHT", 4, 0)
        badge.text:SetPoint("RIGHT", -4, 0)
        badge.text:SetJustifyH("LEFT")

        plateBadges[plate] = badge
    end

    local isFriendly = (contract.side == "friendly")
    if isFriendly then
        badge.icon:SetTexture(BM.MEDIA .. "mark_friendly")
        badge.topLine:SetColorTexture(0.95, 0.70, 0.26, 0.95)
        badge.botLine:SetColorTexture(0.58, 0.28, 0.78, 0.95)
    else
        badge.icon:SetTexture(BM.MEDIA .. "mark_enemy")
        badge.topLine:SetColorTexture(0.83, 0.66, 0.29, 0.95)
        badge.botLine:SetColorTexture(0.78, 0.20, 0.22, 0.95)
    end

    local pot = BM.TotalPot(contract)
    local label = pot > 0 and BM.MoneyPlain(pot) or (isFriendly and "MARKED" or "WANTED")
    badge.text:SetText((isFriendly and "|cFFE8B8FF" or "|cFFF2CE74") .. label .. "|r")
    local w = math.max(74, math.min(132, 32 + (badge.text:GetStringWidth() or 40)))
    badge:SetWidth(w)
    badge:SetFrameLevel((plate:GetFrameLevel() or 1) + 25)
    badge:Show()
end

function Tracker.RefreshAllPlates()
    for unit in pairs(activePlates) do
        local info = Tracker.ReadPlayerUnit(unit)
        local c = info and BM.TopContractOn(info.name, info.guid) or nil
        if c then ShowBadge(unit, c) else HideBadge(unit) end
    end
end

-- ---------------------------------------------------------------------------
-- Sighting pipeline (Tracks BOTH enemies & same-faction players!)
-- ---------------------------------------------------------------------------
local function TryDetectLayerFromUnit(unit)
    if not (unit and UnitExists and UnitExists(unit) and UnitGUID and BM.ExtractZoneUID) then return end
    local ok, guid = pcall(UnitGUID, unit)
    if ok and guid then
        local z = BM.ExtractZoneUID(guid)
        if z and z > 0 then
            BM.SetMyLayer(z)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Online / Offline Presence Engine (100% ToS-safe)
-- Checks: Party/Raid -> Friends -> Guild -> /who cache -> Mesh Peer -> Sightings
-- ---------------------------------------------------------------------------
local lastWhoSentAt = 0
local WHO_COOLDOWN = 5.0
local suppressedWhoFrames = {}

local function RestoreWhoFrames()
    for i = 1, #suppressedWhoFrames do
        local fr = suppressedWhoFrames[i]
        if fr and fr.RegisterEvent then
            pcall(fr.RegisterEvent, fr, "WHO_LIST_UPDATE")
        end
    end
    wipe(suppressedWhoFrames)
end

local function SuppressBlizzardWhoFrames()
    RestoreWhoFrames()
    if GetFramesRegisteredForEvent then
        local frames = { GetFramesRegisteredForEvent("WHO_LIST_UPDATE") }
        for i = 1, #frames do
            local fr = frames[i]
            if fr and fr ~= BM.eventFrame and fr.UnregisterEvent then
                pcall(fr.UnregisterEvent, fr, "WHO_LIST_UPDATE")
                suppressedWhoFrames[#suppressedWhoFrames + 1] = fr
            end
        end
    elseif FriendsFrame and FriendsFrame.IsEventRegistered and FriendsFrame:IsEventRegistered("WHO_LIST_UPDATE") then
        pcall(FriendsFrame.UnregisterEvent, FriendsFrame, "WHO_LIST_UPDATE")
        suppressedWhoFrames[#suppressedWhoFrames + 1] = FriendsFrame
    end
end

-- Update persisted Player Note zone/level/lastOnlineAt from ANY live presence source
local function SyncNotePresenceRecord(targetKey, isOnline, foundZone, foundLevel)
    if not (targetKey and BM.db and BM.db.playerNotes) then return false end
    local rec = BM.db.playerNotes[targetKey]
    if not rec then return false end
    local changed = false
    local nowEpoch = time()
    if isOnline then
        if type(foundZone) == "string" and foundZone ~= "" and rec.zone ~= foundZone then
            rec.zone = foundZone
            changed = true
        end
        if type(foundLevel) == "number" and foundLevel > 0 and rec.level ~= foundLevel then
            rec.level = foundLevel
            changed = true
        end
        if (rec.lastOnlineAt or 0) < nowEpoch - 5 then
            rec.lastOnlineAt = nowEpoch
            changed = true
        end
    end
    rec.lastCheckedAt = nowEpoch
    return changed
end

local function RemoveFromWhoQueue(key)
    if not key or not whoQueueSet[key] then return end
    whoQueueSet[key] = nil
    for i = #whoQueue, 1, -1 do
        if whoQueue[i] and whoQueue[i].key == key then
            table.remove(whoQueue, i)
        end
    end
end

local notFoundPat = nil
local function ExtractOfflineProbeName(msg)
    if type(msg) ~= "string" or (BM.IsSecret and BM.IsSecret(msg)) then return nil, nil end
    if not notFoundPat then
        local fmt = _G.ERR_CHAT_PLAYER_NOT_FOUND_S
        if type(fmt) == "string" and fmt ~= "" then
            local esc = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
            notFoundPat = "^" .. esc:gsub("%%%%s", "(.+)") .. "$"
        else
            notFoundPat = false
        end
    end
    local raw = (notFoundPat and msg:match(notFoundPat))
        or msg:match("[Nn]o player named ['\"]([^'\"]+)['\"]")
    if not raw or raw == "" then return nil, nil end
    local plain = BM.PlainName(raw) or strtrim(raw)
    if not plain or plain == "" then return nil, nil end
    return plain:lower(), plain
end

local function MatchProbeKey(tbl, low, plain)
    if not low then return nil end
    if tbl[low] then return low end
    for k, v in pairs(tbl) do
        local candName = (type(v) == "table" and v.name) or k
        if BM.SamePlayer and BM.SamePlayer(candName, plain) then
            return k
        end
    end
    return nil
end

local function EnsureProbeChatFilter()
    if probeFilterHooked then return end
    if not ChatFrame_AddMessageEventFilter then return end
    probeFilterHooked = true
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
        local low, plain = ExtractOfflineProbeName(msg)
        if not low then return false end
        local matchedKey = MatchProbeKey(probeSuppressUntil, low, plain)
        if matchedKey then
            local exp = probeSuppressUntil[matchedKey]
            if exp and GetTime() <= exp then
                return true
            end
            probeSuppressUntil[matchedKey] = nil
        end
        return false
    end)
end

-- Public helper so Sync.lua can silently whisper online peers without ever printing "No player named..." if one logged off
function Tracker.SuppressOfflineSystemMsg(name, durationSec)
    if not name or name == "" then return end
    EnsureProbeChatFilter()
    local plain = BM.PlainName(name) or name
    local key = plain:lower()
    probeSuppressUntil[key] = GetTime() + (tonumber(durationSec) or 4.5)
end

local function HandleSystemProbeOffline(msg)
    local low, plain = ExtractOfflineProbeName(msg)
    if not low then return end
    local matchedKey = MatchProbeKey(probePending, low, plain)
    if not matchedKey then return end
    probePending[matchedKey] = nil
    whoCache[matchedKey] = { online = false, zone = nil, level = nil, t = GetTime() }
    RemoveFromWhoQueue(matchedKey)
    SyncNotePresenceRecord(matchedKey, false, nil, nil)
    BM.Fire("PRESENCE_CHANGED", matchedKey, false, nil)
end

local function StartParallelPresenceProbes(candidates)
    if not (BM.Sync and BM.Sync.SendPresenceProbe) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    EnsureProbeChatFilter()
    local maxCount = math.min(15, #candidates)
    for i = 1, maxCount do
        local c = candidates[i]
        if c and c.key and c.name then
            local key = c.key
            local name = c.name
            local delay = (i - 1) * 0.08
            local function fireProbe()
                if BM.demoMode then return end
                local now = GetTime()
                probeSuppressUntil[key] = now + 4.5
                local sent = BM.Sync.SendPresenceProbe(name)
                if sent then
                    probeSeq = probeSeq + 1
                    local mySeq = probeSeq
                    probePending[key] = { name = name, at = now, seq = mySeq }
                    BM.Fire("PRESENCE_CHANGED")
                    if C_Timer and C_Timer.After then
                        C_Timer.After(1.65, function()
                            local p = probePending[key]
                            if not p or p.seq ~= mySeq then return end
                            probePending[key] = nil
                            -- No ERR_CHAT_PLAYER_NOT_FOUND_S returned -> player IS online!
                            local existing = whoCache[key]
                            local prevZone = (existing and existing.online and existing.zone) or nil
                            local prevLvl = (existing and existing.online and existing.level) or nil
                            whoCache[key] = { online = true, zone = prevZone, level = prevLvl, t = GetTime() }
                            SyncNotePresenceRecord(key, true, prevZone, prevLvl)
                            BM.Fire("PRESENCE_CHANGED", key, true, prevZone)
                        end)
                    end
                end
            end
            if delay <= 0 or not (C_Timer and C_Timer.After) then
                fireProbe()
            else
                C_Timer.After(delay, fireProbe)
            end
        end
    end
end

-- Check if player is ALREADY resolved by zero-cost passive sources (Party/Raid, Friends, Guild, Peer Mesh)
local function ResolvePassivePresence(plain, low)
    if BM.Me and BM.IsMe(plain) then
        return "online", BM.CurrentZone and BM.CurrentZone() or nil, UnitLevel and UnitLevel("player") or nil
    end

    -- 1) Party / Raid live connection + live zone
    if IsInGroup and IsInGroup() then
        local raid = IsInRaid and IsInRaid()
        local n = GetNumGroupMembers and GetNumGroupMembers() or 0
        if GetRaidRosterInfo then
            for i = 1, n do
                local rName, _, _, rLvl, _, _, rZone, rOnline = GetRaidRosterInfo(i)
                if rName and (BM.PlainName(rName) or rName):lower() == low then
                    local z = (type(rZone) == "string" and rZone ~= "" and rZone ~= "Offline") and rZone or nil
                    local l = (type(rLvl) == "number" and rLvl > 0) and rLvl or nil
                    return rOnline and "online" or "offline", z, l
                end
            end
        end
        for i = 1, raid and n or (n - 1) do
            local u = (raid and "raid" or "party") .. i
            local uName = BM.UnitKey and BM.UnitKey(u)
            if uName and BM.SamePlayer(uName, plain) then
                local lvl = UnitLevel and UnitLevel(u) or nil
                if UnitIsConnected and UnitIsConnected(u) then
                    return "online", nil, (type(lvl) == "number" and lvl > 0) and lvl or nil
                end
                return "offline", nil, (type(lvl) == "number" and lvl > 0) and lvl or nil
            end
        end
    end

    -- 2) Friends list (same-faction exact Online/Offline + live zone + level)
    if C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        local nf = C_FriendList.GetNumFriends() or 0
        for i = 1, nf do
            local fi = C_FriendList.GetFriendInfoByIndex(i)
            if fi and fi.name and (BM.PlainName(fi.name) or fi.name):lower() == low then
                local z = (fi.connected and type(fi.area) == "string" and fi.area ~= "") and fi.area or nil
                local l = (type(fi.level) == "number" and fi.level > 0) and fi.level or nil
                return fi.connected and "online" or "offline", z, l
            end
        end
    end

    -- 3) Guild roster (same-faction exact Online/Offline + live zone + level)
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        local ng = GetNumGuildMembers() or 0
        for i = 1, ng do
            local gName, _, _, gLvl, _, gZone, _, _, gOnline = GetGuildRosterInfo(i)
            if gName and (BM.PlainName(gName) or gName):lower() == low then
                local z = (gOnline and type(gZone) == "string" and gZone ~= "") and gZone or nil
                local l = (type(gLvl) == "number" and gLvl > 0) and gLvl or nil
                return gOnline and "online" or "offline", z, l
            end
        end
    end

    -- 4) Active Bounty Master silent peer mesh (with live zone)
    if BM.Sync and BM.Sync.GetPeerInfo then
        local peer = BM.Sync.GetPeerInfo(plain)
        if peer then
            local z = (type(peer.zone) == "string" and peer.zone ~= "") and peer.zone or nil
            return "online", z, nil
        end
    end

    return nil, nil, nil
end

-- Sync all noted players against Party/Raid, Friends, Guild & Peer Mesh (zero HW-event requirement!)
function Tracker.SyncAllPassivePresence(requestServerRefresh)
    if requestServerRefresh then
        local now = GetTime()
        if (now - lastPassiveRefreshAt) >= 10.0 then
            lastPassiveRefreshAt = now
            if C_FriendList and C_FriendList.ShowFriends then
                pcall(C_FriendList.ShowFriends)
            end
            if IsInGuild and IsInGuild() then
                if C_GuildInfo and C_GuildInfo.GuildRoster then
                    pcall(C_GuildInfo.GuildRoster)
                elseif GuildRoster then
                    pcall(GuildRoster)
                end
            end
        end
    end

    if not (BM.db and BM.db.playerNotes) then return false end
    local anyChanged = false
    for k, rec in pairs(BM.db.playerNotes) do
        if rec and rec.name then
            local plain = BM.PlainName(rec.name) or rec.name
            local low = plain:lower()
            local st, z, lvl = ResolvePassivePresence(plain, low)
            if st == "online" or st == "offline" then
                RemoveFromWhoQueue(low)
                if SyncNotePresenceRecord(k, st == "online", z, lvl) then
                    anyChanged = true
                end
            end
        end
    end
    if anyChanged then
        BM.Fire("PRESENCE_CHANGED")
    end
    return anyChanged
end

function Tracker.CheckOnlineWho(name)
    if not (name and name ~= "") then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    local now = GetTime()
    local plain = BM.PlainName(name) or name
    local key = plain:lower()
    if (now - lastWhoSentAt) < WHO_COOLDOWN then
        -- Put at front of queue so the next click after cooldown checks this exact player first!
        if not whoQueueSet[key] then
            whoQueueSet[key] = true
            table.insert(whoQueue, 1, { key = key, name = plain })
            BM.Fire("PRESENCE_CHANGED")
        end
        return false
    end
    RemoveFromWhoQueue(key)

    -- Suppress ALL Blizzard frames listening to WHO_LIST_UPDATE (including WoW: Forever Looking for Group / WhoFrame!)
    SuppressBlizzardWhoFrames()
    C_Timer.After(4.5, RestoreWhoFrames)

    if C_FriendList and C_FriendList.SendWho then
        pendingWho = { key = key, name = plain, at = now }
        lastWhoSentAt = now
        if C_FriendList.SetWhoToUi then pcall(C_FriendList.SetWhoToUi, true) end
        pcall(C_FriendList.SendWho, 'n-"' .. plain .. '"')
        BM.Fire("PRESENCE_CHANGED")
        return true
    elseif SendWho then
        pendingWho = { key = key, name = plain, at = now }
        lastWhoSentAt = now
        if SetWhoToUI then pcall(SetWhoToUI, 1) end
        pcall(SendWho, 'n-"' .. plain .. '"')
        BM.Fire("PRESENCE_CHANGED")
        return true
    end
    RestoreWhoFrames()
    return false
end

-- Pop and query the next queued noted player (MUST only be called from a real hardware event!)
function Tracker.DrainWhoQueue()
    if #whoQueue == 0 then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    local now = GetTime()
    if pendingWho and (now - (pendingWho.at or 0)) < 6.0 then return false end
    if (now - lastWhoSentAt) < WHO_COOLDOWN then return false end

    while #whoQueue > 0 do
        local item = table.remove(whoQueue, 1)
        if item and item.key then
            whoQueueSet[item.key] = nil
            -- Skip if passive sources or parallel probe already resolved them (offline OR online with known zone)
            local st, pz = ResolvePassivePresence(item.name, item.key)
            local wc = whoCache[item.key]
            local wcFresh = wc and (now - wc.t) <= WHO_CACHE_TTL
            local alreadyDone = (st == "offline")
                or (st == "online" and pz and pz ~= "")
                or (wcFresh and wc.online == false)
                or (wcFresh and wc.online == true and wc.zone and wc.zone ~= "")
            if not alreadyDone then
                return Tracker.CheckOnlineWho(item.name)
            end
        end
    end
    return false
end

-- Queue all unchecked/stale same-faction noted players, fire parallel presence probes for ALL of them at once,
-- and immediately run #1 /who inside the calling click for instant live zone!
function Tracker.QueueNotesOnlineRefresh(force)
    Tracker.SyncAllPassivePresence(true)
    if not (BM.db and BM.db.playerNotes) then return 0 end

    local now = GetTime()
    local candidates = {}
    for _, rec in pairs(BM.db.playerNotes) do
        if rec and rec.name and rec.side ~= "enemy" then
            local plain = BM.PlainName(rec.name) or rec.name
            local low = plain:lower()
            local passiveSt, passiveZone = ResolvePassivePresence(plain, low)
            local resolvedPassive = (passiveSt == "offline") or (passiveSt == "online" and passiveZone and passiveZone ~= "")
            if not resolvedPassive then
                local wc = whoCache[low]
                local age = wc and (now - wc.t) or math.huge
                local missingZone = wc and wc.online and (not wc.zone or wc.zone == "")
                if force or age > WHO_CACHE_TTL or missingZone then
                    candidates[#candidates + 1] = { key = low, name = plain, age = age }
                end
            end
        end
    end
    table.sort(candidates, function(a, b)
        if a.age ~= b.age then return a.age > b.age end
        return a.name < b.name
    end)

    for i = 1, #candidates do
        local c = candidates[i]
        if not whoQueueSet[c.key] and not (pendingWho and pendingWho.key == c.key) then
            whoQueueSet[c.key] = true
            whoQueue[#whoQueue + 1] = { key = c.key, name = c.name }
        end
    end

    if #candidates > 0 then
        -- 1) Fire simultaneous invisible addon whisper probes for ALL candidates (0s cooldown, resolves offline & BM peers in ~0.15s, online non-BM in 1.65s!)
        StartParallelPresenceProbes(candidates)
        -- 2) Also fire /who for candidate #1 right inside this hardware click to fetch live zone for non-BM players
        Tracker.DrainWhoQueue()
        BM.Fire("PRESENCE_CHANGED")
    end
    return #candidates
end

function Tracker.GetWhoQueueStatus(name)
    local now = GetTime()
    local cdLeft = math.max(0, math.ceil(WHO_COOLDOWN - (now - lastWhoSentAt)))
    local totalLeft = #whoQueue + ((pendingWho and (now - (pendingWho.at or 0)) <= 6.0) and 1 or 0)
    if not name or name == "" then
        return nil, cdLeft, totalLeft
    end
    local key = (BM.PlainName(name) or name):lower()
    if (pendingWho and pendingWho.key == key and (now - (pendingWho.at or 0)) <= 6.0)
        or (probePending[key] and (now - (probePending[key].at or 0)) <= 3.0)
    then
        return "checking", cdLeft, totalLeft
    end
    if whoQueueSet[key] then
        return "queued", cdLeft, totalLeft
    end
    return nil, cdLeft, totalLeft
end

-- Silently check the oldest unchecked same-faction noted player (must be called from a hardware click!)
function Tracker.RefreshNextNotedPlayerWho()
    return Tracker.QueueNotesOnlineRefresh(false) > 0
end

local function HandleWhoUpdate()
    local now = GetTime()
    local num = (C_FriendList and C_FriendList.GetNumWhoResults and C_FriendList.GetNumWhoResults())
        or (GetNumWhoResults and GetNumWhoResults()) or 0

    -- Passively update EVERY noted player present in ANY /who result (even manual /who!)
    local anyPassiveHit = false
    local targetKey = pendingWho and pendingWho.key or nil
    local foundOnline = false
    local foundZone = nil
    local foundLevel = nil

    for i = 1, num do
        local wName, wArea, wLvl
        if C_FriendList and C_FriendList.GetWhoInfo then
            local wi = C_FriendList.GetWhoInfo(i)
            if wi then wName, wArea, wLvl = wi.fullName, wi.area, wi.level end
        elseif GetWhoInfo then
            local n, _, l, _, _, a = GetWhoInfo(i)
            wName, wArea, wLvl = n, a, l
        end
        if wName and wName ~= "" then
            local lk = (BM.PlainName(wName) or wName):lower()
            local z = (type(wArea) == "string" and wArea ~= "") and wArea or nil
            local l = (type(wLvl) == "number" and wLvl > 0) and wLvl or nil
            if targetKey and lk == targetKey then
                foundOnline = true
                foundZone = z
                foundLevel = l
            end
            if BM.db and BM.db.playerNotes and BM.db.playerNotes[lk] then
                probePending[lk] = nil
                whoCache[lk] = { online = true, zone = z, level = l, t = now }
                RemoveFromWhoQueue(lk)
                SyncNotePresenceRecord(lk, true, z, l)
                anyPassiveHit = true
            end
        end
    end

    if not pendingWho then
        if anyPassiveHit then
            BM.Fire("PRESENCE_CHANGED")
        end
        return
    end

    if (now - (pendingWho.at or 0)) > 8 then
        pendingWho = nil
        RestoreWhoFrames()
        if anyPassiveHit then BM.Fire("PRESENCE_CHANGED") end
        return
    end

    probePending[targetKey] = nil
    whoCache[targetKey] = { online = foundOnline, zone = foundZone, level = foundLevel, t = now }
    pendingWho = nil
    if C_Timer and C_Timer.After then
        C_Timer.After(0.15, RestoreWhoFrames)
    else
        RestoreWhoFrames()
    end

    -- Persist fresh live zone & level directly into the user's personal Player Note!
    SyncNotePresenceRecord(targetKey, foundOnline, foundZone, foundLevel)
    BM.Fire("PRESENCE_CHANGED", targetKey, foundOnline, foundZone)

    -- UI-only refresh after WHO_COOLDOWN so any queued badge/button countdown updates cleanly (never calls SendWho!)
    if #whoQueue > 0 and C_Timer and C_Timer.After then
        local waitSec = math.max(0.2, WHO_COOLDOWN - (GetTime() - lastWhoSentAt) + 0.15)
        C_Timer.After(waitSec, function()
            BM.Fire("PRESENCE_CHANGED")
        end)
    end
end

function Tracker.GetOnlineStatus(name, guid, side, contract)
    if not name or name == "" then return "unknown", nil end
    if BM.demoMode then
        local low = (BM.PlainName(name) or name):lower()
        if low == "vexblade" or low == "lyra dawn" then return "online", nil end
        if low == "greedfang" then return "offline", nil end
        return "recent", 6 * 60
    end

    local plain = BM.PlainName(name) or name
    local low = plain:lower()

    -- 1-3 + 5) Instant zero-cooldown sources: Self, Party/Raid, Friends, Guild, BountyMaster Peer Mesh
    local passiveSt, passiveZone = ResolvePassivePresence(plain, low)
    if passiveSt == "online" or passiveSt == "offline" then
        return passiveSt, passiveZone
    end

    -- 4) Recent on-demand /who check cache
    local wc = whoCache[low]
    if wc and (GetTime() - wc.t) <= WHO_CACHE_TTL then
        return wc.online and "online" or "offline", wc.zone
    end

    -- 6) Live local sighting (works for BOTH enemies & allies!)
    local s = MatchSeenPlayer(plain, guid)
    if s and s.t then
        local age = GetTime() - s.t
        if age <= 10 * 60 then return "online", age end
        if age <= 45 * 60 then return "recent", age end
    end

    -- 7) Global crowd-sourced contract sighting (works for ENEMIES via R2/mesh!)
    if contract and contract.seen and contract.seen.t and contract.seen.t > 0 then
        local age = math.max(0, time() - contract.seen.t)
        if age <= 10 * 60 then return "online", age end
        if age <= 45 * 60 then return "recent", age end
    end

    return "unknown", nil
end

local function IsUnitInMyGroup(unit, name)
    if unit then
        if UnitInParty and UnitInParty(unit) then return true end
        if UnitInRaid and UnitInRaid(unit) then return true end
    end
    if type(name) == "string" and name ~= "" then
        local low = (BM.PlainName(name) or name):lower()
        if currentGroupMembers[low] then return true end
        for mk in pairs(currentGroupMembers) do
            if BM.SamePlayer(mk, name) then return true end
        end
    end
    return false
end

local function InspectUnit(unit)
    if not BM.db or not BM.InOpenWorld() then return end

    -- 0. Passive Layer/Shard detection from ANY nearby NPC/mob/pet/guard (100% ToS-safe)
    TryDetectLayerFromUnit(unit)

    local info = Tracker.ReadPlayerUnit(unit)
    if not info then return end

    -- 1. If same-faction player, silently ping for global mesh sync
    if info.side == "friendly" and BM.Sync then
        BM.Sync.PingFriendlyUnit(unit)
    end

    -- 2. Record sighting in recent players cache (so user can post bounty on ANY passerby!)
    local now = GetTime()
    local zone, mapID, sub = BM.CurrentZone()
    local rec = seen[info.name]
    if not rec then
        local n, oldestKey, oldestT = 0, nil, math.huge
        for k, v in pairs(seen) do
            n = n + 1
            if v.t < oldestT then oldestKey, oldestT = k, v.t end
        end
        if n >= MAX_SEEN and oldestKey then seen[oldestKey] = nil end
        rec = { name = info.name }
        seen[info.name] = rec
    end
    rec.guid = info.guid or rec.guid
    rec.side = info.side
    rec.class = info.class or rec.class
    rec.race = info.race or rec.race
    rec.level = info.level or rec.level
    rec.zone = zone
    rec.t = now
    if rec.guid then seenByGuid[rec.guid] = rec end

    -- 3. Check if this player has an active bounty
    local contract = BM.TopContractOn(info.name, info.guid)
    if activePlates[unit] then
        if contract then ShowBadge(unit, contract) else HideBadge(unit) end
    end

    if contract then
        if info.guid and not contract.guid then contract.guid = info.guid end
        if info.class and not contract.class then contract.class = info.class end
        if info.level and (not contract.level or contract.level == 0) then contract.level = info.level end

        local m, x, y = BM.PlayerCoords()
        local myLid, myLnum = BM.GetMyLayer()
        if m and x and y then
            BM.ApplySighting(contract, BM.Me() or "You", zone, sub, m, x, y, time(), myLid, myLnum)
            if not sharedAt[contract.key] or now - sharedAt[contract.key] >= SHARE_GAP then
                sharedAt[contract.key] = now
                if BM.Sync then
                    BM.Sync.BroadcastSighting(contract, m, x, y, sub, zone, myLid, myLnum)
                end
                -- Crowd-sourced sighting: push updated zone + coords + live Layer ID globally via Companion -> Cloudflare R2!
                if not BM.demoMode and BM.QueueCompanionOut then
                    BM.QueueCompanionOut("SIGHTING", {
                        key = contract.key,
                        by = BM.Me() or "Bounty Hunter",
                        zone = zone or contract.zone or "",
                        sub = sub or "",
                        mapID = m or 0,
                        x = x or 0,
                        y = y or 0,
                        layerId = myLid or 0,
                        layerNum = myLnum or 0,
                        at = time(),
                    })
                end
            end
        end

        local inMyGroup = IsUnitInMyGroup(unit, info.name)
        if BM.db.alertNear and not inMyGroup and (not alertedAt[contract.key] or now - alertedAt[contract.key] >= ALERT_GAP) then
            alertedAt[contract.key] = now
            BM.Fire("TARGET_SPOTTED_NEAR", contract, sub, x, y)
        end
    else
        -- 4. Personal Player Note proximity alert (clearly distinct + softer sound than bounty alerts!)
        -- Skipped while this player is already in our party/raid (group-join warning handles it once on join).
        local noteRec = BM.GetPlayerNote and BM.GetPlayerNote(info.name, info.guid) or nil
        if noteRec then
            -- Keep stored metadata fresh passively
            if info.guid and not noteRec.guid then noteRec.guid = info.guid end
            if info.level and info.level > 0 then noteRec.level = info.level end
            local inMyGroup = IsUnitInMyGroup(unit, info.name)
            if BM.db.alertNear and not inMyGroup and (not noteAlertedAt[noteRec.key] or (now - noteAlertedAt[noteRec.key] >= ALERT_GAP)) then
                noteAlertedAt[noteRec.key] = now
                local _, x, y = BM.PlayerCoords()
                BM.Fire("NOTE_SPOTTED_NEAR", noteRec, sub, x, y)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Group-Join Warning: fires ONCE immediately when a marked/noted player joins your party/raid,
-- never repeats while staying in the same group, and resets if either player leaves & rejoins.
-- ---------------------------------------------------------------------------
local function ResetGroupWarnings()
    wipe(currentGroupMembers)
    wipe(groupWarnedBounty)
    wipe(groupWarnedNote)
    groupCheckRetries = 0
end

local function ReadGroupMember(unit, raidIndex, isRaid)
    if UnitExists(unit) and UnitIsUnit(unit, "player") then
        return nil, false
    end
    local info = Tracker.ReadPlayerUnit(unit)
    if info and info.name and info.name ~= "" then
        return info, false
    end

    -- Fallback for newly joined / cross-layer / out-of-range group members whose
    -- UnitIsPlayer or UnitName may transiently lag behind GROUP_ROSTER_UPDATE.
    local name = BM.UnitKey(unit)
    if (not name or name == "" or name == UNKNOWNOBJECT or name == "Unknown") and isRaid and GetRaidRosterInfo and raidIndex then
        local ok, rName = pcall(GetRaidRosterInfo, raidIndex)
        if ok and not BM.IsSecret(rName) and type(rName) == "string" and rName ~= "" and rName ~= UNKNOWNOBJECT and rName ~= "Unknown" then
            name = BM.PlainName(rName)
        end
    end
    if name and name ~= "" and name ~= UNKNOWNOBJECT and name ~= "Unknown" then
        if BM.IsMe(name) then return nil, false end
        local guid = UnitGUID and UnitGUID(unit) or nil
        if BM.IsSecret(guid) or type(guid) ~= "string" then guid = nil end
        return { name = name, guid = guid }, false
    end

    -- Slot exists in the group, but client has not resolved its name yet
    return nil, true
end

local function CheckGroupForMarkedPlayers(silent)
    if not BM.db then return end
    local inGroup = IsInGroup and IsInGroup()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if not inGroup or n <= 1 then
        ResetGroupWarnings()
        return
    end

    local raid = IsInRaid and IsInRaid() or false
    local count = raid and n or (n - 1)
    local seenNow = {}
    local seenBounties = {}
    local seenNotes = {}
    local hasUnresolved = false

    for i = 1, count do
        local unit = (raid and "raid" or "party") .. i
        local info, unresolved = ReadGroupMember(unit, i, raid)
        if unresolved then
            hasUnresolved = true
        elseif info and info.name then
            local mkey = (BM.PlainName(info.name) or info.name):lower()
            if mkey ~= "" then
                seenNow[mkey] = true
                local c = BM.TopContractOn(info.name, info.guid)
                if c then
                    seenBounties[c.key] = true
                    if not groupWarnedBounty[c.key] then
                        groupWarnedBounty[c.key] = true
                        if not silent and BM.db.alertGroup then
                            BM.Fire("GROUP_BOUNTY_WARNING", c)
                        end
                    end
                else
                    local noteRec = BM.GetPlayerNote and BM.GetPlayerNote(info.name, info.guid) or nil
                    if noteRec then
                        if info.guid and not noteRec.guid then noteRec.guid = info.guid end
                        if info.level and info.level > 0 then noteRec.level = info.level end
                        seenNotes[noteRec.key] = true
                        if not groupWarnedNote[noteRec.key] then
                            groupWarnedNote[noteRec.key] = true
                            if not silent and BM.db.alertGroup then
                                BM.Fire("NOTE_GROUP_WARNING", noteRec)
                            end
                        end
                    end
                end
            end
        end
    end

    -- Only prune departed members when all active slots resolved cleanly so transient
    -- "Unknown" states during zone/layer transitions never cause duplicate warnings.
    if not hasUnresolved then
        groupCheckRetries = 0
        for k in pairs(currentGroupMembers) do
            if not seenNow[k] then currentGroupMembers[k] = nil end
        end
        for ck in pairs(groupWarnedBounty) do
            if not seenBounties[ck] then groupWarnedBounty[ck] = nil end
        end
        for nk in pairs(groupWarnedNote) do
            if not seenNotes[nk] then groupWarnedNote[nk] = nil end
        end
    elseif groupCheckRetries < 8 then
        groupCheckRetries = groupCheckRetries + 1
        BM.Debounce("group_check_retry", 0.8, function()
            CheckGroupForMarkedPlayers(silent)
        end)
    end

    for k in pairs(seenNow) do
        currentGroupMembers[k] = true
    end
end

local function ScheduleGroupCheck(silent)
    groupCheckRetries = 0
    BM.Debounce("group_check", 0.25, function()
        CheckGroupForMarkedPlayers(silent)
    end)
end

-- ---------------------------------------------------------------------------
-- Kill detection via PARTY_KILL (open world & FFA arenas)
-- ---------------------------------------------------------------------------
local function IsMyKill(killerGUID)
    if BM.IsSecret(killerGUID) or type(killerGUID) ~= "string" then return false end
    if killerGUID == UnitGUID("player") then return true end
    if UnitExists("pet") and killerGUID == UnitGUID("pet") then return true end
    return false
end

local function OnPartyKill(killerGUID, victimGUID)
    if not BM.db or not BM.InOpenWorld() then return end
    if not IsMyKill(killerGUID) then return end
    if BM.IsSecret(victimGUID) or type(victimGUID) ~= "string" then return end

    local s = seenByGuid[victimGUID]
    local victimName = s and s.name or nil
    if not victimName and GetPlayerInfoByGUID then
        local ok, _, _, _, _, _, name = pcall(GetPlayerInfoByGUID, victimGUID)
        if ok and not BM.IsSecret(name) and type(name) == "string" and name ~= "" then
            victimName = BM.PlainName(name)
        end
    end
    if not victimName then return end

    local contracts = BM.ContractsOn(victimName, victimGUID)
    if #contracts == 0 then return end
    local zone = BM.CurrentZone()
    local me = BM.Me() or "You"
    local myLvl = UnitLevel and UnitLevel("player") or 0
    local now = time()
    BM.AuditHunterJobs(now)

    -- Only contracts where YOU actively clicked "Take Job" (within 1h timer) can be completed!
    local activeForMe = {}
    for i = 1, #contracts do
        if BM.HasActiveJob(contracts[i], me, now) then
            activeForMe[#activeForMe + 1] = contracts[i]
        end
    end
    if #activeForMe == 0 then
        BM.Print(BM.L("MSG_NO_JOB_TAKEN", BM.ShortDisplay(victimName)))
        return
    end

    -- Mandatory Corpse Proof Photo: hunter must click the corpse & press "Snap Proof Photo" to complete!
    if BM.ProofCapture and BM.ProofCapture.RequireProof then
        BM.ProofCapture.RequireProof(activeForMe, victimName, victimGUID, zone, me, myLvl)
    else
        for i = 1, #activeForMe do
            BM.FulfilContract(activeForMe[i], me, zone, true, { victimGUID = victimGUID, killerLevel = myLvl })
        end
    end
end

-- ---------------------------------------------------------------------------
-- Tooltip integration (Enemy AND Same-Faction players!)
-- ---------------------------------------------------------------------------
local function AddBountyTooltip(tooltip)
    if not (BM.db and BM.db.tooltips) then return end
    if not tooltip or not tooltip.GetUnit then return end
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    if not ok or BM.IsSecret(unit) or not unit then return end
    local info = Tracker.ReadPlayerUnit(unit)
    if not info then return end

    local c = BM.TopContractOn(info.name, info.guid)
    local noteRec = BM.GetPlayerNote and BM.GetPlayerNote(info.name, info.guid) or nil
    if not c and not noteRec then return end

    local added = false
    if c then
        local pot, backers = BM.TotalPot(c)
        local isFriendly = (c.side == "friendly")
        tooltip:AddLine(" ")
        if isFriendly then
            tooltip:AddLine("|cFFD4A84BBOUNTY MASTER|r  |cFFD088FF• MARKED (SAME FACTION)|r")
        else
            tooltip:AddLine("|cFFD4A84BBOUNTY MASTER|r  |cFFE5484D• WANTED TARGET|r")
        end
        local backerTxt = backers > 0 and (" (+" .. backers .. " backers)") or ""
        tooltip:AddDoubleLine(
            "Reward: " .. BM.MoneyText(pot) .. backerTxt,
            "|cFF9A92A6by " .. BM.ShortDisplay(c.poster) .. "|r"
        )
        if c.note and c.note ~= "" then
            tooltip:AddLine('"' .. c.note .. '"', 0.90, 0.85, 0.72, true)
        end
        added = true
    end

    if noteRec and noteRec.note and noteRec.note ~= "" then
        if not added then tooltip:AddLine(" ") end
        local tagCol, tagLbl = "|cFFF2CE74", BM.L("NOTE_TAG_NEUTRAL")
        if noteRec.tag == "kos" then
            tagCol, tagLbl = "|cFFE5484D", BM.L("NOTE_TAG_KOS")
        elseif noteRec.tag == "avoid" then
            tagCol, tagLbl = "|cFFD088FF", BM.L("NOTE_TAG_AVOID")
        elseif noteRec.tag == "friend" then
            tagCol, tagLbl = "|cFF38B27A", BM.L("NOTE_TAG_FRIEND")
        end
        tooltip:AddLine(BM.L("NOTE_TIP_HDR") .. tagCol .. "[" .. tagLbl:upper() .. "]|r")
        local preview = noteRec.note:gsub("\n+", " | ")
        if #preview > 180 then preview = preview:sub(1, 177) .. "..." end
        tooltip:AddLine(preview, 0.93, 0.89, 0.78, true)
    end
    tooltip:Show()
end

-- ---------------------------------------------------------------------------
-- Right-click unit popup menu on BOTH enemy & friendly player frames!
-- ---------------------------------------------------------------------------
local function HookUnitMenu()
    if not (Menu and Menu.ModifyMenu) then return end
    local menuTags = {
        "MENU_UNIT_ENEMY_PLAYER", "MENU_UNIT_PLAYER",
        "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_FRIEND",
    }
    for _, tag in ipairs(menuTags) do
        pcall(Menu.ModifyMenu, tag, function(_, rootDescription, contextData)
            local info
            if contextData and contextData.unit then
                info = Tracker.ReadPlayerUnit(contextData.unit)
            elseif contextData and type(contextData.name) == "string" and contextData.name ~= "" then
                local plain = BM.PlainName(contextData.name)
                if plain and not BM.IsMe(plain) then
                    local s = MatchSeenPlayer(plain, nil)
                    info = (s and s.guid) and s or { name = plain }
                end
            end
            if not (info and info.name and info.name ~= "") then return end
            local canBounty = info.guid and (BM.ALLOW_SAME_FACTION or info.side ~= "friendly")
            rootDescription:CreateDivider()
            if canBounty then
                rootDescription:CreateButton("|cFFD4A84BPost Bounty (Bounty Master)|r", function()
                    if BM.OpenPostModal then BM.OpenPostModal(info) end
                end)
            end
            rootDescription:CreateButton(BM.L("NOTE_MENU_BTN"), function()
                if BM.OpenNoteModal then BM.OpenNoteModal(info) end
            end)
        end)
    end
end

-- ---------------------------------------------------------------------------
-- Start
-- ---------------------------------------------------------------------------
function Tracker.Start()
    BM.On("NAME_PLATE_UNIT_ADDED", function(unit)
        if type(unit) ~= "string" then return end
        activePlates[unit] = true
        InspectUnit(unit)
    end)
    BM.On("NAME_PLATE_UNIT_REMOVED", function(unit)
        if type(unit) ~= "string" then return end
        activePlates[unit] = nil
        HideBadge(unit)
    end)
    BM.On("PLAYER_TARGET_CHANGED", function() InspectUnit("target") end)
    BM.On("UPDATE_MOUSEOVER_UNIT", function() InspectUnit("mouseover") end)
    BM.On("UNIT_TARGET", function(u)
        if u == "player" or u == "party1" or u == "target" then
            TryDetectLayerFromUnit(u .. "target")
        end
    end)
    BM.On("PLAYER_ENTERING_WORLD", function(isInitialLogin, isReloadingUi)
        if isReloadingUi then
            CheckGroupForMarkedPlayers(true)
        end
        C_Timer.After(1.2, function()
            CheckGroupForMarkedPlayers(isReloadingUi and true or false)
            TryDetectLayerFromUnit("target")
            TryDetectLayerFromUnit("mouseover")
            if C_NamePlate and C_NamePlate.GetNamePlates then
                for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
                    if plate and plate.namePlateUnitToken then
                        TryDetectLayerFromUnit(plate.namePlateUnitToken)
                    end
                end
            end
        end)
    end)
    BM.On("ZONE_CHANGED_NEW_AREA", function()
        C_Timer.After(1.0, function()
            if C_NamePlate and C_NamePlate.GetNamePlates then
                for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
                    if plate and plate.namePlateUnitToken then
                        TryDetectLayerFromUnit(plate.namePlateUnitToken)
                    end
                end
            end
        end)
    end)
    BM.On("GROUP_ROSTER_UPDATE", function()
        ScheduleGroupCheck(false)
        Tracker.SyncAllPassivePresence(false)
        BM.Fire("PRESENCE_CHANGED")
    end)
    BM.On("GROUP_JOINED", function()
        ScheduleGroupCheck(false)
        Tracker.SyncAllPassivePresence(false)
        BM.Fire("PRESENCE_CHANGED")
    end)
    BM.On("GROUP_LEFT", function()
        ResetGroupWarnings()
        BM.Fire("PRESENCE_CHANGED")
    end)
    BM.On("UNIT_NAME_UPDATE", function(unit)
        if type(unit) == "string" and (unit:match("^party%d+$") or unit:match("^raid%d+$")) then
            ScheduleGroupCheck(false)
        end
    end)
    BM.On("WHO_LIST_UPDATE", HandleWhoUpdate)
    BM.On("FRIENDLIST_UPDATE", function()
        Tracker.SyncAllPassivePresence(false)
        BM.Fire("PRESENCE_CHANGED")
    end)
    BM.On("GUILD_ROSTER_UPDATE", function()
        Tracker.SyncAllPassivePresence(false)
        BM.Fire("PRESENCE_CHANGED")
    end)

    -- Taint-free hardware-event piggyback: whenever Player Notes queued multiple non-friend /who checks,
    -- any natural mouse click in the world after the 5s server cooldown silently checks the next queued player!
    if not worldMouseHooked and WorldFrame and WorldFrame.HookScript then
        worldMouseHooked = true
        WorldFrame:HookScript("OnMouseDown", function()
            if #whoQueue > 0 then
                Tracker.DrainWhoQueue()
            end
        end)
    end
    BM.On("CHAT_MSG_SYSTEM", function(msg)
        if type(msg) == "string" and not BM.IsSecret(msg) then
            local id = msg:match("|Hdeathrecap:(%d+)")
            if id then lastRecapId = tonumber(id) end
            HandleSystemProbeOffline(msg)
        end
    end)
    BM.Listen("PEER_PRESENCE_REPLY", function(sender, pZone, pLvl)
        if not sender or sender == "" then return end
        local plain = BM.PlainName(sender) or sender
        local key = plain:lower()
        local z = (type(pZone) == "string" and pZone ~= "") and pZone or nil
        local l = (type(pLvl) == "number" and pLvl > 0) and pLvl or nil
        probePending[key] = nil
        whoCache[key] = { online = true, zone = z, level = l, t = GetTime() }
        RemoveFromWhoQueue(key)
        SyncNotePresenceRecord(key, true, z, l)
        BM.Fire("PRESENCE_CHANGED", key, true, z)
    end)
    BM.On("PLAYER_DEAD", function()
        C_Timer.After(0.45, ResolveKillerFromDeath)
    end)
    BM.Listen("SLAIN_BY_PLAYER", function(killer)
        -- Automatically open Post Bounty pre-filled with killer's Name, Class, Level & GUID!
        if killer and BM.db and BM.db.autoOpenOnDeath and BM.OpenPostModal then
            C_Timer.After(0.25, function()
                if BM.OpenPostModal then BM.OpenPostModal(killer) end
            end)
        end
    end)
    BM.On("PARTY_KILL", OnPartyKill)
    BM.Listen("CONTRACTS_CHANGED", Tracker.RefreshAllPlates)

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, function(tooltip)
            if tooltip == GameTooltip then AddBountyTooltip(tooltip) end
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetUnit", AddBountyTooltip)
    end

    HookUnitMenu()
end
