-- Bounty Master - Global contract store, dual-faction support, pots, expiry, and demo preview
local ADDON, BM = ...

local MAX_CONTRACTS = 300
local MAX_OPEN_PER_POSTER = 2
local MAX_BACKERS = 20
local MAX_REWARD = 5000 * 10000 -- 5000g cap
local KEEP_CLOSED = 14 * BM.DAY
local KEEP_OWED = 30 * BM.DAY
local OWED_LOCK = 3 * BM.DAY   -- 3 days unpaid -> locks new bounties across the network

BM.MAX_OPEN_PER_POSTER = MAX_OPEN_PER_POSTER
BM.MAX_REWARD = MAX_REWARD
BM.OWED_LOCK = OWED_LOCK
BM.MAX_HUNTERS = 10            -- First 10 hunters can accept a bounty job simultaneously
BM.JOB_DURATION = 3600         -- 1 hour to complete once taken (else FAILED for that hunter)
BM.JOB_RETRY_CD = 900          -- 15-minute cooldown before a timed-out hunter can re-take the same job
BM.REP_LAYER_HOP = 2           -- +2 Reputation for helping a same-faction bounty hunter hop to your layer

local DB_DEFAULTS = {
    version = 1,
    lang = "en",                  -- UI language: "en" (default) | "tr"
    channelName = "BountyMaster", -- Dedicated global channel (/join BountyMaster)
    autoOpenOnDeath = true,       -- Automatically open Post Bounty pre-filled with your killer on PvP death
    autoJoinChannel = true,       -- Automatically join #BountyMaster after login (never steals /1 or /2)
    createChatTab = true,         -- Create a dedicated "BountyMaster" tab in the bottom-left chat box
    channelAnnounce = true,       -- Post clean announcements ONLY in #BountyMaster channel (never /1 or /2)
    showChannelInChat = true,     -- Show #BountyMaster announcements in the BountyMaster chat tab
    autoSync = true,              -- Sync silently on login, zone change, and group join
    peerDiscovery = true,         -- Silently exchange global bounties with friendly players you pass by
    allowLayerHop = true,         -- Receive 1-click Layer Hop invite requests (+2 Rep) from same-faction hunters
    alertNew = true,              -- Show alert toast for newly received global bounties
    alertNear = true,             -- Show alert toast when a wanted target (enemy or same-faction) is nearby
    alertGroup = true,            -- Warn if a marked same-faction player joins your party/raid
    alertClaim = true,            -- Show fulfillment banner when a bounty is claimed/resolved
    plateBadges = true,           -- Show bounty badge above wanted enemy & same-faction nameplates
    mapPins = true,               -- Show world/zone map sighting pins
    tooltips = true,              -- Show bounty info on enemy & same-faction tooltips
    sound = true,                 -- Play crisp WoW sound effects on alerts
    defaultDays = 5,              -- Default contract duration (1-7 days)
    minimapAngle = 215,
    minimapShown = true,
    contracts = {},               -- [key] = contract record
    strikes = {},                 -- [lowerPlainName] = { count = n, keys = { [contractKey] = ts } }
    banned = {},                  -- [lowerPlainName] = { at = ts, reason = str }
    flagged = {},                 -- [lowerPlainName] = { at = ts, count = n, reason = str } (detected spoofers)
    leaderboard = {},             -- [plainName] = { name, class, level, rep, kills, doubleKills, paid, strikes, updated }
    hideCompanionPrompt = false,  -- Hide auto Live Sync welcome popup on login
    firstInstallWelcomeDone = false, -- Only auto-open Bounty Master UI once on brand-new first install
    companion = {                 -- Written by external open-source Bounty Master Live Sync Companion
        connected = false,
        lastSync = 0,
        version = "",
        server = "",
    },
    companionPlayer = {},         -- Active character identity for Companion auto-detection
    companionIn = {},             -- Inbound offline/cross-faction contracts written by Companion
    companionOut = {},            -- Outbound events written by Addon for Companion to push
    companionAck = {},            -- Event IDs acknowledged by Companion/Server
    companionLeaderboard = {},    -- Global cross-faction leaderboard synced from Server
    proofKeys = {},               -- [contractKey] = true (proof photo cached in Live Sync Companion)
    latestProof = nil,            -- Latest synced proof metadata for /bm viewproof
    bountiesOnMe = {},            -- Active bounties targeting this player (delivered by Companion)
    seenOnMeKeys = {},            -- Already-alerted bounties targeting this player
    playerNotes = {},             -- [lowerPlainName] = { key, name, guid, side, class, race, level, tag, note, zone, created, updated }
}

local CHAR_DEFAULTS = {
    killsClaimed = 0,
    doubleKills = 0,              -- 2x reputation kills (no-gold / honor / same-faction FFA)
    paidCount = 0,                -- completed payouts made promptly (reliability/trust)
    goldEarned = 0,
    postedCount = 0,
    rep = 0,                      -- global reputation & trustworthiness score
    repTargetCooldown = {},       -- [targetPlainLower] = lastTs (anti-farming: max 1 rep per same target / 24h)
    repPayerCooldown = {},        -- [hunterPlainLower] = lastTs (anti-farming: max 1 trust rep per same hunter / 24h)
}

BM.REP_KILL = 10                  -- standard gold bounty kill
BM.REP_DOUBLE = 20                -- 2x reputation for no-gold / honor / same-faction FFA kills
BM.REP_PAID = 15                  -- reliability reputation for paying a fulfilled bounty (>= 1g)
BM.REP_MIN_PAYOUT_GOLD = 10000    -- 1g minimum payout to earn Trust Rep (blocks 1-copper farming!)
BM.REP_STRIKE_PENALTY = 50        -- reputation penalty on overdue strike

BM.demoMode = false
local demoContracts = {}
local demoLeaderboard = {}
local versionCounter = 0

-- Fast lookup index for open contracts (rebuilt lazily when versionCounter changes)
local indexedVersion = -1
local byGuid, byName, byFirst = {}, {}, {}

local function Touch()
    versionCounter = versionCounter + 1
    BM.Debounce("ui_changed", 0.08, function()
        BM.Fire("CONTRACTS_CHANGED")
    end)
end

function BM.RefreshCompanionPlayer()
    if not BM.db then return end
    local prev = (type(BM.db.companionPlayer) == "table") and BM.db.companionPlayer or {}
    local me = (BM.Me and BM.Me()) or nil
    if (not me or me == "") and UnitName then
        local ok, n = pcall(UnitName, "player")
        if ok and type(n) == "string" and n ~= "" and n ~= UNKNOWNOBJECT and not BM.IsSecret(n) then
            me = strtrim(n)
        end
    end
    local _, myCls = UnitClass and UnitClass("player")
    local fac = (UnitFactionGroup and UnitFactionGroup("player")) or ""
    if fac == "" or fac == "Neutral" then fac = prev.faction or "Unknown" end
    local realm = (GetRealmName and GetRealmName()) or ""
    if realm == "" then realm = prev.realm or "" end
    local lvl = (UnitLevel and UnitLevel("player")) or 0
    if lvl <= 0 then lvl = prev.level or 0 end
    BM.db.companionPlayer = {
        name = (me and me ~= "") and me or (prev.name or ""),
        faction = fac,
        realm = realm,
        class = (myCls and myCls ~= "") and myCls or (prev.class or ""),
        level = lvl,
        layerId = BM.myLayerID or prev.layerId or 0,
        layerNum = BM.myLayerNum or prev.layerNum or 0,
        updated = time(),
    }
end

-- ---------------------------------------------------------------------------
-- Personal Player Notes (100% local, works solo — unlimited multiline dossiers)
-- ---------------------------------------------------------------------------
local NOTE_MAX_LEN = 1000
BM.NOTE_MAX_LEN = NOTE_MAX_LEN

local function NoteKeyFromName(name)
    local plain = BM.PlainName and BM.PlainName(name) or tostring(name or "")
    plain = strtrim(plain):lower()
    return (plain ~= "") and plain or nil
end

local function SanitizeMultilineNote(text, maxLen)
    local s = tostring(text or "")
    s = s:gsub("\r\n", "\n"):gsub("\r", "\n")
    s = s:gsub("[%z\1-\8\11\12\14-\31]", "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if maxLen and #s > maxLen then
        s = s:sub(1, maxLen)
    end
    return s
end

local demoNotes = {}

local function BuildDemoNotes()
    local now = time()
    return {
        {
            key = "vexblade", name = "Vexblade", guid = "Player-DEMO-0001", side = "enemy",
            class = "ROGUE", race = "Undead", level = 60, tag = "kos",
            zone = "Stranglethorn Vale", created = now - 86400 * 2, updated = now - 1800,
            note = "Always camps Nesingwary's Expedition around 21:00 server time.\nOpens with Cheap Shot + Kidney; trinket Kidney and disarm immediately.\nUsually Duo's with a Shadow Priest named Nyxshade.",
        },
        {
            key = "lyra dawn", name = "Lyra Dawn", guid = "Player-DEMO-0002", side = "friendly",
            class = "HUNTER", race = "Night Elf", level = 60, tag = "friend",
            zone = "Blackrock Mountain", created = now - 86400 * 5, updated = now - 7200,
            note = "Super chill & reliable dungeon player. Great trap control in UBRS/BRD and helped me hop layers twice for free.\nAlways invite for raids or World PvP groups!",
        },
        {
            key = "greedfang", name = "Greedfang", guid = "Player-DEMO-0003", side = "friendly",
            class = "WARRIOR", race = "Orc", level = 60, tag = "avoid",
            zone = "Blackrock Depths", created = now - 86400, updated = now - 3600,
            note = "Rolled Need on caster ring & Hand of Justice then hearthed mid-run.\nDo NOT invite to dungeon or raid pugs.",
        },
    }
end

function BM.GetPlayerNote(name, guid)
    if BM.demoMode then
        if #demoNotes == 0 then demoNotes = BuildDemoNotes() end
        local k = NoteKeyFromName(name)
        for _, n in ipairs(demoNotes) do
            if (guid and n.guid and n.guid == guid) or (k and n.key == k) or (name and BM.SamePlayer(n.name, name)) then
                return n
            end
        end
        return nil
    end
    if not (BM.db and BM.db.playerNotes) then return nil end
    if guid and type(guid) == "string" and guid ~= "" then
        for _, rec in pairs(BM.db.playerNotes) do
            if rec.guid == guid then return rec end
        end
    end
    local k = NoteKeyFromName(name)
    if k and BM.db.playerNotes[k] then
        return BM.db.playerNotes[k]
    end
    if type(name) == "string" and name ~= "" then
        for _, rec in pairs(BM.db.playerNotes) do
            if rec.name and BM.SamePlayer(rec.name, name) then
                return rec
            end
        end
    end
    return nil
end

function BM.SavePlayerNote(targetInfo, noteText, tag)
    if not (BM.db and targetInfo and targetInfo.name and targetInfo.name ~= "") then
        return nil, BM.L("NOTE_ERR_NO_TARGET")
    end
    local clean = SanitizeMultilineNote(noteText, NOTE_MAX_LEN)
    if clean == "" then
        return nil, BM.L("NOTE_ERR_EMPTY")
    end
    local k = NoteKeyFromName(targetInfo.name)
    if not k then return nil, BM.L("NOTE_ERR_NO_TARGET") end

    local validTag = (tag == "friend" or tag == "avoid" or tag == "kos") and tag or "neutral"
    local now = time()
    local zone = BM.CurrentZone and BM.CurrentZone() or ""

    if BM.demoMode then
        if #demoNotes == 0 then demoNotes = BuildDemoNotes() end
        for _, rec in ipairs(demoNotes) do
            if rec.key == k then
                rec.note = clean; rec.tag = validTag; rec.updated = now
                rec.class = targetInfo.class or rec.class
                rec.level = targetInfo.level or rec.level
                rec.race = targetInfo.race or rec.race
                rec.side = targetInfo.side or rec.side
                BM.Fire("NOTES_CHANGED")
                return rec
            end
        end
        local rec = {
            key = k, name = BM.PlainName(targetInfo.name) or targetInfo.name,
            guid = targetInfo.guid, side = targetInfo.side or "enemy",
            class = targetInfo.class, race = targetInfo.race, level = targetInfo.level or 0,
            tag = validTag, note = clean, zone = zone, created = now, updated = now,
        }
        table.insert(demoNotes, 1, rec)
        BM.Fire("NOTES_CHANGED")
        return rec
    end

    BM.db.playerNotes = BM.db.playerNotes or {}
    local existing = BM.db.playerNotes[k]
    local rec = existing or { key = k, created = now }
    rec.name = BM.PlainName(targetInfo.name) or targetInfo.name
    rec.guid = (targetInfo.guid and targetInfo.guid ~= "") and targetInfo.guid or rec.guid
    rec.side = targetInfo.side or rec.side or "enemy"
    rec.class = targetInfo.class or rec.class
    rec.race = targetInfo.race or rec.race
    rec.level = (targetInfo.level and targetInfo.level > 0) and targetInfo.level or (rec.level or 0)
    rec.tag = validTag
    rec.note = clean
    rec.zone = (zone and zone ~= "") and zone or (rec.zone or "")
    rec.updated = now
    BM.db.playerNotes[k] = rec
    BM.Fire("NOTES_CHANGED")
    return rec
end

function BM.DeletePlayerNote(key)
    if not key or key == "" then return false end
    local k = key:lower()
    if BM.demoMode then
        for i = #demoNotes, 1, -1 do
            if demoNotes[i].key == k then
                table.remove(demoNotes, i)
                BM.Fire("NOTES_CHANGED")
                return true
            end
        end
        return false
    end
    if BM.db and BM.db.playerNotes and BM.db.playerNotes[k] then
        BM.db.playerNotes[k] = nil
        BM.Fire("NOTES_CHANGED")
        return true
    end
    return false
end

function BM.CountPlayerNotes()
    if BM.demoMode then
        if #demoNotes == 0 then demoNotes = BuildDemoNotes() end
        return #demoNotes
    end
    if not (BM.db and BM.db.playerNotes) then return 0 end
    local n = 0
    for _ in pairs(BM.db.playerNotes) do n = n + 1 end
    return n
end

function BM.GetAllPlayerNotes(filterTag, search)
    local src = {}
    if BM.demoMode then
        if #demoNotes == 0 then demoNotes = BuildDemoNotes() end
        for _, v in ipairs(demoNotes) do src[#src + 1] = v end
    elseif BM.db and BM.db.playerNotes then
        for _, v in pairs(BM.db.playerNotes) do src[#src + 1] = v end
    end
    local q = strtrim(tostring(search or "")):lower()
    local out = {}
    for _, n in ipairs(src) do
        local tagOk = (not filterTag or filterTag == "all" or n.tag == filterTag)
        if tagOk then
            if q == "" then
                out[#out + 1] = n
            else
                local hay = table.concat({
                    tostring(n.name or ""),
                    tostring(n.class or ""),
                    tostring(n.race or ""),
                    tostring(n.zone or ""),
                    tostring(n.note or ""),
                }, " "):lower()
                if hay:find(q, 1, true) then
                    out[#out + 1] = n
                end
            end
        end
    end
    table.sort(out, function(a, b) return (a.updated or 0) > (b.updated or 0) end)
    return out
end

function BM.InitStore()
    local hadPriorDB = (type(BountyMasterDB) == "table" and next(BountyMasterDB) ~= nil)
    local hadWelcomeFlag = hadPriorDB and (BountyMasterDB.firstInstallWelcomeDone ~= nil)
    BountyMasterDB = BountyMasterDB or {}
    for k, v in pairs(DB_DEFAULTS) do
        if BountyMasterDB[k] == nil then
            BountyMasterDB[k] = (type(v) == "table") and CopyTable(v) or v
        end
    end
    -- Existing installs upgrading to this version already saw the UI before — don't pop it up again on login
    if hadPriorDB and not hadWelcomeFlag then
        BountyMasterDB.firstInstallWelcomeDone = true
    end
    BountyMasterCharDB = BountyMasterCharDB or {}
    for k, v in pairs(CHAR_DEFAULTS) do
        if BountyMasterCharDB[k] == nil then
            BountyMasterCharDB[k] = v
        end
    end
    BM.db = BountyMasterDB
    BM.char = BountyMasterCharDB
    BM.db.strikes = BM.db.strikes or {}
    BM.db.banned = BM.db.banned or {}
    BM.db.flagged = BM.db.flagged or {}
    BM.db.leaderboard = BM.db.leaderboard or {}
    BM.db.companion = BM.db.companion or { connected = false, lastSync = 0, version = "", server = "" }
    BM.db.companionPlayer = BM.db.companionPlayer or {}
    BM.db.companionIn = BM.db.companionIn or {}
    BM.db.companionOut = BM.db.companionOut or {}
    BM.db.companionAck = BM.db.companionAck or {}
    BM.db.companionLeaderboard = BM.db.companionLeaderboard or {}
    BM.db.proofKeys = BM.db.proofKeys or {}
    BM.db.bountiesOnMe = BM.db.bountiesOnMe or {}
    BM.db.seenOnMeKeys = BM.db.seenOnMeKeys or {}
    BM.db.playerNotes = BM.db.playerNotes or {}
    BM.db.layerMap = BM.db.layerMap or {}
    BM.globalLayerScouts = BM.globalLayerScouts or {}
    BM.myLayerID = BM.myLayerID or 0
    BM.myLayerNum = BM.myLayerNum or 0
    BM.char.repTargetCooldown = BM.char.repTargetCooldown or {}
    BM.char.repPayerCooldown = BM.char.repPayerCooldown or {}
    BM.char.repLayerCooldown = BM.char.repLayerCooldown or {}
    -- Save active player identity for zero-config Companion auto-detection
    BM.RefreshCompanionPlayer()
    -- Evaluate Companion handshake once at login /reload time so long play sessions
    -- stay Connected while the app runs in background, while Quit or stale (>90s)
    -- immediately reads Offline on /reload!
    BM.companionSessionActive = false
    local ext = _G.BM_COMPANION_DATA
    if type(ext) == "table" and ext.connected then
        local last = tonumber(ext.lastSync) or 0
        if (time() - last) <= 300 then
            BM.companionSessionActive = true
        end
    end
    -- Unlock Cross-Faction Same-Faction Betrayal Bounties automatically when Live Sync Companion is active
    if BM.IsCompanionConnected() then
        BM.ALLOW_SAME_FACTION = true
    end
    BM.IngestCompanionData()
    BM.ExpireContracts()
    BM.AuditHunterJobs()
    BM.AuditStrikes()
    BM.UpdateMyLeaderboardRow()
end

-- ---------------------------------------------------------------------------
-- Take Job / Hunter Slots (Max 10 Active Hunters • 1h Limit • 15m Retry CD)
-- ---------------------------------------------------------------------------
local function HunterKey(name)
    local p = BM.PlainName(name)
    return (p and p ~= "") and p:lower() or nil
end

function BM.GetMyJob(c, who)
    if not (c and type(c.hunters) == "table") then return nil end
    local k = HunterKey(who or BM.Me())
    return k and c.hunters[k] or nil
end

function BM.ActiveHunters(c, now)
    now = now or time()
    local list = {}
    if not (c and type(c.hunters) == "table") then return list, 0 end
    for _, h in pairs(c.hunters) do
        if type(h) == "table" and h.state == "active" and (h.expiresAt or 0) > now then
            list[#list + 1] = h
        end
    end
    table.sort(list, function(a, b) return (a.takenAt or 0) < (b.takenAt or 0) end)
    return list, #list
end

function BM.HasActiveJob(c, who, now)
    now = now or time()
    if not (c and c.state == "o") then return false end
    local h = BM.GetMyJob(c, who)
    return h ~= nil and h.state == "active" and (h.expiresAt or 0) > now
end

function BM.JobRetryLeft(c, who, now)
    now = now or time()
    local h = BM.GetMyJob(c, who)
    if not (h and h.state == "failed_timeout" and h.failedAt) then return 0 end
    return math.max(0, (h.failedAt + BM.JOB_RETRY_CD) - now)
end

function BM.AuditHunterJobs(now)
    now = now or time()
    local changed = false
    local me = BM.Me()
    for _, c in pairs(BM.ActiveMap()) do
        if c.state == "o" and type(c.hunters) == "table" then
            for _, h in pairs(c.hunters) do
                if type(h) == "table" and h.state == "active" and (h.expiresAt or 0) <= now then
                    h.state = "failed_timeout"
                    h.failReason = "timeout"
                    h.failedAt = h.expiresAt or now
                    changed = true
                    if me and BM.SamePlayer(h.name, me) then
                        -- Drop any un-flushed TAKE_JOB for this expired hunt so logout never uploads a stale job
                        if BM.db and type(BM.db.companionOut) == "table" then
                            for idx = #BM.db.companionOut, 1, -1 do
                                local ev = BM.db.companionOut[idx]
                                if type(ev) == "table" and ev.type == "TAKE_JOB" and type(ev.data) == "table"
                                    and ev.data.key == c.key
                                    and (tonumber(ev.data.takenAt) or 0) <= (h.takenAt or now)
                                then
                                    table.remove(BM.db.companionOut, idx)
                                end
                            end
                        end
                        BM.Fire("JOB_FAILED", c, "timeout", nil)
                    end
                end
            end
        end
    end
    if changed then Touch() end
end

function BM.TakeJob(c)
    local me = BM.Me()
    if not (c and me) then return false, "Character not ready." end
    if c.state ~= "o" then return false, "This bounty is no longer active." end
    if BM.SamePlayer(c.poster, me) then return false, "You cannot take your own bounty." end
    if BM.SamePlayer(c.target, me) then return false, "You cannot take a bounty on yourself." end
    if c.side == "friendly" and not BM.demoMode then return false, "Same-faction marks are community warnings — enemy faction hunters can hunt them for 2x Rep." end
    if not BM.demoMode and BM.IsBanned(me) then return false, "You are permanently banned from Bounty Master." end

    local now = time()
    BM.AuditHunterJobs(now)

    c.hunters = c.hunters or {}
    local hk = HunterKey(me)
    local existing = hk and c.hunters[hk]
    if existing and existing.state == "active" and (existing.expiresAt or 0) > now then
        return false, "You have already accepted this bounty job."
    end
    if existing and existing.state == "failed_timeout" then
        local cd = BM.JobRetryLeft(c, me, now)
        if cd > 0 then
            return false, BM.L("ERR_JOB_CD", math.ceil(cd / 60))
        end
    end

    local _, activeCount = BM.ActiveHunters(c, now)
    if activeCount >= BM.MAX_HUNTERS then
        return false, BM.L("ERR_JOB_FULL")
    end

    local _, myCls = UnitClass and UnitClass("player")
    local myLvl = UnitLevel and UnitLevel("player") or 0
    local entry = {
        name = me,
        class = BM.ValidClass(myCls),
        level = BM.ValidLevel(myLvl),
        takenAt = now,
        expiresAt = now + BM.JOB_DURATION,
        state = "active",
    }
    c.hunters[hk] = entry
    c.updated = now
    Touch()

    if not BM.demoMode then
        BM.QueueCompanionOut("TAKE_JOB", {
            key = c.key,
            hunter = me,
            class = entry.class or "",
            level = entry.level or 0,
            takenAt = now,
            expiresAt = entry.expiresAt,
        })
        if BM.Sync and BM.Sync.BroadcastTakeJob then
            BM.Sync.BroadcastTakeJob(c, entry)
        end
    end
    BM.Fire("JOB_TAKEN", c, entry)
    return true
end

local function NotifyMyBountyAccepted(c, hunterEntry, delaySec)
    if BM.demoMode or not (BM.db and c and hunterEntry and c.state == "o") then return end
    if not (c.poster and BM.IsMe and BM.IsMe(c.poster)) then return end
    if not hunterEntry.name or BM.IsMe(hunterEntry.name) then return end
    if hunterEntry.state ~= "active" or (hunterEntry.expiresAt or 0) <= time() then return end
    BM.db.seenJobTakenKeys = BM.db.seenJobTakenKeys or {}
    local hk = HunterKey(hunterEntry.name) or tostring(hunterEntry.name):lower()
    local dKey = tostring(c.key or "") .. ":" .. hk .. ":" .. tostring(hunterEntry.takenAt or 0)
    if BM.db.seenJobTakenKeys[dKey] then return end
    BM.db.seenJobTakenKeys[dKey] = time()
    local function fireNow()
        BM.Fire("JOB_TAKEN_ON_MY_BOUNTY", c, hunterEntry)
    end
    if delaySec and delaySec > 0 and C_Timer and C_Timer.After then
        C_Timer.After(delaySec, fireNow)
    else
        fireNow()
    end
end

function BM.ApplyRemoteTakeJob(key, hunter, cls, lvl, takenAt)
    if BM.demoMode or not (BM.db and key and hunter) then return false end
    local c = BM.db.contracts[key]
    if not (c and c.state == "o") then return false end
    local plain = BM.PlainName(hunter)
    local hk = HunterKey(plain)
    if not hk or BM.SamePlayer(plain, c.poster) or BM.SamePlayer(plain, c.target) then return false end
    local now = time()
    BM.AuditHunterJobs(now)
    c.hunters = c.hunters or {}
    local ex = c.hunters[hk]
    takenAt = tonumber(takenAt) or now
    local expiresAt = takenAt + BM.JOB_DURATION
    if expiresAt <= now then return false end
    if ex and ex.state == "active" and (ex.takenAt or 0) >= takenAt then return false end
    local _, activeCount = BM.ActiveHunters(c, now)
    if not (ex and ex.state == "active") and activeCount >= BM.MAX_HUNTERS then return false end
    local newEntry = {
        name = BM.Sanitize(plain, 40),
        class = BM.ValidClass(cls),
        level = BM.ValidLevel(lvl),
        takenAt = takenAt,
        expiresAt = expiresAt,
        state = "active",
    }
    c.hunters[hk] = newEntry
    c.updated = now
    Touch()
    NotifyMyBountyAccepted(c, newEntry, 0)
    return true
end

-- ---------------------------------------------------------------------------
-- Live Sync Companion Bridge (100% ToS-safe SavedVariables handoff)
-- ---------------------------------------------------------------------------
local companionOutSeq = 0

function BM.HasProofPhoto(c)
    if not c then return false end
    if c.noPhoto then return false end
    if c.proofPhoto then return true end
    if BM.db and BM.db.proofKeys and c.key and BM.db.proofKeys[c.key] then
        return true
    end
    -- Completed contracts (state "d" or "p") without noPhoto penalty have a proof photo
    if c.state == "d" or c.state == "p" then
        return true
    end
    return false
end

function BM.IsCompanionConnected()
    return BM.companionSessionActive and true or false
end

function BM.QueueCompanionOut(evType, payload)
    if BM.demoMode or not BM.db then return end
    BM.db.companionOut = BM.db.companionOut or {}
    companionOutSeq = companionOutSeq + 1
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Unknown"
    local realm = (GetRealmName and GetRealmName()) or ""
    BM.db.companionOut[#BM.db.companionOut + 1] = {
        eventId = tostring(time()) .. "_" .. tostring(companionOutSeq),
        type = evType,
        at = time(),
        player = BM.Me(),
        faction = faction,
        realm = realm,
        data = payload,
    }
    -- Cap outbound queue to avoid SavedVariables bloat
    while #BM.db.companionOut > 120 do
        table.remove(BM.db.companionOut, 1)
    end
end

function BM.IngestCompanionData()
    if not BM.db then return end
    local ext = type(_G.BM_COMPANION_DATA) == "table" and _G.BM_COMPANION_DATA or nil
    if ext and ext.connected then
        BM.db.companion = {
            connected = true,
            lastSync = tonumber(ext.lastSync) or time(),
            version = tostring(ext.version or "1.1"),
            server = tostring(ext.server or ""),
        }
    end
    local ackList = (ext and type(ext.ackIds) == "table" and #ext.ackIds > 0) and ext.ackIds or BM.db.companionAck
    -- Prune outbound events already acknowledged by Companion/Server
    if type(ackList) == "table" and type(BM.db.companionOut) == "table" and #BM.db.companionOut > 0 then
        local ackSet = {}
        for _, id in ipairs(ackList) do ackSet[tostring(id)] = true end
        local remaining = {}
        for _, ev in ipairs(BM.db.companionOut) do
            if not (ev.eventId and ackSet[tostring(ev.eventId)]) then
                remaining[#remaining + 1] = ev
            end
        end
        BM.db.companionOut = remaining
    end
    local incoming = (ext and type(ext.contracts) == "table") and ext.contracts or BM.db.companionIn
    -- If ext is a fresh server snapshot (<= 300s old), prune remote open contracts that were withdrawn/closed on the server!
    if ext and ext.connected and type(ext.contracts) == "table" and (time() - (tonumber(ext.lastSync) or 0)) <= 300 then
        local remoteOpenKeys = {}
        for i = 1, #ext.contracts do
            local item = ext.contracts[i]
            if type(item) == "table" and item.poster and item.id and (item.state or "o") == "o" then
                remoteOpenKeys[item.poster .. "#" .. tostring(item.id)] = true
                if type(item.key) == "string" then remoteOpenKeys[item.key] = true end
            end
        end
        local syncTs = tonumber(ext.lastSync) or time()
        for k, c in pairs(BM.db.contracts) do
            if type(c) == "table" and c.state == "o" and not remoteOpenKeys[k] then
                -- Keep brand-new local posts made AFTER the snapshot, or unacked own posts still waiting in companionOut
                local isOwn = BM.Me and BM.IsMe(c.poster)
                local createdTs = tonumber(c.created) or 0
                if (not isOwn) and createdTs > 0 and createdTs < (syncTs - 30) then
                    c.state = "x"
                    c.closedAt = syncTs
                end
            end
        end
    end
    if type(incoming) == "table" and #incoming > 0 then
        for i = 1, #incoming do
            local item = incoming[i]
            if type(item) == "table" and item.poster and item.target and item.id then
                BM.UpsertRemote(item, true)
            end
        end
    end
    local lbIn = (ext and type(ext.leaderboard) == "table" and #ext.leaderboard > 0) and ext.leaderboard or BM.db.companionLeaderboard
    if type(lbIn) == "table" and #lbIn > 0 then
        for i = 1, #lbIn do
            local row = lbIn[i]
            if type(row) == "table" and row.name and BM.UpsertLeaderboardRow then
                BM.UpsertLeaderboardRow(row)
            end
        end
    end
    -- Ingest proof photo availability keys from Live Sync Companion (opened on-demand without /reload!)
    if ext and type(ext.proofKeys) == "table" then
        BM.db.proofKeys = BM.db.proofKeys or {}
        for pKey, avail in pairs(ext.proofKeys) do
            if avail then
                BM.db.proofKeys[pKey] = true
                local c = BM.db.contracts and BM.db.contracts[pKey]
                if c then c.proofPhoto = true end
            end
        end
    end
    if ext and type(ext.latestProof) == "table" and ext.latestProof.key then
        BM.db.latestProof = ext.latestProof
    end
    if ext and type(ext.layerScouts) == "table" then
        BM.globalLayerScouts = ext.layerScouts
        for i = 1, #ext.layerScouts do
            local sc = ext.layerScouts[i]
            if type(sc) == "table" and tonumber(sc.layerId) and tonumber(sc.layerId) > 0 and tonumber(sc.layerNum) and tonumber(sc.layerNum) > 0 then
                BM.db.layerMap[tonumber(sc.layerId)] = tonumber(sc.layerNum)
            end
        end
    end

    local onMe = (ext and type(ext.bountiesOnMe) == "table" and #ext.bountiesOnMe > 0) and ext.bountiesOnMe or BM.db.bountiesOnMe
    if type(onMe) == "table" and #onMe > 0 then
        local me = BM.Me()
        for i = 1, #onMe do
            local b = onMe[i]
            if type(b) == "table" and b.key and (not me or not b.target or BM.SamePlayer(b.target, me)) then
                if not BM.db.seenOnMeKeys[b.key] then
                    BM.db.seenOnMeKeys[b.key] = time()
                    C_Timer.After(3.0 + (i * 0.4), function()
                        BM.Fire("BOUNTY_ON_YOU", b)
                    end)
                end
            end
        end
    end
end

function BM.ActiveMap()
    if BM.demoMode then return demoContracts end
    return (BM.db and BM.db.contracts) or {}
end

local function RebuildIndex()
    wipe(byGuid)
    wipe(byName)
    wipe(byFirst)
    for _, c in pairs(BM.ActiveMap()) do
        if c.state == "o" then
            if c.guid and c.guid ~= "" then
                byGuid[c.guid] = byGuid[c.guid] or {}
                byGuid[c.guid][#byGuid[c.guid] + 1] = c
            end
            if type(c.target) == "string" and c.target ~= "" then
                local low = (BM.PlainName(c.target) or c.target):lower()
                byName[low] = byName[low] or {}
                byName[low][#byName[low] + 1] = c
                local first = low:match("^[^ ]+") or low
                if first ~= low then
                    byFirst[first] = byFirst[first] or {}
                    byFirst[first][#byFirst[first] + 1] = c
                end
            end
        end
    end
    indexedVersion = versionCounter
end

function BM.TotalPot(c)
    if not c then return 0, 0 end
    local total = tonumber(c.reward) or 0
    local backers = 0
    if type(c.pot) == "table" then
        for who, amt in pairs(c.pot) do
            if who ~= c.poster and (tonumber(amt) or 0) > 0 then
                total = total + amt
                backers = backers + 1
            end
        end
    end
    return total, backers
end

function BM.ContractsOn(name, guid)
    if indexedVersion ~= versionCounter then RebuildIndex() end
    local out, seen = {}, {}
    local function add(list)
        if not list then return end
        for i = 1, #list do
            local c = list[i]
            if c.state == "o" and not seen[c.key] then
                seen[c.key] = true
                out[#out + 1] = c
            end
        end
    end
    if guid then add(byGuid[guid]) end
    if type(name) == "string" and name ~= "" then
        local low = (BM.PlainName(name) or name):lower()
        add(byName[low])
        local first = low:match("^[^ ]+") or low
        if first ~= low then
            add(byName[first])
        else
            add(byFirst[first])
        end
    end
    table.sort(out, function(a, b) return BM.TotalPot(a) > BM.TotalPot(b) end)
    return out
end

function BM.TopContractOn(name, guid)
    local list = BM.ContractsOn(name, guid)
    return list[1]
end

function BM.IsSameZone(c, zoneName, mapID)
    if not c then return false end
    local sMap = c.seen and c.seen.m or c.mapID
    local sZone = (c.seen and c.seen.zone and c.seen.zone ~= "") and c.seen.zone or c.zone
    if mapID and mapID > 0 and sMap and sMap > 0 and sMap == mapID then
        return true
    end
    if type(zoneName) == "string" and zoneName ~= "" and type(sZone) == "string" and sZone ~= "" then
        return sZone:lower() == zoneName:lower()
    end
    return false
end

function BM.GetContracts(filter)
    filter = filter or {}
    local list = {}
    local now = time()
    local curZone, curMap = BM.CurrentZone()
    local me = BM.Me()
    local q = type(filter.search) == "string" and strtrim(filter.search):lower() or ""
    local sideFilter = filter.side or "all" -- "all" | "enemy" | "friendly"

    for _, c in pairs(BM.ActiveMap()) do
        if c.state == "o" and c.expires and c.expires > 0 and c.expires <= now then
            c.state = "e"
            c.closedAt = c.expires
        end
        local pass = true
        if filter.tab == "global" then
            pass = (c.state == "o")
        elseif filter.tab == "zone" then
            pass = (c.state == "o") and BM.IsSameZone(c, curZone, curMap)
        elseif filter.tab == "mine" then
            local backed = c.pot and me and c.pot[me] and c.pot[me] > 0
            local claimedByMe = c.doneBy and me and BM.SamePlayer(c.doneBy, me)
            local postedByMe = c.poster and me and BM.SamePlayer(c.poster, me)
            local myJob = me and BM.GetMyJob(c, me)
            pass = (postedByMe or backed or claimedByMe or myJob ~= nil) and (c.state == "o" or c.state == "d" or c.state == "p")
        elseif filter.tab == "history" then
            local myJob = me and BM.GetMyJob(c, me)
            pass = (c.state ~= "o") or (myJob ~= nil and (myJob.state == "failed_timeout" or myJob.state == "failed_claimed"))
        end

        if pass and not BM.ALLOW_SAME_FACTION and not BM.demoMode and BM.ValidSide(c.side) == "friendly" then
            pass = false
        end
        if pass and sideFilter ~= "all" then
            local cSide = BM.ValidSide(c.side)
            if cSide ~= sideFilter then pass = false end
        end
        if pass and filter.myLayerOnly and c.state == "o" then
            if not BM.IsOnSameLayer(c) then pass = false end
        end

        if pass and q ~= "" then
            local hay = ((c.target or "") .. " " .. (c.poster or "") .. " " .. (c.zone or "") .. " " .. (c.note or "") .. " " .. (c.class or "") .. " " .. (c.side or "")):lower()
            if not hay:find(q, 1, true) then pass = false end
        end

        if pass then list[#list + 1] = c end
    end

    local sortBy = filter.sortBy or "gold"
    table.sort(list, function(a, b)
        if filter.tab == "history" then
            return (a.closedAt or a.doneAt or a.created or 0) > (b.closedAt or b.doneAt or b.created or 0)
        end
        -- Prioritize targets on YOUR current layer to the top of open boards!
        if filter.tab == "global" or filter.tab == "zone" then
            local la = BM.IsOnSameLayer(a) and 1 or 0
            local lb = BM.IsOnSameLayer(b) and 1 or 0
            if la ~= lb then return la > lb end
        end
        if sortBy == "newest" then
            return (a.created or 0) > (b.created or 0)
        elseif sortBy == "spotted" then
            local sa = (a.seen and a.seen.t) or 0
            local sb = (b.seen and b.seen.t) or 0
            if sa ~= sb then return sa > sb end
            return BM.TotalPot(a) > BM.TotalPot(b)
        else
            local pa, pb = BM.TotalPot(a), BM.TotalPot(b)
            if pa ~= pb then return pa > pb end
            return (a.created or 0) > (b.created or 0)
        end
    end)

    return list
end

function BM.CountZoneActive(zoneName, mapID)
    if not zoneName then zoneName, mapID = BM.CurrentZone() end
    local n = 0
    local now = time()
    for _, c in pairs(BM.ActiveMap()) do
        if c.state == "o" and (not c.expires or c.expires == 0 or c.expires > now)
            and (BM.ALLOW_SAME_FACTION or BM.demoMode or BM.ValidSide(c.side) ~= "friendly")
            and BM.IsSameZone(c, zoneName, mapID) then
            n = n + 1
        end
    end
    return n
end

function BM.CountAllActive()
    local n = 0
    local now = time()
    for _, c in pairs(BM.ActiveMap()) do
        if c.state == "o" and (not c.expires or c.expires == 0 or c.expires > now)
            and (BM.ALLOW_SAME_FACTION or BM.demoMode or BM.ValidSide(c.side) ~= "friendly") then
            n = n + 1
        end
    end
    return n
end

-- ---------------------------------------------------------------------------
-- Pruning & Expiration
-- ---------------------------------------------------------------------------
function BM.ExpireContracts()
    if not BM.db then return end
    local map = BM.db.contracts
    local now = time()
    local changed = false
    local total = 0
    for key, c in pairs(map) do
        if c.state == "o" and c.expires and c.expires > 0 and c.expires <= now then
            c.state = "e"
            c.closedAt = c.expires
            changed = true
        end
        local keepFor = (c.state == "d") and KEEP_OWED or KEEP_CLOSED
        if c.state ~= "o" and now - (c.closedAt or c.doneAt or c.created or now) > keepFor then
            map[key] = nil
            changed = true
        else
            total = total + 1
        end
    end
    if total > MAX_CONTRACTS then
        local arr = {}
        local me = BM.Me()
        for k, c in pairs(map) do
            if not (me and BM.SamePlayer(c.poster, me) and c.state == "o") then
                arr[#arr + 1] = { k = k, closed = (c.state ~= "o") and 0 or 1, t = c.created or 0 }
            end
        end
        table.sort(arr, function(a, b)
            if a.closed ~= b.closed then return a.closed < b.closed end
            return a.t < b.t
        end)
        for i = 1, math.min(#arr, total - MAX_CONTRACTS) do
            map[arr[i].k] = nil
            changed = true
        end
    end
    if changed then Touch() end
end

-- ---------------------------------------------------------------------------
-- Mutations (Local & Remote Sync)
-- ---------------------------------------------------------------------------
local STATE_RANK = { o = 0, d = 1, p = 2, x = 2, e = 2 }

function BM.UpsertRemote(data, fromSync)
    if BM.demoMode then return nil, false end
    if type(data) ~= "table" or not data.poster or not data.id or not data.target then return nil, false end
    local map = BM.db.contracts
    local key = data.poster .. "#" .. tostring(data.id)
    local existing = map[key]
    local now = time()

    -- Reconcile chat-channel placeholder (no GUID, slightly different timestamp id) with authoritative addon/server contract
    if not existing and (data.state or "o") == "o" then
        local inCreated = tonumber(data.created) or now
        for oldK, oldC in pairs(map) do
            if type(oldC) == "table" and oldC.state == "o"
                and BM.SamePlayer(oldC.poster, data.poster)
                and BM.SamePlayer(oldC.target, data.target)
                and math.abs((tonumber(oldC.created) or now) - inCreated) <= 180
            then
                if (not oldC.guid or oldC.guid == "") and type(data.guid) == "string" and data.guid ~= "" then
                    -- Upgrade placeholder key -> authoritative key from whisper/server
                    map[oldK] = nil
                    oldC.key = key
                    oldC.id = tonumber(data.id) or oldC.id
                    oldC.guid = data.guid
                    map[key] = oldC
                    existing = oldC
                else
                    existing = oldC
                end
                break
            end
        end
    end

    if existing then
        local curRank = STATE_RANK[existing.state] or 0
        local newRank = STATE_RANK[data.state or "o"] or 0
        if newRank < curRank then return existing, false end
        if data.byPoster or fromSync then
            if data.reward ~= nil then existing.reward = math.max(0, math.min(data.reward, MAX_REWARD)) end
            if data.note ~= nil and data.note ~= "" then existing.note = BM.Sanitize(data.note, 80) end
            if data.expires and data.expires > (existing.expires or 0) then existing.expires = data.expires end
            if data.class and not existing.class then existing.class = data.class end
            if data.race and not existing.race then existing.race = data.race end
            if data.level and (not existing.level or existing.level == 0) then existing.level = data.level end
            if data.guid and not existing.guid then existing.guid = data.guid end
            if data.side then existing.side = BM.ValidSide(data.side) end
            if data.zone and data.zone ~= "" then existing.zone = data.zone end
            if data.mapID and data.mapID > 0 then existing.mapID = data.mapID end
            local inLid = tonumber(data.layerID or data.layerId) or 0
            local inLnum = tonumber(data.layerNum) or 0
            if inLid > 0 then existing.layerID = inLid end
            if inLnum > 0 then
                existing.layerNum = inLnum
                if inLid > 0 and BM.db and BM.db.layerMap then BM.db.layerMap[inLid] = inLnum end
            end
            if type(data.seen) == "table" and (tonumber(data.seen.t) or 0) > (existing.seen and existing.seen.t or 0) then
                existing.seen = CopyTable(data.seen)
            end
            if newRank > curRank then
                local wasWaitingMe = (existing.state == "d") and (data.state == "p")
                    and existing.doneBy and BM.IsMe(existing.doneBy) and (existing.reward or 0) > 0
                existing.state = data.state
                if data.doneBy then existing.doneBy = data.doneBy end
                if data.doneAt then existing.doneAt = data.doneAt end
                if data.paidAt then existing.paidAt = data.paidAt elseif data.state == "p" then existing.paidAt = existing.paidAt or now end
                existing.closedAt = data.closedAt or now
                if wasWaitingMe then
                    C_Timer.After(0.5, function() BM.Fire("PAYOUT_SENT", existing) end)
                end
            end
        end
        if type(data.hunters) == "table" then
            existing.hunters = existing.hunters or {}
            for hk, h in pairs(data.hunters) do
                if type(h) == "table" and h.name then
                    local curH = existing.hunters[hk]
                    if not curH or (tonumber(h.takenAt) or 0) > (tonumber(curH.takenAt) or 0) then
                        existing.hunters[hk] = h
                        if existing.state == "o" and h.state == "active" then
                            NotifyMyBountyAccepted(existing, h, 2.5)
                        end
                    end
                end
            end
        end
        existing.updated = now
        Touch()
        return existing, false
    end

    if (data.state or "o") == "o" then
        local openByPoster = 0
        for _, c in pairs(map) do
            if c.state == "o" and BM.SamePlayer(c.poster, data.poster) then
                openByPoster = openByPoster + 1
            end
        end
        if openByPoster >= MAX_OPEN_PER_POSTER then return nil, false end
    end

    local created = tonumber(data.created) or now
    local expires = tonumber(data.expires) or 0
    if (data.state or "o") == "o" and expires > 0 and expires <= now then return nil, false end

    local c = {
        key = key,
        id = tonumber(data.id) or now,
        poster = BM.Sanitize(BM.PlainName(data.poster) or data.poster, 40),
        target = BM.Sanitize(BM.PlainName(data.target) or data.target, 40),
        side = BM.ValidSide(data.side),
        guid = (type(data.guid) == "string" and data.guid ~= "") and data.guid or nil,
        class = BM.ValidClass(data.class),
        race = (type(data.race) == "string" and data.race ~= "") and BM.Sanitize(data.race, 24) or nil,
        level = BM.ValidLevel(data.level),
        reward = math.max(0, math.min(math.floor(tonumber(data.reward) or 0), MAX_REWARD)),
        note = BM.Sanitize(data.note or "", 80),
        zone = BM.Sanitize(data.zone or "", 48),
        mapID = tonumber(data.mapID) or 0,
        layerID = tonumber(data.layerID or data.layerId) or 0,
        layerNum = tonumber(data.layerNum) or 0,
        seen = (type(data.seen) == "table") and CopyTable(data.seen) or nil,
        created = created,
        expires = expires,
        state = data.state or "o",
        doneBy = data.doneBy and BM.Sanitize(data.doneBy, 40) or nil,
        doneAt = data.doneAt,
        pot = {},
        hunters = (type(data.hunters) == "table") and CopyTable(data.hunters) or {},
        updated = now,
    }
    map[key] = c
    BM.ExpireContracts()
    Touch()
    return c, true
end

function BM.GetMyOpenBounties()
    local me = BM.Me()
    local list = {}
    if not me then return list end
    local now = time()
    for _, c in pairs(BM.ActiveMap()) do
        if c.state == "o" and (not c.expires or c.expires == 0 or c.expires > now) and BM.SamePlayer(c.poster, me) then
            list[#list + 1] = c
        end
    end
    table.sort(list, function(a, b) return (a.created or 0) > (b.created or 0) end)
    return list
end

function BM.CountMyOpenBounties()
    return #BM.GetMyOpenBounties()
end

-- Post a bounty on ANY verified player (enemy OR same faction — target or recent killer, requires real GUID!)
function BM.PostContract(targetInfo, copper, note, opts)
    opts = opts or {}
    local me = BM.Me()
    if not me then return nil, "Character name not ready yet — try again in a second." end
    local targetName = BM.PlainName(targetInfo and (targetInfo.name or targetInfo.target))
    if not targetName or targetName == "" then return nil, "Target a player in-game (or pick your last killer / nearby player) first." end
    if not BM.demoMode and (type(targetInfo.guid) ~= "string" or not targetInfo.guid:find("^Player%-")) then
        return nil, "Target a real player in-game (or pick your last killer / nearby player) so their GUID is verified."
    end
    if BM.SamePlayer(targetName, me) then return nil, "You cannot place a bounty on yourself." end

    local side = BM.ValidSide(opts.side or targetInfo.side)
    if side == "friendly" and not BM.ALLOW_SAME_FACTION then
        return nil, "Only enemy faction players can have bounties placed on them."
    end
    -- Same-faction marks never carry gold rewards (community warning + 2x Reputation in FFA PvP)
    if side == "friendly" then
        copper = 0
    else
        copper = math.max(0, math.min(math.floor(tonumber(copper) or 0), MAX_REWARD))
    end
    note = BM.Sanitize(note or "", 80)
    local zoneName, mapID = BM.CurrentZone()
    if opts.zone and opts.zone ~= "" then zoneName = BM.Sanitize(opts.zone, 48) end
    if opts.mapID and opts.mapID > 0 then mapID = opts.mapID end

    local now = time()
    local map = BM.ActiveMap()

    local myLid, myLnum = BM.GetMyLayer()
    local ttl = (side == "friendly") and (3 * BM.DAY) or BM.DAY
    local myOpen = 0
    for _, c in pairs(map) do
        if c.state == "o" and (not c.expires or c.expires == 0 or c.expires > now) and BM.SamePlayer(c.poster, me) then
            if BM.SamePlayer(c.target, targetName) or (targetInfo.guid and c.guid == targetInfo.guid) then
                c.reward = copper
                c.note = note
                c.side = side
                c.zone = zoneName
                c.mapID = mapID
                if myLid > 0 then c.layerID = myLid end
                if myLnum > 0 then c.layerNum = myLnum end
                c.expires = now + ttl
                c.class = targetInfo.class or c.class
                c.race = targetInfo.race or c.race
                c.level = targetInfo.level or c.level
                c.guid = targetInfo.guid or c.guid
                c.updated = now
                Touch()
                if not BM.demoMode then
                    local _, myCls = UnitClass and UnitClass("player")
                    local myLvl = (UnitLevel and UnitLevel("player")) or 0
                    BM.QueueCompanionOut("POST", {
                        key = c.key, id = c.id, poster = c.poster, target = c.target,
                        posterClass = myCls or "", posterLevel = myLvl,
                        side = c.side, guid = c.guid, class = c.class, race = c.race,
                        level = c.level, reward = c.reward, note = c.note,
                        zone = c.zone, mapID = c.mapID,
                        layerId = c.layerID or 0, layerNum = c.layerNum or 0,
                        created = c.created, expires = c.expires,
                    })
                    if BM.Sync then
                        BM.Sync.BroadcastContract(c, opts.channelAnnounce)
                    end
                end
                return c, nil, true
            end
            myOpen = myOpen + 1
        end
    end

    if myOpen >= MAX_OPEN_PER_POSTER then
        return nil, BM.L("ERR_POST_CAP", MAX_OPEN_PER_POSTER)
    end

    -- Permanent ban & 3-day unpaid lockout checks
    if not BM.demoMode then
        if BM.IsBanned(me) then
            return nil, "PERMANENTLY BANNED: You failed to pay bounties twice (2/2 strikes). You cannot use Bounty Master."
        end
        BM.AuditStrikes(now)
        if BM.IsBanned(me) then
            return nil, "PERMANENTLY BANNED: You failed to pay bounties twice (2/2 strikes). You cannot use Bounty Master."
        end
        local overdue = BM.OverdueDebts(me, now)
        if #overdue > 0 then
            local e = overdue[1]
            return nil, ("LOCKED (STRIKE %d/2): You owe %s %s for %s (>3 days). Pay at Mailbox! A 2nd offense = PERMANENT BAN."):format(
                math.max(1, BM.StrikeCount(me)), BM.ShortDisplay(e.to), BM.MoneyText(e.amount, true), BM.ShortDisplay(e.contract.target))
        end
    end

    local id = now
    while map[me .. "#" .. id] do id = id + 1 end
    local key = me .. "#" .. id
    local pm, px, py = BM.PlayerCoords()
    local _, _, curSub = BM.CurrentZone()
    local initialSeen = nil
    if pm and pm > 0 and px and py then
        initialSeen = {
            by = me,
            zone = zoneName,
            sub = (curSub and curSub ~= "") and curSub or zoneName,
            m = pm,
            x = px,
            y = py,
            layerID = myLid,
            layerNum = myLnum,
            t = now,
        }
    end
    local c = {
        key = key,
        id = id,
        poster = me,
        target = targetName,
        side = side,
        guid = targetInfo.guid,
        class = BM.ValidClass(targetInfo.class),
        race = targetInfo.race and BM.Sanitize(targetInfo.race, 24) or nil,
        level = BM.ValidLevel(targetInfo.level),
        reward = copper,
        note = note,
        zone = zoneName,
        mapID = mapID,
        layerID = myLid,
        layerNum = myLnum,
        seen = initialSeen,
        created = now,
        expires = now + ttl,
        state = "o",
        pot = {},
        updated = now,
    }
    map[key] = c
    if not BM.demoMode then
        local _, myCls = UnitClass and UnitClass("player")
        local myLvl = (UnitLevel and UnitLevel("player")) or 0
        BM.char.postedCount = (BM.char.postedCount or 0) + 1
        BM.QueueCompanionOut("POST", {
            key = c.key, id = c.id, poster = c.poster, target = c.target,
            posterClass = myCls or "", posterLevel = myLvl,
            side = c.side, guid = c.guid, class = c.class, race = c.race,
            level = c.level, reward = c.reward, note = c.note,
            zone = c.zone, mapID = c.mapID,
            seenX = (initialSeen and initialSeen.x) or 0,
            seenY = (initialSeen and initialSeen.y) or 0,
            seenSub = (initialSeen and initialSeen.sub) or "",
            layerId = c.layerID or 0, layerNum = c.layerNum or 0,
            created = c.created, expires = c.expires,
        })
        BM.ExpireContracts()
        if BM.Sync then
            BM.Sync.BroadcastContract(c, opts.channelAnnounce)
        end
    end
    Touch()
    return c, nil, false
end

function BM.ContributeToPot(c, copper, channelAnnounce)
    local me = BM.Me()
    if not (c and me and c.state == "o") then return false end
    if c.side == "friendly" then return false end
    if not BM.demoMode and BM.IsBanned(me) then
        BM.Print("|cFFE5484DYou are permanently banned from Bounty Master (2/2 unpaid strikes).|r")
        return false
    end
    if BM.SamePlayer(c.poster, me) then return false end
    copper = math.max(0, math.min(math.floor(tonumber(copper) or 0), MAX_REWARD))
    c.pot = c.pot or {}
    local count = 0
    for _ in pairs(c.pot) do count = count + 1 end
    if not c.pot[me] and count >= MAX_BACKERS and copper > 0 then return false end
    c.pot[me] = copper > 0 and copper or nil
    c.updated = time()
    Touch()
    if not BM.demoMode and BM.Sync then
        BM.Sync.BroadcastPot(c, me, copper, channelAnnounce)
    end
    return true
end

function BM.ApplyRemotePot(key, backer, copper)
    if BM.demoMode then return end
    local c = BM.db.contracts[key]
    if not (c and c.state == "o" and backer) then return end
    if BM.SamePlayer(c.poster, backer) then return end
    copper = math.max(0, math.min(math.floor(tonumber(copper) or 0), MAX_REWARD))
    c.pot = c.pot or {}
    local count = 0
    for _ in pairs(c.pot) do count = count + 1 end
    if not c.pot[backer] and count >= MAX_BACKERS and copper > 0 then return end
    c.pot[backer] = copper > 0 and copper or nil
    c.updated = time()
    Touch()
end

function BM.WithdrawContract(c)
    local me = BM.Me()
    if not (c and me and c.state == "o" and BM.SamePlayer(c.poster, me)) then return false end
    c.state = "x"
    c.closedAt = time()
    c.updated = c.closedAt
    Touch()
    if not BM.demoMode then
        BM.QueueCompanionOut("WITHDRAW", { key = c.key, poster = me })
        if BM.Sync then
            BM.Sync.BroadcastWithdraw(c)
        end
    end
    return true
end

function BM.FulfilContract(c, hunter, zone, isLocalKill, proof)
    if not (c and c.state == "o" and hunter) then return false end
    proof = proof or {}

    -- Anti-spoofing: if contract already has a target GUID, a remote claim MUST present the exact matching GUID!
    local guidMatched = false
    if type(c.guid) == "string" and c.guid ~= "" then
        if proof.victimGUID and proof.victimGUID == c.guid then
            guidMatched = true
        elseif not isLocalKill then
            return false, "GUID mismatch (spoof rejected)"
        end
    elseif proof.victimGUID and type(proof.victimGUID) == "string" and proof.victimGUID:find("^Player%-") then
        c.guid = proof.victimGUID
        guidMatched = true
    end

    -- Anti-spoofing: level sanity check (prevents level 1 alts from spoofing level 60 kills)
    if not isLocalKill and proof.killerLevel and c.level and c.level > 20 then
        if proof.killerLevel > 0 and (proof.killerLevel + 25) < c.level then
            return false, "Implausible killer level (spoof rejected)"
        end
    end

    local now = time()
    local noPhotoPenalty = proof.noPhotoPenalty and true or false
    if noPhotoPenalty then
        c.noPhoto = true
        c.reward = math.floor((tonumber(c.reward) or 0) * 0.50)
        if type(c.pot) == "table" then
            for backer, amt in pairs(c.pot) do
                local reduced = math.floor((tonumber(amt) or 0) * 0.50)
                c.pot[backer] = reduced > 0 and reduced or nil
            end
        end
    end
    c.state = "d"
    c.doneBy = BM.Sanitize(BM.PlainName(hunter) or hunter, 40)
    c.doneAt = now
    c.doneZone = zone or c.zone
    c.killVerified = (isLocalKill or guidMatched) and true or false
    c.proofPhoto = (not noPhotoPenalty) and (proof.proofPhoto ~= false) and true or false
    c.closedAt = now
    c.updated = now

    -- Update hunter jobs: winner = "won", every other active hunter = "failed_claimed" (with winner name!)
    local me = BM.Me()
    local iFailedBecauseClaimed = false
    if type(c.hunters) == "table" then
        for _, h in pairs(c.hunters) do
            if type(h) == "table" then
                if BM.SamePlayer(h.name, c.doneBy) then
                    h.state = "won"
                elseif h.state == "active" then
                    h.state = "failed_claimed"
                    h.failReason = "claimed"
                    h.failBy = c.doneBy
                    h.failedAt = now
                    if me and BM.SamePlayer(h.name, me) then
                        iFailedBecauseClaimed = true
                    end
                end
            end
        end
    end
    local pot = BM.TotalPot(c)
    if isLocalKill and not BM.demoMode then
        if not BM.SamePlayer(c.poster, hunter) and c.killVerified then
            BM.char.killsClaimed = (BM.char.killsClaimed or 0) + 1
            BM.char.goldEarned = (BM.char.goldEarned or 0) + pot
            -- Anti-farming: at most 1 Reputation award per same target every 24 hours
            local tKey = (BM.PlainName(c.target) or c.target):lower()
            BM.char.repTargetCooldown = BM.char.repTargetCooldown or {}
            local lastT = BM.char.repTargetCooldown[tKey] or 0
            if (now - lastT) >= BM.DAY then
                BM.char.repTargetCooldown[tKey] = now
                local isDouble = (pot == 0) or (c.side == "friendly")
                if noPhotoPenalty then
                    local reducedRep = math.max(1, math.floor((isDouble and BM.REP_DOUBLE or BM.REP_KILL) * 0.50))
                    BM.AddReputation(reducedRep, "Bounty Kill (50% - No Photo)")
                elseif isDouble then
                    BM.char.doubleKills = (BM.char.doubleKills or 0) + 1
                    BM.AddReputation(BM.REP_DOUBLE, "2x Honor Bounty Kill")
                else
                    BM.AddReputation(BM.REP_KILL, "Bounty Kill")
                end
            end
        end
        local _, myCls = UnitClass and UnitClass("player")
        BM.QueueCompanionOut("FULFILL", {
            key = c.key,
            victimGUID = proof.victimGUID or c.guid,
            doneBy = c.doneBy,
            killerLevel = (UnitLevel and UnitLevel("player")) or 0,
            killerClass = myCls or "",
            doneAt = now,
            proofPhoto = proof.proofPhoto and true or false,
            noPhotoPenalty = noPhotoPenalty,
            proofAt = proof.proofAt or now,
            cropX = proof.cropX,
            cropY = proof.cropY,
            hasPlate = proof.hasPlate and true or false,
        })
        if BM.Sync then
            BM.Sync.BroadcastFulfil(c, proof.victimGUID or c.guid)
        end
    end
    Touch()
    BM.Fire("CONTRACT_FULFILLED", c, isLocalKill)
    if iFailedBecauseClaimed then
        BM.Fire("JOB_FAILED", c, "claimed", c.doneBy)
    end
    return true
end

-- Poster can reject an UNVERIFIED (no-GUID) claim as fake so spoofers cannot force payouts or strikes
function BM.RejectUnverifiedClaim(c)
    local me = BM.Me()
    if not (c and me and c.state == "d" and BM.SamePlayer(c.poster, me) and not c.killVerified) then
        return false
    end
    c.state = "o"
    c.doneBy = nil
    c.doneAt = nil
    c.doneZone = nil
    c.closedAt = nil
    c.updated = time()
    Touch()
    BM.Print(("Rejected unverified kill claim on %s — contract reopened."):format(BM.ColorName(c.target, c.class)))
    return true
end

function BM.MarkPaid(c)
    local me = BM.Me()
    if not (c and me and (c.state == "d" or c.state == "o")) then return false end
    if BM.SamePlayer(c.poster, me) then
        local wasUnpaidGold = (c.state == "d") and (c.reward or 0) > 0 and c.doneBy and not BM.SamePlayer(c.doneBy, me)
        c.state = "p"
        c.doneBy = c.doneBy or me
        c.paidAt = time()
        c.closedAt = c.closedAt or c.paidAt
        c.updated = c.paidAt
        if wasUnpaidGold and not BM.demoMode then
            BM.char.paidCount = (BM.char.paidCount or 0) + 1
            -- Anti-farming: Trust Rep requires >= 1g payout AND max 1 award per same hunter per 24h
            if (c.reward or 0) >= BM.REP_MIN_PAYOUT_GOLD then
                local hKey = (BM.PlainName(c.doneBy) or c.doneBy):lower()
                BM.char.repPayerCooldown = BM.char.repPayerCooldown or {}
                local lastH = BM.char.repPayerCooldown[hKey] or 0
                if (time() - lastH) >= BM.DAY then
                    BM.char.repPayerCooldown[hKey] = time()
                    BM.AddReputation(BM.REP_PAID, "Verified Bounty Payout")
                end
            end
        end
        Touch()
        if not BM.demoMode then
            local _, myCls = UnitClass and UnitClass("player")
            BM.QueueCompanionOut("PAID", {
                key = c.key,
                poster = me,
                posterClass = myCls or "",
                to = c.doneBy,
                amount = c.reward or 0,
            })
            if BM.Sync then
                BM.Sync.BroadcastPaid(c)
            end
        end
        return true
    elseif c.pot and c.pot[me] and c.pot[me] > 0 then
        local firstPay = not (c.paidBackers and c.paidBackers[me])
        c.paidBackers = c.paidBackers or {}
        c.paidBackers[me] = true
        c.updated = time()
        if firstPay and not BM.demoMode then
            BM.char.paidCount = (BM.char.paidCount or 0) + 1
            BM.AddReputation(BM.REP_PAID, "Pot Share Payout")
        end
        Touch()
        return true
    end
    return false
end

-- Returns list of fulfilled bounties where YOU owe gold to a hunter:
-- { { contract = c, to = hunterName, amount = copper, isPoster = bool } }
function BM.OwedByMe()
    local me = BM.Me()
    local list = {}
    if not me then return list end
    for _, c in pairs(BM.ActiveMap()) do
        if (c.state == "d" or c.state == "p") and c.doneBy and not BM.SamePlayer(c.doneBy, me) then
            if c.state == "d" and BM.SamePlayer(c.poster, me) and (c.reward or 0) > 0 then
                list[#list + 1] = { contract = c, to = c.doneBy, amount = c.reward, isPoster = true }
            end
            local myPot = c.pot and c.pot[me]
            local backerPaid = c.paidBackers and c.paidBackers[me]
            if myPot and myPot > 0 and not BM.SamePlayer(c.poster, me) and not backerPaid then
                list[#list + 1] = { contract = c, to = c.doneBy, amount = myPot, isPoster = false }
            end
        end
    end
    table.sort(list, function(a, b)
        return (a.contract.doneAt or 0) < (b.contract.doneAt or 0)
    end)
    return list
end

-- ---------------------------------------------------------------------------
-- 2-Strike Escalation & Permanent Ban System
--   Strike 1: First bounty left unpaid > 3 days -> Posting LOCKED until paid (strike kept permanently)
--   Strike 2: Second bounty left unpaid > 3 days -> PERMANENT BAN from Bounty Master!
-- ---------------------------------------------------------------------------
local function StrikeKey(name)
    local p = BM.PlainName(name)
    return p and p:lower() or nil
end

function BM.StrikeCount(playerName)
    if not (BM.db and BM.db.strikes) then return 0 end
    local k = StrikeKey(playerName)
    local rec = k and BM.db.strikes[k]
    return (rec and rec.count) or 0
end

function BM.IsBanned(playerName)
    if not (BM.db and BM.db.banned) then return false end
    local k = StrikeKey(playerName)
    if not k then return false end
    if BM.db.banned[k] then return true end
    return BM.StrikeCount(playerName) >= 2
end

function BM.RecordStrike(playerName, contractKey, now)
    if BM.demoMode or not (BM.db and BM.db.strikes) then return 0, false end
    local k = StrikeKey(playerName)
    if not k or not contractKey then return 0, false end
    local rec = BM.db.strikes[k]
    if not rec then
        rec = { count = 0, keys = {} }
        BM.db.strikes[k] = rec
    end
    if rec.keys[contractKey] then
        return rec.count, BM.IsBanned(playerName)
    end
    now = now or time()
    rec.keys[contractKey] = now
    rec.count = (rec.count or 0) + 1
    if BM.IsMe(playerName) then
        BM.AddReputation(-BM.REP_STRIKE_PENALTY, "Unpaid Overdue Strike")
    end
    local newlyBanned = false
    if rec.count >= 2 and not BM.db.banned[k] then
        BM.db.banned[k] = { at = now, reason = "2 unpaid bounties (>3 days overdue)" }
        newlyBanned = true
        if BM.IsMe(playerName) then
            BM.Print("|cFFE5484D[BANNED] You have been permanently banned from Bounty Master (2/2 unpaid bounty strikes).|r")
        end
    end
    Touch()
    return rec.count, newlyBanned
end

-- Scans contracts and permanently awards strikes for any verified fulfilled bounty unpaid > 3 days
function BM.AuditStrikes(now)
    if BM.demoMode or not BM.db then return end
    now = now or time()
    for _, c in pairs(BM.db.contracts) do
        if (c.state == "d" or c.state == "p") and c.doneBy and c.killVerified ~= false then
            local age = now - (c.doneAt or now)
            if age > OWED_LOCK then
                -- Poster overdue strike (only if still unpaid or hunter explicitly disputed receipt)
                if (c.state == "d" or c.verified == "n") and c.verified ~= "r"
                    and (c.reward or 0) > 0 and not BM.SamePlayer(c.doneBy, c.poster) then
                    BM.RecordStrike(c.poster, c.key, now)
                end
                -- Backer overdue strike
                if type(c.pot) == "table" then
                    for backer, amt in pairs(c.pot) do
                        local paid = c.paidBackers and c.paidBackers[backer]
                        if amt > 0 and not paid and not BM.SamePlayer(backer, c.poster) and not BM.SamePlayer(backer, c.doneBy) then
                            BM.RecordStrike(backer, c.key .. "|pot|" .. backer, now)
                        end
                    end
                end
            end
        end
    end
end

-- Overdue unpaid debts for ANY player (past OWED_LOCK = 3 days without payment or hunter receipt)
function BM.OverdueDebts(payerName, now)
    now = now or time()
    local list = {}
    if type(payerName) ~= "string" or payerName == "" then return list end
    for _, c in pairs(BM.ActiveMap()) do
        if (c.state == "d" or c.state == "p") and c.doneBy and not BM.SamePlayer(c.doneBy, payerName) and c.killVerified ~= false then
            local age = now - (c.doneAt or now)
            if age > OWED_LOCK then
                if (c.state == "d" or c.verified == "n") and BM.SamePlayer(c.poster, payerName) and (c.reward or 0) > 0
                    and c.verified ~= "r" then
                    list[#list + 1] = { contract = c, to = c.doneBy, amount = c.reward, overdueBy = age - OWED_LOCK }
                end
                local potAmt = c.pot and c.pot[payerName]
                local backerPaid = c.paidBackers and c.paidBackers[payerName]
                if potAmt and potAmt > 0 and not BM.SamePlayer(c.poster, payerName) and not backerPaid then
                    list[#list + 1] = { contract = c, to = c.doneBy, amount = potAmt, overdueBy = age - OWED_LOCK }
                end
            end
        end
    end
    return list
end

-- Returns list of fulfilled bounties where OTHER players owe YOU (the hunter) gold
function BM.OwedToMe()
    local me = BM.Me()
    local list = {}
    if not me then return list end
    for _, c in pairs(BM.ActiveMap()) do
        if (c.state == "d" or c.state == "p") and c.doneBy and BM.SamePlayer(c.doneBy, me) then
            if not BM.SamePlayer(c.poster, me) and (c.reward or 0) > 0 and c.verified ~= "r" then
                list[#list + 1] = { contract = c, from = c.poster, amount = c.reward }
            end
        end
    end
    table.sort(list, function(a, b) return (a.contract.doneAt or 0) < (b.contract.doneAt or 0) end)
    return list
end

-- Hunter verifies whether gold arrived ("r" = received, "n" = not received / dispute)
function BM.SetReceipt(c, status, fromSync)
    if not (c and (status == "r" or status == "n")) then return false end
    -- Never downgrade a confirmed receipt ("r") back to "n"
    if c.verified == "r" or c.verified == status then return false end
    c.verified = status
    c.verifiedAt = time()
    if status == "r" and c.state == "d" then
        c.state = "p"
        c.paidAt = c.paidAt or c.verifiedAt
    end
    c.updated = c.verifiedAt
    Touch()
    if not fromSync and not BM.demoMode and BM.Sync then
        BM.Sync.BroadcastReceipt(c, status)
    end
    return true
end

-- Called automatically when hunter collects gold from Inbox or receives Trade from a poster who owes them
function BM.RecordReceipt(fromName, copper)
    copper = math.floor(tonumber(copper) or 0)
    if type(fromName) ~= "string" or fromName == "" or copper <= 0 then return false end
    local due = BM.OwedToMe()
    local remaining = copper
    local verifiedAny = false
    for _, entry in ipairs(due) do
        if BM.SamePlayer(entry.from, fromName) and remaining >= entry.amount then
            remaining = remaining - entry.amount
            if BM.SetReceipt(entry.contract, "r", false) then
                verifiedAny = true
                BM.Print(("Payment verified! Received %s from %s for %s."):format(
                    BM.MoneyText(entry.amount), BM.ShortDisplay(entry.from), BM.ColorName(entry.contract.target, entry.contract.class)
                ))
            end
        end
    end
    return verifiedAny
end

-- ---------------------------------------------------------------------------
-- Global Player Reputation & Trustworthiness Leaderboard
-- ---------------------------------------------------------------------------
function BM.ReputationRank(rep, playerName)
    if playerName and BM.IsBanned(playerName) then
        return "BANNED", { 0.90, 0.22, 0.24, 1 }
    end
    if playerName and BM.StrikeCount(playerName) >= 1 then
        return "Warning (1/2 Strike)", { 0.95, 0.48, 0.22, 1 }
    end
    rep = tonumber(rep) or 0
    if rep >= 350 then return "Grand Bounty Master", { 0.96, 0.82, 0.42, 1 } end
    if rep >= 180 then return "Shadow Warden", { 0.78, 0.56, 0.98, 1 } end
    if rep >= 80  then return "Iron Vanguard", { 0.45, 0.78, 0.96, 1 } end
    if rep >= 30  then return "Trusted Bounty Hunter", { 0.22, 0.74, 0.50, 1 } end
    return "Initiate", { 0.62, 0.59, 0.67, 1 }
end

function BM.UpdateMyLeaderboardRow()
    if BM.demoMode or not (BM.db and BM.char) then return end
    local me = BM.Me()
    if not me then return end
    local _, cls = UnitClass("player")
    local lvl = UnitLevel and UnitLevel("player") or 0
    BM.db.leaderboard = BM.db.leaderboard or {}
    BM.db.leaderboard[me] = {
        name = me,
        class = BM.ValidClass(cls),
        level = BM.ValidLevel(lvl),
        rep = math.max(0, math.floor(BM.char.rep or 0)),
        kills = math.max(0, math.floor(BM.char.killsClaimed or 0)),
        doubleKills = math.max(0, math.floor(BM.char.doubleKills or 0)),
        paid = math.max(0, math.floor(BM.char.paidCount or 0)),
        strikes = BM.StrikeCount(me),
        updated = time(),
    }
end

function BM.AddReputation(delta, reason)
    if BM.demoMode or not BM.char then return end
    delta = math.floor(tonumber(delta) or 0)
    BM.char.rep = math.max(0, (BM.char.rep or 0) + delta)
    BM.UpdateMyLeaderboardRow()
    Touch()
    if delta > 0 then
        BM.Print(("|cFF38B27A+%d Reputation|r (%s) — Total: |cFFF2CE74%d Rep|r"):format(delta, reason or "Bounty", BM.char.rep))
    elseif delta < 0 then
        BM.Print(("|cFFE5484D%d Reputation|r (%s) — Total: %d Rep"):format(delta, reason or "Penalty", BM.char.rep))
    end
    if BM.Sync and BM.Sync.BroadcastReputation then
        BM.Sync.BroadcastReputation()
    end
end

-- ---------------------------------------------------------------------------
-- Anti-Spoofing / Fraud Detection (blocks Reputation & Fake-Kill hackers)
-- ---------------------------------------------------------------------------
function BM.FlagSpoofer(playerName, reason)
    if BM.demoMode or not (BM.db and BM.db.flagged) then return end
    local k = StrikeKey(playerName)
    if not k or BM.IsMe(playerName) then return end
    local f = BM.db.flagged[k] or { count = 0 }
    f.count = f.count + 1
    f.at = time()
    f.reason = BM.Sanitize(reason or "Spoofed packet", 64)
    BM.db.flagged[k] = f
    -- Remove flagged spoofers from the Leaderboard immediately
    local plain = BM.PlainName(playerName)
    if plain and BM.db.leaderboard and BM.db.leaderboard[plain] then
        BM.db.leaderboard[plain] = nil
        Touch()
    end
end

function BM.IsFlaggedSpoofer(playerName)
    if not (BM.db and BM.db.flagged) then return false end
    local k = StrikeKey(playerName)
    local f = k and BM.db.flagged[k]
    return f ~= nil and (f.count or 0) >= 1
end

-- Anti-cheat validation for remote leaderboard rows:
--   1. Drops flagged spoofers & banned players
--   2. Rejects math-impossible rep (rep > maxPossible) -> flags sender as spoofer!
--   3. Rejects absurd low-level stat claims (lvl < 15 with > 5 kills)
--   4. Velocity guard: rejects sudden unnatural jumps (> +10 kills or > +200 rep within 1 hour)
function BM.UpsertLeaderboardRow(row, directSender)
    if BM.demoMode or not (BM.db and type(row) == "table" and row.name) then return false end
    local plain = BM.PlainName(row.name)
    if not plain or plain == "" or BM.IsMe(plain) then return false end
    if BM.IsFlaggedSpoofer(plain) or BM.IsBanned(plain) then return false end

    local kills = math.max(0, math.floor(tonumber(row.kills) or 0))
    local dbl = math.max(0, math.floor(tonumber(row.doubleKills) or 0))
    local paid = math.max(0, math.floor(tonumber(row.paid) or 0))
    local rep = math.max(0, math.floor(tonumber(row.rep) or 0))
    local lvl = BM.ValidLevel(row.level)

    -- 1. Hard math check: impossible rep or doubleKills > kills = tampered packet!
    local maxPossible = math.max(0, kills - dbl) * BM.REP_KILL + dbl * BM.REP_DOUBLE + paid * BM.REP_PAID
    if dbl > kills or rep > maxPossible or kills > 5000 or paid > 5000 then
        if directSender then BM.FlagSpoofer(plain, "Tampered Reputation values") end
        return false
    end

    -- 2. Low-level plausibility check
    if lvl and lvl > 0 and lvl < 15 and (kills > 5 or rep > 120) then
        if directSender then BM.FlagSpoofer(plain, "Implausible low-level Reputation") end
        return false
    end

    BM.db.leaderboard = BM.db.leaderboard or {}
    local existing = BM.db.leaderboard[plain]
    local ts = tonumber(row.updated) or time()

    -- 3. Velocity guard against sudden hacked jumps from a previously observed player
    if existing then
        local dt = math.max(1, ts - (existing.updated or ts))
        local dKills = kills - (existing.kills or 0)
        local dRep = rep - (existing.rep or 0)
        if dt < 3600 and (dKills > 10 or dRep > 220) then
            if directSender then BM.FlagSpoofer(plain, "Impossible Reputation spike") end
            return false
        end
        if (existing.updated or 0) > ts and (existing.rep or 0) >= rep then
            return false
        end
    end

    BM.db.leaderboard[plain] = {
        name = BM.Sanitize(plain, 40),
        class = BM.ValidClass(row.class) or (existing and existing.class),
        level = lvl or (existing and existing.level),
        rep = rep,
        kills = kills,
        doubleKills = dbl,
        paid = paid,
        strikes = math.max(tonumber(row.strikes) or 0, BM.StrikeCount(plain)),
        updated = ts,
    }
    -- Cap stored leaderboard size to 250 highest-rep / freshest rows
    local n = 0
    for _ in pairs(BM.db.leaderboard) do n = n + 1 end
    if n > 250 then
        local worstK, worstScore = nil, math.huge
        for k, v in pairs(BM.db.leaderboard) do
            if not BM.IsMe(k) then
                local sc = (v.rep or 0) * 100000 + (v.updated or 0)
                if sc < worstScore then worstK, worstScore = k, sc end
            end
        end
        if worstK then BM.db.leaderboard[worstK] = nil end
    end
    Touch()
    return true
end

function BM.PlayerReputation(name)
    local plain = BM.PlainName(name)
    if not plain then return 0 end
    local src = BM.demoMode and demoLeaderboard or (BM.db and BM.db.leaderboard) or {}
    local row = src[plain]
    if row then return row.rep or 0 end
    for k, v in pairs(src) do
        if BM.SamePlayer(k, plain) then return v.rep or 0 end
    end
    return 0
end

function BM.GetLeaderboard(search)
    local src = BM.demoMode and demoLeaderboard or (BM.db and BM.db.leaderboard) or {}
    local q = type(search) == "string" and strtrim(search):lower() or ""
    local list = {}
    for _, row in pairs(src) do
        local pass = true
        if q ~= "" then
            local hay = ((row.name or "") .. " " .. (row.class or "")):lower()
            if not hay:find(q, 1, true) then pass = false end
        end
        if pass then list[#list + 1] = row end
    end
    table.sort(list, function(a, b)
        local ba = BM.IsBanned(a.name) and 1 or 0
        local bb = BM.IsBanned(b.name) and 1 or 0
        if ba ~= bb then return ba < bb end
        if (a.rep or 0) ~= (b.rep or 0) then return (a.rep or 0) > (b.rep or 0) end
        if (a.kills or 0) ~= (b.kills or 0) then return (a.kills or 0) > (b.kills or 0) end
        return (a.name or "") < (b.name or "")
    end)
    return list
end

-- Poster reputation summary across known contracts: { paid, verified, overdue, disputed }
function BM.PosterReputation(posterName)
    local rep = { paid = 0, verified = 0, overdue = 0, disputed = 0 }
    if type(posterName) ~= "string" or posterName == "" then return rep end
    local now = time()
    for _, c in pairs(BM.ActiveMap()) do
        if BM.SamePlayer(c.poster, posterName) and (c.reward or 0) > 0 and c.doneBy and not BM.SamePlayer(c.doneBy, posterName) then
            if c.verified == "r" then
                rep.verified = rep.verified + 1
                rep.paid = rep.paid + 1
            elseif c.verified == "n" then
                rep.disputed = rep.disputed + 1
            elseif c.state == "p" then
                rep.paid = rep.paid + 1
            elseif c.state == "d" and (now - (c.doneAt or now)) > OWED_LOCK then
                rep.overdue = rep.overdue + 1
            end
        end
    end
    return rep
end

-- Called automatically when Mail or Trade detects gold sent to a hunter you owe
function BM.RecordPayout(toName, copper)
    copper = math.floor(tonumber(copper) or 0)
    if type(toName) ~= "string" or toName == "" or copper <= 0 then return false end
    local owed = BM.OwedByMe()
    local remaining = copper
    local paidAny = false
    for _, entry in ipairs(owed) do
        if BM.SamePlayer(entry.to, toName) and remaining >= entry.amount then
            remaining = remaining - entry.amount
            BM.MarkPaid(entry.contract)
            paidAny = true
            BM.Print(("Bounty paid automatically: %s sent to %s for %s!"):format(
                BM.MoneyText(entry.amount), BM.ShortDisplay(entry.to), BM.ColorName(entry.contract.target, entry.contract.class)
            ))
        end
    end
    return paidAny
end

-- ---------------------------------------------------------------------------
-- Automatic Layer / Shard Detection (100% ToS-safe NPC GUID zoneUID + NWB/AutoLayer)
-- ---------------------------------------------------------------------------
function BM.ExtractZoneUID(guid)
    if type(guid) ~= "string" or BM.IsSecret(guid) then return 0 end
    local unitType, _, _, _, zoneUID = strsplit("-", guid)
    if unitType == "Creature" or unitType == "Vehicle" or unitType == "Pet" or unitType == "GameObject" then
        local z = tonumber(zoneUID)
        if z and z > 0 then return z end
    end
    return 0
end

function BM.DetectExternalLayerNum(zoneUID)
    -- 1) NovaWorldBuffs (if user has NWB installed, use canonical server layer # directly!)
    local nwb = _G.NWB
    if type(nwb) == "table" then
        local cur = tonumber(nwb.currentLayer) or tonumber(_G.NWB_CurrentLayer)
        if cur and cur > 0 and cur < 500 then return cur end
    end
    local nwbCur = tonumber(_G.NWB_CurrentLayer)
    if nwbCur and nwbCur > 0 and nwbCur < 500 then return nwbCur end
    -- 2) AutoLayer global (if present)
    local al = _G.AutoLayer
    if type(al) == "table" then
        local cur = tonumber(al.currentLayer) or tonumber(al.layer)
        if cur and cur > 0 and cur < 500 then return cur end
    end
    -- 3) Previously learned canonical mapping zoneUID -> layerNum
    if zoneUID and zoneUID > 0 and BM.db and type(BM.db.layerMap) == "table" then
        local mapped = tonumber(BM.db.layerMap[zoneUID])
        if mapped and mapped > 0 then return mapped end
    end
    return 0
end

function BM.GetMyLayer()
    local lid = tonumber(BM.myLayerID) or 0
    local lnum = tonumber(BM.myLayerNum) or 0
    if lnum == 0 then
        lnum = BM.DetectExternalLayerNum(lid)
        if lnum > 0 then BM.myLayerNum = lnum end
    end
    return lid, lnum
end

function BM.SetMyLayer(zoneUID, explicitNum)
    zoneUID = tonumber(zoneUID) or 0
    if zoneUID <= 0 then return false end
    local lnum = tonumber(explicitNum) or 0
    if lnum <= 0 then
        lnum = BM.DetectExternalLayerNum(zoneUID)
    end
    if lnum > 0 and BM.db and BM.db.layerMap then
        BM.db.layerMap[zoneUID] = lnum
    end
    local changed = (zoneUID ~= (BM.myLayerID or 0)) or (lnum > 0 and lnum ~= (BM.myLayerNum or 0))
    BM.myLayerID = zoneUID
    if lnum > 0 then
        BM.myLayerNum = lnum
    elseif changed then
        BM.myLayerNum = BM.DetectExternalLayerNum(zoneUID)
    end
    if BM.db and BM.db.companionPlayer then
        BM.db.companionPlayer.layerId = BM.myLayerID
        BM.db.companionPlayer.layerNum = BM.myLayerNum
    end
    if changed then
        BM.Fire("LAYER_CHANGED", BM.myLayerID, BM.myLayerNum)
    end
    return changed
end

function BM.ContractLayer(c)
    if type(c) ~= "table" then return 0, 0 end
    local lid = (c.seen and tonumber(c.seen.layerID)) or tonumber(c.layerID) or tonumber(c.layerId) or 0
    local lnum = (c.seen and tonumber(c.seen.layerNum)) or tonumber(c.layerNum) or 0
    if lnum == 0 and lid > 0 and BM.db and type(BM.db.layerMap) == "table" then
        lnum = tonumber(BM.db.layerMap[lid]) or 0
    end
    return lid, lnum
end

function BM.FormatLayerLabel(layerID, layerNum)
    layerID = tonumber(layerID) or 0
    layerNum = tonumber(layerNum) or 0
    if layerNum == 0 and layerID > 0 and BM.db and type(BM.db.layerMap) == "table" then
        layerNum = tonumber(BM.db.layerMap[layerID]) or 0
    end
    if layerNum > 0 then
        return "Layer " .. tostring(layerNum)
    elseif layerID > 0 then
        return "Shard #" .. tostring(layerID % 10000)
    end
    return nil
end

function BM.IsOnSameLayer(c)
    local myID, myNum = BM.GetMyLayer()
    local cID, cNum = BM.ContractLayer(c)
    if myID > 0 and cID > 0 then
        return myID == cID
    end
    if myNum > 0 and cNum > 0 then
        return myNum == cNum
    end
    return false
end

function BM.AwardLayerScoutRep(requester)
    if BM.demoMode or not (BM.char and requester) then return false end
    local rk = (BM.PlainName(requester) or tostring(requester)):lower()
    if rk == "" or BM.IsMe(requester) then return false end
    BM.char.repLayerCooldown = BM.char.repLayerCooldown or {}
    local now = time()
    if (now - (BM.char.repLayerCooldown[rk] or 0)) < 300 then
        return false
    end
    BM.char.repLayerCooldown[rk] = now
    BM.AddReputation(BM.REP_LAYER_HOP or 2, "Layer Hop Scout Assist")
    return true
end

function BM.ApplySighting(c, by, zone, subzone, mapID, x, y, ts, layerID, layerNum)
    if not (c and c.state == "o") then return end
    ts = tonumber(ts) or time()
    if c.seen and (c.seen.t or 0) >= ts then return end
    local lid = tonumber(layerID) or 0
    local lnum = tonumber(layerNum) or 0
    if lid > 0 then c.layerID = lid end
    if lnum > 0 then
        c.layerNum = lnum
        if lid > 0 and BM.db and BM.db.layerMap then BM.db.layerMap[lid] = lnum end
    end
    c.seen = {
        by = BM.Sanitize(by or "Bounty Hunter", 40),
        zone = BM.Sanitize(zone or c.zone or "", 48),
        sub = BM.Sanitize(subzone or "", 48),
        m = tonumber(mapID) or 0,
        x = tonumber(x),
        y = tonumber(y),
        layerID = lid > 0 and lid or (c.layerID or 0),
        layerNum = lnum > 0 and lnum or (c.layerNum or 0),
        t = ts,
    }
    Touch()
end

-- ---------------------------------------------------------------------------
-- Demo Preview Mode (shows both Enemy & Same-Faction global bounties + pins!)
-- ---------------------------------------------------------------------------
function BM.ToggleDemoMode(force)
    if force ~= nil then BM.demoMode = force else BM.demoMode = not BM.demoMode end
    if BM.demoMode then
        wipe(demoContracts)
        local zone, mapID = BM.CurrentZone()
        local _, px, py = BM.PlayerCoords()
        local bx, by = px or 480, py or 520
        local me = BM.Me() or "Caner"
        local now = time()
        local myLid, myLnum = BM.GetMyLayer()
        local demoSameLid = (myLid and myLid > 0) and myLid or 14811
        local demoSameLnum = (myLnum and myLnum > 0) and myLnum or 11
        if (BM.myLayerID or 0) == 0 then BM.myLayerID = demoSameLid; BM.myLayerNum = demoSameLnum end
        local samples = {
            {
                key = "Kaelen#1", id = 1, poster = "Kaelen Voss", target = "Vexblade", side = "enemy",
                class = "ROGUE", race = "Undead", level = 60, reward = 25 * 10000,
                note = "Camping flight master! Click Take Job (3/10 slots) -> 1h hunt timer starts.",
                zone = zone, mapID = mapID, layerID = demoSameLid, layerNum = demoSameLnum, created = now - 420, expires = now + BM.DAY - 420,
                state = "o", pot = { ["Tharok Iron"] = 10 * 10000, ["Lyra Dawn"] = 5 * 10000 },
                hunters = {
                    ["lyra dawn"]   = { name = "Lyra Dawn",   class = "ROGUE",   level = 60, takenAt = now - 720,  expiresAt = now + 2880, state = "active" },
                    ["tharok iron"] = { name = "Tharok Iron", class = "WARRIOR", level = 60, takenAt = now - 480,  expiresAt = now + 3120, state = "active" },
                    ["mira storm"]  = { name = "Mira Storm",  class = "MAGE",    level = 60, takenAt = now - 180,  expiresAt = now + 3420, state = "active" },
                },
                seen = { by = "Lyra Dawn", zone = zone, sub = "Main Road", m = mapID, x = math.min(920, bx + 45), y = math.max(80, by - 35), layerID = demoSameLid, layerNum = demoSameLnum, t = now - 95 },
            },
            {
                key = "Mira#2", id = 2, poster = "Mira Storm", target = "Grommashor", side = "enemy",
                class = "WARRIOR", race = "Orc", level = 60, reward = 0,
                note = "FULL (10/10 bounty hunters active) — located in another zone to demo 'Go to Zone to Hop'!",
                zone = (zone == "Stranglethorn Vale") and "Tanaris" or "Stranglethorn Vale",
                mapID = (zone == "Stranglethorn Vale") and 1446 or 1434,
                layerID = 14838, layerNum = 38, created = now - 1600, expires = 0,
                state = "o", pot = {},
                hunters = {
                    ["hunter 1"]  = { name = "Aeloria",     class = "HUNTER",  level = 60, takenAt = now - 1500, expiresAt = now + 2100, state = "active" },
                    ["hunter 2"]  = { name = "Bromgar",     class = "WARRIOR", level = 60, takenAt = now - 1400, expiresAt = now + 2200, state = "active" },
                    ["hunter 3"]  = { name = "Calyx",       class = "ROGUE",   level = 60, takenAt = now - 1300, expiresAt = now + 2300, state = "active" },
                    ["hunter 4"]  = { name = "Drenna",      class = "MAGE",    level = 59, takenAt = now - 1200, expiresAt = now + 2400, state = "active" },
                    ["hunter 5"]  = { name = "Eryndor",     class = "PALADIN", level = 60, takenAt = now - 1100, expiresAt = now + 2500, state = "active" },
                    ["hunter 6"]  = { name = "Faelan",      class = "DRUID",   level = 60, takenAt = now - 1000, expiresAt = now + 2600, state = "active" },
                    ["hunter 7"]  = { name = "Garrick",     class = "PRIEST",  level = 60, takenAt = now - 900,  expiresAt = now + 2700, state = "active" },
                    ["hunter 8"]  = { name = "Haldor",      class = "WARLOCK", level = 60, takenAt = now - 800,  expiresAt = now + 2800, state = "active" },
                    ["hunter 9"]  = { name = "Isolde",      class = "SHAMAN",  level = 60, takenAt = now - 700,  expiresAt = now + 2900, state = "active" },
                    ["hunter 10"] = { name = "Jorik",       class = "ROGUE",   level = 60, takenAt = now - 600,  expiresAt = now + 3000, state = "active" },
                },
                seen = {
                    by = "Mira Storm",
                    zone = (zone == "Stranglethorn Vale") and "Tanaris" or "Stranglethorn Vale",
                    sub = "Booty Bay Road",
                    m = (zone == "Stranglethorn Vale") and 1446 or 1434,
                    x = 420, y = 510, layerID = 14838, layerNum = 38, t = now - 240,
                },
            },
            {
                key = "Kaelen#8", id = 8, poster = "Kaelen Voss", target = "Greedfang", side = "friendly",
                class = "HUNTER", race = "Troll", level = 60, reward = 0,
                note = "Ninja-looted dungeon drop and left group — Same-Faction warning (no Take Job / Hop Layer)!",
                zone = zone, mapID = mapID, layerID = demoSameLid, layerNum = demoSameLnum, created = now - 900, expires = now + (3 * BM.DAY) - 900,
                state = "o", pot = {}, hunters = {},
                seen = { by = "Kaelen Voss", zone = zone, sub = zone, m = mapID, x = math.max(80, bx - 55), y = math.min(920, by + 45), layerID = demoSameLid, layerNum = demoSameLnum, t = now - 140 },
            },
            {
                key = me .. "#3", id = 3, poster = me, target = "Netherhex", side = "enemy",
                class = "WARLOCK", race = "Gnome", level = 58, reward = 5 * 10000 + 50 * 100,
                note = "YOUR posted bounty — see all 3 bounty hunters who accepted this job below!",
                zone = "Felwood", mapID = 1448, created = now - 3600, expires = now + BM.DAY - 3600,
                state = "o", pot = { ["Kaelen Voss"] = 2 * 10000 },
                seen = { by = "Kaelen Voss", zone = "Felwood", sub = "Emerald Sanctuary", m = 1448, x = 510, y = 810, t = now - 320 },
                hunters = {
                    ["kaelen voss"] = { name = "Kaelen Voss", class = "WARRIOR", level = 60, takenAt = now - 1200, expiresAt = now + 2400, state = "active" },
                    ["lyra dawn"]   = { name = "Lyra Dawn",   class = "ROGUE",   level = 60, takenAt = now - 660,  expiresAt = now + 2940, state = "active" },
                    ["bram oak"]    = { name = "Bram Oak",    class = "DRUID",   level = 59, takenAt = now - 180,  expiresAt = now + 3420, state = "active" },
                },
            },
            {
                key = "Bram#4", id = 4, poster = "Bram Oak", target = "Frostwhisper", side = "enemy",
                class = "MAGE", race = "Human", level = 60, reward = 20 * 10000,
                note = "Example: Your 1h job timer expired 4m ago (15m retry CD). Bounty stays open for others!",
                zone = "Stranglethorn Vale", mapID = 1434, created = now - 5400, expires = now + BM.DAY - 5400,
                state = "o", pot = {},
                seen = { by = "Doran Ash", zone = "Stranglethorn Vale", sub = "Nesingwary's Expedition", m = 1434, x = 355, y = 108, t = now - 480 },
                hunters = {
                    [HunterKey(me) or "you"] = {
                        name = me, class = select(2, UnitClass("player")) or "WARRIOR", level = UnitLevel and UnitLevel("player") or 60,
                        takenAt = now - 3840, expiresAt = now - 240, state = "failed_timeout", failReason = "timeout", failedAt = now - 240,
                    },
                    ["doran ash"] = { name = "Doran Ash", class = "HUNTER", level = 58, takenAt = now - 500, expiresAt = now + 3100, state = "active" },
                },
            },
            {
                key = "Doran#5", id = 5, poster = "Doran Ash", target = "Bloodfang", side = "enemy",
                class = "WARRIOR", race = "Orc", level = 60, reward = 12 * 10000,
                note = "Example FAILED job: Another bounty hunter (Lyra Dawn) landed the killing blow first!",
                zone = zone, mapID = mapID, created = now - 14000, expires = now + 2 * BM.DAY,
                state = "d", doneBy = "Lyra Dawn", doneAt = now - 600, closedAt = now - 600, pot = {},
                hunters = {
                    ["lyra dawn"] = { name = "Lyra Dawn", class = "ROGUE", level = 60, takenAt = now - 1800, expiresAt = now + 1800, state = "won" },
                    [HunterKey(me) or "you"] = {
                        name = me, class = select(2, UnitClass("player")) or "WARRIOR", level = UnitLevel and UnitLevel("player") or 60,
                        takenAt = now - 1500, expiresAt = now + 2100, state = "failed_claimed", failReason = "claimed", failBy = "Lyra Dawn", failedAt = now - 600,
                    },
                },
            },
            {
                key = me .. "#6", id = 6, poster = me, target = "Skullbreaker", side = "enemy",
                class = "WARRIOR", race = "Orc", level = 60, reward = 8 * 10000,
                note = "Demo unpaid bounty posted by YOU — pay at Mailbox or click View Kill Screenshot!",
                zone = zone, mapID = mapID, created = now - 7200, expires = now + 4 * BM.DAY,
                state = "d", doneBy = "Lyra Dawn", doneAt = now - 600, closedAt = now - 600,
                killVerified = true, proofPhoto = true, pot = {},
                hunters = {
                    ["lyra dawn"] = { name = "Lyra Dawn", class = "ROGUE", level = 60, takenAt = now - 1200, expiresAt = now + 2400, state = "won" },
                },
            },
            {
                key = "Tharok#7", id = 7, poster = "Tharok Iron", target = "Shadowfang", side = "enemy",
                class = "ROGUE", race = "Undead", level = 60, reward = 15 * 10000,
                note = "YOU completed this bounty! Watch the 3-day payout countdown & click 'Sim Pay!' to see 1h Mail alert.",
                zone = zone, mapID = mapID, created = now - 3600 * 8, expires = now + 4 * BM.DAY,
                state = "d", doneBy = me, doneAt = now - 3600 * 6, closedAt = now - 3600 * 6,
                killVerified = true, proofPhoto = true, pot = {},
                hunters = {
                    [HunterKey(me) or "you"] = {
                        name = me, class = select(2, UnitClass("player")) or "WARRIOR", level = UnitLevel and UnitLevel("player") or 60,
                        takenAt = now - 3600 * 7, expiresAt = now - 3600 * 6, state = "won",
                    },
                },
            },
        }
        for _, s in ipairs(samples) do demoContracts[s.key] = s end
        wipe(demoLeaderboard)
        local sampleRep = {
            { name = "Lyra Dawn",   class = "ROGUE",   level = 60, rep = 420, kills = 21, doubleKills = 9,  paid = 8,  strikes = 0, updated = now },
            { name = "Kaelen Voss", class = "WARRIOR", level = 60, rep = 285, kills = 14, doubleKills = 5,  paid = 6,  strikes = 0, updated = now },
            { name = me,            class = select(2, UnitClass("player")) or "PALADIN", level = UnitLevel and UnitLevel("player") or 60, rep = 165, kills = 8, doubleKills = 4, paid = 3, strikes = 0, updated = now },
            { name = "Mira Storm",  class = "MAGE",    level = 60, rep = 110, kills = 5,  doubleKills = 3,  paid = 2,  strikes = 0, updated = now },
            { name = "Bram Oak",    class = "DRUID",   level = 59, rep = 55,  kills = 4,  doubleKills = 1,  paid = 1,  strikes = 0, updated = now },
            { name = "Doran Ash",   class = "HUNTER",  level = 58, rep = 20,  kills = 1,  doubleKills = 1,  paid = 0,  strikes = 0, updated = now },
        }
        for _, r in ipairs(sampleRep) do demoLeaderboard[r.name] = r end
    end
    Touch()
    return BM.demoMode
end
