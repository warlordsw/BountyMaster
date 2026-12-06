-- Bounty Master - Main Global Obsidian & Burnished Gold Bounty Board Window
local ADDON, BM = ...
local T = BM.Theme

local win
local activeTab = "global"   -- "profile" | "global" | "notes" | "leaderboard" | "zone" | "mine" | "history" | "settings"
local sideFilter = "all"     -- "all" | "enemy" | "friendly"
local noteTagFilter = "all"  -- "all" | "kos" | "avoid" | "friend" | "neutral"
local myLayerOnly = false
local sortBy = "gold"        -- "gold" | "newest" | "spotted"
local searchQuery = ""
local expandedKey = nil      -- Accordion-expanded contract key
local cardPool = {}
local lbPool = {}
local notePool = {}

local W, H = 890, 636
local HEADER_H = 60
local RAIL_W = 208
local CARD_H = 126
local CARD_GAP = 10
local LB_ROW_H = 72
local LB_GAP = 8

local function OpenWhisper(playerName)
    if not playerName or playerName == "" then return end
    local target = BM.WhisperTarget(playerName)
    if ChatFrame_OpenChat then
        ChatFrame_OpenChat("/w " .. target .. " ")
    elseif DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox then
        local eb = DEFAULT_CHAT_FRAME.editBox
        eb:SetAttribute("chatType", "WHISPER")
        eb:SetAttribute("tellTarget", target)
        eb:Show()
        eb:SetFocus()
    end
end

local function CreateOnlineBadgeBtn(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(18)
    b:SetWidth(58)
    T.Box(b, T.C.inset, T.C.border)
    b.txt = b:CreateFontString(nil, "OVERLAY")
    T.Font(b.txt, 9, T.C.muted)
    b.txt:SetPoint("CENTER", 0, 0)
    return b
end

local function ApplyOnlineBadge(btn, name, guid, side, contract)
    if not btn then return end
    local status, extra = "unknown", nil
    if BM.Tracker and BM.Tracker.GetOnlineStatus then
        status, extra = BM.Tracker.GetOnlineStatus(name, guid, side, contract)
    end
    local qState, cdLeft = nil, 0
    if side ~= "enemy" and BM.Tracker and BM.Tracker.GetWhoQueueStatus then
        qState, cdLeft = BM.Tracker.GetWhoQueueStatus(name)
    end
    local label, bg, fg, brd = BM.L("ONLINE_UNKNOWN"), T.C.inset, T.C.dim, T.C.border
    local clickable = false
    if qState == "checking" then
        label = "..."
        bg, fg, brd = { 0.24, 0.20, 0.12, 0.95 }, T.C.goldBright, T.C.gold
        clickable = true
    elseif status == "online" then
        if type(extra) == "string" and extra ~= "" then
            local zShort = (#extra > 18) and (extra:sub(1, 16) .. "..") or extra
            label = BM.L("ONLINE_YES") .. " • " .. zShort
        else
            label = BM.L("ONLINE_YES")
        end
        bg, fg, brd = T.C.emeraldSoft, T.C.emerald, T.C.emerald
        clickable = (side ~= "enemy")
    elseif status == "offline" then
        label = BM.L("ONLINE_OFF")
        bg, fg, brd = T.C.inset, T.C.dim, T.C.border
        clickable = (side ~= "enemy")
    elseif status == "recent" then
        local mins = math.max(1, math.floor((tonumber(extra) or 60) / 60))
        label = BM.L("ONLINE_SEEN", mins .. "m")
        bg, fg, brd = { 0.24, 0.20, 0.12, 0.92 }, T.C.goldBright, T.C.goldDim
        clickable = (side ~= "enemy")
    elseif qState == "queued" then
        label = (cdLeft and cdLeft > 0) and ("... " .. cdLeft .. "s") or BM.L("ONLINE_QUEUED")
        bg, fg, brd = { 0.16, 0.14, 0.22, 0.92 }, T.C.goldBright, T.C.goldDim
        clickable = true
    elseif side ~= "enemy" then
        label = BM.L("ONLINE_CHECK")
        bg, fg, brd = { 0.14, 0.13, 0.20, 0.92 }, T.C.goldBright, T.C.goldDim
        clickable = true
    end
    btn.txt:SetText(label)
    btn.txt:SetTextColor(fg[1], fg[2], fg[3], fg[4] or 1)
    btn._bg:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 0.92)
    T.SetBorderColor(btn, brd)
    local w = math.max(52, math.ceil((btn.txt:GetStringWidth() or 40) + 14))
    btn:SetWidth(w)
    btn:SetScript("OnClick", function()
        BM.PlaySFX("click")
        if clickable and BM.Tracker and BM.Tracker.CheckOnlineWho then
            btn.txt:SetText("...")
            BM.Tracker.CheckOnlineWho(name)
        else
            BM.Print(BM.GetLang() == "tr"
                and "Blizzard karşı faction için /who sorgusunu engeller — düşman oyuncular yakında veya global ağda görüldüğünde otomatik ONLINE olur."
                or "Blizzard blocks /who on opposite-faction players — enemy targets turn ONLINE automatically whenever spotted nearby or via global sightings.")
        end
    end)
    btn:Show()
end

-- ---------------------------------------------------------------------------
-- Contract Card Builder (recycled pool)
-- ---------------------------------------------------------------------------
local function AcquireCard(parent, idx)
    local c = cardPool[idx]
    if c then return c end

    c = CreateFrame("Frame", nil, parent)
    c:SetHeight(CARD_H)
    T.SkinTexture(c, "card_parchment", T.C.goldDim, T.C.gold)

    c.strip = c:CreateTexture(nil, "ARTWORK")
    c.strip:SetWidth(4)
    c.strip:SetPoint("TOPLEFT", 1, -1)
    c.strip:SetPoint("BOTTOMLEFT", 1, 1)

    c:EnableMouse(true)
    c:SetScript("OnMouseUp", function(self, btn)
        if btn == "LeftButton" and self._data and self._data.key then
            BM.PlaySFX("click")
            if expandedKey == self._data.key then
                expandedKey = nil
            else
                expandedKey = self._data.key
            end
            BM.RefreshBoard()
        end
    end)
    c:SetScript("OnEnter", function(self)
        self._bg:SetVertexColor(1.18, 1.13, 1.06, 1)
        T.SetBorderColor(self, T.C.gold, T.C.goldBright)
    end)
    c:SetScript("OnLeave", function(self)
        self._bg:SetVertexColor(1, 1, 1, 1)
        T.SetBorderColor(self, T.C.goldDim, T.C.gold)
    end)

    c.avatar = T.ClassAvatar(c, 46)
    c.avatar:SetPoint("TOPLEFT", 16, -15)

    c.name = c:CreateFontString(nil, "OVERLAY")
    T.Font(c.name, 14, T.C.ivory)
    c.name:SetPoint("TOPLEFT", c.avatar, "TOPRIGHT", 12, 2)
    c.name:SetJustifyH("LEFT")

    c.meta = c:CreateFontString(nil, "OVERLAY")
    T.Font(c.meta, 10, T.C.muted)
    c.meta:SetPoint("LEFT", c.name, "RIGHT", 8, -1)

    c.onlineBtn = CreateOnlineBadgeBtn(c)
    c.onlineBtn:SetPoint("LEFT", c.meta, "RIGHT", 8, 0)

    c.expandLbl = c:CreateFontString(nil, "OVERLAY")
    T.Font(c.expandLbl, 9, T.C.goldBright)
    c.expandLbl:SetPoint("TOPRIGHT", -178, -15)

    c.sidePill = T.Pill(c, "ENEMY", T.C.crimsonSoft, T.C.ivory, T.C.crimson)
    c.sidePill:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -5)

    c.hunterPill = T.Pill(c, "0/10", T.C.inset, T.C.goldBright, T.C.goldDim)
    c.hunterPill:SetPoint("LEFT", c.sidePill, "RIGHT", 6, 0)

    c.zonePill = T.Pill(c, "", T.C.inset, T.C.ivory, T.C.border)
    c.zonePill:SetPoint("LEFT", c.hunterPill, "RIGHT", 6, 0)

    c.seenPill = T.Pill(c, "", T.C.crimsonSoft, T.C.ivory, T.C.crimson)
    c.seenPill:SetPoint("LEFT", c.zonePill, "RIGHT", 6, 0)

    c.quoteBox = CreateFrame("Frame", nil, c)
    c.quoteBox:SetHeight(26)
    c.quoteBox:SetPoint("TOPLEFT", c.sidePill, "BOTTOMLEFT", 0, -6)
    c.quoteBox:SetPoint("RIGHT", c, "RIGHT", -178, 0)
    T.Box(c.quoteBox, T.C.inset, { 0.16, 0.14, 0.20, 0.85 })

    c.quote = c.quoteBox:CreateFontString(nil, "OVERLAY")
    T.Font(c.quote, 10, { 0.92, 0.88, 0.78, 1 })
    c.quote:SetPoint("LEFT", 8, 0)
    c.quote:SetPoint("RIGHT", -8, 0)
    c.quote:SetJustifyH("LEFT")
    c.quote:SetWordWrap(false)

    -- Anchor footer relative to TOP so expanding the accordion drawer never shifts it!
    c.footer = c:CreateFontString(nil, "OVERLAY")
    T.Font(c.footer, 10, T.C.dim)
    c.footer:SetPoint("TOPLEFT", 20, -96)
    c.footer:SetPoint("RIGHT", c, "RIGHT", -178, 0)
    c.footer:SetJustifyH("LEFT")
    c.footer:SetWordWrap(false)

    c.goldPlate = CreateFrame("Frame", nil, c)
    c.goldPlate:SetSize(154, 50)
    c.goldPlate:SetPoint("TOPRIGHT", -14, -12)
    T.Box(c.goldPlate, T.C.rail, T.C.goldDim, T.C.gold)

    c.goldLbl = c.goldPlate:CreateFontString(nil, "OVERLAY")
    T.Font(c.goldLbl, 9, T.C.muted)
    c.goldLbl:SetPoint("TOP", 0, -5)
    c.goldLbl:SetText("BOUNTY REWARD")

    c.goldVal = c.goldPlate:CreateFontString(nil, "OVERLAY")
    T.Font(c.goldVal, 15, T.C.goldBright)
    c.goldVal:SetPoint("BOTTOM", 0, 6)

    c.btnPrimary = T.Button(c, "+ Pot", 74, 26, "dark")
    c.btnPrimary:SetPoint("TOPRIGHT", -94, -70)

    c.btnSecondary = T.Button(c, "Whisper", 74, 26, "ghost")
    c.btnSecondary:SetPoint("TOPRIGHT", -14, -70)

    -- 1-Click Layer Hop / SAME LAYER badge cleanly anchored right below action buttons (zero overlap!)
    c.hopBtn = T.Button(c, "Hop Layer", 154, 20, "ghost")
    c.hopBtn:SetPoint("TOPRIGHT", -14, -99)
    T.Font(c.hopBtn.label, 9, T.C.goldBright)
    c.hopBtn:Hide()

    -- ==================== ACCORDION DETAILS DRAWER (CLICK CARD TO EXPAND) ====================
    c.drawer = CreateFrame("Frame", nil, c)
    c.drawer:SetPoint("TOPLEFT", 12, -CARD_H + 2)
    c.drawer:SetPoint("TOPRIGHT", -12, -CARD_H + 2)
    T.Box(c.drawer, T.C.rail, T.C.goldDim, T.C.gold)

    c.dIntelHdr = c.drawer:CreateFontString(nil, "OVERLAY")
    T.Font(c.dIntelHdr, 9, T.C.gold)
    c.dIntelHdr:SetPoint("TOPLEFT", 12, -10)

    c.dIntelBody = c.drawer:CreateFontString(nil, "OVERLAY")
    T.Font(c.dIntelBody, 10, T.C.ivory)
    c.dIntelBody:SetPoint("TOPLEFT", c.dIntelHdr, "BOTTOMLEFT", 0, -4)
    c.dIntelBody:SetPoint("RIGHT", -12, 0)
    c.dIntelBody:SetJustifyH("LEFT")

    c.dMetaLine = c.drawer:CreateFontString(nil, "OVERLAY")
    T.Font(c.dMetaLine, 9, T.C.muted)
    c.dMetaLine:SetPoint("TOPLEFT", c.dIntelBody, "BOTTOMLEFT", 0, -5)
    c.dMetaLine:SetPoint("RIGHT", -12, 0)
    c.dMetaLine:SetJustifyH("LEFT")

    c.dDiv = c.drawer:CreateTexture(nil, "ARTWORK")
    c.dDiv:SetHeight(1)
    c.dDiv:SetPoint("TOPLEFT", 12, -74)
    c.dDiv:SetPoint("TOPRIGHT", -12, -74)
    c.dDiv:SetColorTexture(0.32, 0.27, 0.16, 0.75)

    c.dHuntersHdr = c.drawer:CreateFontString(nil, "OVERLAY")
    T.Font(c.dHuntersHdr, 9, T.C.goldBright)
    c.dHuntersHdr:SetPoint("TOPLEFT", 12, -82)

    c.dNoHunters = c.drawer:CreateFontString(nil, "OVERLAY")
    T.Font(c.dNoHunters, 10, T.C.muted)
    c.dNoHunters:SetPoint("TOPLEFT", 12, -104)
    c.dNoHunters:SetPoint("RIGHT", -12, 0)
    c.dNoHunters:SetJustifyH("LEFT")

    -- 2-column grid of up to 10 hunter slots inside the drawer
    c.dHunterRows = {}
    for idx = 1, 10 do
        local row = CreateFrame("Frame", nil, c.drawer)
        row:SetSize(292, 20)
        local col = (idx - 1) % 2
        local rIdx = math.floor((idx - 1) / 2)
        row:SetPoint("TOPLEFT", 12 + col * 300, -104 - rIdx * 22)
        row.left = row:CreateFontString(nil, "OVERLAY")
        T.Font(row.left, 10, T.C.ivory)
        row.left:SetPoint("LEFT", 0, 0)
        row.left:SetWidth(196)
        row.left:SetJustifyH("LEFT")
        row.left:SetWordWrap(false)

        row.right = row:CreateFontString(nil, "OVERLAY")
        T.Font(row.right, 9, T.C.emerald)
        row.right:SetPoint("RIGHT", 0, 0)
        row.right:SetJustifyH("RIGHT")
        row:Hide()
        c.dHunterRows[idx] = row
    end

    -- ==================== COMPLETED CARD: UNPAID PAYOUT WARNING BANNER ====================
    c.payWarnBar = CreateFrame("Frame", nil, c)
    c.payWarnBar:SetHeight(52)
    c.payWarnBar:SetPoint("TOPLEFT", 12, -CARD_H + 2)
    c.payWarnBar:SetPoint("TOPRIGHT", -12, -CARD_H + 2)
    T.Box(c.payWarnBar, { 0.34, 0.08, 0.09, 0.96 }, T.C.crimson, T.C.goldBright)

    c.payWarnAccent = c.payWarnBar:CreateTexture(nil, "ARTWORK")
    c.payWarnAccent:SetWidth(4)
    c.payWarnAccent:SetPoint("TOPLEFT", 1, -1)
    c.payWarnAccent:SetPoint("BOTTOMLEFT", 1, 1)
    c.payWarnAccent:SetColorTexture(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)

    c.payWarnBadge = CreateFrame("Frame", nil, c.payWarnBar)
    c.payWarnBadge:SetSize(30, 30)
    c.payWarnBadge:SetPoint("LEFT", 10, 0)
    T.Box(c.payWarnBadge, { 0.56, 0.14, 0.14, 1 }, T.C.goldBright)
    c.payWarnBang = c.payWarnBadge:CreateFontString(nil, "OVERLAY")
    T.Font(c.payWarnBang, 16, T.C.goldBright, "OUTLINE")
    c.payWarnBang:SetPoint("CENTER", 0, 0)
    c.payWarnBang:SetText("!")

    c.payWarnHdr = c.payWarnBar:CreateFontString(nil, "OVERLAY")
    T.Font(c.payWarnHdr, 10, T.C.goldBright, "OUTLINE")
    c.payWarnHdr:SetPoint("TOPLEFT", c.payWarnBadge, "TOPRIGHT", 10, -1)
    c.payWarnHdr:SetWidth(420)
    c.payWarnHdr:SetJustifyH("LEFT")
    c.payWarnHdr:SetWordWrap(false)

    c.payWarnBody = c.payWarnBar:CreateFontString(nil, "OVERLAY")
    T.Font(c.payWarnBody, 10, T.C.ivory)
    c.payWarnBody:SetPoint("TOPLEFT", c.payWarnHdr, "BOTTOMLEFT", 0, -4)
    c.payWarnBody:SetWidth(420)
    c.payWarnBody:SetJustifyH("LEFT")
    c.payWarnBody:SetWordWrap(false)

    c.payWarnBtn = T.Button(c.payWarnBar, "Pay Now", 118, 30, "gold")
    c.payWarnBtn:SetPoint("RIGHT", -10, 0)

    -- Subtle animated border pulse so unpaid gold bounties are impossible to miss!
    c.payWarnBar._pulseT = 0
    c.payWarnBar:SetScript("OnUpdate", function(self, elapsed)
        self._pulseT = self._pulseT + elapsed
        local a = 0.55 + 0.45 * math.sin(self._pulseT * 4.2)
        if self._edges then
            self._edges[1]:SetColorTexture(1.0, 0.84, 0.42, a)
            self._edges[2]:SetColorTexture(0.90, 0.24, 0.24, a)
        end
    end)
    c.payWarnBar:Hide()

    -- ==================== COMPLETED CARD: EYE-CATCHING KILL SCREENSHOT CTA BAR ====================
    c.proofCtaBar = CreateFrame("Frame", nil, c)
    c.proofCtaBar:SetHeight(52)
    c.proofCtaBar:SetPoint("TOPLEFT", 12, -CARD_H + 2)
    c.proofCtaBar:SetPoint("TOPRIGHT", -12, -CARD_H + 2)
    T.Box(c.proofCtaBar, { 0.06, 0.14, 0.12, 0.96 }, T.C.emerald, T.C.goldBright)

    c.proofCtaAccent = c.proofCtaBar:CreateTexture(nil, "ARTWORK")
    c.proofCtaAccent:SetWidth(4)
    c.proofCtaAccent:SetPoint("TOPLEFT", 1, -1)
    c.proofCtaAccent:SetPoint("BOTTOMLEFT", 1, 1)
    c.proofCtaAccent:SetColorTexture(T.C.emerald[1], T.C.emerald[2], T.C.emerald[3], 1)

    c.proofCtaIcon = c.proofCtaBar:CreateTexture(nil, "ARTWORK")
    c.proofCtaIcon:SetSize(30, 30)
    c.proofCtaIcon:SetPoint("LEFT", 10, 0)
    c.proofCtaIcon:SetTexture(BM.MEDIA .. "emblem")

    c.proofCtaTitle = c.proofCtaBar:CreateFontString(nil, "OVERLAY")
    T.Font(c.proofCtaTitle, 10, T.C.goldBright, "OUTLINE")
    c.proofCtaTitle:SetPoint("TOPLEFT", c.proofCtaIcon, "TOPRIGHT", 10, -1)
    c.proofCtaTitle:SetWidth(356)
    c.proofCtaTitle:SetJustifyH("LEFT")
    c.proofCtaTitle:SetWordWrap(false)

    c.proofCtaSub = c.proofCtaBar:CreateFontString(nil, "OVERLAY")
    T.Font(c.proofCtaSub, 9, T.C.ivory)
    c.proofCtaSub:SetPoint("TOPLEFT", c.proofCtaTitle, "BOTTOMLEFT", 0, -4)
    c.proofCtaSub:SetWidth(356)
    c.proofCtaSub:SetJustifyH("LEFT")
    c.proofCtaSub:SetWordWrap(false)

    c.proofCtaBtn = T.Button(c.proofCtaBar, "VIEW KILL SCREENSHOT", 214, 34, "gold")
    c.proofCtaBtn:SetPoint("RIGHT", -10, 0)
    c.proofCtaBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    c.proofCtaBtn._pulseT = 0
    c.proofCtaBtn:SetScript("OnUpdate", function(self, elapsed)
        self._pulseT = self._pulseT + elapsed
        local glow = 0.65 + 0.35 * math.sin(self._pulseT * 3.4)
        if self._edges and not self._opening then
            for i = 1, 4 do
                self._edges[i]:SetColorTexture(1.0, 0.85 * glow + 0.15, 0.42 * glow + 0.12, 1)
            end
        end
    end)

    c.proofCtaBar:Hide()

    c.drawer:Hide()
    cardPool[idx] = c
    return c
end

local function PopulateCard(card, data)
    card._data = data
    local now = time()
    local curZone, curMap = BM.CurrentZone()
    local sameZone = BM.IsSameZone(data, curZone, curMap)
    local pot, backers = BM.TotalPot(data)
    local me = BM.Me()
    local isMine = me and BM.SamePlayer(data.poster, me)
    local isHunter = me and data.doneBy and BM.SamePlayer(data.doneBy, me)
    local isFriendly = (data.side == "friendly")
    local activeHunters, hunterCount = BM.ActiveHunters(data, now)
    local myJob = me and BM.GetMyJob(data, me) or nil
    local iHaveJob = me and BM.HasActiveJob(data, me, now) or false
    local retryLeft = me and BM.JobRetryLeft(data, me, now) or 0

    -- Strip color by state & faction
    if data.state == "p" or data.state == "d" then
        card.strip:SetColorTexture(T.C.emerald[1], T.C.emerald[2], T.C.emerald[3], 1)
    elseif data.state == "x" or data.state == "e" then
        card.strip:SetColorTexture(T.C.dim[1], T.C.dim[2], T.C.dim[3], 1)
    elseif isFriendly then
        card.strip:SetColorTexture(T.C.violet[1], T.C.violet[2], T.C.violet[3], 1)
    elseif pot >= 10 * 10000 then
        card.strip:SetColorTexture(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
    else
        card.strip:SetColorTexture(T.C.crimson[1], T.C.crimson[2], T.C.crimson[3], 1)
    end

    card.avatar:SetClass(data.class, data.level)
    card.name:SetText(BM.ColorName(data.target, data.class))

    local clsTxt = data.class and BM.CLASSES[data.class] or ""
    local raceTxt = data.race and (data.race .. " ") or ""
    card.meta:SetText(raceTxt .. clsTxt)
    if card.onlineBtn then
        if data.state == "o" then
            ApplyOnlineBadge(card.onlineBtn, data.target, data.guid, data.side, data)
        else
            card.onlineBtn:Hide()
        end
    end

    -- Faction side pill + Hunter slots (0/10 .. FULL 10/10)
    if isFriendly then
        card.sidePill:SetPill(BM.L("TAG_SAME_FACTION"), T.C.violetSoft, T.C.violet, T.C.violet)
    else
        card.sidePill:SetPill(BM.L("TAG_ENEMY"), T.C.crimsonSoft, T.C.ivory, T.C.crimson)
    end

    if data.state == "o" then
        if hunterCount >= BM.MAX_HUNTERS then
            card.hunterPill:SetPill(BM.L("PILL_FULL_10"), T.C.crimsonSoft, T.C.crimson, T.C.crimson)
        elseif iHaveJob then
            local remM = math.max(1, math.ceil(((myJob.expiresAt or now) - now) / 60))
            card.hunterPill:SetPill(BM.L("BTN_ACTIVE_TIME", remM) .. (" (%d/10)"):format(hunterCount), T.C.emeraldSoft, T.C.emerald, T.C.emerald)
        else
            card.hunterPill:SetPill(BM.L("PILL_HUNTERS", hunterCount), T.C.inset, T.C.goldBright, T.C.goldDim)
        end
        card.hunterPill:Show()
    else
        card.hunterPill:Hide()
    end

    -- Re-anchor zonePill & seenPill dynamically so Row 2 NEVER collides with goldPlate!
    -- For OPEN bounties (even when the player previously failed/timed out), ALWAYS keep the target's zone visible!
    local isClosedSpecial = (data.state ~= "o")
    local isOpenFailed = (data.state == "o") and (myJob and myJob.state == "failed_timeout")
    card.zonePill:ClearAllPoints()
    if card.hunterPill:IsShown() then
        card.zonePill:SetPoint("LEFT", card.hunterPill, "RIGHT", 6, 0)
    else
        card.zonePill:SetPoint("LEFT", card.sidePill, "RIGHT", 6, 0)
    end

    local zLabel = (data.seen and data.seen.zone and data.seen.zone ~= "") and data.seen.zone
        or ((data.zone and data.zone ~= "") and data.zone or "Global")
    if isClosedSpecial then
        -- Give full Row-2 space to Payout / Claimed / Mail Transit pill on closed bounties (zone is in expanded drawer)
        card.zonePill:Hide()
        card.seenPill:ClearAllPoints()
        card.seenPill:SetPoint("LEFT", card.hunterPill:IsShown() and card.hunterPill or card.sidePill, "RIGHT", 6, 0)
    else
        if sameZone and data.state == "o" then
            card.zonePill:SetPill("• " .. zLabel, T.C.emeraldSoft, T.C.emerald, T.C.emerald)
        else
            card.zonePill:SetPill(zLabel, T.C.inset, T.C.muted, T.C.border)
        end
        card.zonePill:Show()
        card.seenPill:ClearAllPoints()
        card.seenPill:SetPoint("LEFT", card.zonePill, "RIGHT", 6, 0)
        card.seenPill:Hide()
    end

    -- State, Failure Reason, or Payout pill
    if myJob and myJob.state == "failed_claimed" then
        card.seenPill:SetPill(BM.L("PILL_FAILED_CLAIMED", BM.ShortDisplay(myJob.failBy or data.doneBy or "?")), T.C.crimsonSoft, T.C.crimson, T.C.crimson)
        card.seenPill:Show()
    elseif isOpenFailed then
        card.seenPill:SetPill(BM.L("PILL_FAILED_TIMEOUT"), T.C.crimsonSoft, T.C.crimson, T.C.crimson)
        -- If full failure text + zone would collide with goldPlate on the right, use compact tag so BOTH fit cleanly!
        local availW = (card:GetWidth() or 680) - 256
        local usedW = (card.sidePill:GetWidth() or 52)
            + (card.hunterPill:IsShown() and ((card.hunterPill:GetWidth() or 120) + 6) or 0)
            + (card.zonePill:GetWidth() or 90) + 6
            + (card.seenPill:GetWidth() or 140) + 6
        if usedW > availW then
            local compactFail = (BM.GetLang and BM.GetLang() == "tr") and "BAŞARISIZ (1s)" or "FAILED (1h)"
            card.seenPill:SetPill(compactFail, T.C.crimsonSoft, T.C.crimson, T.C.crimson)
        end
        card.seenPill:Show()
    elseif data.state == "d" then
        if isHunter and pot > 0 then
            local rem = (data.doneAt or now) + BM.OWED_LOCK - now
            if rem > 0 then
                card.seenPill:SetPill(BM.L("PILL_WAIT_PAY", BM.TimeLeft((data.doneAt or now) + BM.OWED_LOCK)), T.C.inset, T.C.goldBright, T.C.gold)
            else
                card.seenPill:SetPill(BM.L("PILL_PAY_OVERDUE"), T.C.crimsonSoft, T.C.crimson, T.C.crimson)
            end
        else
            card.seenPill:SetPill("CLAIMED • " .. BM.ShortDisplay(data.doneBy), T.C.emeraldSoft, T.C.emerald, T.C.emerald)
        end
        card.seenPill:Show()
    elseif data.state == "p" then
        if isHunter and pot > 0 then
            if data.verified == "r" then
                card.seenPill:SetPill(BM.L("PILL_PAID_VERIFIED"), T.C.emeraldSoft, T.C.goldBright, T.C.gold)
            else
                local mailRem = ((data.paidAt or data.closedAt or now) + 3600) - now
                if mailRem > 0 then
                    card.seenPill:SetPill(BM.L("PILL_MAIL_TRANSIT", math.max(1, math.ceil(mailRem / 60))), T.C.emeraldSoft, T.C.emerald, T.C.emerald)
                else
                    card.seenPill:SetPill(BM.L("PILL_IN_MAILBOX"), T.C.emeraldSoft, T.C.goldBright, T.C.emerald)
                end
            end
        else
            card.seenPill:SetPill("RESOLVED • " .. BM.ShortDisplay(data.doneBy or data.poster), T.C.emeraldSoft, T.C.goldBright, T.C.goldDim)
        end
        card.seenPill:Show()
    elseif data.state == "x" then
        card.seenPill:SetPill("WITHDRAWN", T.C.inset, T.C.dim, T.C.border)
        card.seenPill:Show()
    elseif data.state == "e" then
        card.seenPill:SetPill("EXPIRED", T.C.inset, T.C.dim, T.C.border)
        card.seenPill:Show()
    end

    if data.note and data.note ~= "" then
        card.quote:SetText('"' .. data.note .. '"')
        card.quote:SetTextColor(0.90, 0.86, 0.76, 1)
    else
        card.quote:SetText("No additional intel provided.")
        card.quote:SetTextColor(0.45, 0.42, 0.50, 1)
    end

    local backerStr = backers > 0 and ("  •  |cFFF2CE74+" .. backers .. " backer" .. (backers == 1 and "" or "s") .. "|r") or ""
    local rep = BM.PosterReputation(data.poster)
    local pRepScore = BM.PlayerReputation(data.poster)
    local pStrikes = BM.StrikeCount(data.poster)
    local repStr = ""
    if BM.IsBanned(data.poster) then
        repStr = "  •  |cFFE5484D[BANNED]|r"
    elseif pStrikes >= 1 or rep.overdue > 0 or rep.disputed > 0 then
        repStr = ("  •  |cFFE5484D[!] Strike %d/2|r"):format(math.max(1, pStrikes))
    elseif pRepScore > 0 then
        local rankName = BM.ReputationRank(pRepScore, data.poster)
        repStr = ("  •  |cFF38B27A[%s • %d Rep]|r"):format(rankName, pRepScore)
    elseif rep.verified > 0 then
        repStr = ("  •  |cFF38B27A[Verified Payer: %d]|r"):format(rep.verified)
    elseif rep.paid > 0 then
        repStr = ("  •  |cFF38B27A[Paid: %d]|r"):format(rep.paid)
    end
    local timeStr = (data.state == "o" and data.expires and data.expires > 0)
        and BM.TimeLeft(data.expires)
        or BM.TimeAgo((data.state == "o" and data.created) or data.closedAt or data.doneAt or data.created)
    local hunterNamesStr = ""
    if isMine and data.state == "o" and hunterCount > 0 then
        local names = {}
        for idx = 1, math.min(hunterCount, 3) do
            names[#names + 1] = BM.ShortDisplay(activeHunters[idx].name)
        end
        local more = hunterCount > 3 and (" +" .. (hunterCount - 3)) or ""
        hunterNamesStr = "  •  |cFF38B27A" .. BM.L("PILL_HUNTERS", hunterCount) .. ": " .. table.concat(names, ", ") .. more .. "|r"
    end
    card.footer:SetText(("Posted by %s%s  •  %s%s%s"):format(BM.ShortDisplay(data.poster), repStr, timeStr, backerStr, hunterNamesStr))

    if isFriendly then
        card.goldLbl:SetText("SAME-FACTION MARK")
        card.goldVal:SetText("|cFFD088FF2x REP (+20)|r")
        T.SetBorderColor(card.goldPlate, T.C.violet, T.C.goldBright)
    else
        card.goldLbl:SetText(data.noPhoto and BM.L("PROOF_NO_PHOTO_TAG") or (backers > 0 and ("TOTAL POT (+" .. backers .. ")") or "BOUNTY REWARD"))
        card.goldVal:SetText(pot > 0 and BM.MoneyText(pot, true) or "|cFF38B27A2x REP (+20)|r")
        if pot >= 10 * 10000 then
            T.SetBorderColor(card.goldPlate, T.C.gold, T.C.goldBright)
        else
            T.SetBorderColor(card.goldPlate, T.C.goldDim, T.C.gold)
        end
    end

    card.btnPrimary:Show()
    card.btnPrimary:Enable()
    card.btnPrimary:SetAlpha(1)
    card.btnPrimary:SetStyle("dark")
    card.btnSecondary:Show()

    if data.state == "o" then
        if isMine then
            if BM.demoMode then
                card.btnPrimary:SetLabel(BM.L("BTN_SIM_KILL"))
                card.btnPrimary:SetScript("OnClick", function()
                    BM.PlaySFX("click")
                    local hunter = (activeHunters[1] and activeHunters[1].name) or "Lyra Dawn"
                    local zone = data.zone or BM.CurrentZone()
                    BM.FulfilContract(data, hunter, zone, false, { victimGUID = data.guid or "Player-DEMO-0001", killerLevel = 60, proofPhoto = true })
                    activeTab = "history"
                    BM.RefreshBoard()
                    if BM.Payout then
                        BM.Print(("(Demo) %s fulfilled YOUR bounty on %s! Switched to Completed tab — click VIEW KILL SCREENSHOT or Pay Now!"):format(
                            hunter, BM.ColorName(data.target, data.class)))
                    end
                end)
            else
                card.btnPrimary:SetLabel("Edit")
                card.btnPrimary:SetScript("OnClick", function()
                    BM.PlaySFX("click")
                    BM.OpenPostModal({
                        name = data.target, guid = data.guid, side = data.side, class = data.class,
                        race = data.race, level = data.level, reward = data.reward, note = data.note,
                    })
                end)
            end
            card.btnSecondary:SetLabel(BM.L("BTN_WITHDRAW"))
            card.btnSecondary:SetScript("OnClick", function()
                BM.PlaySFX("click")
                BM.WithdrawContract(data)
            end)
        elseif isFriendly then
            -- Same-faction mark viewed by another same-faction player: community warning only (no Take Job / no Hop Layer!)
            card.btnPrimary:Hide()
            card.btnSecondary:SetLabel(BM.L("BTN_WHISPER"))
            card.btnSecondary:SetScript("OnClick", function()
                BM.PlaySFX("click")
                OpenWhisper(data.poster)
            end)
        else
            -- Non-poster on an open enemy bounty: Take Job (max 10 hunters, 1h timer, 15m retry CD)
            if iHaveJob then
                if BM.demoMode then
                    card.btnPrimary:SetLabel(BM.L("BTN_SIM_KILL"))
                    card.btnPrimary:SetStyle("gold")
                    card.btnPrimary:SetScript("OnClick", function()
                        BM.PlaySFX("click")
                        local zone = data.zone or BM.CurrentZone()
                        BM.FulfilContract(data, me or "You", zone, true, { victimGUID = data.guid or "Player-DEMO-0001", killerLevel = 60, proofPhoto = true })
                        activeTab = "history"
                        BM.RefreshBoard()
                        local repGain = (BM.TotalPot(data) == 0) and BM.REP_DOUBLE or BM.REP_KILL
                        BM.Print(("|cFF38B27A(Demo) +%d Reputation!|r You fulfilled %s's bounty on %s."):format(
                            repGain, BM.ShortDisplay(data.poster), BM.ColorName(data.target, data.class)))
                    end)
                else
                    local remM = math.max(1, math.ceil(((myJob.expiresAt or now) - now) / 60))
                    card.btnPrimary:SetLabel(BM.L("BTN_ACTIVE_TIME", remM))
                    card.btnPrimary:SetColors(
                        { T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], 0.95 },
                        { T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], 0.95 },
                        T.C.emerald,
                        T.C.ivory
                    )
                    card.btnPrimary:Disable()
                    card.btnPrimary:SetScript("OnClick", nil)
                end
            elseif retryLeft > 0 then
                local cdM = math.max(1, math.ceil(retryLeft / 60))
                card.btnPrimary:SetLabel(BM.L("BTN_RETRY_CD", cdM))
                card.btnPrimary:Disable()
                card.btnPrimary:SetAlpha(0.65)
                card.btnPrimary:SetScript("OnClick", nil)
            elseif hunterCount >= BM.MAX_HUNTERS then
                card.btnPrimary:SetLabel(BM.L("BTN_FULL_10"))
                card.btnPrimary:SetColors(
                    { T.C.crimsonSoft[1], T.C.crimsonSoft[2], T.C.crimsonSoft[3], 0.85 },
                    { T.C.crimsonSoft[1], T.C.crimsonSoft[2], T.C.crimsonSoft[3], 0.85 },
                    T.C.crimson,
                    T.C.ivory
                )
                card.btnPrimary:Disable()
                card.btnPrimary:SetAlpha(0.75)
                card.btnPrimary:SetScript("OnClick", nil)
            else
                card.btnPrimary:SetLabel(BM.L("BTN_TAKE_JOB"))
                card.btnPrimary:SetStyle("gold")
                card.btnPrimary:SetScript("OnClick", function()
                    BM.PlaySFX("click")
                    local ok, err = BM.TakeJob(data)
                    if ok then
                        BM.Print(BM.L("MSG_JOB_TAKEN", BM.ColorName(data.target, data.class)))
                        BM.RefreshBoard()
                    elseif err then
                        BM.Print("|cFFE5484D" .. tostring(err) .. "|r")
                    end
                end)
            end

            if isFriendly then
                card.btnSecondary:SetLabel(BM.L("BTN_WHISPER"))
                card.btnSecondary:SetScript("OnClick", function()
                    BM.PlaySFX("click")
                    OpenWhisper(data.poster)
                end)
            else
                card.btnSecondary:SetLabel(BM.L("BTN_POT"))
                card.btnSecondary:SetScript("OnClick", function()
                    BM.PlaySFX("click")
                    BM.OpenPotModal(data)
                end)
            end
        end
    elseif data.state == "d" then
        if isMine then
            -- No manual Mark Paid bypass! Payments are verified automatically via Mailbox or Trade.
            card.btnPrimary:SetLabel(BM.L("BTN_PAY_NOW"))
            card.btnPrimary:SetStyle("gold")
            card.btnPrimary:SetScript("OnClick", function()
                BM.PlaySFX("click")
                if BM.Payout and BM.Payout.TogglePreview then
                    BM.Payout.TogglePreview()
                end
                BM.Print("Open any Mailbox in-game to send gold in 1 click (marked PAID automatically on send!).")
            end)
            card.btnSecondary:SetLabel(BM.L("BTN_WHISPER"))
            card.btnSecondary:SetScript("OnClick", function()
                BM.PlaySFX("click")
                OpenWhisper(data.doneBy)
            end)
        elseif isHunter then
            if BM.demoMode and pot > 0 then
                card.btnPrimary:SetLabel(BM.L("BTN_SIM_PAY"))
                card.btnPrimary:SetStyle("emerald")
                card.btnPrimary:SetScript("OnClick", function()
                    BM.PlaySFX("claim")
                    data.state = "p"
                    data.paidAt = time()
                    data.closedAt = data.closedAt or data.paidAt
                    BM.Fire("PAYOUT_SENT", data)
                    BM.RefreshBoard()
                end)
            else
                card.btnPrimary:SetLabel("Announce")
                card.btnPrimary:SetScript("OnClick", function()
                    BM.PlaySFX("click")
                    if BM.Sync then
                        local ok, info = BM.Sync.SendToBountyChannel(BM.Sync.FormatChannelClaim(data))
                        if ok then BM.Print("Claim announced in " .. tostring(info or "#BountyMaster") .. ".")
                        elseif info then BM.Print(info) end
                    end
                end)
            end
            card.btnSecondary:SetLabel("Whisper")
            card.btnSecondary:SetScript("OnClick", function()
                BM.PlaySFX("click")
                OpenWhisper(data.poster)
            end)
        else
            card.btnPrimary:Hide()
            card.btnSecondary:SetLabel("Whisper")
            card.btnSecondary:SetScript("OnClick", function()
                BM.PlaySFX("click")
                OpenWhisper(data.doneBy or data.poster)
            end)
        end
    else
        card.btnPrimary:Hide()
        card.btnSecondary:Hide()
    end

    -- ==================== LAYER BADGE / 1-CLICK HOP TO POSTER/SPOTTER LAYER ====================
    local tLid, tLnum = 0, 0
    if BM.ContractLayer then tLid, tLnum = BM.ContractLayer(data) end
    local tLayerLabel = BM.FormatLayerLabel and BM.FormatLayerLabel(tLid, tLnum) or nil
    local onSameLayer = BM.IsOnSameLayer and BM.IsOnSameLayer(data) or false
    local hopHosts = (data.state == "o" and not isMine and not isFriendly and BM.Sync and BM.Sync.FindScoutsForContract) and BM.Sync.FindScoutsForContract(data) or {}

    if data.state == "o" and not isMine and not isFriendly and #hopHosts > 0 then
        if sameZone then
            local firstRole = hopHosts[1].role
            local btnLbl = (firstRole == "poster" or firstRole == "spotter")
                and BM.L("BTN_HOP_HOST")
                or BM.L("BTN_HOP_LAYER", tLayerLabel or "Layer")
            card.hopBtn:SetLabel(btnLbl)
            card.hopBtn:SetColors(
                { 0.11, 0.17, 0.28, 0.95 },
                { 0.16, 0.25, 0.40, 1.00 },
                { 0.35, 0.68, 0.96, 1 },
                { 0.68, 0.88, 1.0, 1 }
            )
        else
            card.hopBtn:SetLabel(BM.L("BTN_HOP_GO_ZONE"))
            card.hopBtn:SetColors(
                { 0.22, 0.16, 0.08, 0.92 },
                { 0.30, 0.22, 0.11, 1.00 },
                T.C.goldDim,
                T.C.goldBright
            )
        end
        card.hopBtn:SetScript("OnClick", function()
            BM.PlaySFX("click")
            if BM.Sync and BM.Sync.RequestLayerHop then
                BM.Sync.RequestLayerHop(data)
            end
        end)
        card.hopBtn:Show()
    elseif data.state == "o" and onSameLayer and tLayerLabel then
        card.hopBtn:SetLabel(BM.L("PILL_SAME_LAYER"))
        card.hopBtn:SetColors(
            { T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], 0.95 },
            { 0.14, 0.42, 0.29, 1.00 },
            T.C.emerald,
            T.C.emerald
        )
        card.hopBtn:SetScript("OnClick", function()
            BM.PlaySFX("click")
            BM.Print("|cFF38B27ATarget is on your current layer!|r")
        end)
        card.hopBtn:Show()
    else
        card.hopBtn:Hide()
    end

    -- ==================== COMPLETED CARD ACTION BARS (ALWAYS VISIBLE!) ====================
    local baseH = CARD_H
    local isCompleted = (data.state == "d" or data.state == "p")
    local showPayWarn = (data.state == "d") and isMine and ((data.reward or 0) > 0)

    if showPayWarn then
        card.payWarnBar:ClearAllPoints()
        card.payWarnBar:SetPoint("TOPLEFT", 12, -baseH + 2)
        card.payWarnBar:SetPoint("TOPRIGHT", -12, -baseH + 2)

        local lockAt = (data.doneAt or now) + (BM.OWED_LOCK or (3 * BM.DAY))
        local rem = lockAt - now
        local owedMoney = BM.MoneyPlain(data.reward or pot)
        local hunterDisp = BM.ShortDisplay(data.doneBy or "Bounty Hunter")

        card.payWarnHdr:SetText(BM.L("PAYOUT_WARN_HDR"))
        if rem <= 0 then
            card.payWarnBody:SetText(BM.L("PAYOUT_WARN_OVERDUE", owedMoney, hunterDisp))
        else
            card.payWarnBody:SetText(BM.L("PAYOUT_WARN_BODY", owedMoney, hunterDisp, BM.TimeLeft(lockAt)))
        end
        card.payWarnBtn:SetLabel(BM.L("BTN_PAY_NOW"))
        card.payWarnBtn:SetScript("OnClick", function()
            BM.PlaySFX("click")
            if BM.Payout and BM.Payout.TogglePreview then
                BM.Payout.TogglePreview()
            end
            BM.Print("Open any Mailbox in-game to send gold in 1 click (marked PAID automatically on send!).")
        end)
        card.payWarnBar:Show()
        baseH = baseH + 58
    else
        card.payWarnBar:Hide()
    end

    if isCompleted then
        card.proofCtaBar:ClearAllPoints()
        card.proofCtaBar:SetPoint("TOPLEFT", 12, -baseH + 2)
        card.proofCtaBar:SetPoint("TOPRIGHT", -12, -baseH + 2)

        local hasProof = BM.HasProofPhoto and BM.HasProofPhoto(data)
        if hasProof then
            T.Box(card.proofCtaBar, { 0.06, 0.14, 0.12, 0.96 }, T.C.emerald, T.C.goldBright)
            card.proofCtaAccent:SetColorTexture(T.C.emerald[1], T.C.emerald[2], T.C.emerald[3], 1)
            card.proofCtaTitle:SetText(BM.L("PROOF_CTA_TITLE"))
            card.proofCtaTitle:SetTextColor(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
            card.proofCtaSub:SetText(BM.L("PROOF_CTA_HINT"))
            card.proofCtaSub:SetTextColor(T.C.ivory[1], T.C.ivory[2], T.C.ivory[3], 1)

            local proofPayload = {
                key = data.key,
                target = data.target,
                hunter = data.doneBy or data.poster,
                doneBy = data.doneBy or data.poster,
                zone = data.doneZone or data.zone or zLabel,
                reward = pot,
                at = data.doneAt or data.closedAt or now,
            }

            card.proofCtaBtn._opening = false
            card.proofCtaBtn:SetLabel(BM.L("BTN_VIEW_PROOF"))
            card.proofCtaBtn._bg:SetColorTexture(card.proofCtaBtn._bgIdle[1], card.proofCtaBtn._bgIdle[2], card.proofCtaBtn._bgIdle[3], card.proofCtaBtn._bgIdle[4])
            card.proofCtaBtn:SetScript("OnClick", function(self, mouseBtn)
                local useFallback = (mouseBtn == "RightButton")
                if BM.OpenProofInCompanion then
                    local ok, mode = BM.OpenProofInCompanion(proofPayload, useFallback)
                    if ok and mode == "oneclick" then
                        self._opening = true
                        self:SetLabel(BM.L("BTN_VIEW_PROOF_OPEN"))
                        self._bg:SetColorTexture(T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], 1)
                        T.SetBorderColor(self, T.C.emerald)
                        C_Timer.After(1.8, function()
                            if self then
                                self._opening = false
                                self:SetLabel(BM.L("BTN_VIEW_PROOF"))
                                self._bg:SetColorTexture(self._bgIdle[1], self._bgIdle[2], self._bgIdle[3], self._bgIdle[4])
                                T.SetBorderColor(self, self._border)
                            end
                        end)
                    end
                end
            end)
            card.proofCtaBtn:Show()
        else
            T.Box(card.proofCtaBar, T.C.inset, T.C.border)
            card.proofCtaAccent:SetColorTexture(T.C.dim[1], T.C.dim[2], T.C.dim[3], 1)
            card.proofCtaTitle:SetText(BM.L("PROOF_NO_PHOTO_TAG"))
            card.proofCtaTitle:SetTextColor(T.C.muted[1], T.C.muted[2], T.C.muted[3], 1)
            card.proofCtaSub:SetText(BM.L("PROOF_NO_PHOTO_BAR"))
            card.proofCtaSub:SetTextColor(T.C.dim[1], T.C.dim[2], T.C.dim[3], 1)
            card.proofCtaBtn:Hide()
        end
        card.proofCtaBar:Show()
        baseH = baseH + 58
    else
        card.proofCtaBar:Hide()
    end

    -- ==================== POPULATE ACCORDION DETAILS DRAWER ====================
    local isExpanded = (expandedKey ~= nil and expandedKey == data.key)
    card.expandLbl:SetText(isExpanded and BM.L("CARD_DETAILS_CLOSE") or BM.L("CARD_DETAILS_OPEN"))
    if isExpanded then
        card.drawer:ClearAllPoints()
        card.drawer:SetPoint("TOPLEFT", 12, -baseH + 2)
        card.drawer:SetPoint("TOPRIGHT", -12, -baseH + 2)
        card.dIntelHdr:SetText(BM.L("DRAWER_INTEL_HDR"))
        local fullNote = (data.note and data.note ~= "") and ('"' .. data.note .. '"') or "No additional intel note."
        card.dIntelBody:SetText(fullNote)

        local spotTxt
        if data.seen and data.seen.t then
            local where = (data.seen.sub and data.seen.sub ~= "") and data.seen.sub or (data.seen.zone or zLabel)
            local coords = (data.seen.x and data.seen.y) and (" (%d,%d)"):format(math.floor(data.seen.x / 10), math.floor(data.seen.y / 10)) or ""
            spotTxt = BM.L("DRAWER_SPOTTED", where .. coords, BM.TimeAgo(data.seen.t), BM.ShortDisplay(data.seen.by or "Bounty Hunter"))
        else
            spotTxt = BM.L("DRAWER_NOT_SPOTTED", zLabel)
        end
        local metaParts = { spotTxt }
        if tLayerLabel then
            metaParts[#metaParts + 1] = onSameLayer and ("|cFF38B27A[" .. BM.L("PILL_SAME_LAYER") .. ": " .. tLayerLabel .. "]|r") or ("|cFF7AC0FF[" .. tLayerLabel .. "]|r")
        end
        if data.guid and data.guid:find("^Player%-") then
            metaParts[#metaParts + 1] = BM.L("DRAWER_GUID_OK")
        end
        if backers > 0 and type(data.pot) == "table" then
            local bList = {}
            for bn, bamt in pairs(data.pot) do
                if (tonumber(bamt) or 0) > 0 then
                    bList[#bList + 1] = BM.ShortDisplay(bn) .. " (" .. BM.MoneyPlain(bamt) .. ")"
                end
            end
            if #bList > 0 then
                metaParts[#metaParts + 1] = BM.L("DRAWER_BACKERS", table.concat(bList, ", "))
            end
        end
        card.dMetaLine:SetText(table.concat(metaParts, "  •  "))

        local allH = {}
        if type(data.hunters) == "table" then
            for _, h in pairs(data.hunters) do
                if type(h) == "table" and h.name then
                    allH[#allH + 1] = h
                end
            end
        end
        table.sort(allH, function(a, b)
            local ra = (a.state == "won" and 0) or (a.state == "active" and 1) or 2
            local rb = (b.state == "won" and 0) or (b.state == "active" and 1) or 2
            if ra ~= rb then return ra < rb end
            return (a.takenAt or 0) < (b.takenAt or 0)
        end)

        card.dHuntersHdr:SetText(BM.L("DRAWER_HUNTERS_HDR", hunterCount))
        for idx = 1, 10 do card.dHunterRows[idx]:Hide() end

        local shownRows = math.min(#allH, 10)
        if shownRows == 0 then
            card.dNoHunters:SetText(BM.L("DRAWER_NO_HUNTERS"))
            card.dNoHunters:Show()
        else
            card.dNoHunters:Hide()
            for idx = 1, shownRows do
                local h = allH[idx]
                local row = card.dHunterRows[idx]
                local clsTxt = (h.class and BM.CLASSES[h.class]) and (" " .. BM.CLASSES[h.class]) or ""
                local lvlTxt = (h.level and h.level > 0) and (" L" .. h.level) or ""
                row.left:SetText(("%d. %s|cFF9A92A6%s%s|r"):format(idx, BM.ColorName(h.name, h.class), lvlTxt, clsTxt))
                if h.state == "active" and (h.expiresAt or 0) > now then
                    local mins = math.max(1, math.ceil((h.expiresAt - now) / 60))
                    row.right:SetText(BM.L("DRAWER_HUNTER_LEFT", mins))
                    row.right:SetTextColor(T.C.emerald[1], T.C.emerald[2], T.C.emerald[3], 1)
                elseif h.state == "won" then
                    row.right:SetText(BM.L("DRAWER_HUNTER_WON"))
                    row.right:SetTextColor(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
                elseif h.state == "failed_timeout" then
                    row.right:SetText(BM.L("DRAWER_HUNTER_TIME"))
                    row.right:SetTextColor(T.C.crimson[1], T.C.crimson[2], T.C.crimson[3], 1)
                else
                    row.right:SetText(BM.L("DRAWER_HUNTER_CLAIM"))
                    row.right:SetTextColor(T.C.crimson[1], T.C.crimson[2], T.C.crimson[3], 1)
                end
                row:Show()
            end
        end

        local gridRows = math.max(1, math.ceil(shownRows / 2))
        local drawerH = 116 + gridRows * 22

        card.drawer:SetHeight(drawerH)
        card.drawer:Show()
        card:SetHeight(baseH + drawerH + 10)
        return baseH + drawerH + 10
    else
        card.drawer:Hide()
        card:SetHeight(baseH)
        return baseH
    end
end

-- ---------------------------------------------------------------------------
-- Global Reputation Leaderboard Row Builder (recycled pool)
-- ---------------------------------------------------------------------------
local function AcquireLeaderRow(parent, idx)
    local r = lbPool[idx]
    if r then return r end

    r = CreateFrame("Frame", nil, parent)
    r:SetHeight(LB_ROW_H)
    T.SkinTexture(r, "card_parchment", T.C.goldDim, T.C.gold)

    r.rankBox = CreateFrame("Frame", nil, r)
    r.rankBox:SetSize(38, 38)
    r.rankBox:SetPoint("LEFT", 12, 0)
    T.Box(r.rankBox, T.C.rail, T.C.gold)

    r.rankText = r.rankBox:CreateFontString(nil, "OVERLAY")
    T.Font(r.rankText, 15, T.C.goldBright, "OUTLINE")
    r.rankText:SetPoint("CENTER", 0, 0)

    r.avatar = T.ClassAvatar(r, 44)
    r.avatar:SetPoint("LEFT", r.rankBox, "RIGHT", 10, 0)

    r.name = r:CreateFontString(nil, "OVERLAY")
    T.Font(r.name, 14, T.C.ivory, "OUTLINE")
    r.name:SetPoint("TOPLEFT", r.avatar, "TOPRIGHT", 10, -4)

    r.tierPill = T.Pill(r, "Initiate", T.C.inset, T.C.goldBright, T.C.goldDim)
    r.tierPill:SetPoint("LEFT", r.name, "RIGHT", 8, 0)

    r.stats = r:CreateFontString(nil, "OVERLAY")
    T.Font(r.stats, 10, T.C.muted)
    r.stats:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -5)

    r.repPlate = CreateFrame("Frame", nil, r)
    r.repPlate:SetSize(134, 50)
    r.repPlate:SetPoint("RIGHT", -12, 0)
    T.Box(r.repPlate, T.C.rail, T.C.goldDim, T.C.gold)

    r.repLbl = r.repPlate:CreateFontString(nil, "OVERLAY")
    T.Font(r.repLbl, 8, T.C.muted)
    r.repLbl:SetPoint("TOP", 0, -5)
    r.repLbl:SetText("REPUTATION")

    r.repVal = r.repPlate:CreateFontString(nil, "OVERLAY")
    T.Font(r.repVal, 16, T.C.goldBright, "OUTLINE")
    r.repVal:SetPoint("BOTTOM", 0, 5)

    lbPool[idx] = r
    return r
end

local function PopulateLeaderRow(r, rankIdx, data)
    local isMe = BM.IsMe(data.name)
    r.rankText:SetText("#" .. rankIdx)
    if rankIdx == 1 then
        T.SetBorderColor(r.rankBox, T.C.goldBright, T.C.goldBright)
        r.rankText:SetTextColor(1.0, 0.85, 0.35, 1)
    elseif rankIdx == 2 then
        T.SetBorderColor(r.rankBox, { 0.80, 0.84, 0.90, 1 })
        r.rankText:SetTextColor(0.84, 0.88, 0.94, 1)
    elseif rankIdx == 3 then
        T.SetBorderColor(r.rankBox, { 0.82, 0.54, 0.32, 1 })
        r.rankText:SetTextColor(0.88, 0.60, 0.36, 1)
    else
        T.SetBorderColor(r.rankBox, T.C.border)
        r.rankText:SetTextColor(0.65, 0.62, 0.70, 1)
    end

    if isMe then
        T.SetBorderColor(r, T.C.emerald, T.C.goldBright)
    else
        T.SetBorderColor(r, T.C.goldDim, T.C.gold)
    end

    r.avatar:SetClass(data.class, data.level)
    r.name:SetText(BM.ColorName(data.name, data.class) .. (isMe and " |cFF38B27A(You)|r" or ""))

    local tierTitle, tierCol = BM.ReputationRank(data.rep, data.name)
    r.tierPill:SetPill(tierTitle, T.C.inset, tierCol, tierCol)

    r.stats:SetText(("Bounties: |cFFEFE8DA%d|r  •  2x Honor/Special: |cFFD088FF%d|r  •  Verified Payouts: |cFF38B27A%d|r"):format(
        data.kills or 0, data.doubleKills or 0, data.paid or 0
    ))

    r.repVal:SetText(tostring(data.rep or 0) .. " |cFFD4A84BRep|r")
end

-- ---------------------------------------------------------------------------
-- My Profile & Reputation View
-- ---------------------------------------------------------------------------
local function NextTierInfo(rep)
    rep = tonumber(rep) or 0
    if rep < 30  then return 0,   30,  "Trusted Bounty Hunter" end
    if rep < 80  then return 30,  80,  "Iron Vanguard" end
    if rep < 180 then return 80,  180, "Shadow Warden" end
    if rep < 350 then return 180, 350, "Grand Bounty Master" end
    return 350, 350, "MAX RANK"
end

local function BuildProfilePane(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()

    -- Top Hero Profile Card
    p.hero = CreateFrame("Frame", nil, p)
    p.hero:SetHeight(160)
    p.hero:SetPoint("TOPLEFT", 16, -14)
    p.hero:SetPoint("TOPRIGHT", -16, -14)
    T.SkinTexture(p.hero, "card_parchment", T.C.gold, T.C.goldBright)

    -- Ornate 86x86 live 3D portrait
    p.portBox = CreateFrame("Frame", nil, p.hero)
    p.portBox:SetSize(86, 86)
    p.portBox:SetPoint("TOPLEFT", 16, -16)

    p.portTex = p.portBox:CreateTexture(nil, "ARTWORK", nil, 1)
    p.portTex:SetSize(68, 68)
    p.portTex:SetPoint("CENTER")
    local mask = p.portBox:CreateMaskTexture()
    mask:SetTexture(T.PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(p.portTex)
    p.portTex:AddMaskTexture(mask)

    p.portRing = p.portBox:CreateTexture(nil, "OVERLAY")
    p.portRing:SetAllPoints()
    p.portRing:SetTexture(BM.MEDIA .. "wanted_frame")

    p.name = p.hero:CreateFontString(nil, "OVERLAY")
    T.Font(p.name, 19, T.C.ivory, "OUTLINE")
    p.name:SetPoint("TOPLEFT", p.portBox, "TOPRIGHT", 14, -4)

    p.sub = p.hero:CreateFontString(nil, "OVERLAY")
    T.Font(p.sub, 11, T.C.muted)
    p.sub:SetPoint("TOPLEFT", p.name, "BOTTOMLEFT", 0, -5)

    p.tierPill = T.Pill(p.hero, "Initiate", T.C.inset, T.C.goldBright, T.C.gold)
    p.tierPill:SetPoint("TOPLEFT", p.sub, "BOTTOMLEFT", 0, -9)

    p.standPill = T.Pill(p.hero, "Clean Standing", T.C.emeraldSoft, T.C.emerald, T.C.emerald)
    p.standPill:SetPoint("LEFT", p.tierPill, "RIGHT", 8, 0)

    -- Right side: Big Reputation Score Plate
    p.repBox = CreateFrame("Frame", nil, p.hero)
    p.repBox:SetSize(156, 82)
    p.repBox:SetPoint("TOPRIGHT", -16, -14)
    T.Box(p.repBox, T.C.rail, T.C.gold, T.C.goldBright)

    local rl = p.repBox:CreateFontString(nil, "OVERLAY")
    T.Font(rl, 9, T.C.muted)
    rl:SetPoint("TOP", 0, -7)
    rl:SetText("GLOBAL REPUTATION")

    p.repVal = p.repBox:CreateFontString(nil, "OVERLAY")
    T.Font(p.repVal, 24, T.C.goldBright, "OUTLINE")
    p.repVal:SetPoint("CENTER", 0, -1)

    p.rankVal = p.repBox:CreateFontString(nil, "OVERLAY")
    T.Font(p.rankVal, 9, T.C.emerald)
    p.rankVal:SetPoint("BOTTOM", 0, 7)

    -- Progress bar toward next reputation rank
    p.barBg = CreateFrame("Frame", nil, p.hero)
    p.barBg:SetHeight(22)
    p.barBg:SetPoint("BOTTOMLEFT", 16, 14)
    p.barBg:SetPoint("BOTTOMRIGHT", -16, 14)
    T.Box(p.barBg, T.C.rail, T.C.goldDim)

    p.barFill = p.barBg:CreateTexture(nil, "ARTWORK")
    p.barFill:SetPoint("TOPLEFT", 2, -2)
    p.barFill:SetPoint("BOTTOMLEFT", 2, 2)
    p.barFill:SetWidth(10)
    p.barFill:SetColorTexture(0.85, 0.67, 0.28, 0.92)

    p.barText = p.barBg:CreateFontString(nil, "OVERLAY")
    T.Font(p.barText, 10, T.C.ivory)
    p.barText:SetPoint("CENTER", 0, 0)

    -- 4 Forged Stat Tiles (2x2 grid)
    local function StatTile(xOff, yOff, titleTxt)
        local tile = CreateFrame("Frame", nil, p)
        tile:SetSize(316, 92)
        tile:SetPoint("TOPLEFT", xOff, yOff)
        T.SkinTexture(tile, "card_parchment", T.C.goldDim, T.C.gold)

        tile.kicker = tile:CreateFontString(nil, "OVERLAY")
        T.Font(tile.kicker, 10, T.C.goldBright)
        tile.kicker:SetPoint("TOPLEFT", 14, -11)
        tile.kicker:SetWidth(288)
        tile.kicker:SetJustifyH("LEFT")
        tile.kicker:SetWordWrap(false)
        tile.kicker:SetText(titleTxt)

        tile.big = tile:CreateFontString(nil, "OVERLAY")
        T.Font(tile.big, 22, T.C.ivory, "OUTLINE")
        tile.big:SetPoint("TOPLEFT", 14, -33)

        tile.note = tile:CreateFontString(nil, "OVERLAY")
        T.Font(tile.note, 10, T.C.muted)
        tile.note:SetPoint("BOTTOMLEFT", 14, 12)
        tile.note:SetWidth(288)
        tile.note:SetJustifyH("LEFT")
        tile.note:SetWordWrap(false)
        return tile
    end

    p.tileKills   = StatTile(16,  -188, "BOUNTIES COMPLETED")
    p.tileGold    = StatTile(344, -188, "GOLD EARNED")
    p.tilePayouts = StatTile(16,  -292, "VERIFIED PAYOUTS (TRUST)")
    p.tileIssued  = StatTile(344, -292, "CONTRACTS ISSUED & OWED")

    -- Reputation Rules Reference Box
    p.rulesBox = CreateFrame("Frame", nil, p)
    p.rulesBox:SetHeight(104)
    p.rulesBox:SetPoint("TOPLEFT", 16, -398)
    p.rulesBox:SetPoint("TOPRIGHT", -16, -398)
    T.Box(p.rulesBox, T.C.inset, T.C.goldDim, T.C.gold)

    p.rHead = p.rulesBox:CreateFontString(nil, "OVERLAY")
    T.Font(p.rHead, 10, T.C.goldBright)
    p.rHead:SetPoint("TOPLEFT", 14, -12)
    p.rHead:SetText(BM.L("RULES_HEAD"))

    p.rBody = p.rulesBox:CreateFontString(nil, "OVERLAY")
    T.Font(p.rBody, 10, T.C.ivory)
    p.rBody:SetPoint("TOPLEFT", p.rHead, "BOTTOMLEFT", 0, -8)
    p.rBody:SetPoint("RIGHT", -14, 0)
    p.rBody:SetJustifyH("LEFT")
    p.rBody:SetSpacing(5)
    p.rBody:SetText(BM.L("RULES_BODY"))

    -- Bottom quick action buttons
    p.goLB = T.Button(p, BM.L("BTN_OPEN_LB"), 204, 34, "gold", function()
        activeTab = "leaderboard"
        BM.RefreshBoard()
    end)
    p.goLB:SetPoint("BOTTOMLEFT", 16, 18)

    p.syncBtn = T.Button(p, BM.L("BTN_BROADCAST_REP"), 216, 34, "dark", function()
        if BM.Sync and BM.Sync.BroadcastReputation then
            BM.Sync.BroadcastReputation()
            BM.Print("Broadcasted your Reputation profile to the Bounty Master network.")
        end
    end)
    p.syncBtn:SetPoint("LEFT", p.goLB, "RIGHT", 10, 0)

    function p:Refresh()
        local me = BM.Me() or "You"
        local _, myCls = UnitClass("player")
        local myRace = UnitRace and UnitRace("player") or ""
        local myLvl = UnitLevel and UnitLevel("player") or 0
        if SetPortraitTexture then
            pcall(SetPortraitTexture, self.portTex, "player")
        end

        local myRep, kills, dblKills, paid, earned, issued
        if BM.demoMode then
            local rows = BM.GetLeaderboard()
            local found
            for idx, r in ipairs(rows) do
                if BM.IsMe(r.name) then found = r; found._rank = idx break end
            end
            myRep = found and found.rep or 165
            kills = found and found.kills or 8
            dblKills = found and found.doubleKills or 4
            paid = found and found.paid or 3
            earned = 62 * 10000
            issued = 5
            self.rankVal:SetText(found and ("Rank #" .. found._rank .. " Globally (Demo)") or "Demo Preview")
        else
            BM.UpdateMyLeaderboardRow()
            myRep = (BM.char and BM.char.rep) or 0
            kills = (BM.char and BM.char.killsClaimed) or 0
            dblKills = (BM.char and BM.char.doubleKills) or 0
            paid = (BM.char and BM.char.paidCount) or 0
            earned = (BM.char and BM.char.goldEarned) or 0
            issued = (BM.char and BM.char.postedCount) or 0
            local rankIdx
            for idx, r in ipairs(BM.GetLeaderboard()) do
                if BM.IsMe(r.name) then rankIdx = idx break end
            end
            self.rankVal:SetText(rankIdx and ("Rank #" .. rankIdx .. " Globally") or "Unranked")
        end

        self.name:SetText(BM.ColorName(me, myCls))
        self.sub:SetText(("Level %d %s %s"):format(myLvl, myRace, (myCls and BM.CLASSES[myCls]) or ""))

        local tierTitle, tierCol = BM.ReputationRank(myRep, me)
        self.tierPill:SetPill(tierTitle, T.C.inset, tierCol, tierCol)

        local strikes = BM.StrikeCount(me)
        if BM.IsBanned(me) then
            self.standPill:SetPill(BM.L("STANDING_BANNED"), T.C.crimsonSoft, T.C.crimson, T.C.crimson)
        elseif strikes >= 1 then
            self.standPill:SetPill(BM.L("STANDING_STRIKE1"), T.C.crimsonSoft, T.C.goldBright, T.C.crimson)
        else
            self.standPill:SetPill(BM.L("STANDING_CLEAN"), T.C.emeraldSoft, T.C.emerald, T.C.emerald)
        end

        self.repVal:SetText(tostring(myRep))

        local lo, hi, nextTitle = NextTierInfo(myRep)
        local maxBarW = math.max(100, (self.barBg:GetWidth() or 560) - 4)
        if hi == lo then
            self.barFill:SetWidth(maxBarW)
            self.barText:SetText("MAX REPUTATION TIER REACHED — GRAND BOUNTY MASTER!")
        else
            local frac = math.max(0.02, math.min(1, (myRep - lo) / (hi - lo)))
            self.barFill:SetWidth(math.floor(maxBarW * frac))
            self.barText:SetText(("%d / %d Rep  ->  Next Rank: %s (%d Rep needed)"):format(myRep, hi, nextTitle, hi - myRep))
        end

        self.tileKills.kicker:SetText(BM.L("TILE_KILLS"))
        self.tileGold.kicker:SetText(BM.L("TILE_GOLD"))
        self.tilePayouts.kicker:SetText(BM.L("TILE_PAYOUTS"))
        self.tileIssued.kicker:SetText(BM.L("TILE_ISSUED"))
        self.rHead:SetText(BM.L("RULES_HEAD"))
        self.rBody:SetText(BM.L("RULES_BODY"))
        self.goLB:SetLabel(BM.L("BTN_OPEN_LB"))
        self.syncBtn:SetLabel(BM.L("BTN_BROADCAST_REP"))

        self.tileKills.big:SetText(tostring(kills))
        self.tileKills.note:SetText(BM.L("NOTE_KILLS", dblKills))

        self.tileGold.big:SetText(BM.MoneyText(earned, true))
        self.tileGold.note:SetText(BM.L("NOTE_GOLD"))

        self.tilePayouts.big:SetText(tostring(paid))
        self.tilePayouts.note:SetText(BM.L("NOTE_PAYOUTS", paid * BM.REP_PAID))

        local owedCount = #BM.OwedByMe()
        self.tileIssued.big:SetText(tostring(issued))
        self.tileIssued.note:SetText(owedCount > 0 and BM.L("NOTE_OWED", owedCount) or BM.L("NOTE_NO_OWED"))
    end

    p:Hide()
    return p
end

-- ---------------------------------------------------------------------------
-- Settings View
-- ---------------------------------------------------------------------------
local function BuildSettingsPane(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()

    p.title = p:CreateFontString(nil, "OVERLAY")
    T.Font(p.title, 15, T.C.goldBright)
    p.title:SetPoint("TOPLEFT", 16, -14)
    p.title:SetText(BM.L("SETTINGS_TITLE"))

    p.sub = p:CreateFontString(nil, "OVERLAY")
    T.Font(p.sub, 10, T.C.muted)
    p.sub:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -4)
    p.sub:SetWidth(408)
    p.sub:SetJustifyH("LEFT")
    p.sub:SetWordWrap(false)
    p.sub:SetText(BM.L("SETTINGS_SUB"))

    -- Language selector (top-right of Settings header: default EN, optional TR)
    p.langLbl = p:CreateFontString(nil, "OVERLAY")
    T.Font(p.langLbl, 10, T.C.gold)
    p.langLbl:SetPoint("TOPRIGHT", -118, -17)
    p.langLbl:SetText(BM.L("LANG_LABEL"))

    p.btnEN = T.Button(p, "EN", 44, 22, "gold", function() BM.SetLang("en") end)
    p.btnEN:SetPoint("TOPRIGHT", -66, -12)

    p.btnTR = T.Button(p, "TR", 44, 22, "ghost", function() BM.SetLang("tr") end)
    p.btnTR:SetPoint("TOPRIGHT", -16, -12)

    local opts = {
        { key = "autoOpenOnDeath",   lk = "OPT_AUTOOPEN_L",  dk = "OPT_AUTOOPEN_D" },
        { key = "allowLayerHop",     lk = "OPT_LAYERHOP_L",  dk = "OPT_LAYERHOP_D" },
        { key = "autoJoinChannel",   lk = "OPT_AUTOJOIN_L",  dk = "OPT_AUTOJOIN_D" },
        { key = "channelAnnounce",   lk = "OPT_ANNOUNCE_L",  dk = "OPT_ANNOUNCE_D" },
        { key = "showChannelInChat", lk = "OPT_SHOWCHAT_L",  dk = "OPT_SHOWCHAT_D" },
        { key = "autoSync",          lk = "OPT_AUTOSYNC_L",  dk = "OPT_AUTOSYNC_D" },
        { key = "createChatTab",     lk = "OPT_CHATTAB_L",   dk = "OPT_CHATTAB_D" },
        { key = "alertNew",          lk = "OPT_ALERTNEW_L",  dk = "OPT_ALERTNEW_D" },
        { key = "alertNear",         lk = "OPT_ALERTNEAR_L", dk = "OPT_ALERTNEAR_D" },
        { key = "plateBadges",       lk = "OPT_PLATES_L",    dk = "OPT_PLATES_D" },
        { key = "sound",             lk = "OPT_SOUND_L",     dk = "OPT_SOUND_D" },
    }
    if BM.ALLOW_SAME_FACTION then
        table.insert(opts, 9, { key = "alertGroup", lk = "OPT_ALERTGRP_L", dk = "OPT_ALERTGRP_D" })
    end

    p.rows = {}
    local y = -48
    for i, opt in ipairs(opts) do
        local row = T.ToggleRow(p, BM.L(opt.lk), BM.L(opt.dk), BM.db and BM.db[opt.key], function(val)
            if BM.db then BM.db[opt.key] = val end
            if opt.key == "autoJoinChannel" and BM.Sync then
                if val then BM.Sync.JoinBountyChannel(true) else BM.Sync.LeaveBountyChannel() end
            elseif opt.key == "showChannelInChat" and BM.Sync then
                BM.Sync.SyncChatVisibility()
            elseif opt.key == "plateBadges" then
                if BM.db then BM.db.mapPins = val; BM.db.tooltips = val end
                if BM.Tracker then BM.Tracker.RefreshAllPlates() end
                if BM.RefreshMapPins then BM.RefreshMapPins() end
            end
        end)
        row:SetHeight(34)
        row:SetPoint("TOPLEFT", 16, y)
        row:SetPoint("RIGHT", -16, 0)
        row._key = opt.key
        row._lk = opt.lk
        row._dk = opt.dk
        p.rows[i] = row
        y = y - 36
    end

    p.testBtn = T.Button(p, BM.L("BTN_TEST_ALERT"), 150, 30, "dark", function()
        local zone = BM.CurrentZone()
        BM.Alerts.Push({
            kind = "near",
            kicker = BM.L("ALERT_NEAR_K"),
            title = BM.ColorName("Vexblade", "ROGUE"),
            sub = "Spotted at " .. zone .. " (52, 48) • by Kaelen Voss",
            gold = "25g",
            class = "ROGUE",
            level = 60,
            duration = 6,
        })
    end)
    p.testBtn:SetPoint("BOTTOMLEFT", 16, 14)

    p.testFxBtn = T.Button(p, BM.L("BTN_TEST_FX"), 168, 30, "gold", function()
        if BM.KillFX then BM.KillFX.PlayDemo() end
    end)
    p.testWantedBtn = T.Button(p, BM.L("BTN_TEST_WANTED"), 164, 30, "crimson", function()
        if BM.Alerts and BM.Alerts.TestBountyOnYou then BM.Alerts.TestBountyOnYou() end
    end)
    if BM.ALLOW_SAME_FACTION then
        local testGrpBtn = T.Button(p, "Test Same-Faction", 148, 30, "violet", function()
            BM.Alerts.Push({
                kind = "group",
                kicker = "BOUNTY TARGET IN YOUR GROUP!",
                title = BM.ColorName("Greedfang", "HUNTER"),
                sub = '"Ninja-looted dungeon drop and left group"',
                gold = "2x REP",
                class = "HUNTER",
                level = 60,
                duration = 6,
            })
        end)
        testGrpBtn:SetPoint("LEFT", p.testBtn, "RIGHT", 6, 0)
        p.testFxBtn:SetPoint("LEFT", testGrpBtn, "RIGHT", 6, 0)
        p.testWantedBtn:SetPoint("LEFT", p.testFxBtn, "RIGHT", 6, 0)
    else
        p.testFxBtn:SetPoint("LEFT", p.testBtn, "RIGHT", 8, 0)
        p.testWantedBtn:SetPoint("LEFT", p.testFxBtn, "RIGHT", 8, 0)
    end

    function p:SyncFromDB()
        if not BM.db then return end
        self.title:SetText(BM.L("SETTINGS_TITLE"))
        self.sub:SetText(BM.L("SETTINGS_SUB"))
        self.langLbl:SetText(BM.L("LANG_LABEL"))
        self.testBtn:SetLabel(BM.L("BTN_TEST_ALERT"))
        self.testFxBtn:SetLabel(BM.L("BTN_TEST_FX"))
        self.testWantedBtn:SetLabel(BM.L("BTN_TEST_WANTED"))
        local isTr = BM.GetLang and BM.GetLang() == "tr"
        self.btnEN._bg:SetColorTexture(isTr and 0.11 or 0.34, isTr and 0.10 or 0.27, isTr and 0.14 or 0.13, 0.95)
        T.SetBorderColor(self.btnEN, isTr and T.C.border or T.C.goldBright)
        self.btnTR._bg:SetColorTexture(isTr and 0.34 or 0.11, isTr and 0.27 or 0.10, isTr and 0.13 or 0.14, 0.95)
        T.SetBorderColor(self.btnTR, isTr and T.C.goldBright or T.C.border)
        for _, row in ipairs(self.rows) do
            row:SetChecked(BM.db[row._key])
            if row.title and row._lk then row.title:SetText(BM.L(row._lk)) end
            if row.desc and row._dk then row.desc:SetText(BM.L(row._dk)) end
        end
    end

    p:Hide()
    return p
end

-- ---------------------------------------------------------------------------
-- Main Window Construction
-- ---------------------------------------------------------------------------
local function BuildBoard()
    if win then return win end
    local f = CreateFrame("Frame", "BountyMasterBoardFrame", UIParent)
    f:SetSize(W, H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BountyMasterBoardFrame")

    T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 18, T.C.goldBright)

    -- ==================== TOP FORGED HEADER ====================
    f.header = CreateFrame("Frame", nil, f)
    f.header:SetHeight(HEADER_H)
    f.header:SetPoint("TOPLEFT", 1, -1)
    f.header:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(f.header, "header_plate", T.C.goldDim, T.C.goldBright)

    f.emblem = f.header:CreateTexture(nil, "ARTWORK")
    f.emblem:SetSize(34, 34)
    f.emblem:SetPoint("LEFT", 14, 0)
    f.emblem:SetTexture(BM.MEDIA .. "emblem")

    f.brand = f.header:CreateFontString(nil, "OVERLAY")
    T.Font(f.brand, 16, T.C.goldBright)
    f.brand:SetPoint("LEFT", f.emblem, "RIGHT", 10, 6)
    f.brand:SetText("BOUNTY |cFFEFE8DAMASTER|r")

    f.brandSub = f.header:CreateFontString(nil, "OVERLAY")
    T.Font(f.brandSub, 9, T.C.muted)
    f.brandSub:SetPoint("TOPLEFT", f.brand, "BOTTOMLEFT", 0, -2)
    f.brandSub:SetWidth(210)
    f.brandSub:SetJustifyH("LEFT")
    f.brandSub:SetWordWrap(false)
    f.brandSub:SetText("GLOBAL NETWORK  •  GUILDLESS")

    f.chanBtn = CreateFrame("Button", nil, f.header)
    f.chanBtn:SetHeight(24)
    f.chanBtn:SetPoint("LEFT", 262, 0)
    T.Box(f.chanBtn, T.C.emeraldSoft, T.C.emerald)
    f.chanBtn.text = f.chanBtn:CreateFontString(nil, "OVERLAY")
    T.Font(f.chanBtn.text, 10, T.C.emerald)
    f.chanBtn.text:SetPoint("CENTER", 0, 0)
    f.chanBtn:SetScript("OnClick", function()
        BM.PlaySFX("click")
        if BM.Sync then BM.Sync.JoinBountyChannel(true) end
    end)

    f.peerPill = T.Pill(f.header, "Mesh Ready", T.C.inset, T.C.muted, T.C.border)
    f.peerPill:SetPoint("LEFT", f.chanBtn, "RIGHT", 6, 0)

    f.closeBtn = T.Button(f.header, "×", 30, 30, "ghost", function() f:Hide() end)
    f.closeBtn:SetPoint("RIGHT", -10, 0)

    f.postBtn = T.Button(f.header, "+ Post Bounty", 124, 32, "gold", function()
        BM.OpenPostModal()
    end)
    f.postBtn:SetPoint("RIGHT", f.closeBtn, "LEFT", -6, 0)

    f.syncBtn = T.Button(f.header, "Sync Now", 84, 32, "dark", function()
        if BM.Sync then
            BM.Sync.RequestGlobalSync(true)
            f.peerPill:SetPill(BM.L("BTN_SYNCING"), T.C.inset, T.C.goldBright, T.C.gold)
            C_Timer.After(1.4, function() if win and win:IsShown() then BM.RefreshBoard() end end)
        end
        if BM.Tracker then
            if activeTab == "notes" and BM.Tracker.QueueNotesOnlineRefresh then
                BM.Tracker.QueueNotesOnlineRefresh(true)
            elseif BM.Tracker.DrainWhoQueue then
                BM.Tracker.DrainWhoQueue()
            end
        end
    end)
    f.syncBtn:SetPoint("RIGHT", f.postBtn, "LEFT", -6, 0)

    f.langBtn = T.Button(f.header, "EN | TR", 64, 32, "ghost", function()
        BM.ToggleLang()
    end)
    f.langBtn:SetPoint("RIGHT", f.syncBtn, "LEFT", -6, 0)

    -- ==================== LEFT NAVIGATION RAIL ====================
    f.rail = CreateFrame("Frame", nil, f)
    f.rail:SetWidth(RAIL_W)
    f.rail:SetPoint("TOPLEFT", 1, -HEADER_H)
    f.rail:SetPoint("BOTTOMLEFT", 1, 1)
    T.SkinTexture(f.rail, "rail_bg", T.C.goldDim, T.C.goldDim)

    -- ==================== CLICKABLE HERO MINI-PROFILE CARD (TOP OF RAIL) ====================
    f.miniProfile = CreateFrame("Button", nil, f.rail)
    f.miniProfile:SetSize(RAIL_W - 18, 94)
    f.miniProfile:SetPoint("TOPLEFT", 9, -10)
    T.SkinTexture(f.miniProfile, "card_parchment", T.C.gold, T.C.goldBright)

    f.mpPortBox = CreateFrame("Frame", nil, f.miniProfile)
    f.mpPortBox:SetSize(46, 46)
    f.mpPortBox:SetPoint("TOPLEFT", 8, -10)
    f.mpPortTex = f.mpPortBox:CreateTexture(nil, "ARTWORK", nil, 1)
    f.mpPortTex:SetSize(37, 37)
    f.mpPortTex:SetPoint("CENTER")
    local mpMask = f.mpPortBox:CreateMaskTexture()
    mpMask:SetTexture(T.PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mpMask:SetAllPoints(f.mpPortTex)
    f.mpPortTex:AddMaskTexture(mpMask)
    f.mpPortRing = f.mpPortBox:CreateTexture(nil, "OVERLAY")
    f.mpPortRing:SetAllPoints()
    f.mpPortRing:SetTexture(BM.MEDIA .. "wanted_frame")

    f.mpName = f.miniProfile:CreateFontString(nil, "OVERLAY")
    T.Font(f.mpName, 11, T.C.ivory, "OUTLINE")
    f.mpName:SetPoint("TOPLEFT", f.mpPortBox, "TOPRIGHT", 7, -1)
    f.mpName:SetWidth(124)
    f.mpName:SetJustifyH("LEFT")
    f.mpName:SetWordWrap(false)

    f.mpRep = f.miniProfile:CreateFontString(nil, "OVERLAY")
    T.Font(f.mpRep, 11, T.C.goldBright)
    f.mpRep:SetPoint("TOPLEFT", f.mpName, "BOTTOMLEFT", 0, -2)

    f.mpRank = f.miniProfile:CreateFontString(nil, "OVERLAY")
    T.Font(f.mpRank, 9, T.C.emerald)
    f.mpRank:SetPoint("TOPLEFT", f.mpRep, "BOTTOMLEFT", 0, -2)
    f.mpRank:SetWidth(124)
    f.mpRank:SetJustifyH("LEFT")
    f.mpRank:SetWordWrap(false)

    f.mpHint = f.miniProfile:CreateFontString(nil, "OVERLAY")
    T.Font(f.mpHint, 9, T.C.goldBright)
    f.mpHint:SetPoint("BOTTOM", 0, 7)
    f.mpHint:SetWidth(RAIL_W - 26)
    f.mpHint:SetJustifyH("CENTER")
    f.mpHint:SetWordWrap(false)
    f.mpHint:SetText("My Profile & Reputation >")

    f.miniProfile:SetScript("OnClick", function()
        BM.PlaySFX("click")
        activeTab = "profile"
        BM.RefreshBoard()
    end)
    f.miniProfile:SetScript("OnEnter", function(self)
        self._bg:SetVertexColor(1.18, 1.13, 1.06, 1)
        T.SetBorderColor(self, T.C.goldBright, T.C.goldBright)
    end)
    f.miniProfile:SetScript("OnLeave", function(self)
        self._bg:SetVertexColor(1, 1, 1, 1)
        T.SetBorderColor(self, activeTab == "profile" and T.C.goldBright or T.C.gold, T.C.goldBright)
    end)

    local navItems = {
        { id = "global",      label = "Global Board",   sub = "All active bounties" },
        { id = "notes",       label = "Player Notes",   sub = "Personal dossier" },
        { id = "leaderboard", label = "* Leaderboard",  sub = "Global Rep rankings" },
        { id = "zone",        label = "Current Zone",   sub = "Local filter" },
        { id = "mine",        label = "My Contracts",   sub = "Posted & backed" },
        { id = "history",     label = "History",        sub = "Claimed & closed" },
        { id = "settings",    label = "Settings",       sub = "Sync & alerts" },
    }
    f.navBtns = {}
    local ny = -110
    for _, item in ipairs(navItems) do
        local nb = CreateFrame("Button", nil, f.rail)
        nb:SetSize(RAIL_W - 18, 42)
        nb:SetPoint("TOPLEFT", 9, ny)
        T.Box(nb, T.C.rail, { 0, 0, 0, 0 })

        nb.bar = nb:CreateTexture(nil, "ARTWORK")
        nb.bar:SetSize(3, 26)
        nb.bar:SetPoint("LEFT", 1, 0)
        nb.bar:SetColorTexture(T.C.gold[1], T.C.gold[2], T.C.gold[3], 1)
        nb.bar:Hide()

        nb.title = nb:CreateFontString(nil, "OVERLAY")
        T.Font(nb.title, 12, (item.id == "leaderboard" or item.id == "notes") and T.C.goldBright or T.C.ivory)
        nb.title:SetPoint("TOPLEFT", 12, -5)
        nb.title:SetWidth(132)
        nb.title:SetJustifyH("LEFT")
        nb.title:SetWordWrap(false)
        nb.title:SetText(item.label)

        nb.sub = nb:CreateFontString(nil, "OVERLAY")
        T.Font(nb.sub, 9, T.C.dim)
        nb.sub:SetPoint("TOPLEFT", nb.title, "BOTTOMLEFT", 0, -2)
        nb.sub:SetWidth(132)
        nb.sub:SetJustifyH("LEFT")
        nb.sub:SetWordWrap(false)
        nb.sub:SetText(item.sub)

        nb.count = T.Pill(nb, "0", T.C.inset, T.C.goldBright, T.C.goldDim)
        nb.count:SetPoint("RIGHT", -8, 0)
        if item.id == "settings" then nb.count:Hide() end

        nb._id = item.id
        nb:SetScript("OnClick", function()
            BM.PlaySFX("click")
            activeTab = item.id
            if item.id == "notes" and BM.Tracker and BM.Tracker.QueueNotesOnlineRefresh then
                BM.Tracker.QueueNotesOnlineRefresh(false)
            elseif BM.Tracker and BM.Tracker.DrainWhoQueue then
                BM.Tracker.DrainWhoQueue()
            end
            BM.RefreshBoard()
        end)
        nb:SetScript("OnEnter", function(self)
            if activeTab ~= self._id then
                self._bg:SetColorTexture(0.11, 0.10, 0.14, 0.85)
            end
        end)
        nb:SetScript("OnLeave", function(self)
            if activeTab ~= self._id then
                self._bg:SetColorTexture(T.C.rail[1], T.C.rail[2], T.C.rail[3], 1)
            end
        end)

        f.navBtns[item.id] = nb
        ny = ny - 45
    end

    -- ==================== LIVE SYNC COMPANION CARD (LEFT RAIL) ====================
    f.compCard = CreateFrame("Button", nil, f.rail)
    f.compCard:SetSize(RAIL_W - 18, 52)
    f.compCard:SetPoint("BOTTOMLEFT", 9, 52)
    T.Box(f.compCard, T.C.crimsonSoft, T.C.crimson)

    f.compTitle = f.compCard:CreateFontString(nil, "OVERLAY")
    T.Font(f.compTitle, 10, T.C.goldBright)
    f.compTitle:SetPoint("TOPLEFT", 9, -8)
    f.compTitle:SetWidth(RAIL_W - 34)
    f.compTitle:SetJustifyH("LEFT")
    f.compTitle:SetWordWrap(false)
    f.compTitle:SetText("[OFF] Live Sync")

    f.compSub = f.compCard:CreateFontString(nil, "OVERLAY")
    T.Font(f.compSub, 9, T.C.ivory)
    f.compSub:SetPoint("TOPLEFT", f.compTitle, "BOTTOMLEFT", 0, -4)
    f.compSub:SetWidth(RAIL_W - 34)
    f.compSub:SetJustifyH("LEFT")
    f.compSub:SetWordWrap(false)
    f.compSub:SetText("See limits & 15s setup >")

    f.compCard:SetScript("OnClick", function()
        BM.PlaySFX("click")
        if BM.OpenCompanionModal then BM.OpenCompanionModal() end
    end)
    f.compCard:SetScript("OnEnter", function(self)
        T.SetBorderColor(self, T.C.goldBright)
    end)
    f.compCard:SetScript("OnLeave", function(self)
        local ok = BM.IsCompanionConnected and BM.IsCompanionConnected()
        T.SetBorderColor(self, ok and T.C.emerald or T.C.crimson)
    end)

    f.demoBtn = T.Button(f.rail, "Preview Demo", RAIL_W - 18, 28, "ghost", function()
        local on = BM.ToggleDemoMode()
        BM.Print(on and "Demo preview enabled (sample bounties, Leaderboard & Mailbox payout!)." or "Demo preview disabled (live data restored).")
        BM.RefreshBoard()
    end)
    f.demoBtn:SetPoint("BOTTOMLEFT", 9, 12)

    -- ==================== MAIN CONTENT CONTAINER ====================
    f.main = CreateFrame("Frame", nil, f)
    f.main:SetPoint("TOPLEFT", f.rail, "TOPRIGHT", 0, 0)
    f.main:SetPoint("BOTTOMRIGHT", -1, 1)

    -- Toolbar: Search + Faction Filter chips + Sort chips
    f.toolbar = CreateFrame("Frame", nil, f.main)
    f.toolbar:SetHeight(42)
    f.toolbar:SetPoint("TOPLEFT", 12, -10)
    f.toolbar:SetPoint("TOPRIGHT", -12, -10)

    f.searchBox = T.Input(f.toolbar, BM.ALLOW_SAME_FACTION and 158 or 280, 30, 40, "Search...")
    f.searchBox:SetPoint("LEFT", 0, 0)
    f.searchBox._onChange = function(_, text)
        searchQuery = text or ""
        BM.RefreshBoard()
    end

    -- Side filter chips (All / Enemy / Same Faction) + My Layer toggle
    local sideDefs = {
        { id = "all",      label = "All",          w = 36 },
        { id = "enemy",    label = "Enemy",        w = 54 },
        { id = "friendly", label = "Same Faction", w = 94 },
    }
    f.sideBtns = {}
    local fx = 164
    for _, sd in ipairs(sideDefs) do
        local fb = T.Button(f.toolbar, sd.label, sd.w, 28, "ghost", function()
            sideFilter = sd.id
            BM.RefreshBoard()
        end)
        fb:SetPoint("LEFT", fx, 0)
        fb._id = sd.id
        f.sideBtns[sd.id] = fb
        fx = fx + sd.w + 4
    end

    f.layerFilterBtn = T.Button(f.toolbar, BM.L("FILTER_MY_LAYER"), 80, 28, "ghost", function()
        myLayerOnly = not myLayerOnly
        BM.RefreshBoard()
    end)
    f.layerFilterBtn:SetPoint("LEFT", fx + 2, 0)

    local sortDefs = {
        { id = "gold",    label = "Gold",    w = 50 },
        { id = "newest",  label = "Newest",  w = 64 },
        { id = "spotted", label = "Spotted", w = 70 },
    }
    f.sortBtns = {}
    local sx = 0
    for i = #sortDefs, 1, -1 do
        local sd = sortDefs[i]
        local sb = T.Button(f.toolbar, sd.label, sd.w, 28, "ghost", function()
            sortBy = sd.id
            BM.RefreshBoard()
        end)
        sb:SetPoint("RIGHT", -sx, 0)
        sb._id = sd.id
        f.sortBtns[sd.id] = sb
        sx = sx + sd.w + 4
    end

    -- Dedicated Player Notes toolbar controls (tag filter pills + '+ New Note' button)
    local noteTagDefs = {
        { id = "all",     lk = "NOTE_TAG_ALL",     w = 44 },
        { id = "kos",     lk = "NOTE_TAG_KOS",     w = 90 },
        { id = "avoid",   lk = "NOTE_TAG_AVOID",   w = 68 },
        { id = "friend",  lk = "NOTE_TAG_FRIEND",  w = 78 },
        { id = "neutral", lk = "NOTE_TAG_NEUTRAL", w = 48 },
    }
    f.noteTagBtns = {}
    local nfx = 164
    for _, nd in ipairs(noteTagDefs) do
        local nb = T.Button(f.toolbar, BM.L(nd.lk), nd.w, 28, "ghost", function()
            noteTagFilter = nd.id
            if BM.Tracker and BM.Tracker.DrainWhoQueue then BM.Tracker.DrainWhoQueue() end
            BM.RefreshBoard()
        end)
        nb:SetPoint("LEFT", nfx, 0)
        nb._id = nd.id
        nb._lk = nd.lk
        nb:Hide()
        f.noteTagBtns[nd.id] = nb
        nfx = nfx + nd.w + 4
    end

    f.addNoteBtn = T.Button(f.toolbar, BM.L("BTN_ADD_NOTE"), 110, 28, "gold", function()
        if BM.OpenNoteModal then BM.OpenNoteModal() end
    end)
    f.addNoteBtn:SetPoint("RIGHT", 0, 0)
    f.addNoteBtn:Hide()

    f.scroll = CreateFrame("ScrollFrame", "BountyMasterBoardScroll", f.main, "UIPanelScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", 12, -56)
    f.scroll:SetPoint("BOTTOMRIGHT", -28, 12)
    f.scroll:HookScript("OnMouseWheel", function()
        if BM.Tracker and BM.Tracker.DrainWhoQueue then BM.Tracker.DrainWhoQueue() end
    end)
    f:HookScript("OnMouseDown", function()
        if BM.Tracker and BM.Tracker.DrainWhoQueue then BM.Tracker.DrainWhoQueue() end
    end)

    f.content = CreateFrame("Frame", nil, f.scroll)
    f.content:SetSize(W - RAIL_W - 44, 400)
    f.scroll:SetScrollChild(f.content)

    -- Empty state panel
    f.empty = CreateFrame("Frame", nil, f.main)
    f.empty:SetSize(468, 224)
    f.empty:SetPoint("CENTER", f.main, "CENTER", 0, -12)
    T.SkinTexture(f.empty, "card_parchment", T.C.goldDim, T.C.gold)

    f.emptyIcon = f.empty:CreateTexture(nil, "ARTWORK")
    f.emptyIcon:SetSize(46, 46)
    f.emptyIcon:SetPoint("TOP", 0, -18)
    f.emptyIcon:SetTexture(BM.MEDIA .. "emblem")

    f.emptyTitle = f.empty:CreateFontString(nil, "OVERLAY")
    T.Font(f.emptyTitle, 14, T.C.goldBright)
    f.emptyTitle:SetPoint("TOP", f.emptyIcon, "BOTTOM", 0, -10)

    f.emptyDesc = f.empty:CreateFontString(nil, "OVERLAY")
    T.Font(f.emptyDesc, 11, T.C.muted)
    f.emptyDesc:SetPoint("TOP", f.emptyTitle, "BOTTOM", 0, -8)
    f.emptyDesc:SetWidth(420)
    f.emptyDesc:SetJustifyH("CENTER")

    f.emptyPost = T.Button(f.empty, "+ Post First Bounty", 190, 32, "gold", function()
        if activeTab == "notes" and BM.OpenNoteModal then
            BM.OpenNoteModal()
        else
            BM.OpenPostModal()
        end
    end)
    f.emptyPost:SetPoint("BOTTOMLEFT", 48, 16)

    f.emptyDemo = T.Button(f.empty, "Preview Demo", 150, 32, "dark", function()
        BM.ToggleDemoMode(true)
        BM.RefreshBoard()
    end)
    f.emptyDemo:SetPoint("BOTTOMRIGHT", -48, 16)
    f.empty:Hide()

    f.profilePane = BuildProfilePane(f.main)
    f.settingsPane = BuildSettingsPane(f.main)

    f:Hide()
    win = f
    return f
end

-- ---------------------------------------------------------------------------
-- Personal Player Note Card Builder (recycled pool, dynamic height for long notes)
-- ---------------------------------------------------------------------------
local function AcquireNoteCard(parent, idx)
    local c = notePool[idx]
    if c then return c end

    c = CreateFrame("Frame", nil, parent)
    c:SetHeight(140)
    T.SkinTexture(c, "card_parchment", T.C.goldDim, T.C.gold)

    c.strip = c:CreateTexture(nil, "ARTWORK")
    c.strip:SetWidth(4)
    c.strip:SetPoint("TOPLEFT", 1, -1)
    c.strip:SetPoint("BOTTOMLEFT", 1, 1)

    c.avatar = T.ClassAvatar(c, 44)
    c.avatar:SetPoint("TOPLEFT", 14, -12)

    c.name = c:CreateFontString(nil, "OVERLAY")
    T.Font(c.name, 14, T.C.ivory)
    c.name:SetPoint("TOPLEFT", c.avatar, "TOPRIGHT", 10, 1)
    c.name:SetJustifyH("LEFT")

    c.meta = c:CreateFontString(nil, "OVERLAY")
    T.Font(c.meta, 10, T.C.muted)
    c.meta:SetPoint("LEFT", c.name, "RIGHT", 8, -1)

    c.tagPill = T.Pill(c, "NOTE", T.C.inset, T.C.goldBright, T.C.gold)
    c.tagPill:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -5)

    c.sidePill = T.Pill(c, "", T.C.inset, T.C.muted, T.C.border)
    c.sidePill:SetPoint("LEFT", c.tagPill, "RIGHT", 6, 0)

    c.onlineBtn = CreateOnlineBadgeBtn(c)
    c.onlineBtn:SetPoint("LEFT", c.sidePill, "RIGHT", 6, 0)

    c.timeLbl = c:CreateFontString(nil, "OVERLAY")
    T.Font(c.timeLbl, 9, T.C.dim)
    c.timeLbl:SetPoint("LEFT", c.onlineBtn, "RIGHT", 8, 0)

    -- Right-side quick actions (Whisper / +Bounty / Edit / Delete)
    c.delBtn = T.Button(c, "×", 24, 26, "ghost")
    c.delBtn:SetPoint("TOPRIGHT", -12, -12)

    c.editBtn = T.Button(c, "Edit", 64, 26, "gold")
    c.editBtn:SetPoint("RIGHT", c.delBtn, "LEFT", -5, 0)

    c.whisperBtn = T.Button(c, "Whisper", 68, 26, "ghost")
    c.whisperBtn:SetPoint("RIGHT", c.editBtn, "LEFT", -5, 0)

    c.bountyBtn = T.Button(c, "+ Bounty", 76, 26, "dark")
    c.bountyBtn:SetPoint("RIGHT", c.whisperBtn, "LEFT", -5, 0)

    -- Spacious multi-line note body box
    c.bodyBox = CreateFrame("Frame", nil, c)
    c.bodyBox:SetPoint("TOPLEFT", 14, -66)
    c.bodyBox:SetPoint("TOPRIGHT", -14, -66)
    T.Box(c.bodyBox, T.C.inset, { 0.18, 0.16, 0.23, 0.90 })

    c.body = c.bodyBox:CreateFontString(nil, "OVERLAY")
    T.Font(c.body, 11, T.C.ivory)
    c.body:SetPoint("TOPLEFT", 10, -8)
    c.body:SetPoint("TOPRIGHT", -10, -8)
    c.body:SetJustifyH("LEFT")
    c.body:SetWordWrap(true)
    c.body:SetSpacing(3)

    notePool[idx] = c
    return c
end

local function PopulateNoteCard(card, rec, cardW)
    card._rec = rec
    local tag = rec.tag or "neutral"
    local stripCol = T.C.gold
    local pillBg, pillFg, pillBrd, pillTxt = { 0.24, 0.20, 0.12, 0.95 }, T.C.goldBright, T.C.gold, BM.L("NOTE_TAG_NEUTRAL")
    if tag == "kos" then
        stripCol = T.C.crimson
        pillBg, pillFg, pillBrd, pillTxt = T.C.crimsonSoft, T.C.crimson, T.C.crimson, BM.L("NOTE_TAG_KOS")
    elseif tag == "avoid" then
        stripCol = T.C.violet
        pillBg, pillFg, pillBrd, pillTxt = T.C.violetSoft, T.C.violet, T.C.violet, BM.L("NOTE_TAG_AVOID")
    elseif tag == "friend" then
        stripCol = T.C.emerald
        pillBg, pillFg, pillBrd, pillTxt = T.C.emeraldSoft, T.C.emerald, T.C.emerald, BM.L("NOTE_TAG_FRIEND")
    end

    card.strip:SetColorTexture(stripCol[1], stripCol[2], stripCol[3], 1)
    card.avatar:SetClass(rec.class, rec.level)
    card.name:SetText(BM.ColorName(rec.name, rec.class))
    local clsTxt = rec.class and BM.CLASSES[rec.class] or ""
    local raceTxt = rec.race and (rec.race .. " ") or ""
    card.meta:SetText(raceTxt .. clsTxt)

    card.tagPill:SetPill(pillTxt:upper(), pillBg, pillFg, pillBrd)
    if rec.side == "friendly" then
        card.sidePill:SetPill(BM.L("TAG_SAME_FACTION"), T.C.violetSoft, T.C.violet, T.C.violet)
    elseif rec.side == "enemy" then
        card.sidePill:SetPill(BM.L("TAG_ENEMY"), T.C.crimsonSoft, T.C.ivory, T.C.crimson)
    else
        card.sidePill:SetPill("PLAYER", T.C.inset, T.C.muted, T.C.border)
    end

    local noteContract = BM.TopContractOn and BM.TopContractOn(rec.name, rec.guid) or nil
    local liveSt, liveExtra = "unknown", nil
    if BM.Tracker and BM.Tracker.GetOnlineStatus then
        liveSt, liveExtra = BM.Tracker.GetOnlineStatus(rec.name, rec.guid, rec.side, noteContract)
    end
    local displayZone = (liveSt == "online" and type(liveExtra) == "string" and liveExtra ~= "") and liveExtra or rec.zone
    local zPart = (displayZone and displayZone ~= "") and (displayZone .. " • ") or ""
    if liveSt == "online" then
        card.timeLbl:SetText(zPart .. BM.L("ONLINE_NOW"))
    else
        local freshTs = math.max(tonumber(rec.lastOnlineAt) or 0, tonumber(rec.updated) or 0, tonumber(rec.created) or 0)
        card.timeLbl:SetText(zPart .. BM.TimeAgo(freshTs > 0 and freshTs or time()))
    end
    if card.onlineBtn then
        ApplyOnlineBadge(card.onlineBtn, rec.name, rec.guid, rec.side, noteContract)
    end

    card.editBtn:SetLabel(BM.L("BTN_EDIT_NOTE"))
    card.editBtn:SetScript("OnClick", function()
        BM.PlaySFX("click")
        if BM.OpenNoteModal then BM.OpenNoteModal(rec) end
    end)
    card.delBtn:SetScript("OnClick", function()
        BM.PlaySFX("click")
        if BM.DeletePlayerNote(rec.key) then
            BM.Print(BM.L("NOTE_DELETED_MSG", BM.ColorName(rec.name, rec.class)))
        end
    end)

    -- Whisper button (same-faction / unknown-side noted players)
    local canWhisper = (rec.side ~= "enemy") and rec.name and rec.name ~= ""
    if card.whisperBtn then
        if canWhisper then
            card.whisperBtn:SetLabel(BM.L("BTN_WHISPER"))
            card.whisperBtn:SetScript("OnClick", function()
                BM.PlaySFX("click")
                OpenWhisper(rec.name)
            end)
            card.whisperBtn:Show()
        else
            card.whisperBtn:Hide()
        end
    end

    local canBounty = rec.guid and rec.guid:find("^Player%-") and (BM.ALLOW_SAME_FACTION or rec.side ~= "friendly")
    if canBounty then
        card.bountyBtn:ClearAllPoints()
        if canWhisper and card.whisperBtn then
            card.bountyBtn:SetPoint("RIGHT", card.whisperBtn, "LEFT", -5, 0)
        else
            card.bountyBtn:SetPoint("RIGHT", card.editBtn, "LEFT", -5, 0)
        end
        card.bountyBtn:SetLabel(BM.L("BTN_TO_BOUNTY"))
        card.bountyBtn:SetScript("OnClick", function()
            BM.PlaySFX("click")
            if BM.OpenPostModal then
                BM.OpenPostModal({
                    name = rec.name, guid = rec.guid, side = rec.side,
                    class = rec.class, race = rec.race, level = rec.level,
                    note = (rec.note or ""):gsub("\n+", " "):sub(1, 140),
                })
            end
        end)
        card.bountyBtn:Show()
    else
        card.bountyBtn:Hide()
    end

    local innerTextW = math.max(300, (cardW or 630) - 48)
    card.body:SetWidth(innerTextW)
    card.body:SetText(rec.note or "")
    local textH = math.max(32, math.ceil(card.body:GetStringHeight() or 32))
    local boxH = textH + 18
    card.bodyBox:SetHeight(boxH)
    local totalH = 66 + boxH + 12
    card:SetHeight(totalH)
    return totalH
end

-- ---------------------------------------------------------------------------
-- Refresh Board State
-- ---------------------------------------------------------------------------
function BM.RefreshBoard()
    if not win or not win:IsShown() then return end

    local zone, mapID = BM.CurrentZone()
    local zoneCount = BM.CountZoneActive(zone, mapID)
    local allCount = BM.CountAllActive()
    local peerCount = BM.Sync and BM.Sync.PeerCount() or 0

    local chID = BM.Sync and BM.Sync.GetBountyChannelID()
    if chID then
        win.chanBtn.text:SetText("• #" .. BM.Sync.ChannelName() .. " (/" .. chID .. ")")
        win.chanBtn.text:SetTextColor(T.C.emerald[1], T.C.emerald[2], T.C.emerald[3], 1)
        win.chanBtn._bg:SetColorTexture(T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], T.C.emeraldSoft[4])
        T.SetBorderColor(win.chanBtn, T.C.emerald)
    else
        win.chanBtn.text:SetText("Join #" .. (BM.Sync and BM.Sync.ChannelName() or "BountyMaster"))
        win.chanBtn.text:SetTextColor(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
        win.chanBtn._bg:SetColorTexture(T.C.inset[1], T.C.inset[2], T.C.inset[3], T.C.inset[4])
        T.SetBorderColor(win.chanBtn, T.C.goldDim)
    end
    win.chanBtn:SetWidth(math.max(112, (win.chanBtn.text:GetStringWidth() or 80) + 16))

    if BM.demoMode then
        win.peerPill:SetPill("DEMO PREVIEW", T.C.crimsonSoft, T.C.goldBright, T.C.crimson)
        win.demoBtn:SetLabel(BM.L("BTN_EXIT_DEMO"))
        win.postBtn:SetLabel(BM.L("BTN_POST_BOUNTY"))
    elseif BM.Me() and BM.IsBanned(BM.Me()) then
        win.peerPill:SetPill("BANNED (2/2 STRIKES)", T.C.crimsonSoft, T.C.crimson, T.C.crimson)
        win.demoBtn:SetLabel(BM.L("BTN_PREVIEW_DEMO"))
        win.postBtn:SetLabel(BM.L("BTN_BANNED"))
    else
        local myLid, myLnum = 0, 0
        if BM.GetMyLayer then myLid, myLnum = BM.GetMyLayer() end
        local myLLbl = BM.FormatLayerLabel and BM.FormatLayerLabel(myLid, myLnum) or nil
        local pTxt
        if myLLbl then
            pTxt = myLLbl .. " • " .. allCount .. " Active"
        else
            pTxt = peerCount > 0 and ("Mesh: " .. peerCount .. " peers") or (allCount .. " Active")
        end
        win.peerPill:SetPill(pTxt, T.C.inset, (myLLbl or peerCount > 0) and T.C.goldBright or T.C.muted, (myLLbl or peerCount > 0) and T.C.goldDim or T.C.border)
        win.demoBtn:SetLabel(BM.L("BTN_PREVIEW_DEMO"))
        win.postBtn:SetLabel(BM.L("BTN_POST_BOUNTY"))
    end

    -- Refresh bilingual UI labels live
    local isTr = BM.GetLang and BM.GetLang() == "tr"
    win.brandSub:SetText(BM.L("BRAND_SUB"))
    win.syncBtn:SetLabel(BM.L("BTN_SYNC_NOW"))
    if win.langBtn then
        win.langBtn:SetLabel(isTr and "|cFF9A92A6EN|r | |cFFF2CE74TR|r" or "|cFFF2CE74EN|r | |cFF9A92A6TR|r")
    end
    win.mpHint:SetText(BM.L("MY_PROFILE_HINT"))
    win.navBtns.global.title:SetText(BM.L("NAV_GLOBAL"))
    win.navBtns.global.sub:SetText(BM.L("NAV_GLOBAL_SUB"))
    win.navBtns.notes.title:SetText(BM.L("NAV_NOTES"))
    win.navBtns.notes.sub:SetText(BM.L("NAV_NOTES_SUB"))
    win.navBtns.leaderboard.title:SetText(BM.L("NAV_LB"))
    win.navBtns.leaderboard.sub:SetText(BM.L("NAV_LB_SUB"))
    win.navBtns.zone.title:SetText(BM.L("NAV_ZONE"))
    win.navBtns.mine.title:SetText(BM.L("NAV_MINE"))
    win.navBtns.mine.sub:SetText(BM.L("NAV_MINE_SUB"))
    win.navBtns.history.title:SetText(BM.L("NAV_HISTORY"))
    win.navBtns.history.sub:SetText(BM.L("NAV_HISTORY_SUB"))
    win.navBtns.settings.title:SetText(BM.L("NAV_SETTINGS"))
    win.navBtns.settings.sub:SetText(BM.L("NAV_SETTINGS_SUB"))
    if win.sortBtns then
        win.sortBtns.gold:SetLabel(BM.L("SORT_GOLD"))
        win.sortBtns.newest:SetLabel(BM.L("SORT_NEWEST"))
        win.sortBtns.spotted:SetLabel(BM.L("SORT_SPOTTED"))
    end
    if win.sideBtns then
        win.sideBtns.all:SetLabel(BM.L("SIDE_ALL"))
        win.sideBtns.enemy:SetLabel(BM.L("SIDE_ENEMY"))
        win.sideBtns.friendly:SetLabel(BM.L("SIDE_FRIENDLY"))
    end
    win.emptyPost:SetLabel(BM.L("BTN_POST_FIRST"))
    win.emptyDemo:SetLabel(BM.L("BTN_PREVIEW_DEMO"))

    for id, nb in pairs(win.navBtns) do
        local sel = (id == activeTab)
        nb.bar:SetShown(sel)
        if sel then
            nb._bg:SetColorTexture(0.145, 0.133, 0.180, 1)
            T.SetBorderColor(nb, T.C.goldDim)
            nb.title:SetTextColor(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
        else
            nb._bg:SetColorTexture(T.C.rail[1], T.C.rail[2], T.C.rail[3], 1)
            T.SetBorderColor(nb, { 0, 0, 0, 0 })
            nb.title:SetTextColor(T.C.ivory[1], T.C.ivory[2], T.C.ivory[3], 1)
        end
    end
    -- Update Hero Mini-Profile Card in Left Rail
    local me = BM.Me() or "You"
    local _, myCls = UnitClass("player")
    if SetPortraitTexture and win.mpPortTex then
        pcall(SetPortraitTexture, win.mpPortTex, "player")
    end
    local myRep = BM.demoMode and BM.PlayerReputation(me) or ((BM.char and BM.char.rep) or 0)
    local myRank, myRankCol = BM.ReputationRank(myRep, me)
    win.mpName:SetText(BM.ColorName(me, myCls))
    win.mpRep:SetText(tostring(myRep) .. " Rep")
    win.mpRank:SetText(myRank)
    win.mpRank:SetTextColor(myRankCol[1], myRankCol[2], myRankCol[3], 1)
    T.SetBorderColor(win.miniProfile, activeTab == "profile" and T.C.goldBright or T.C.gold, T.C.goldBright)

    if win.compCard then
        local liveOn = BM.IsCompanionConnected and BM.IsCompanionConnected()
        if liveOn then
            win.compCard._bg:SetColorTexture(T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], T.C.emeraldSoft[4])
            T.SetBorderColor(win.compCard, T.C.emerald)
            win.compTitle:SetText(BM.L("LIVE_CONNECTED"))
            win.compSub:SetText(BM.L("LIVE_CONNECTED_SUB"))
        else
            win.compCard._bg:SetColorTexture(T.C.crimsonSoft[1], T.C.crimsonSoft[2], T.C.crimsonSoft[3], T.C.crimsonSoft[4])
            T.SetBorderColor(win.compCard, T.C.crimson)
            win.compTitle:SetText(BM.L("LIVE_OFFLINE"))
            win.compSub:SetText(BM.L("LIVE_OFFLINE_SUB"))
        end
    end

    win.navBtns.global.count:SetPill(tostring(allCount))
    win.navBtns.notes.count:SetPill(tostring(BM.CountPlayerNotes and BM.CountPlayerNotes() or 0))
    win.navBtns.zone.sub:SetText(zone)
    win.navBtns.zone.count:SetPill(tostring(zoneCount))
    win.navBtns.leaderboard.count:SetPill(tostring(#BM.GetLeaderboard()))
    win.navBtns.mine.count:SetPill(tostring(#BM.GetContracts({ tab = "mine" })))
    local histCount = #BM.GetContracts({ tab = "history" })
    local owedCount = BM.OwedByMe and #BM.OwedByMe() or 0
    if owedCount > 0 then
        win.navBtns.history.count:SetPill("!" .. tostring(histCount), T.C.crimsonSoft, T.C.goldBright, T.C.crimson)
    else
        win.navBtns.history.count:SetPill(tostring(histCount), T.C.inset, T.C.goldBright, T.C.goldDim)
    end

    local isProfile = (activeTab == "profile")
    local isSettings = (activeTab == "settings")
    local isLB = (activeTab == "leaderboard")
    local isNotes = (activeTab == "notes")
    win.toolbar:SetShown(not isSettings and not isProfile)
    win.scroll:SetShown(not isSettings and not isProfile)
    win.profilePane:SetShown(isProfile)
    win.settingsPane:SetShown(isSettings)
    if isProfile then
        win.empty:Hide()
        win.profilePane:Refresh()
        return
    end
    if isSettings then
        win.empty:Hide()
        win.settingsPane:SyncFromDB()
        return
    end

    if win.searchBox then
        win.searchBox:SetWidth((isNotes or BM.ALLOW_SAME_FACTION) and 158 or 280)
    end
    -- Hide faction filter pills when same-faction marks are disabled, on Leaderboard, or on Player Notes
    for _, fb in pairs(win.sideBtns) do fb:SetShown(BM.ALLOW_SAME_FACTION and not isLB and not isNotes) end
    for _, sb in pairs(win.sortBtns) do sb:SetShown(not isLB and not isNotes) end
    if win.layerFilterBtn then
        win.layerFilterBtn:SetShown(not isLB and not isNotes and (activeTab == "global" or activeTab == "zone"))
        win.layerFilterBtn:SetLabel(BM.L("FILTER_MY_LAYER"))
        if myLayerOnly then
            win.layerFilterBtn._bg:SetColorTexture(T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], 0.95)
            T.SetBorderColor(win.layerFilterBtn, T.C.emerald)
            win.layerFilterBtn.label:SetTextColor(T.C.emerald[1], T.C.emerald[2], T.C.emerald[3], 1)
        else
            win.layerFilterBtn._bg:SetColorTexture(0.11, 0.10, 0.14, 0.45)
            T.SetBorderColor(win.layerFilterBtn, T.C.border)
            win.layerFilterBtn.label:SetTextColor(T.C.muted[1], T.C.muted[2], T.C.muted[3], 1)
        end
    end
    if win.noteTagBtns then
        for id, nb in pairs(win.noteTagBtns) do
            nb:SetShown(isNotes)
            if isNotes then
                nb:SetLabel(BM.L(nb._lk))
                if id == noteTagFilter then
                    nb._bg:SetColorTexture(0.24, 0.20, 0.12, 0.95)
                    T.SetBorderColor(nb, T.C.gold)
                    nb.label:SetTextColor(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
                else
                    nb._bg:SetColorTexture(0.11, 0.10, 0.14, 0.45)
                    T.SetBorderColor(nb, T.C.border)
                    nb.label:SetTextColor(T.C.muted[1], T.C.muted[2], T.C.muted[3], 1)
                end
            end
        end
    end
    if win.addNoteBtn then
        win.addNoteBtn:SetShown(isNotes)
        win.addNoteBtn:SetLabel(BM.L("BTN_ADD_NOTE"))
    end

    for i = 1, #cardPool do cardPool[i]:Hide() end
    for i = 1, #lbPool do lbPool[i]:Hide() end
    for i = 1, #notePool do notePool[i]:Hide() end

    if isNotes then
        local notes = BM.GetAllPlayerNotes and BM.GetAllPlayerNotes(noteTagFilter, searchQuery) or {}
        if #notes == 0 then
            win.empty:Show()
            win.emptyTitle:SetText(BM.L("NOTE_EMPTY_T"))
            win.emptyDesc:SetText(BM.L("NOTE_EMPTY_D"))
            win.emptyPost:SetLabel(BM.L("BTN_ADD_FIRST_NOTE"))
            return
        end
        win.empty:Hide()
        local cardW = (W - RAIL_W - 44)
        win.content:SetWidth(cardW)
        local curY = 0
        for i, rec in ipairs(notes) do
            local nc = AcquireNoteCard(win.content, i)
            nc:ClearAllPoints()
            nc:SetWidth(cardW)
            nc:SetPoint("TOPLEFT", 0, -curY)
            local h = PopulateNoteCard(nc, rec, cardW) or 140
            nc:Show()
            curY = curY + h + CARD_GAP
        end
        win.content:SetHeight(math.max(360, curY + 12))
        return
    end

    if isLB then
        local rows = BM.GetLeaderboard(searchQuery)
        if #rows == 0 then
            win.empty:Show()
            win.emptyTitle:SetText("Global Reputation Leaderboard")
            win.emptyDesc:SetText("Complete bounties (+10 Rep), 2x Honor/Special bounties (+20 Rep), or pay completed bounties (+15 Trust Rep) to climb the Global Leaderboard!")
            return
        end
        win.empty:Hide()
        local rowW = (W - RAIL_W - 44)
        win.content:SetWidth(rowW)
        for i, rowData in ipairs(rows) do
            local r = AcquireLeaderRow(win.content, i)
            r:ClearAllPoints()
            r:SetWidth(rowW)
            r:SetPoint("TOPLEFT", 0, -((i - 1) * (LB_ROW_H + LB_GAP)))
            PopulateLeaderRow(r, i, rowData)
            r:Show()
        end
        win.content:SetHeight(math.max(360, #rows * (LB_ROW_H + LB_GAP) + 12))
        return
    end

    -- Faction filter highlights
    for id, fb in pairs(win.sideBtns) do
        if id == sideFilter then
            if id == "friendly" then
                fb._bg:SetColorTexture(0.30, 0.15, 0.44, 0.95)
                T.SetBorderColor(fb, T.C.violet)
                fb.label:SetTextColor(0.96, 0.88, 1, 1)
            elseif id == "enemy" then
                fb._bg:SetColorTexture(0.42, 0.12, 0.14, 0.95)
                T.SetBorderColor(fb, T.C.crimson)
                fb.label:SetTextColor(1, 0.92, 0.88, 1)
            else
                fb._bg:SetColorTexture(0.24, 0.20, 0.12, 0.95)
                T.SetBorderColor(fb, T.C.gold)
                fb.label:SetTextColor(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
            end
        else
            fb._bg:SetColorTexture(0.11, 0.10, 0.14, 0.45)
            T.SetBorderColor(fb, T.C.border)
            fb.label:SetTextColor(T.C.muted[1], T.C.muted[2], T.C.muted[3], 1)
        end
    end

    for id, sb in pairs(win.sortBtns) do
        if id == sortBy then
            sb._bg:SetColorTexture(0.24, 0.20, 0.12, 0.95)
            T.SetBorderColor(sb, T.C.gold)
            sb.label:SetTextColor(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
        else
            sb._bg:SetColorTexture(0.11, 0.10, 0.14, 0.45)
            T.SetBorderColor(sb, T.C.border)
            sb.label:SetTextColor(T.C.muted[1], T.C.muted[2], T.C.muted[3], 1)
        end
    end

    local list = BM.GetContracts({ tab = activeTab, side = sideFilter, sortBy = sortBy, search = searchQuery, myLayerOnly = myLayerOnly and (activeTab == "global" or activeTab == "zone") })
    for i = 1, #cardPool do cardPool[i]:Hide() end

    if #list == 0 then
        win.empty:Show()
        if activeTab == "global" then
            win.emptyTitle:SetText(BM.L("EMPTY_GLOBAL_T"))
            win.emptyDesc:SetText(BM.L("EMPTY_GLOBAL_D"))
        elseif activeTab == "zone" then
            win.emptyTitle:SetText(BM.L("EMPTY_ZONE_T", zone))
            win.emptyDesc:SetText(BM.L("EMPTY_ZONE_D"))
        elseif activeTab == "mine" then
            win.emptyTitle:SetText(BM.L("EMPTY_MINE_T"))
            win.emptyDesc:SetText(BM.L("EMPTY_MINE_D"))
        else
            win.emptyTitle:SetText(BM.L("EMPTY_HIST_T"))
            win.emptyDesc:SetText(BM.L("EMPTY_HIST_D"))
        end
        return
    end

    win.empty:Hide()
    local cardW = (W - RAIL_W - 44)
    win.content:SetWidth(cardW)
    local curY = 0
    local scrollTargetY = nil
    for i, item in ipairs(list) do
        local card = AcquireCard(win.content, i)
        card:ClearAllPoints()
        card:SetWidth(cardW)
        card:SetPoint("TOPLEFT", 0, -curY)
        if expandedKey and item.key == expandedKey then
            scrollTargetY = curY
        end
        local h = PopulateCard(card, item) or CARD_H
        card:Show()
        curY = curY + h + CARD_GAP
    end
    win.content:SetHeight(math.max(360, curY + 12))
    if scrollTargetY and win._pendingScrollToKey and win._pendingScrollToKey == expandedKey then
        win._pendingScrollToKey = nil
        if win.scroll and win.scroll.SetVerticalScroll then
            local maxScroll = math.max(0, (curY + 12) - (win.scroll:GetHeight() or 400))
            win.scroll:SetVerticalScroll(math.min(scrollTargetY, maxScroll))
        end
    end
end

function BM.OpenBoard(tab, focusKey)
    local f = BuildBoard()
    if tab then activeTab = tab end
    if focusKey and focusKey ~= "" then
        sideFilter = "all"
        myLayerOnly = false
        searchQuery = ""
        if f.searchBox and f.searchBox.SetText then f.searchBox:SetText("") end
        expandedKey = focusKey
        f._pendingScrollToKey = focusKey
    end
    f:Show()
    f:Raise()
    if activeTab == "notes" and BM.Tracker and BM.Tracker.QueueNotesOnlineRefresh then
        BM.Tracker.QueueNotesOnlineRefresh(false)
    end
    BM.RefreshBoard()
end

function BM.ToggleBoard()
    local f = BuildBoard()
    if f:IsShown() then f:Hide() else BM.OpenBoard() end
end

function BM.StartBoard()
    BM.Listen("CONTRACTS_CHANGED", BM.RefreshBoard)
    BM.Listen("NOTES_CHANGED", BM.RefreshBoard)
    BM.Listen("PRESENCE_CHANGED", BM.RefreshBoard)
    BM.Listen("ZONE_CHANGED", BM.RefreshBoard)
    BM.Listen("PEERS_CHANGED", BM.RefreshBoard)
    BM.Listen("CHANNEL_CHANGED", BM.RefreshBoard)
    BM.Listen("LANG_CHANGED", BM.RefreshBoard)
    BM.Listen("LAYER_CHANGED", BM.RefreshBoard)
    BM.Listen("CONTRACT_FULFILLED", function(c, isLocalKill)
        local me = BM.Me()
        local isMyPosted = c and me and BM.SamePlayer(c.poster, me) and not isLocalKill
        if isMyPosted or isLocalKill or BM.demoMode then
            activeTab = "history"
            if win and win:IsShown() then
                BM.RefreshBoard()
            elseif (isMyPosted or BM.demoMode) and not (InCombatLockdown and InCombatLockdown()) then
                BM.OpenBoard("history")
            end
        end
    end)
    -- Periodically expire 1-hour hunter jobs & update 15-min retry cooldowns live
    C_Timer.NewTicker(15, function()
        if BM.AuditHunterJobs then BM.AuditHunterJobs() end
        if win and win:IsShown() then BM.RefreshBoard() end
    end)
end
