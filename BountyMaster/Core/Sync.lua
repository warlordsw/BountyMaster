-- Bounty Master - Global Channel (#BountyMaster) + Silent Peer Mesh Sync Engine
-- Combines:
--   1. Dedicated global custom channel (/join BountyMaster) — announcements ONLY go to #BountyMaster (never /1 or /2!)
--   2. Silent background addon mesh: YELL (~300y) + PARTY/RAID/INSTANCE_CHAT + optional GUILD + invisible WHISPER peers
--   3. Passive friendly peer discovery + automatic whisper sync when hearing new peers in #BountyMaster
local ADDON, BM = ...

local PREFIX = "BNTYMSTR"
local PROTO = 1
local MAX_MSG = 250
local DEFAULT_CHANNEL = "BountyMaster"

local Sync = {}
BM.Sync = Sync

local peers = {}            -- [plainName] = { t = GetTime(), zone = str }
local pinged = {}           -- [plainName] = GetTime()
local senderBudget = {}     -- [sender] = { n, since }
local lastPeerReply = {}    -- [requester] = GetTime()
local askedFromChannel = {} -- [sender] = GetTime()

local lastChatPost = 0
local lastGlobalPing = 0
local lastGlobalSync = 0

local PEER_TTL = 30 * 60
local PING_COOLDOWN = 12 * 60
local GLOBAL_PING_GAP = 2.5
local CHAT_GAP = 1.2
local BUDGET_MAX, BUDGET_WIN = 30, 10
local MAX_BUNDLE_SEND = 20

-- ---------------------------------------------------------------------------
-- Dedicated #BountyMaster global channel & bottom-left chat tab helpers
-- ---------------------------------------------------------------------------
function Sync.ChannelName()
    local name = (BM.db and type(BM.db.channelName) == "string" and BM.db.channelName ~= "") and BM.db.channelName or DEFAULT_CHANNEL
    return (name:gsub("%s+", ""))
end

function Sync.GetBountyChannelID()
    local targetLower = Sync.ChannelName():lower()
    if GetChannelList then
        local list = { GetChannelList() }
        for i = 1, #list, 3 do
            local id, name, disabled = list[i], list[i + 1], list[i + 2]
            if id and not disabled and type(name) == "string" and name:lower() == targetLower then
                return id, name
            end
        end
    end
    if GetChannelName then
        local id, name = GetChannelName(Sync.ChannelName())
        if id and id > 0 and type(name) == "string" and name ~= "" then
            return id, name
        end
    end
    return nil, nil
end

function Sync.FindChatTab()
    local targetLower = Sync.ChannelName():lower()
    local maxWin = NUM_CHAT_WINDOWS or 10
    for i = 1, maxWin do
        local name = GetChatWindowInfo and GetChatWindowInfo(i)
        if type(name) == "string" and name:lower() == targetLower then
            return _G["ChatFrame" .. i], i
        end
    end
    return nil, nil
end

function Sync.EnsureChatTab()
    if not (BM.db and BM.db.createChatTab) then return nil end
    local chName = Sync.ChannelName()
    local tab, tabID = Sync.FindChatTab()

    if not tab and FCF_OpenNewWindow then
        local ok, created = pcall(FCF_OpenNewWindow, chName, true)
        if ok and created then
            tab = created
            tabID = tab:GetID()
            -- Keep the BountyMaster tab clean: remove General/Trade/Combat chatter from it
            if ChatFrame_RemoveAllMessageGroups then pcall(ChatFrame_RemoveAllMessageGroups, tab) end
            if ChatFrame_RemoveAllChannels then pcall(ChatFrame_RemoveAllChannels, tab) end
        end
    end

    if tab then
        if ChatFrame_AddChannel then pcall(ChatFrame_AddChannel, tab, chName) end
        if tab.AddChannel then pcall(tab.AddChannel, tab, chName) end
        -- Keep ChatFrame1 (General) tidy so BountyMaster lines live cleanly in the BountyMaster tab
        if ChatFrame1 and ChatFrame1 ~= tab and ChatFrame_RemoveChannel then
            pcall(ChatFrame_RemoveChannel, ChatFrame1, chName)
        end
    end
    return tab, tabID
end

function Sync.LogToTab(msg)
    if not (BM.db and BM.db.showChannelInChat) then return end
    local tab = Sync.FindChatTab()
    if tab and tab.AddMessage then
        pcall(tab.AddMessage, tab, "|cFFD4A84B[Bounty Master]|r " .. tostring(msg), 0.94, 0.91, 0.85)
    end
end

function Sync.SyncChatVisibility()
    local chName = Sync.ChannelName()
    local tab = Sync.FindChatTab()
    if BM.db and BM.db.showChannelInChat then
        if tab then
            if ChatFrame_AddChannel then pcall(ChatFrame_AddChannel, tab, chName) end
            if tab.AddChannel then pcall(tab.AddChannel, tab, chName) end
        elseif DEFAULT_CHAT_FRAME and ChatFrame_AddChannel then
            pcall(ChatFrame_AddChannel, DEFAULT_CHAT_FRAME, chName)
        end
    else
        if tab and ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, tab, chName) end
        if DEFAULT_CHAT_FRAME and ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, DEFAULT_CHAT_FRAME, chName) end
    end
end

function Sync.JoinBountyChannel(manual)
    local chName = Sync.ChannelName()
    local tab, tabID = Sync.EnsureChatTab()
    local frameID = tabID or (DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME:GetID()) or 1

    local existingID = Sync.GetBountyChannelID()
    if existingID then
        Sync.SyncChatVisibility()
        if manual then
            BM.Print(("Connected to global channel |cFF38B27A#%s|r (/%d)."):format(chName, existingID))
        end
        BM.Fire("CHANNEL_CHANGED")
        return existingID
    end

    if JoinPermanentChannel then
        pcall(JoinPermanentChannel, chName, nil, frameID, 1)
    elseif JoinChannelByName then
        pcall(JoinChannelByName, chName, nil, frameID, 1)
    elseif JoinTemporaryChannel then
        pcall(JoinTemporaryChannel, chName, nil, frameID, 1)
    end

    C_Timer.After(1.2, function()
        local id = Sync.GetBountyChannelID()
        if id then
            Sync.EnsureChatTab()
            Sync.SyncChatVisibility()
            Sync.LogToTab(("Connected to |cFF38B27A#%s|r (/%d). Global bounty alerts will appear here."):format(chName, id))
            if manual then
                BM.Print(("Joined global channel |cFF38B27A#%s|r (/%d) — check the |cFFF2CE74%s|r tab in your chat window!"):format(chName, id, chName))
            end
        elseif manual then
            BM.Print(("Could not auto-join #%s — type |cFFF2CE74/join %s|r in chat once to connect!"):format(chName, chName))
        end
        BM.Fire("CHANNEL_CHANGED")
    end)
    return nil
end

function Sync.LeaveBountyChannel()
    local chName = Sync.ChannelName()
    if LeaveChannelByName then pcall(LeaveChannelByName, chName) end
    C_Timer.After(0.6, function() BM.Fire("CHANNEL_CHANGED") end)
end

-- Send a clean bounty announcement EXCLUSIVELY to #BountyMaster (never /1 General or /2 Trade!)
function Sync.SendToBountyChannel(text)
    if BM.demoMode then
        BM.Print("|cFF9A92A6(Demo #" .. Sync.ChannelName() .. ")|r " .. text)
        return true
    end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return false, "Chat is temporarily locked."
    end
    local now = GetTime()
    if now - lastChatPost < CHAT_GAP then
        return false, ("Wait %ds before announcing in #%s again."):format(math.ceil(CHAT_GAP - (now - lastChatPost)), Sync.ChannelName())
    end
    local chID = Sync.GetBountyChannelID()
    if not chID then
        Sync.JoinBountyChannel(false)
        return false, ("Joining #%s channel — click again in a moment to announce."):format(Sync.ChannelName())
    end
    local sendFn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not sendFn then return false, "Chat API unavailable." end
    local ok = pcall(sendFn, BM.Sanitize(text, 240), "CHANNEL", nil, chID)
    if ok then
        lastChatPost = now
        return true, "#" .. Sync.ChannelName()
    end
    return false, "Could not send to #" .. Sync.ChannelName() .. "."
end

-- ---------------------------------------------------------------------------
-- Low-level silent addon message sender
-- ---------------------------------------------------------------------------
local function SendAddon(text, dist, target)
    if BM.demoMode or type(text) ~= "string" or #text == 0 or #text > MAX_MSG then return false end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false end
    if dist ~= "PARTY" and dist ~= "RAID" and dist ~= "INSTANCE_CHAT" and dist ~= "GUILD" and dist ~= "OFFICER" and dist ~= "WHISPER" then
        return false
    end
    if dist == "WHISPER" then
        if not target or target == "" or BM.IsMe(target) then return false end
        target = BM.WhisperTarget(target)
    end
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, dist, target)
    return ok and (res == nil or res == 0 or res == true)
end

-- ---------------------------------------------------------------------------
-- Peer tracking
-- ---------------------------------------------------------------------------
local function NotePeer(name, zone, layerID, layerNum)
    if not name or BM.IsMe(name) then return end
    local plain = BM.PlainName(name)
    if not plain or plain == "" then return end
    local isNew = (peers[plain] == nil)
    local prev = peers[plain]
    local lid = tonumber(layerID) or (prev and prev.layerID) or 0
    local lnum = tonumber(layerNum) or (prev and prev.layerNum) or 0
    if lid > 0 and lnum > 0 and BM.db and BM.db.layerMap then
        BM.db.layerMap[lid] = lnum
    end
    peers[plain] = {
        t = GetTime(),
        zone = (type(zone) == "string" and zone ~= "") and zone or (prev and prev.zone) or "",
        layerID = lid,
        layerNum = lnum,
    }
    if isNew then BM.Fire("PEERS_CHANGED") end
end

function Sync.GetPeerInfo(name)
    if not name or name == "" then return nil end
    local now = GetTime()
    local target = (BM.PlainName and BM.PlainName(name) or name):lower()
    for k, p in pairs(peers) do
        if now - p.t <= 900 and tostring(k):lower() == target then
            return p
        end
    end
    return nil
end

function Sync.IsPeerOnline(name)
    return Sync.GetPeerInfo(name) ~= nil
end

function Sync.PeerCount()
    local now = GetTime()
    local n = 0
    for k, p in pairs(peers) do
        if now - p.t > PEER_TTL then
            peers[k] = nil
        else
            n = n + 1
        end
    end
    return n
end

-- Collect recently active same-faction BountyMaster peers for instant zero-/reload addon whisper relay
local function CollectActivePeerTargets(maxTargets)
    local out = {}
    local seen = {}
    local nowGt = GetTime()
    local nowEp = time()
    local myFac = (UnitFactionGroup and UnitFactionGroup("player")) or "Unknown"
    local cap = maxTargets or 18

    local function add(name)
        if #out >= cap or not name or name == "" or BM.IsMe(name) then return end
        local plain = BM.PlainName(name)
        if not plain or plain == "" then return end
        local low = plain:lower()
        if seen[low] then return end
        seen[low] = true
        out[#out + 1] = plain
    end

    -- 1) Live peers heard in this session
    for pName, info in pairs(peers) do
        if info and (nowGt - (info.t or 0)) <= PEER_TTL then
            add(pName)
        end
    end
    -- 2) Fresh global same-faction scouts from Companion R2 snapshot
    if type(BM.globalLayerScouts) == "table" then
        for _, sc in ipairs(BM.globalLayerScouts) do
            if type(sc) == "table" and sc.name and (nowEp - (tonumber(sc.updated) or 0)) <= 1800 then
                local sf = sc.faction
                if not sf or sf == "Unknown" or sf == myFac then
                    add(sc.name)
                end
            end
        end
    end
    -- 3) Same-faction players in Player Notes & recent contract posters (for friends outside party/guild!)
    if BM.db and type(BM.db.playerNotes) == "table" then
        for _, rec in pairs(BM.db.playerNotes) do
            if rec and rec.name and rec.side ~= "enemy" then
                add(rec.name)
            end
        end
    end
    if BM.db and type(BM.db.contracts) == "table" then
        for _, c in pairs(BM.db.contracts) do
            if c and c.poster and (nowEp - (tonumber(c.updated or c.created) or 0)) <= 7200 then
                local pf = c.posterFaction
                if not pf or pf == "Unknown" or pf == myFac then
                    add(c.poster)
                end
            end
        end
    end
    return out
end

local function BroadcastToKnownPeers(payload, maxTargets)
    if BM.demoMode or type(payload) ~= "string" or #payload == 0 then return end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return end
    local targets = CollectActivePeerTargets(maxTargets or 18)
    for i = 1, #targets do
        local target = targets[i]
        local delay = (i - 1) * 0.05
        local function sendOne()
            if BM.Tracker and BM.Tracker.SuppressOfflineSystemMsg then
                BM.Tracker.SuppressOfflineSystemMsg(target, 4.5)
            end
            SendAddon(payload, "WHISPER", target)
        end
        if delay <= 0 or not (C_Timer and C_Timer.After) then
            sendOne()
        else
            C_Timer.After(delay, sendOne)
        end
    end
end

local function BroadcastMesh(payload, includePeers)
    -- Note: Both "YELL" and "CHANNEL" are unsupported by C_ChatInfo.SendAddonMessage in WoW: Forever 16001
    -- (the client falls back to enum 0 = PARTY and prints "You aren't in a party." in system chat!).
    -- Global sync uses Live Sync Companion + #BountyMaster chat announcements + silent whisper peer relay,
    -- while silent addon broadcasts use strictly-guarded group/guild distributions + active peers.
    if IsInGroup and IsInGroup() then
        if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
            SendAddon(payload, "INSTANCE_CHAT")
        elseif IsInRaid and IsInRaid() then
            SendAddon(payload, "RAID")
        elseif (GetNumSubgroupMembers and GetNumSubgroupMembers() > 0) or (LE_PARTY_CATEGORY_HOME and IsInGroup(LE_PARTY_CATEGORY_HOME)) then
            SendAddon(payload, "PARTY")
        end
    end
    if IsInGuild and IsInGuild() then
        SendAddon(payload, "GUILD")
    end
    if includePeers then
        BroadcastToKnownPeers(payload)
    end
end

-- ---------------------------------------------------------------------------
-- Compact wire serialization (max 250 bytes per packet)
-- ---------------------------------------------------------------------------
local function EncodeContract(c)
    local sideCode = (c.side == "friendly") and "f" or "e"
    local parts = {
        "C", PROTO,
        tostring(c.id or 0),
        BM.Sanitize(c.poster, 24),
        BM.Sanitize(c.target, 24),
        sideCode,
        c.class or "",
        tostring(c.level or 0),
        tostring(c.reward or 0),
        tostring(c.created or 0),
        tostring(c.expires or 0),
        tostring(c.mapID or 0),
        BM.Sanitize(c.zone or "", 24),
        c.state or "o",
        BM.Sanitize(c.doneBy or "", 24),
        BM.Sanitize(c.note or "", 48),
        (type(c.guid) == "string" and #c.guid <= 28) and c.guid or "",
    }
    local out = table.concat(parts, ";")
    if #out > MAX_MSG then
        local excess = #out - MAX_MSG
        parts[16] = parts[16]:sub(1, math.max(0, #parts[16] - excess))
        out = table.concat(parts, ";")
    end
    return out
end

local function SplitFields(text)
    local out = {}
    local start = 1
    while #out < 20 do
        local i = text:find(";", start, true)
        if not i then
            out[#out + 1] = text:sub(start)
            break
        end
        out[#out + 1] = text:sub(start, i - 1)
        start = i + 1
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Outbound broadcasts (Silent mesh + dedicated #BountyMaster channel)
-- ---------------------------------------------------------------------------
function Sync.FormatChannelPost(c)
    local lvl = (c.level and c.level > 0) and ("Lvl " .. c.level .. " ") or ""
    local cls = (c.class and BM.CLASSES[c.class]) or "Player"
    local tag = (c.side == "friendly") and "MARKED (Same-Faction)" or "WANTED"
    local money = BM.MoneyPlain(BM.TotalPot(c))
    local notePart = (c.note and c.note ~= "") and (' - "' .. c.note .. '"') or ""
    return ("[BountyMaster] %s: %s (%s%s) | %s | %s%s"):format(
        tag, c.target, lvl, cls, money, c.zone or "Global", notePart
    )
end

function Sync.FormatChannelClaim(c)
    return ("[BountyMaster] CLAIMED: %s slain by %s! (%s)"):format(
        c.target, c.doneBy or BM.Me() or "Bounty Hunter", BM.MoneyPlain(BM.TotalPot(c))
    )
end

function Sync.FormatChannelPot(c, addedCopper)
    return ("[BountyMaster] +%s added to bounty on %s (Total: %s)"):format(
        BM.MoneyPlain(addedCopper), c.target, BM.MoneyPlain(BM.TotalPot(c))
    )
end

function Sync.FormatChannelWithdraw(c)
    return ("[BountyMaster] WITHDRAWN: Bounty on %s cancelled."):format(c.target)
end

function Sync.BroadcastContract(c, channelAnnounce)
    BroadcastMesh(EncodeContract(c), true)
    if channelAnnounce then
        local ok, info = Sync.SendToBountyChannel(Sync.FormatChannelPost(c))
        if not ok and info then BM.Print(info) end
    end
end

function Sync.BroadcastPot(c, backer, copper, channelAnnounce)
    local msg = table.concat({ "T", PROTO, BM.Sanitize(c.poster, 26), tostring(c.id), tostring(copper) }, ";")
    BroadcastMesh(msg, true)
    if channelAnnounce and copper > 0 then
        Sync.SendToBountyChannel(Sync.FormatChannelPot(c, copper))
    end
end

function Sync.BroadcastWithdraw(c)
    local msg = table.concat({ "W", PROTO, BM.Sanitize(c.poster, 26), tostring(c.id) }, ";")
    BroadcastMesh(msg, true)
    if BM.db and BM.db.channelAnnounce then
        Sync.SendToBountyChannel(Sync.FormatChannelWithdraw(c))
    end
end

function Sync.BroadcastFulfil(c, victimGUID)
    local myLvl = UnitLevel and UnitLevel("player") or 0
    local g = (type(victimGUID) == "string" and #victimGUID <= 28) and victimGUID or ""
    local msg = table.concat({
        "F", PROTO, BM.Sanitize(c.poster, 24), tostring(c.id),
        BM.Sanitize(c.doneZone or c.zone or "", 24), g, tostring(myLvl),
    }, ";")
    BroadcastMesh(msg, true)
end

function Sync.BroadcastPaid(c)
    local msg = table.concat({ "D", PROTO, BM.Sanitize(c.poster, 26), tostring(c.id) }, ";")
    BroadcastMesh(msg, true)
end

-- Hunter broadcasts verified receipt ("r") or missing payment dispute ("n")
function Sync.BroadcastReceipt(c, status)
    local msg = table.concat({ "V", PROTO, BM.Sanitize(c.poster, 26), tostring(c.id), status }, ";")
    BroadcastMesh(msg)
end

-- Broadcast own Reputation & Reliability row across the network
function Sync.BroadcastReputation()
    if BM.demoMode or not BM.char then return end
    BM.UpdateMyLeaderboardRow()
    local me = BM.Me()
    local row = me and BM.db and BM.db.leaderboard and BM.db.leaderboard[me]
    if not row then return end
    local msg = table.concat({
        "R", PROTO,
        tostring(row.rep or 0),
        tostring(row.kills or 0),
        tostring(row.doubleKills or 0),
        tostring(row.paid or 0),
        tostring(row.strikes or 0),
        row.class or "",
        tostring(row.level or 0),
    }, ";")
    BroadcastMesh(msg)
end

function Sync.BroadcastSighting(c, mapID, x, y, subzone, zoneName, layerID, layerNum)
    local myLid, myLnum = BM.GetMyLayer()
    local lid = tonumber(layerID) or myLid or 0
    local lnum = tonumber(layerNum) or myLnum or 0
    local msg = table.concat({
        "S", PROTO, BM.Sanitize(c.poster, 26), tostring(c.id),
        tostring(mapID or 0), tostring(x or 0), tostring(y or 0),
        BM.Sanitize(subzone or "", 24), BM.Sanitize(zoneName or "", 26),
        tostring(lid), tostring(lnum),
    }, ";")
    BroadcastMesh(msg)
end

local lastLayerHopReq = 0

-- Find reachable same-faction hosts standing on the target's exact layer:
--   1) Latest same-faction Spotter (contract.seen.by, seen within 20m)
--   2) The Poster (for enemy bounties, Poster is same-faction as the hunter & literally got ganked on that layer!)
--   3) Any other BountyMaster volunteer scout matching layerID/layerNum
function Sync.FindScoutsForContract(contract)
    local matches = {}
    local seenNames = {}
    if type(contract) ~= "table" then return matches end
    local nowGt = GetTime()
    local nowEp = time()
    local myFac = (UnitFactionGroup and UnitFactionGroup("player")) or "Unknown"

    local function addHost(name, role)
        if not name or name == "" or BM.IsMe(name) then return end
        local plain = BM.PlainName(name)
        if not plain or seenNames[plain:lower()] then return end
        seenNames[plain:lower()] = true
        matches[#matches + 1] = { name = plain, role = role or "scout" }
    end

    -- 1) Latest Spotter (fresh within 25 min; same-faction on enemy bounties)
    if contract.seen and contract.seen.by and (nowEp - (tonumber(contract.seen.t) or 0)) <= 1500 then
        if contract.side ~= "friendly" then
            addHost(contract.seen.by, "spotter")
        end
    end

    -- 2) The Poster (enemy bounties: Poster is ALWAYS same faction as hunters and posted from the target's exact layer!)
    if contract.side ~= "friendly" and contract.poster then
        local pf = contract.posterFaction
        if not pf or pf == "Unknown" or pf == myFac then
            addHost(contract.poster, "poster")
        end
    end

    -- 3) Other known same-faction BountyMaster scouts on matching layerID/layerNum (if available)
    local tLid, tLnum = 0, 0
    if BM.ContractLayer then tLid, tLnum = BM.ContractLayer(contract) end
    if tLid > 0 or tLnum > 0 then
        for pName, info in pairs(peers) do
            if info and (nowGt - (info.t or 0)) <= PEER_TTL then
                local hit = (tLid > 0 and info.layerID == tLid) or (tLnum > 0 and info.layerNum == tLnum)
                if hit then addHost(pName, "scout") end
            end
        end
        if type(BM.globalLayerScouts) == "table" then
            for _, sc in ipairs(BM.globalLayerScouts) do
                if type(sc) == "table" and (nowEp - (tonumber(sc.updated) or 0)) <= 1800 then
                    local sf = sc.faction
                    if not sf or sf == "Unknown" or sf == myFac then
                        local hit = (tLid > 0 and (tonumber(sc.layerId or sc.layerID) or 0) == tLid)
                            or (tLnum > 0 and (tonumber(sc.layerNum) or 0) == tLnum)
                        if hit then addHost(sc.name, "scout") end
                    end
                end
            end
        end
    end
    return matches
end

-- 1-Click Layer Hop (Live WoW: Forever verified):
-- Sends a hidden addon whisper directly to the Poster / Spotter / Scouts on that layer.
-- They receive a 1-click [+2 Rep Invite] popup; joining their party in the SAME ZONE triggers Blizzard's SHARD_TRANSFER!
function Sync.RequestLayerHop(contract)
    if not contract then return false end
    if BM.demoMode then
        local targetZone = (contract.seen and contract.seen.zone and contract.seen.zone ~= "") and contract.seen.zone or (contract.zone or "")
        local curZone, curMap = BM.CurrentZone()
        local inTargetZone = BM.IsSameZone and BM.IsSameZone(contract, curZone, curMap)
        if not inTargetZone and targetZone ~= "" then
            BM.Fire("LAYER_HOP_WRONG_ZONE", targetZone, contract)
            return false
        end
        BM.Fire("LAYER_HOP_SENT", BM.ShortDisplay(contract.poster or "Kaelen Voss"), targetZone ~= "" and targetZone or curZone, contract)
        BM.Print("|cFF38B27A(Demo)|r Showing Hunter's 'Waiting for Invite' toast — followed by what the Poster sees on their screen!")
        C_Timer.After(2.0, function()
            BM.Fire("LAYER_HOP_REQUEST", nil, "Lyra Dawn", 0, 0, contract.target or "Vexblade", targetZone ~= "" and targetZone or curZone, "ROGUE", 60, true)
        end)
        return true
    end
    local now = GetTime()
    if now - lastLayerHopReq < 8 then
        BM.Print(("Wait %ds before sending another Layer Hop request."):format(math.ceil(8 - (now - lastLayerHopReq))))
        return false
    end
    lastLayerHopReq = now

    local hosts = Sync.FindScoutsForContract(contract)
    if #hosts == 0 then
        BM.Print("No same-faction Poster or Spotter is available on that layer yet. Use LayerSwap in " .. tostring(contract.zone or "the target's zone") .. " — if you spot them, the alert lets you Take Job in 1 click!")
        return false
    end

    local targetZone = (contract.seen and contract.seen.zone and contract.seen.zone ~= "") and contract.seen.zone or (contract.zone or "")
    local curZone, curMap = BM.CurrentZone()
    local inTargetZone = BM.IsSameZone and BM.IsSameZone(contract, curZone, curMap)
    if not inTargetZone and targetZone ~= "" then
        -- Do NOT spam the host with a cross-zone invite (WoW Forever only transfers layers in the same zone!)
        lastLayerHopReq = 0
        BM.Fire("LAYER_HOP_WRONG_ZONE", targetZone, contract)
        return false
    end

    local tLid, tLnum = 0, 0
    if BM.ContractLayer then tLid, tLnum = BM.ContractLayer(contract) end

    local _, myCls = UnitClass and UnitClass("player")
    local myLvl = (UnitLevel and UnitLevel("player")) or 0
    local pingedNames = {}
    for i = 1, math.min(3, #hosts) do
        local h = hosts[i]
        local isDirect = (h.role == "poster" or h.role == "spotter") and "1" or "0"
        local payload = table.concat({
            "LH", PROTO, tostring(tLid), tostring(tLnum),
            BM.Sanitize(contract.target or "Target", 26),
            BM.Sanitize(targetZone, 26),
            isDirect,
            tostring(myCls or ""),
            tostring(myLvl or 0),
        }, ";")
        if SendAddon(payload, "WHISPER", h.name) then
            pingedNames[#pingedNames + 1] = BM.ShortDisplay(h.name)
        end
    end

    if #pingedNames > 0 then
        Sync._pendingHopAt = GetTime()
        Sync._pendingHopTarget = contract.target or "Target"
        BM.Fire("LAYER_HOP_SENT", table.concat(pingedNames, ", "), targetZone ~= "" and targetZone or curZone, contract)
        BM.Print(("|cFF38B27ALayer Hop request sent to %s!|r Accept their party invite in %s to hop straight to the target's layer (then leave party after ~4s)."):format(
            table.concat(pingedNames, ", "), targetZone ~= "" and targetZone or "the target's zone"
        ))
        return true
    end
    BM.Print("Could not send Layer Hop whisper right now — try again in a moment.")
    return false
end

function Sync.RequestGlobalSync(manual)
    local now = GetTime()
    if not manual and now - lastGlobalSync < 15 then return false end
    lastGlobalSync = now
    local zone = BM.CurrentZone()
    local lid, lnum = BM.GetMyLayer()
    local msg = table.concat({ "Q", PROTO, BM.Sanitize(zone, 30), tostring(lid), tostring(lnum) }, ";")
    BroadcastMesh(msg, true)
    BM.Fire("SYNC_PULSE")
    return true
end

-- Silent parallel presence probe for same-faction Player Notes:
--   - Offline target -> WoW server emits ERR_CHAT_PLAYER_NOT_FOUND_S (silently filtered -> instant OFFLINE!)
--   - Online BountyMaster peer -> replies "A;<zone>;<lid>;<lnum>;<lvl>" (instant ONLINE + live zone & level!)
--   - Online non-addon player -> no error within 1.6s (instant ONLINE!)
function Sync.SendPresenceProbe(targetName)
    if BM.demoMode or not targetName or targetName == "" then return false end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return false
    end
    local zone = BM.CurrentZone()
    local lid, lnum = BM.GetMyLayer()
    local payload = table.concat({ "P", PROTO, BM.Sanitize(zone, 30), tostring(lid), tostring(lnum) }, ";")
    return SendAddon(payload, "WHISPER", targetName)
end

-- No-op kept for compatibility: we no longer whisper random passersby to guarantee zero "No player named..." chat spam
function Sync.PingFriendlyUnit()
end

function Sync.BroadcastTakeJob(c, entry)
    if BM.demoMode or not (c and entry) then return end
    local msg = table.concat({
        "J", PROTO,
        BM.Sanitize(c.poster, 26),
        tostring(c.id),
        BM.Sanitize(entry.name, 26),
        entry.class or "",
        tostring(entry.level or 0),
        tostring(entry.takenAt or time()),
    }, ";")
    BroadcastMesh(msg, true)
    -- Also whisper the poster directly so they ALWAYS get an instant acceptance notification even outside party/guild!
    if c.poster and c.poster ~= "" and not BM.IsMe(c.poster) then
        if BM.Tracker and BM.Tracker.SuppressOfflineSystemMsg then
            BM.Tracker.SuppressOfflineSystemMsg(c.poster, 4.5)
        end
        SendAddon(msg, "WHISPER", c.poster)
    end
end

-- ---------------------------------------------------------------------------
-- Reply to global sync requests
-- ---------------------------------------------------------------------------
local function SendGlobalBundleTo(requester)
    local now = GetTime()
    if lastPeerReply[requester] and now - lastPeerReply[requester] < 20 then return end
    lastPeerReply[requester] = now

    local zone = BM.CurrentZone()
    local lid, lnum = BM.GetMyLayer()
    local myLvl = (UnitLevel and UnitLevel("player")) or 0
    SendAddon(table.concat({ "A", PROTO, BM.Sanitize(zone, 30), tostring(lid), tostring(lnum), tostring(myLvl) }, ";"), "WHISPER", requester)

    local list = {}
    local tsNow = time()
    for _, c in pairs(BM.db.contracts) do
        if c.state == "o" and (not c.expires or c.expires == 0 or c.expires > tsNow) then
            list[#list + 1] = c
        end
    end
    table.sort(list, function(a, b)
        local pa, pb = BM.TotalPot(a), BM.TotalPot(b)
        if pa ~= pb then return pa > pb end
        return (a.created or 0) > (b.created or 0)
    end)

    local maxSend = math.min(#list, MAX_BUNDLE_SEND)
    for i = 1, maxSend do
        local c = list[i]
        C_Timer.After(i * 0.16, function()
            SendAddon(EncodeContract(c), "WHISPER", requester)
            if c.pot then
                for backer, amt in pairs(c.pot) do
                    if amt > 0 and BM.IsMe(backer) then
                        local tmsg = table.concat({ "T", PROTO, BM.Sanitize(c.poster, 26), tostring(c.id), tostring(amt) }, ";")
                        SendAddon(tmsg, "WHISPER", requester)
                    end
                end
            end
            if c.seen and c.seen.m and c.seen.x and c.seen.y and (time() - (c.seen.t or 0)) <= 1200 then
                local smsg = table.concat({
                    "S", PROTO, BM.Sanitize(c.poster, 26), tostring(c.id),
                    tostring(c.seen.m), tostring(c.seen.x), tostring(c.seen.y),
                    BM.Sanitize(c.seen.sub or "", 24), BM.Sanitize(c.seen.zone or c.zone or "", 26),
                }, ";")
                SendAddon(smsg, "WHISPER", requester)
            end
        end)
    end

    -- Also relay top 12 global reputation leaderboard rows so everyone's leaderboard stays synced!
    local topRep = BM.GetLeaderboard()
    local maxRep = math.min(#topRep, 12)
    for j = 1, maxRep do
        local row = topRep[j]
        C_Timer.After((maxSend + j) * 0.14, function()
            local lmsg = table.concat({
                "L", PROTO,
                BM.Sanitize(row.name, 26),
                tostring(row.rep or 0),
                tostring(row.kills or 0),
                tostring(row.doubleKills or 0),
                tostring(row.paid or 0),
                tostring(row.strikes or 0),
                row.class or "",
                tostring(row.level or 0),
                tostring(row.updated or time()),
            }, ";")
            SendAddon(lmsg, "WHISPER", requester)
        end)
    end
end

-- ---------------------------------------------------------------------------
-- Inbound silent addon message handler
-- ---------------------------------------------------------------------------
local function WithinBudget(sender)
    local now = GetTime()
    local b = senderBudget[sender]
    if not b or now - b.since > BUDGET_WIN then
        senderBudget[sender] = { n = 1, since = now }
        return true
    end
    b.n = b.n + 1
    return b.n <= BUDGET_MAX
end

local function OnAddonMessage(prefix, text, dist, rawSender)
    if prefix ~= PREFIX or not BM.db then return end
    if BM.IsSecret(text) or BM.IsSecret(rawSender) or type(text) ~= "string" or #text > 300 then return end
    local sender = BM.PlainName(rawSender)
    if not sender or BM.IsMe(sender) then return end
    if not WithinBudget(sender) then return end

    local f = SplitFields(text)
    local kind = f[1]
    if tonumber(f[2]) ~= PROTO then return end

    if kind == "C" then
        local id = tonumber(f[3])
        local poster = BM.PlainName(f[4])
        local target = BM.PlainName(f[5])
        if not (id and poster and target and poster ~= "" and target ~= "") then return end
        local side = (f[6] == "f") and "friendly" or "enemy"
        local mapID = tonumber(f[12]) or 0
        local zone = BM.Sanitize(f[13] or "", 48)
        NotePeer(sender, zone)

        local isOwn = BM.SamePlayer(sender, poster)
        -- Network enforcement: permanently drop all new bounties from banned or overdue non-payers
        local incomingState = (f[14] == "o" or f[14] == "d" or f[14] == "p" or f[14] == "x" or f[14] == "e") and f[14] or "o"
        if incomingState == "o" and not BM.db.contracts[poster .. "#" .. id] then
            if BM.IsBanned(poster) or BM.IsBanned(sender) or #BM.OverdueDebts(poster) > 0 then return end
        end
        local c, isNew = BM.UpsertRemote({
            id = id,
            poster = poster,
            target = target,
            side = side,
            class = BM.ValidClass(f[7]),
            level = tonumber(f[8]),
            reward = tonumber(f[9]) or 0,
            created = tonumber(f[10]) or time(),
            expires = tonumber(f[11]),
            mapID = mapID,
            zone = zone,
            state = incomingState,
            doneBy = (f[15] and f[15] ~= "") and f[15] or nil,
            note = f[16] or "",
            guid = (f[17] and f[17] ~= "") and f[17] or nil,
            byPoster = isOwn,
        }, true)
        if isNew and c and c.state == "o" and (time() - (c.created or 0)) <= 300 then
            Sync.LogToTab(("New %s bounty: %s (%s) in %s — by %s"):format(
                c.side == "friendly" and "|cFFD088FFSame-Faction|r" or "|cFFE5484DEnemy|r",
                BM.ColorName(c.target, c.class), BM.MoneyText(BM.TotalPot(c), true),
                c.zone or "World", BM.ShortDisplay(c.poster)
            ))
            BM.Fire("NEW_BOUNTY", c)
        end

    elseif kind == "T" then
        if BM.IsBanned(sender) then return end
        local poster, id, copper = BM.PlainName(f[3]), tonumber(f[4]), tonumber(f[5])
        if poster and id and copper then
            NotePeer(sender)
            BM.ApplyRemotePot(poster .. "#" .. id, sender, copper)
        end

    elseif kind == "W" then
        local poster, id = BM.PlainName(f[3]), tonumber(f[4])
        if poster and id and BM.SamePlayer(sender, poster) then
            NotePeer(sender)
            local c = BM.db.contracts[poster .. "#" .. id]
            if c and c.state == "o" then
                c.state = "x"
                c.closedAt = time()
                BM.Fire("CONTRACTS_CHANGED")
            end
        end

    elseif kind == "F" then
        if BM.IsBanned(sender) or BM.IsFlaggedSpoofer(sender) then return end
        local poster, id, zone = BM.PlainName(f[3]), tonumber(f[4]), BM.Sanitize(f[5] or "", 48)
        local vGuid = (type(f[6]) == "string" and f[6] ~= "") and f[6] or nil
        local kLvl = tonumber(f[7]) or 0
        if poster and id then
            NotePeer(sender, zone)
            local c = BM.db.contracts[poster .. "#" .. id]
            if c and c.state == "o" then
                local ok, rejectReason = BM.FulfilContract(c, sender, zone, false, { victimGUID = vGuid, killerLevel = kLvl })
                if not ok and rejectReason then
                    BM.FlagSpoofer(sender, rejectReason)
                end
            end
        end

    elseif kind == "D" then
        local poster, id = BM.PlainName(f[3]), tonumber(f[4])
        if poster and id and BM.SamePlayer(sender, poster) then
            NotePeer(sender)
            local c = BM.db.contracts[poster .. "#" .. id]
            if c and (c.state == "d" or c.state == "o") then
                local wasWaiting = (c.state == "d")
                c.state = "p"
                c.paidAt = time()
                c.closedAt = c.closedAt or c.paidAt
                BM.Fire("CONTRACTS_CHANGED")
                if wasWaiting and c.doneBy and BM.IsMe(c.doneBy) and (c.reward or 0) > 0 then
                    BM.Fire("PAYOUT_SENT", c)
                end
            end
        end

    elseif kind == "V" then
        -- Hunter receipt confirmation ("r") or dispute ("n"): only accepted from the hunter who fulfilled it
        local poster, id, status = BM.PlainName(f[3]), tonumber(f[4]), f[5]
        if poster and id and (status == "r" or status == "n") then
            NotePeer(sender)
            local c = BM.db.contracts[poster .. "#" .. id]
            if c and c.doneBy and BM.SamePlayer(sender, c.doneBy) then
                BM.SetReceipt(c, status, true)
            end
        end

    elseif kind == "R" then
        -- Sender's own reputation & trust row (strict anti-cheat + spoofer flagging!)
        NotePeer(sender)
        BM.UpsertLeaderboardRow({
            name = sender,
            rep = tonumber(f[3]),
            kills = tonumber(f[4]),
            doubleKills = tonumber(f[5]),
            paid = tonumber(f[6]),
            strikes = tonumber(f[7]),
            class = f[8],
            level = tonumber(f[9]),
            updated = time(),
        }, true)

    elseif kind == "L" then
        -- Relayed leaderboard row
        NotePeer(sender)
        local pName = BM.PlainName(f[3])
        if pName then
            BM.UpsertLeaderboardRow({
                name = pName,
                rep = tonumber(f[4]),
                kills = tonumber(f[5]),
                doubleKills = tonumber(f[6]),
                paid = tonumber(f[7]),
                strikes = tonumber(f[8]),
                class = f[9],
                level = tonumber(f[10]),
                updated = tonumber(f[11]) or time(),
            }, false)
        end

    elseif kind == "J" then
        -- Hunter accepted a bounty job (Take Job — max 10 active hunters, 1h timer)
        local poster, id = BM.PlainName(f[3]), tonumber(f[4])
        local hunter = BM.PlainName(f[5]) or sender
        local hCls = f[6]
        local hLvl = tonumber(f[7]) or 0
        local takenAt = tonumber(f[8]) or time()
        if poster and id and hunter then
            NotePeer(sender)
            BM.ApplyRemoteTakeJob(poster .. "#" .. id, hunter, hCls, hLvl, takenAt)
        end

    elseif kind == "S" then
        local poster, id = BM.PlainName(f[3]), tonumber(f[4])
        local mapID, x, y = tonumber(f[5]), tonumber(f[6]), tonumber(f[7])
        local sub = BM.Sanitize(f[8] or "", 32)
        local z = BM.Sanitize(f[9] or "", 48)
        local lid = tonumber(f[10]) or 0
        local lnum = tonumber(f[11]) or 0
        if poster and id and mapID and x and y then
            NotePeer(sender, z, lid, lnum)
            local c = BM.db.contracts[poster .. "#" .. id]
            if c and c.state == "o" then
                BM.ApplySighting(c, sender, (z ~= "" and z) or c.zone, sub, mapID, x, y, time(), lid, lnum)
            end
        end

    elseif kind == "LH" then
        -- 1-Click Layer Hop Request from a same-faction bounty hunter!
        if BM.db and BM.db.allowLayerHop ~= false then
            local reqLid = tonumber(f[3]) or 0
            local reqLnum = tonumber(f[4]) or 0
            local reqTarget = BM.Sanitize(f[5] or "Target", 32)
            local reqZone = BM.Sanitize(f[6] or "", 32)
            local isDirect = (f[7] == "1")
            local reqCls = BM.ValidClass and BM.ValidClass(f[8]) or nil
            local reqLvl = tonumber(f[9]) or 0
            local myLid, myLnum = BM.GetMyLayer()
            local onReqLayer = (reqLid > 0 and myLid == reqLid) or (reqLnum > 0 and myLnum == reqLnum)
            -- Accept direct Poster/Spotter requests unconditionally (WoW Forever build 71037+ randomizes creature GUIDs!)
            if (isDirect or onReqLayer) and not BM.IsMe(sender) then
                NotePeer(sender)
                BM.Fire("LAYER_HOP_REQUEST", rawSender, sender, reqLid, reqLnum, reqTarget, reqZone, reqCls, reqLvl, false)
            end
        end

    elseif kind == "Q" or kind == "P" then
        local pZone = BM.Sanitize(f[3] or "", 48)
        local pLid = tonumber(f[4]) or 0
        local pLnum = tonumber(f[5]) or 0
        NotePeer(sender, pZone, pLid, pLnum)
        SendGlobalBundleTo(rawSender)

    elseif kind == "A" then
        local pZone = BM.Sanitize(f[3] or "", 48)
        local pLid = tonumber(f[4]) or 0
        local pLnum = tonumber(f[5]) or 0
        local pLvl = tonumber(f[6]) or 0
        NotePeer(sender, pZone, pLid, pLnum)
        BM.Fire("PEER_PRESENCE_REPLY", sender, pZone, pLvl)
    end
end

-- ---------------------------------------------------------------------------
-- Live parser for #BountyMaster global channel announcements
-- ---------------------------------------------------------------------------
local function OnChannelChat(msg, sender, _, _, _, _, _, _, chName)
    if BM.demoMode or not BM.db then return end
    if BM.IsSecret(msg) or BM.IsSecret(sender) or type(msg) ~= "string" then return end
    if not msg:find("[BountyMaster]", 1, true) then return end
    sender = BM.PlainName(sender)
    if not sender or BM.IsMe(sender) then return end

    NotePeer(sender)

    -- 1. WANTED / MARKED announcement
    local tag, target, details, moneyPart, rest = msg:match("^%[BountyMaster%] ([^:]+): ([^%(]+) %(([^%)]+)%) %| ([^%|]+) %| (.+)$")
    if tag and target and moneyPart and rest then
        target = strtrim(target)
        local side = tag:lower():find("same", 1, true) and "friendly" or "enemy"
        local lvl = tonumber(details:match("Lvl (%d+)"))
        local clsWord = strtrim(details:gsub("Lvl %d+", ""))
        local cls = BM.ValidClass(clsWord)
        local zonePart, note = rest:match('^(.-)%s*%-%s*"(.-)"$')
        if not zonePart then zonePart, note = rest, "" end
        zonePart = strtrim(zonePart)
        local copper = BM.ParseMoney(moneyPart)
        local curZone, curMap = BM.CurrentZone()
        local mapID = (zonePart:lower() == curZone:lower()) and curMap or 0

        -- Enforce permanent ban & 3-day unpaid lockout on channel announcements too
        if BM.IsBanned(sender) or #BM.OverdueDebts(sender) > 0 then return end

        local now = time()
        for _, existing in pairs(BM.db.contracts) do
            if existing.state == "o" and BM.SamePlayer(existing.poster, sender)
                and BM.SamePlayer(existing.target, target) and math.abs(now - (existing.created or 0)) < 30 then
                return
            end
        end

        local c, isNew = BM.UpsertRemote({
            id = now,
            poster = sender,
            target = target,
            side = side,
            class = cls,
            level = lvl,
            reward = copper,
            created = now,
            expires = now + 5 * BM.DAY,
            mapID = mapID,
            zone = zonePart,
            state = "o",
            note = note or "",
            byPoster = true,
        }, false)
        if isNew and c then BM.Fire("NEW_BOUNTY", c) end
        return
    end

    -- 2. CLAIMED channel lines are DISPLAY-ONLY (anti-spoofing: plain chat text can NEVER auto-claim gold!)
    if msg:find("^%[BountyMaster%] CLAIMED:") then
        return
    end

    -- 3. POT BOOST announcement
    local addedStr, pTarget = msg:match("^%[BountyMaster%] %+(.-) added to bounty on ([^%(]+)")
    if addedStr and pTarget then
        if BM.IsBanned(sender) then return end
        local copper = BM.ParseMoney(addedStr)
        if copper > 0 then
            for _, c in ipairs(BM.ContractsOn(strtrim(pTarget))) do
                if c.state == "o" then
                    BM.ApplyRemotePot(c.key, sender, copper)
                    break
                end
            end
        end
        return
    end

    -- 4. WITHDRAWN announcement (only poster can withdraw their own)
    local wTarget = msg:match("^%[BountyMaster%] WITHDRAWN: Bounty on (.-) cancelled%.$")
    if wTarget then
        wTarget = strtrim(wTarget)
        for _, c in pairs(BM.db.contracts) do
            if c.state == "o" and BM.SamePlayer(c.poster, sender) and BM.SamePlayer(c.target, wTarget) then
                c.state = "x"
                c.closedAt = time()
                BM.Fire("CONTRACTS_CHANGED")
                break
            end
        end
    end
end

-- Hide #BountyMaster messages from chat window if user prefers silent chat while still receiving all bounties
local function ChatFilter(_, _, msg, _, _, _, _, _, _, _, chName)
    if BM.db and BM.db.showChannelInChat == false then
        if type(chName) == "string" and chName:lower() == Sync.ChannelName():lower() then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Startup
-- ---------------------------------------------------------------------------
function Sync.Start()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    if ChatFrame_AddMessageEventFilter then
        pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_CHANNEL", ChatFilter)
    end
    BM.On("CHAT_MSG_ADDON", OnAddonMessage)
    BM.On("CHAT_MSG_CHANNEL", OnChannelChat)
    BM.On("CHANNEL_UI_UPDATE", function() BM.Fire("CHANNEL_CHANGED") end)
    -- Confirm layer transfer on WoW: Forever when joining a Layer Hop host's party!
    pcall(BM.On, "SHARD_TRANSFER", function()
        if Sync._pendingHopAt and (GetTime() - Sync._pendingHopAt) <= 90 then
            local tgt = Sync._pendingHopTarget or "your target"
            Sync._pendingHopAt = nil
            BM.Print(("|cFF38B27ALayer transfer complete!|r You are now on the host's layer — wait ~4s, leave party, and hunt |cFFF2CE74%s|r!"):format(tgt))
        end
    end)

    local function TriggerAutoSync()
        BM.Fire("ZONE_CHANGED")
        if BM.db and BM.db.autoSync then
            BM.Debounce("global_sync", 2.0, function()
                Sync.RequestGlobalSync(false)
                Sync.BroadcastReputation()
            end)
        end
    end

    BM.On("ZONE_CHANGED_NEW_AREA", TriggerAutoSync)
    BM.On("GROUP_ROSTER_UPDATE", function()
        if BM.db and BM.db.autoSync and IsInGroup and IsInGroup() then
            BM.Debounce("group_sync", 3.0, function()
                Sync.RequestGlobalSync(false)
            end)
        end
    end)
    local bootRan = false
    local function RunChannelBoot()
        if bootRan then return end
        bootRan = true
        if BM.db and BM.db.createChatTab then
            Sync.EnsureChatTab()
        end
        if BM.db and BM.db.autoJoinChannel then
            Sync.JoinBountyChannel(false)
        end
        TriggerAutoSync()
    end

    BM.On("PLAYER_ENTERING_WORLD", function()
        C_Timer.After(4, RunChannelBoot)
    end)
    -- Safety fallback in case PLAYER_ENTERING_WORLD already fired before PLAYER_LOGIN on /reload
    C_Timer.After(4.5, RunChannelBoot)

    C_Timer.NewTicker(300, function()
        BM.ExpireContracts()
        BM.AuditStrikes()
        BM.Fire("PEERS_CHANGED")
    end)
end
