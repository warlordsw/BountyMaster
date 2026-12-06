-- Bounty Master - Draggable Minimap Medallion, Slash Commands, and Addon Bootstrap
local ADDON, BM = ...
local T = BM.Theme

local miniBtn

local function UpdateMinimapPos()
    if not miniBtn or not Minimap then return end
    local angle = math.rad((BM.db and BM.db.minimapAngle) or 150)
    -- Compute outer rim radius dynamically from the live Minimap frame (WoW: Forever uses larger ~200px minimap)
    local mw = Minimap:GetWidth() or 198
    local radius = (mw * 0.5) + 5
    local x = math.cos(angle) * radius
    local y = math.sin(angle) * radius
    miniBtn:ClearAllPoints()
    miniBtn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function UpdateMinimapBadge()
    if not miniBtn then return end
    local n = BM.CountAllActive()
    if n > 0 then
        miniBtn.badgeText:SetText(n > 99 and "99+" or tostring(n))
        miniBtn.badge:Show()
    else
        miniBtn.badge:Hide()
    end
end

local function BuildMinimapButton()
    if miniBtn or not Minimap then return end
    local b = CreateFrame("Button", "BountyMasterMinimapButton", Minimap)
    b:SetSize(32, 32)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(26, 26)
    b.icon:SetPoint("CENTER")
    b.icon:SetTexture(BM.MEDIA .. "emblem")

    b.ring = b:CreateTexture(nil, "OVERLAY")
    b.ring:SetAllPoints()
    b.ring:SetTexture(BM.MEDIA .. "ring")

    b.badge = CreateFrame("Frame", nil, b)
    b.badge:SetSize(18, 15)
    b.badge:SetPoint("TOPRIGHT", 4, 4)
    b.badge:SetFrameLevel(b:GetFrameLevel() + 4)
    T.Box(b.badge, T.C.crimson, T.C.goldBright)
    b.badgeText = b.badge:CreateFontString(nil, "OVERLAY")
    T.Font(b.badgeText, 9, T.C.ivory)
    b.badgeText:SetPoint("CENTER", 0, 0)
    b.badge:Hide()

    b:SetScript("OnDragStart", function(self)
        self._dragging = true
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            local deg = math.deg(math.atan2(cy - my, cx - mx))
            if BM.db then BM.db.minimapAngle = deg end
            UpdateMinimapPos()
        end)
    end)
    b:SetScript("OnDragStop", function(self)
        self._dragging = false
        self:SetScript("OnUpdate", nil)
    end)

    b:SetScript("OnClick", function(_, btn)
        BM.PlaySFX("click")
        if btn == "RightButton" then
            BM.OpenPostModal()
        else
            BM.ToggleBoard()
        end
    end)

    b:SetScript("OnEnter", function(self)
        local zone = BM.CurrentZone()
        local zn = BM.CountZoneActive()
        local an = BM.CountAllActive()
        local peers = BM.Sync and BM.Sync.PeerCount() or 0
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("|cFFD4A84BBounty|r |cFFEFE8DAMaster|r  |cFF9A92A6v" .. BM.VERSION .. "|r")
        GameTooltip:AddDoubleLine(BM.L("TIP_ACTIVE"), "|cFFF2CE74" .. an .. "|r", 0.7, 0.7, 0.75)
        GameTooltip:AddDoubleLine(BM.L("TIP_IN_ZONE", zone), "|cFFEFE8DA" .. zn .. "|r", 0.7, 0.7, 0.75)
        GameTooltip:AddDoubleLine(BM.L("TIP_PEERS"), "|cFF38B27A" .. peers .. "|r", 0.7, 0.7, 0.75)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(BM.L("TIP_LEFT"), 0.85, 0.85, 0.85)
        GameTooltip:AddLine(BM.L("TIP_RIGHT"), 0.85, 0.85, 0.85)
        GameTooltip:AddLine(BM.L("TIP_DRAG"), 0.6, 0.6, 0.65)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    miniBtn = b
    UpdateMinimapPos()
    UpdateMinimapBadge()
end

-- ---------------------------------------------------------------------------
-- Slash commands: /bm, /bounty, /bountymaster
-- ---------------------------------------------------------------------------
SLASH_BOUNTYMASTER1 = "/bm"
SLASH_BOUNTYMASTER2 = "/bounty"
SLASH_BOUNTYMASTER3 = "/bountymaster"

SlashCmdList["BOUNTYMASTER"] = function(raw)
    local cmd = strtrim(tostring(raw or "")):lower()
    if cmd == "" or cmd == "open" or cmd == "board" then
        BM.ToggleBoard()
    elseif cmd == "post" or cmd == "new" then
        BM.OpenPostModal()
    elseif cmd == "note" then
        if BM.OpenNoteModal then BM.OpenNoteModal() end
    elseif cmd == "notes" or cmd == "notlar" then
        BM.OpenBoard("notes")
    elseif cmd == "testnote" then
        if BM.Alerts and BM.Alerts.TestNoteAlert then BM.Alerts.TestNoteAlert() end
    elseif cmd == "join" then
        if BM.Sync then BM.Sync.JoinBountyChannel(true) end
    elseif cmd == "payout" or cmd == "mail" then
        if BM.Payout then BM.Payout.TogglePreview() end
    elseif cmd == "fx" or cmd == "killfx" or cmd == "anim" then
        if BM.KillFX then BM.KillFX.PlayDemo() end
    elseif cmd == "proof" or cmd == "ss" or cmd == "photo" then
        if BM.ProofCapture then BM.ProofCapture.StartDemo() end
    elseif cmd == "viewproof" or cmd == "showproof" then
        if BM.OpenProofViewer then BM.OpenProofViewer(BM.db and BM.db.latestProof or {}) end
    elseif cmd == "wanted" then
        if BM.Alerts and BM.Alerts.TestBountyOnYou then BM.Alerts.TestBountyOnYou() end
    elseif cmd == "hop" or cmd == "layer" then
        BM.Fire("LAYER_HOP_REQUEST", nil, "Lyra Dawn", 0, 0, "Vexblade", BM.CurrentZone(), "ROGUE", 60, true)
    elseif cmd == "companion" or cmd == "livesync" or cmd == "download" then
        if BM.OpenCompanionModal then BM.OpenCompanionModal() end
    elseif cmd == "lang" or cmd == "language" or cmd == "en" or cmd == "tr" or cmd == "lang en" or cmd == "lang tr" then
        local targetLang = (cmd == "tr" or cmd == "lang tr") and "tr" or ((cmd == "en" or cmd == "lang en") and "en" or nil)
        local chosen = targetLang and BM.SetLang(targetLang) or BM.ToggleLang()
        BM.Print("Language switched to: |cFFF2CE74" .. (chosen == "tr" and "Türkçe (TR)" or "English (EN)") .. "|r")
    elseif cmd == "lb" or cmd == "top" or cmd == "rep" or cmd == "leaderboard" then
        BM.OpenBoard("leaderboard")
    elseif cmd == "profile" or cmd == "me" then
        BM.OpenBoard("profile")
    elseif cmd == "sync" then
        if BM.Sync then
            BM.Sync.RequestGlobalSync(true)
            BM.Print("Global sync pulse sent.")
        end
    elseif cmd == "demo" then
        local on = BM.ToggleDemoMode()
        BM.OpenBoard("global")
        BM.Print(on and "Demo mode ON." or "Demo mode OFF.")
    elseif cmd == "settings" or cmd == "options" then
        BM.OpenBoard("settings")
    elseif cmd == "debug" then
        BM.debug = not BM.debug
        BM.Print("Debug logging: " .. (BM.debug and "ON" or "OFF"))
    else
        BM.Print("Commands: |cFFF2CE74/bm|r (board), |cFFF2CE74/bm post|r (new bounty), |cFFF2CE74/bm join|r (join #BountyMaster), |cFFF2CE74/bm sync|r (sync), |cFFF2CE74/bm demo|r (preview)")
    end
end

-- ---------------------------------------------------------------------------
-- Bootstrap on PLAYER_LOGIN
-- ---------------------------------------------------------------------------
BM.On("PLAYER_LOGIN", function()
    BM.InitStore()
    BM.Sync.Start()
    BM.Tracker.Start()
    BM.Alerts.Start()
    BM.KillFX.Start()
    if BM.ProofCapture then BM.ProofCapture.Start() end
    if BM.ProofBridge then BM.ProofBridge.Start() end
    BM.StartBoard()
    BM.Payout.Start()
    BM.StartMapPins()
    BuildMinimapButton()

    BM.Listen("CONTRACTS_CHANGED", UpdateMinimapBadge)
    BM.Listen("ZONE_CHANGED", UpdateMinimapBadge)

    -- Refresh companionPlayer after full world load & right before /reload or logout flushes SavedVariables
    BM.On("PLAYER_ENTERING_WORLD", function()
        if BM.RefreshCompanionPlayer then BM.RefreshCompanionPlayer() end
    end)
    BM.On("PLAYER_LOGOUT", function()
        if BM.RefreshCompanionPlayer then BM.RefreshCompanionPlayer() end
    end)
    C_Timer.After(2.0, function()
        if BM.RefreshCompanionPlayer then BM.RefreshCompanionPlayer() end
    end)

    BM.Print(("v%s loaded (Silent Global Network). Type |cFFF2CE74/bm|r or |cFFF2CE74/bm companion|r for Live Sync info."):format(BM.VERSION))

    -- Only auto-open the UI ONCE on brand-new first install (never again on subsequent logins/reloads)
    C_Timer.After(0.6, function()
        if not (BM.db and not BM.db.firstInstallWelcomeDone) then return end
        BM.db.firstInstallWelcomeDone = true
        if not BM.db.hideCompanionPrompt and not (BM.IsCompanionConnected and BM.IsCompanionConnected()) then
            if BM.OpenCompanionModal then
                BM.OpenCompanionModal({ openBoardAfter = true })
            end
        elseif BM.OpenBoard then
            BM.OpenBoard("global")
        end
    end)
end)
