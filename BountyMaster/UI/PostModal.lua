-- Bounty Master - Sleek Verified-Target "Issue Bounty Contract" Modal
-- Zero manual typing: targets are ALWAYS auto-filled with verified GUID, Class, Level & Faction from:
--   1. Clicking ANY player in-game (enemy or same-faction, live via PLAYER_TARGET_CHANGED)
--   2. Automatically captured Last Killer when an enemy player kills you
--   3. Recent verified players spotted nearby
local ADDON, BM = ...
local T = BM.Theme

local modal
local potModal
local slotCapModal
local selectedTarget = nil -- { name, guid, side, class, race, level }
local selectedDays = 5

local function IsTargetAlreadyMyOpenBounty(targetInfo)
    if not (targetInfo and (targetInfo.name or targetInfo.guid)) then return false end
    local myList = BM.GetMyOpenBounties and BM.GetMyOpenBounties() or {}
    for _, c in ipairs(myList) do
        if (targetInfo.name and BM.SamePlayer(c.target, targetInfo.name))
            or (targetInfo.guid and c.guid and c.guid == targetInfo.guid)
        then
            return true
        end
    end
    return false
end

local function IsPostCapReached(targetInfo)
    local maxCap = BM.MAX_OPEN_PER_POSTER or 2
    local myOpen = BM.CountMyOpenBounties and BM.CountMyOpenBounties() or 0
    if myOpen < maxCap then return false end
    if IsTargetAlreadyMyOpenBounty(targetInfo) then return false end
    return true
end

local function BuildPostModal()
    if modal then return modal end
    local MW, MH = 564, 624
    local pad = 18
    local innerW = MW - pad * 2 -- 528

    local f = CreateFrame("Frame", "BountyMasterPostModal", UIParent)
    f:SetSize(MW, MH)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 15)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BountyMasterPostModal")

    T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 16, T.C.goldBright)

    -- Header bar
    f.head = CreateFrame("Frame", nil, f)
    f.head:SetHeight(54)
    f.head:SetPoint("TOPLEFT", 1, -1)
    f.head:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(f.head, "header_plate", T.C.goldDim, T.C.goldBright)

    f.logo = f.head:CreateTexture(nil, "ARTWORK")
    f.logo:SetSize(28, 28)
    f.logo:SetPoint("LEFT", 14, 0)
    f.logo:SetTexture(BM.MEDIA .. "emblem")

    f.title = f.head:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 14, T.C.goldBright)
    f.title:SetPoint("LEFT", f.logo, "RIGHT", 10, 8)
    f.title:SetWidth(452)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
    f.title:SetText(BM.L("POST_TITLE"))

    f.zoneSub = f.head:CreateFontString(nil, "OVERLAY")
    T.Font(f.zoneSub, 10, T.C.muted)
    f.zoneSub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.zoneSub:SetWidth(452)
    f.zoneSub:SetJustifyH("LEFT")
    f.zoneSub:SetWordWrap(false)

    f.close = T.Button(f.head, "×", 28, 28, "ghost", function() f:Hide() end)
    f.close:SetPoint("RIGHT", -10, 0)

    local y = -66

    -- ==================== LARGE ORNATE VERIFIED TARGET CARD ====================
    f.preview = CreateFrame("Frame", nil, f)
    f.preview:SetSize(innerW, 88)
    f.preview:SetPoint("TOPLEFT", pad, y)
    T.SkinTexture(f.preview, "card_parchment", T.C.gold, T.C.goldBright)

    f.prevAvatar = T.ClassAvatar(f.preview, 62)
    f.prevAvatar:SetPoint("LEFT", 12, 0)

    f.prevName = f.preview:CreateFontString(nil, "OVERLAY")
    T.Font(f.prevName, 16, T.C.ivory, "OUTLINE")
    f.prevName:SetPoint("TOPLEFT", f.prevAvatar, "TOPRIGHT", 12, -2)
    f.prevName:SetWidth(298)
    f.prevName:SetJustifyH("LEFT")
    f.prevName:SetWordWrap(false)

    f.prevInfo = f.preview:CreateFontString(nil, "OVERLAY")
    T.Font(f.prevInfo, 11, T.C.muted)
    f.prevInfo:SetPoint("TOPLEFT", f.prevName, "BOTTOMLEFT", 0, -4)
    f.prevInfo:SetWidth(298)
    f.prevInfo:SetJustifyH("LEFT")
    f.prevInfo:SetWordWrap(false)

    f.prevGuid = f.preview:CreateFontString(nil, "OVERLAY")
    T.Font(f.prevGuid, 9, T.C.emerald)
    f.prevGuid:SetPoint("TOPLEFT", f.prevInfo, "BOTTOMLEFT", 0, -4)
    f.prevGuid:SetWidth(316)
    f.prevGuid:SetJustifyH("LEFT")
    f.prevGuid:SetWordWrap(false)

    f.prevPill = T.Pill(f.preview, "NO TARGET", T.C.inset, T.C.muted, T.C.border)
    f.prevPill:SetPoint("TOPRIGHT", -12, -12)

    f.useTargetBtn = T.Button(f.preview, "Read Target", 108, 26, "dark", function()
        local info = BM.Tracker and BM.Tracker.ReadPlayerUnit("target")
        if info and info.guid and (BM.ALLOW_SAME_FACTION or info.side ~= "friendly") then
            BM.FillPostTarget(info)
        else
            f.status:SetText("|cFFE5484DTarget an enemy faction player in-game to lock target!|r")
        end
    end)
    f.useTargetBtn:SetPoint("BOTTOMRIGHT", -12, 10)

    function f:RefreshPreview()
        local t = selectedTarget
        self.title:SetText(BM.L("POST_TITLE"))
        if self.useTargetBtn then self.useTargetBtn:SetLabel(BM.L("POST_BTN_READ")) end
        if self.recLbl then self.recLbl:SetText(BM.L("POST_RECENT_HDR")) end
        if self.bLbl then self.bLbl:SetText(BM.L("POST_REWARD_HDR")) end
        if self.nLbl then self.nLbl:SetText(BM.L("POST_NOTE_HDR")) end
        if not (t and t.name and t.name ~= "") then
            self.prevAvatar:SetClass(nil, nil)
            self.prevName:SetText(BM.L("POST_WAIT_NAME"))
            self.prevInfo:SetText(BM.L("POST_WAIT_INFO"))
            self.prevGuid:SetText(BM.L("POST_WAIT_GUID"))
            self.prevPill:SetPill("WAITING", T.C.inset, T.C.muted, T.C.border)
            if self.goldSection and self.friendlyInfoBox then
                self.goldSection:Show()
                self.friendlyInfoBox:Hide()
            end
            if self.submitBtn then self.submitBtn:SetLabel(BM.L("POST_SUBMIT")) end
            if self.RefreshWarnBanner then self:RefreshWarnBanner() end
            return
        end
        self.prevAvatar:SetClass(t.class, t.level)
        self.prevName:SetText(BM.ColorName(t.name, t.class))
        local parts = {}
        if t.level and t.level > 0 then parts[#parts + 1] = "Level " .. t.level end
        if t.race then parts[#parts + 1] = t.race end
        if t.class and BM.CLASSES[t.class] then
            parts[#parts + 1] = "|c" .. BM.ClassHex(t.class) .. BM.CLASSES[t.class] .. "|r"
        end
        self.prevInfo:SetText(#parts > 0 and table.concat(parts, " ") or "Verified Player")
        if t.guid and t.guid:find("^Player%-") then
            self.prevGuid:SetText("|cFF38B27A[GUID Verified]|r  Anti-spoof kill proof active")
        else
            self.prevGuid:SetText("|cFFE5484DTarget player in-game to verify GUID|r")
        end
        if t.side == "friendly" then
            self.prevPill:SetPill("SAME FACTION", T.C.violetSoft, T.C.violet, T.C.violet)
        else
            self.prevPill:SetPill("ENEMY", T.C.crimsonSoft, T.C.ivory, T.C.crimson)
        end
        if self.goldSection and self.friendlyInfoBox then
            local isFriendly = (t.side == "friendly")
            self.goldSection:SetShown(not isFriendly)
            self.friendlyInfoBox:SetShown(isFriendly)
            if self.submitBtn then
                self.submitBtn:SetLabel(isFriendly and BM.L("POST_SUBMIT_MARK") or BM.L("POST_SUBMIT"))
            end
            if self.RefreshWarnBanner then self:RefreshWarnBanner() end
        end
    end

    -- ==================== QUICK PICK: LAST KILLER + RECENT PLAYERS ====================
    y = y - 98
    f.killerBtn = T.Button(f, "", innerW, 26, "crimson")
    f.killerBtn:SetPoint("TOPLEFT", pad, y)
    f.killerBtn:Hide()

    f.recLbl = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.recLbl, 9, T.C.muted)
    f.recLbl:SetPoint("TOPLEFT", pad, y - 32)
    f.recLbl:SetWidth(innerW)
    f.recLbl:SetJustifyH("LEFT")
    f.recLbl:SetWordWrap(false)
    f.recLbl:SetText("RECENT VERIFIED PLAYERS NEARBY (CLICK TO SELECT)")

    f.recentHolder = CreateFrame("Frame", nil, f)
    f.recentHolder:SetSize(innerW, 26)
    f.recentHolder:SetPoint("TOPLEFT", pad, y - 50)
    f.recentBtns = {}

    -- ==================== BOUNTY REWARD (ENEMY) OR 2x REP INFO BOX (SAME FACTION) ====================
    y = y - 86
    f.goldSection = CreateFrame("Frame", nil, f)
    f.goldSection:SetSize(innerW, 64)
    f.goldSection:SetPoint("TOPLEFT", pad, y)

    f.bLbl = f.goldSection:CreateFontString(nil, "OVERLAY")
    T.Font(f.bLbl, 10, T.C.gold)
    f.bLbl:SetPoint("TOPLEFT", 0, 0)
    f.bLbl:SetText(BM.L("POST_REWARD_HDR"))

    f.bagGoldLbl = f.goldSection:CreateFontString(nil, "OVERLAY")
    T.Font(f.bagGoldLbl, 10, T.C.muted)
    f.bagGoldLbl:SetPoint("TOPRIGHT", 0, 0)

    f.goldBox = T.Input(f.goldSection, 86, 30, 4, "0", true)
    f.goldBox:SetPoint("TOPLEFT", 0, -22)
    local gTxt = f.goldSection:CreateFontString(nil, "OVERLAY")
    T.Font(gTxt, 12, T.C.goldBright)
    gTxt:SetPoint("LEFT", f.goldBox, "RIGHT", 6, 0)
    gTxt:SetText("g")

    f.silverBox = T.Input(f.goldSection, 58, 30, 2, "0", true)
    f.silverBox:SetPoint("LEFT", gTxt, "RIGHT", 12, 0)
    local sTxt = f.goldSection:CreateFontString(nil, "OVERLAY")
    T.Font(sTxt, 12, T.C.muted)
    sTxt:SetPoint("LEFT", f.silverBox, "RIGHT", 6, 0)
    sTxt:SetText("s")

    local presets = {
        { "Honor", 0, 62 }, { "1g", 1, 44 }, { "5g", 5, 44 }, { "10g", 10, 48 }, { "25g", 25, 48 },
    }
    local px = 264
    for _, pr in ipairs(presets) do
        local pb = T.Button(f.goldSection, pr[1], pr[3], 28, "dark", function()
            f.goldBox:SetText(pr[2] > 0 and tostring(pr[2]) or "")
            f.silverBox:SetText("")
        end)
        pb:SetPoint("TOPLEFT", px, -23)
        px = px + pr[3] + 4
    end

    -- Shown in place of gold controls whenever a SAME-FACTION player is selected
    f.friendlyInfoBox = CreateFrame("Frame", nil, f)
    f.friendlyInfoBox:SetSize(innerW, 84)
    f.friendlyInfoBox:SetPoint("TOPLEFT", pad, y)
    T.Box(f.friendlyInfoBox, T.C.violetSoft, T.C.violet, T.C.goldBright)

    f.fiBar = f.friendlyInfoBox:CreateTexture(nil, "ARTWORK")
    f.fiBar:SetWidth(4)
    f.fiBar:SetPoint("TOPLEFT", 1, -1)
    f.fiBar:SetPoint("BOTTOMLEFT", 1, 1)
    f.fiBar:SetColorTexture(0.75, 0.48, 0.98, 1)

    f.fiTitle = f.friendlyInfoBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.fiTitle, 10, T.C.goldBright)
    f.fiTitle:SetPoint("TOPLEFT", 12, -8)
    f.fiTitle:SetWidth(innerW - 22)
    f.fiTitle:SetJustifyH("LEFT")
    f.fiTitle:SetWordWrap(false)
    f.fiTitle:SetText("SAME-FACTION MARK — NO GOLD REWARD (2x REPUTATION: +20 REP)")

    f.fiBody = f.friendlyInfoBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.fiBody, 9, T.C.ivory)
    f.fiBody:SetPoint("TOPLEFT", f.fiTitle, "BOTTOMLEFT", 0, -4)
    f.fiBody:SetWidth(innerW - 22)
    f.fiBody:SetJustifyH("LEFT")
    f.fiBody:SetSpacing(2)
    f.fiBody:SetText("Gold cannot be placed on same-faction players. Marks them globally with a violet nameplate badge, tooltip warning, party/raid join alert, and +20 Rep (2x) if slain in FFA PvP!")
    f.friendlyInfoBox:Hide()

    -- ==================== REASON / NOTE ====================
    y = y - 94
    f.nLbl = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.nLbl, 10, T.C.gold)
    f.nLbl:SetPoint("TOPLEFT", pad, y)
    f.nLbl:SetText(BM.L("POST_NOTE_HDR"))

    y = y - 20
    f.noteBox = T.Input(f, innerW, 30, 80, "e.g. Ganked me on the road / Camping flight master / Toxic player")
    f.noteBox:SetPoint("TOPLEFT", pad, y)

    -- ==================== #BOUNTYMASTER CHANNEL TOGGLE ====================
    y = y - 42
    f.broadcastToggle = T.ToggleRow(f,
        "Announce in #BountyMaster channel",
        "Posts ONLY inside the dedicated #BountyMaster channel (never General /1 or Trade /2)",
        true, nil
    )
    f.broadcastToggle:SetPoint("TOPLEFT", pad, y)
    f.broadcastToggle:SetWidth(innerW)

    -- ==================== PROMINENT PAYMENT RULE & 2-STRIKE BAN WARNING ====================
    y = y - 52
    f.warnBox = CreateFrame("Frame", nil, f)
    f.warnBox:SetSize(innerW, 84)
    f.warnBox:SetPoint("TOPLEFT", pad, y)
    T.Box(f.warnBox, { 0.24, 0.10, 0.08, 0.92 }, T.C.gold, T.C.crimson)

    f.warnBar = f.warnBox:CreateTexture(nil, "ARTWORK")
    f.warnBar:SetWidth(4)
    f.warnBar:SetPoint("TOPLEFT", 1, -1)
    f.warnBar:SetPoint("BOTTOMLEFT", 1, 1)
    f.warnBar:SetColorTexture(0.95, 0.72, 0.22, 1)

    f.warnTitle = f.warnBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.warnTitle, 10, T.C.goldBright)
    f.warnTitle:SetPoint("TOPLEFT", 12, -8)
    f.warnTitle:SetWidth(innerW - 22)
    f.warnTitle:SetJustifyH("LEFT")
    f.warnTitle:SetWordWrap(false)

    f.warnBody = f.warnBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.warnBody, 9, T.C.ivory)
    f.warnBody:SetPoint("TOPLEFT", f.warnTitle, "BOTTOMLEFT", 0, -4)
    f.warnBody:SetWidth(innerW - 22)
    f.warnBody:SetJustifyH("LEFT")
    f.warnBody:SetSpacing(2)

    -- Status line (strictly above footer buttons)
    f.status = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.status, 10, T.C.muted)
    f.status:SetPoint("BOTTOMLEFT", pad, 54)
    f.status:SetWidth(innerW)
    f.status:SetJustifyH("LEFT")
    f.status:SetWordWrap(false)

    -- Footer buttons
    f.cancelBtn = T.Button(f, "Cancel", 108, 32, "ghost", function() f:Hide() end)
    f.cancelBtn:SetPoint("BOTTOMLEFT", pad, 14)

    f.submitBtn = T.Button(f, "POST BOUNTY", 198, 32, "gold", function()
        if not (selectedTarget and selectedTarget.name and selectedTarget.guid) then
            f.status:SetText("|cFFE5484DSelect a real player first (target them in-game, pick Last Killer, or click a nearby player).|r")
            return
        end
        if IsPostCapReached(selectedTarget) then
            BM.PlaySFX("click")
            f:RefreshCapState()
            if BM.OpenSlotCapModal then BM.OpenSlotCapModal(selectedTarget) end
            return
        end
        local copper = 0
        if selectedTarget.side ~= "friendly" then
            local g = tonumber(f.goldBox:GetText()) or 0
            local s = tonumber(f.silverBox:GetText()) or 0
            copper = g * 10000 + s * 100
            local bagMoney = GetMoney and GetMoney() or 0
            if copper > 0 and bagMoney > 0 and copper > bagMoney then
                f.status:SetText(("|cFFE5484DYou only have %s on this character — lower the reward first.|r"):format(BM.MoneyText(bagMoney, true)))
                return
            end
        end
        local note = f.noteBox:GetText() or ""
        local zone, mapID = BM.CurrentZone()
        local c, err, updated = BM.PostContract(selectedTarget, copper, note, {
            zone = zone,
            mapID = mapID,
            side = selectedTarget.side,
            days = selectedDays,
            channelAnnounce = f.broadcastToggle:GetChecked(),
        })
        if not c then
            f.status:SetText("|cFFE5484D" .. tostring(err or "Could not post bounty.") .. "|r")
            return
        end
        BM.PlaySFX("new")
        local chanTxt = f.broadcastToggle:GetChecked() and "announced in #BountyMaster + mesh." or "synced silently via mesh."
        BM.Print(("%s %s bounty on %s (%s) — %s"):format(
            updated and "Updated" or "Posted",
            (c.side == "friendly") and "|cFFD088FFSame-Faction|r" or "|cFFE5484DEnemy|r",
            BM.ColorName(c.target, c.class),
            BM.MoneyText(BM.TotalPot(c)),
            chanTxt
        ))
        f:Hide()
    end)
    f.submitBtn:SetPoint("BOTTOMRIGHT", -pad, 14)

    f.manageCapBtn = T.Button(f, "", 142, 32, "crimson", function()
        BM.PlaySFX("click")
        if BM.OpenSlotCapModal then BM.OpenSlotCapModal(selectedTarget) end
    end)
    f.manageCapBtn:SetPoint("RIGHT", f.submitBtn, "LEFT", -10, 0)
    f.manageCapBtn:Hide()

    function f:RefreshCapState(keepStatus)
        local maxCap = BM.MAX_OPEN_PER_POSTER or 2
        local myOpen = BM.CountMyOpenBounties and BM.CountMyOpenBounties() or 0
        if IsPostCapReached(selectedTarget) then
            self.manageCapBtn:SetLabel(BM.L("SLOTCAP_BTN_MANAGE", myOpen, maxCap))
            self.manageCapBtn:Show()
            if not keepStatus then
                self.status:SetText("|cFFE5484D" .. BM.L("ERR_POST_CAP", maxCap) .. "|r")
            end
        else
            self.manageCapBtn:Hide()
            if not keepStatus then
                self.status:SetText("")
            end
        end
    end

    f:SetScript("OnHide", function()
        if slotCapModal and slotCapModal:IsShown() then
            slotCapModal:Hide()
        end
    end)

    function f:RefreshWarnBanner()
        local me = BM.Me()
        local isBanned = (not BM.demoMode and me) and BM.IsBanned(me) or false
        local strikes = (not BM.demoMode and me) and BM.StrikeCount(me) or 0
        local overdue = (not BM.demoMode and me) and BM.OverdueDebts(me) or {}
        local isFriendly = selectedTarget and selectedTarget.side == "friendly"

        if isBanned then
            T.Box(self.warnBox, { 0.42, 0.06, 0.08, 0.98 }, T.C.crimson, T.C.crimson)
            self.warnBar:SetColorTexture(1.0, 0.20, 0.22, 1)
            self.warnTitle:SetText("PERMANENTLY BANNED FROM BOUNTY MASTER (2/2 STRIKES)")
            self.warnBody:SetText("You failed to pay completed bounties twice (>3 days overdue). Posting and pot-boosting are permanently disabled across the network.")
        elseif #overdue > 0 then
            local e = overdue[1]
            T.Box(self.warnBox, { 0.36, 0.08, 0.10, 0.96 }, T.C.crimson, T.C.crimson)
            self.warnBar:SetColorTexture(0.95, 0.25, 0.28, 1)
            self.warnTitle:SetText(("LOCKED (STRIKE %d/2) — 1 MORE OFFENSE = PERMANENT BAN!"):format(math.max(1, strikes)))
            self.warnBody:SetText(("You owe %s %s for %s (>3 days overdue). Visit any Mailbox to pay in 1 click and unlock posting!"):format(
                BM.ShortDisplay(e.to), BM.MoneyText(e.amount, true), BM.ShortDisplay(e.contract.target)))
        elseif strikes >= 1 then
            T.Box(self.warnBox, { 0.30, 0.12, 0.06, 0.95 }, T.C.crimson, T.C.goldBright)
            self.warnBar:SetColorTexture(0.95, 0.45, 0.20, 1)
            self.warnTitle:SetText("FINAL WARNING: YOU HAVE 1/2 UNPAID STRIKE!")
            self.warnBody:SetText("Leaving another fulfilled bounty unpaid for >3 days will PERMANENTLY BAN you from Bounty Master across all players!")
        elseif isFriendly then
            T.Box(self.warnBox, { 0.14, 0.10, 0.22, 0.94 }, T.C.violet, T.C.goldDim)
            self.warnBar:SetColorTexture(0.75, 0.48, 0.98, 1)
            self.warnTitle:SetText("COMMUNITY WARNING & 2x REPUTATION MARK (NO GOLD)")
            self.warnBody:SetText("No gold changes hands for same-faction marks. Use this to warn other players about toxic behavior or ninja-looting — bounty hunters earn +20 Rep (2x) in FFA PvP!")
        else
            T.Box(self.warnBox, { 0.24, 0.10, 0.08, 0.92 }, T.C.gold, T.C.crimson)
            self.warnBar:SetColorTexture(0.95, 0.72, 0.22, 1)
            self.warnTitle:SetText("PAYMENT RULE: 1st Unpaid (>3d) = LOCK  •  2nd = PERMANENT BAN!")
            self.warnBody:SetText("WoW does not auto-send gold. When your target is slain, open any Mailbox to pay in 1 click. 1st overdue (>3d) locks you; a 2nd offense permanently bans you!")
        end
    end

    -- LIVE AUTO-FILL: clicking an enemy player in-game while this modal is open immediately fills their verified profile!
    BM.On("PLAYER_TARGET_CHANGED", function()
        if not (modal and modal:IsShown()) then return end
        local info = BM.Tracker and BM.Tracker.ReadPlayerUnit("target")
        if info and info.guid and (BM.ALLOW_SAME_FACTION or info.side ~= "friendly") then
            BM.FillPostTarget(info)
        end
    end)

    BM.Listen("CONTRACTS_CHANGED", function()
        if modal and modal:IsShown() then
            modal:RefreshCapState(true)
        end
        if slotCapModal and slotCapModal:IsShown() and slotCapModal.RefreshRows then
            slotCapModal:RefreshRows()
        end
    end)

    f:Hide()
    modal = f
    return f
end

local function RefreshQuickPicks(f)
    -- Last Killer button (if someone recently killed you!)
    local killer = BM.Tracker and BM.Tracker.LastKiller() or nil
    if killer and killer.guid then
        local cls = killer.class and BM.CLASSES[killer.class] or "Enemy"
        f.killerBtn:SetLabel(("Killed You: %s (%s) — Click to Select"):format(BM.ShortDisplay(killer.name), cls))
        f.killerBtn:SetScript("OnClick", function()
            BM.PlaySFX("click")
            BM.FillPostTarget(killer)
        end)
        f.killerBtn:Show()
    else
        f.killerBtn:Hide()
    end

    -- Recent verified players nearby (only those with valid GUID!)
    for _, b in ipairs(f.recentBtns) do b:Hide() end
    local rec = BM.Tracker and BM.Tracker.RecentPlayers(12) or {}
    local valid = {}
    for _, info in ipairs(rec) do
        if info.guid and info.guid:find("^Player%-") and (BM.ALLOW_SAME_FACTION or info.side ~= "friendly") then
            valid[#valid + 1] = info
            if #valid >= 4 then break end
        end
    end

    if #valid == 0 then
        f.recLbl:SetText("RECENT VERIFIED ENEMIES NEARBY: NONE YET (TARGET OR MOUSEOVER AN ENEMY)")
        return
    end
    f.recLbl:SetText("RECENT VERIFIED ENEMIES NEARBY (CLICK TO SELECT)")
    local maxHolderW = (f.recentHolder and f.recentHolder:GetWidth()) or 528
    local x = 0
    for i, info in ipairs(valid) do
        local btn = f.recentBtns[i]
        if not btn then
            btn = T.Button(f.recentHolder, "", 96, 24, "ghost")
            btn.label:SetJustifyH("CENTER")
            btn.label:SetWordWrap(false)
            f.recentBtns[i] = btn
        end
        local prefix = (info.side == "friendly") and "|cFFD088FF•|r " or "|cFFE5484D•|r "
        btn:SetLabel(prefix .. BM.ShortDisplay(info.name))
        btn.label:SetTextColor(BM.ClassColorRGB(info.class))
        local w = math.max(82, math.min(168, math.ceil((btn.label:GetStringWidth() or 48) + 20)))
        if x + w > maxHolderW then break end
        btn.label:SetWidth(w - 10)
        btn:SetSize(w, 24)
        btn:ClearAllPoints()
        btn:SetPoint("LEFT", f.recentHolder, "LEFT", x, 0)
        btn:SetScript("OnClick", function()
            BM.PlaySFX("click")
            BM.FillPostTarget(info)
        end)
        btn:Show()
        x = x + w + 6
    end
end

function BM.FillPostTarget(info)
    local f = BuildPostModal()
    selectedTarget = info
    f:RefreshPreview()
    f:RefreshCapState()
end

-- ---------------------------------------------------------------------------
-- Compact "2/2 Bounty Slots Full" quick-delete modal (preserves locked target/killer!)
-- ---------------------------------------------------------------------------
local function BuildSlotCapModal()
    if slotCapModal then return slotCapModal end

    local W = 488
    local pad = 16
    local f = CreateFrame("Frame", "BountyMasterSlotCapModal", UIParent)
    f:SetSize(W, 306)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 28)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(200)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BountyMasterSlotCapModal")

    T.SkinTexture(f, "board_bg", T.C.crimson, T.C.goldBright)
    T.AddCornerFiligree(f, 14, T.C.goldBright)

    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetHeight(48)
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(hdr, "header_plate", T.C.crimson, T.C.goldBright)

    local emb = hdr:CreateTexture(nil, "ARTWORK")
    emb:SetSize(24, 24)
    emb:SetPoint("LEFT", 12, 0)
    emb:SetTexture(BM.MEDIA .. "emblem")

    f.title = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 13, T.C.goldBright)
    f.title:SetPoint("LEFT", emb, "RIGHT", 9, 0)
    f.title:SetWidth(W - 86)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    local closeX = T.Button(hdr, "×", 26, 26, "ghost", function() f:Hide() end)
    closeX:SetPoint("RIGHT", -10, 0)

    f.sub = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.sub, 10, T.C.ivory)
    f.sub:SetPoint("TOPLEFT", pad, -58)
    f.sub:SetWidth(W - pad * 2)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(true)
    f.sub:SetSpacing(3)

    f.rows = {}
    local rowW = W - pad * 2
    local rowH = 66
    local rowGap = 8
    local listTopY = -104

    local function EnsureRow(idx)
        if f.rows[idx] then return f.rows[idx] end
        local r = CreateFrame("Frame", nil, f)
        r:SetSize(rowW, rowH)
        r:SetPoint("TOPLEFT", pad, listTopY - (idx - 1) * (rowH + rowGap))
        T.SkinTexture(r, "card_parchment", T.C.goldDim, T.C.gold)

        r.avatar = T.ClassAvatar(r, 40)
        r.avatar:SetPoint("LEFT", 12, 0)

        r.nameTxt = r:CreateFontString(nil, "OVERLAY")
        T.Font(r.nameTxt, 13, T.C.ivory, "OUTLINE")
        r.nameTxt:SetPoint("TOPLEFT", r.avatar, "TOPRIGHT", 10, -2)
        r.nameTxt:SetWidth(rowW - 166)
        r.nameTxt:SetJustifyH("LEFT")
        r.nameTxt:SetWordWrap(false)

        r.metaTxt = r:CreateFontString(nil, "OVERLAY")
        T.Font(r.metaTxt, 10, T.C.muted)
        r.metaTxt:SetPoint("TOPLEFT", r.nameTxt, "BOTTOMLEFT", 0, -5)
        r.metaTxt:SetWidth(rowW - 166)
        r.metaTxt:SetJustifyH("LEFT")
        r.metaTxt:SetWordWrap(false)

        r.delBtn = T.Button(r, BM.L("SLOTCAP_BTN_DELETE"), 88, 28, "crimson", function()
            local contract = r._contract
            if not contract then return end
            local removedName = BM.ColorName(contract.target, contract.class)
            if BM.WithdrawContract(contract) then
                BM.PlaySFX("click")
                BM.Print(("Withdrew your bounty on %s."):format(removedName))
                local maxCap = BM.MAX_OPEN_PER_POSTER or 2
                local remain = BM.CountMyOpenBounties and BM.CountMyOpenBounties() or 0
                if modal then
                    modal:RefreshCapState(true)
                    if remain < maxCap then
                        modal.status:SetText("|cFF38B27A" .. BM.L("SLOTCAP_FREED", removedName, remain, maxCap) .. "|r")
                    end
                end
                if remain < maxCap then
                    f:Hide()
                    if modal and modal:IsShown() then modal:Raise() end
                else
                    f:RefreshRows()
                end
            end
        end)
        r.delBtn:SetPoint("RIGHT", -12, 0)

        f.rows[idx] = r
        return r
    end

    f.closeBtn = T.Button(f, BM.L("SLOTCAP_BTN_CLOSE"), 108, 30, "ghost", function() f:Hide() end)
    f.closeBtn:SetPoint("BOTTOMRIGHT", -pad, 14)

    function f:RefreshRows()
        local maxCap = BM.MAX_OPEN_PER_POSTER or 2
        local list = BM.GetMyOpenBounties and BM.GetMyOpenBounties() or {}
        local count = #list
        if count < maxCap then
            self:Hide()
            return
        end

        self.title:SetText(BM.L("SLOTCAP_TITLE", count, maxCap))
        self.closeBtn:SetLabel(BM.L("SLOTCAP_BTN_CLOSE"))
        local pt = self._pendingTarget
        if pt and pt.name and pt.name ~= "" then
            self.sub:SetText(BM.L("SLOTCAP_SUB_TARGET", count, BM.ColorName(pt.name, pt.class)))
        else
            self.sub:SetText(BM.L("SLOTCAP_SUB_GENERIC", count))
        end

        local shown = math.min(count, 4)
        for i = 1, shown do
            local c = list[i]
            local r = EnsureRow(i)
            r._contract = c
            r.avatar:SetClass(c.class, c.level)
            local sideBadge = (c.side == "friendly") and " |cFFD088FF[Same-Faction]|r" or ""
            local lvlTxt = (c.level and c.level > 0) and (" |cFF9A92A6Lv." .. c.level .. "|r") or ""
            r.nameTxt:SetText(BM.ColorName(c.target, c.class) .. lvlTxt .. sideBadge)

            local rewardTxt
            if c.side == "friendly" then
                rewardTxt = "|cFFD088FF2x Rep Mark|r"
            else
                local pot = BM.TotalPot(c)
                rewardTxt = (pot > 0) and ("|cFFF2CE74" .. BM.MoneyPlain(pot) .. "|r") or "|cFF38B27AHonor (2x Rep)|r"
            end
            local zTxt = (c.zone and c.zone ~= "") and c.zone or "World"
            local tLeft = (c.expires and c.expires > 0 and BM.TimeLeft) and BM.TimeLeft(c.expires) or ""
            local sep = (tLeft ~= "") and ("  •  " .. tLeft) or ""
            r.metaTxt:SetText(zTxt .. "  •  " .. rewardTxt .. sep)
            r.delBtn:SetLabel(BM.L("SLOTCAP_BTN_DELETE"))
            r:Show()
        end
        for i = shown + 1, #self.rows do
            self.rows[i]:Hide()
        end

        local totalH = 104 + shown * rowH + math.max(0, shown - 1) * rowGap + 56
        self:SetHeight(math.max(246, totalH))
    end

    f:Hide()
    slotCapModal = f
    return f
end

function BM.OpenSlotCapModal(pendingTarget)
    local f = BuildSlotCapModal()
    f._pendingTarget = pendingTarget or selectedTarget
    f:RefreshRows()
    if (BM.CountMyOpenBounties and BM.CountMyOpenBounties() or 0) >= (BM.MAX_OPEN_PER_POSTER or 2) then
        f:Show()
        f:Raise()
    end
end

function BM.OpenPostModal(prefill)
    local f = BuildPostModal()
    local zone = BM.CurrentZone()
    f.zoneSub:SetText("Global Network (#BountyMaster)  •  Location: " .. zone .. "  •  No guild needed")
    local bagMoney = GetMoney and GetMoney() or 0
    f.bagGoldLbl:SetText("Your gold: " .. BM.MoneyText(bagMoney, true))
    selectedDays = (BM.db and BM.db.defaultDays) or 5
    f.broadcastToggle:SetChecked(BM.db and BM.db.channelAnnounce ~= false)
    f.status:SetText("")

    if prefill then
        BM.FillPostTarget(prefill)
        if prefill.reward then
            local g = math.floor(prefill.reward / 10000)
            local s = math.floor((prefill.reward % 10000) / 100)
            f.goldBox:SetText(g > 0 and tostring(g) or "")
            f.silverBox:SetText(s > 0 and tostring(s) or "")
        else
            f.goldBox:SetText("5")
            f.silverBox:SetText("")
        end
        f.noteBox:SetText(prefill.note or "")
    else
        -- Auto-fill priority: 1) Current Enemy Target  2) Last Killer who killed you!
        local targetInfo = BM.Tracker and BM.Tracker.ReadPlayerUnit("target")
        local killerInfo = BM.Tracker and BM.Tracker.LastKiller()
        if targetInfo and targetInfo.guid and (BM.ALLOW_SAME_FACTION or targetInfo.side ~= "friendly") then
            BM.FillPostTarget(targetInfo)
        elseif killerInfo and killerInfo.guid and (BM.ALLOW_SAME_FACTION or killerInfo.side ~= "friendly") then
            BM.FillPostTarget(killerInfo)
        else
            BM.FillPostTarget(nil)
        end
        f.goldBox:SetText("5")
        f.silverBox:SetText("")
        f.noteBox:SetText("")
    end

    f:RefreshCapState()
    RefreshQuickPicks(f)
    f:Show()
    f:Raise()

    -- If 2/2 active bounty limit is full for this new target (e.g. auto-opened right after PvP death),
    -- immediately show the compact slot-manager popup on top so user can delete 1 without closing PostModal!
    if (not prefill or prefill.reward == nil) and IsPostCapReached(selectedTarget) then
        C_Timer.After(0.05, function()
            if modal and modal:IsShown() and IsPostCapReached(selectedTarget) then
                BM.OpenSlotCapModal(selectedTarget)
            end
        end)
    end
end

-- ---------------------------------------------------------------------------
-- Compact "Add to Pot" modal
-- ---------------------------------------------------------------------------
function BM.OpenPotModal(contract)
    if not contract then return end
    if not potModal then
        local f = CreateFrame("Frame", "BountyMasterPotModal", UIParent)
        f:SetSize(436, 268)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        tinsert(UISpecialFrames, "BountyMasterPotModal")
        T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
        T.AddCornerFiligree(f, 12, T.C.goldBright)

        f.title = f:CreateFontString(nil, "OVERLAY")
        T.Font(f.title, 13, T.C.goldBright)
        f.title:SetPoint("TOPLEFT", 16, -16)
        f.title:SetWidth(404)
        f.title:SetJustifyH("LEFT")
        f.title:SetWordWrap(false)

        f.desc = f:CreateFontString(nil, "OVERLAY")
        T.Font(f.desc, 11, T.C.muted)
        f.desc:SetPoint("TOPLEFT", 16, -42)
        f.desc:SetWidth(404)
        f.desc:SetJustifyH("LEFT")

        f.gold = T.Input(f, 94, 30, 4, "5", true)
        f.gold:SetPoint("TOPLEFT", 16, -104)
        local gL = f:CreateFontString(nil, "OVERLAY")
        T.Font(gL, 12, T.C.goldBright)
        gL:SetPoint("LEFT", f.gold, "RIGHT", 6, 0)
        gL:SetText("g")

        f.silver = T.Input(f, 64, 30, 2, "0", true)
        f.silver:SetPoint("LEFT", gL, "RIGHT", 12, 0)
        local sL = f:CreateFontString(nil, "OVERLAY")
        T.Font(sL, 12, T.C.muted)
        sL:SetPoint("LEFT", f.silver, "RIGHT", 6, 0)
        sL:SetText("s")

        f.broadcast = T.ToggleRow(f, "Announce boost in #BountyMaster channel", nil, true, nil)
        f.broadcast:SetPoint("TOPLEFT", 16, -150)
        f.broadcast:SetWidth(404)

        f.cancel = T.Button(f, "Cancel", 100, 32, "ghost", function() f:Hide() end)
        f.cancel:SetPoint("BOTTOMLEFT", 16, 16)

        f.save = T.Button(f, "ADD TO POT", 148, 32, "gold", function()
            local c = f._contract
            if not c then return end
            local copper = (tonumber(f.gold:GetText()) or 0) * 10000 + (tonumber(f.silver:GetText()) or 0) * 100
            local bagMoney = GetMoney and GetMoney() or 0
            if copper > 0 and bagMoney > 0 and copper > bagMoney then
                BM.Print(("You only have %s on this character — cannot back %s."):format(BM.MoneyText(bagMoney, true), BM.MoneyText(copper, true)))
                return
            end
            if BM.ContributeToPot(c, copper, f.broadcast:GetChecked()) then
                BM.PlaySFX("new")
                BM.Print(("Updated your share on %s to %s."):format(BM.ColorName(c.target, c.class), BM.MoneyText(copper)))
            end
            f:Hide()
        end)
        f.save:SetPoint("BOTTOMRIGHT", -16, 16)
        potModal = f
    end

    potModal._contract = contract
    potModal.title:SetText("BOOST BOUNTY: " .. BM.ShortDisplay(contract.target):upper())
    local total = BM.TotalPot(contract)
    local me = BM.Me()
    local mine = (contract.pot and me and contract.pot[me]) or 0
    potModal.desc:SetText(("Current pot: %s (posted by %s). Enter your gold contribution (0 removes your share)."):format(
        BM.MoneyText(total), BM.ShortDisplay(contract.poster)))
    potModal.gold:SetText(mine >= 10000 and tostring(math.floor(mine / 10000)) or "5")
    potModal.silver:SetText(mine % 10000 >= 100 and tostring(math.floor((mine % 10000) / 100)) or "")
    potModal.broadcast:SetChecked(BM.db and BM.db.channelAnnounce ~= false)
    potModal:Show()
    potModal:Raise()
end
