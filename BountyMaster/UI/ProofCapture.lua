-- Bounty Master - Mandatory Corpse Proof Screenshot Capture + Watermark Seal
-- After slaying a bounty target (PARTY_KILL), the hunter MUST click the target's corpse
-- (so Target Frame + Nameplate/Name are visible) and press the 1-click "Snap Proof Photo"
-- button. The addon stamps a verified Bounty Proof Seal, calls WoW's native Screenshot(),
-- and only then officially fulfills the contract!
local ADDON, BM = ...
local T = BM.Theme

local Proof = {}
BM.ProofCapture = Proof

local promptFrame
local sealFrame
local barcodeFrame
local corpseTagFrame
local IsTargetValidCorpse
local pending = nil   -- { contracts, victimName, victimGUID, zone, hunter, killerLevel, startedAt, expiresAt, isDemo, clickX, clickY }
local ticker
local snapping = false
local lastTargetClickX, lastTargetClickY = nil, nil

local PROOF_WINDOW_SEC = 120

local function RecordTargetClickPos()
    if not (UnitExists("target") and GetCursorPosition and UIParent) then return end
    local cx, cy = GetCursorPosition()
    local eff = UIParent:GetEffectiveScale() or 1
    local uiW, uiH = UIParent:GetWidth(), UIParent:GetHeight()
    if cx and cy and uiW and uiH and uiW > 0 and uiH > 0 then
        local nx = (cx / eff) / uiW
        local ny = 1.0 - ((cy / eff) / uiH)
        -- Only record when user clicked in the 3D world (away from edge HUD bars)
        if nx >= 0.06 and nx <= 0.94 and ny >= 0.06 and ny <= 0.86 then
            lastTargetClickX = nx
            lastTargetClickY = ny
        end
    end
    if pending and pending.isDemo then
        local tName = BM.UnitKey("target") or UnitName("target")
        if tName and tName ~= "" and not BM.IsSecret(tName) then
            pending.victimName = tName
        end
        pending.clickX = lastTargetClickX
        pending.clickY = lastTargetClickY
    elseif pending and IsTargetValidCorpse and lastTargetClickX then
        pending.clickX = lastTargetClickX
        pending.clickY = lastTargetClickY
    end
end

IsTargetValidCorpse = function()
    if not pending then return false end
    if not UnitExists("target") then return false end

    -- In /bm proof demo mode, allow ANY targeted unit so the user can test immediately
    if pending.isDemo then
        return true
    end

    if not UnitIsDeadOrGhost("target") then
        return false, "alive"
    end

    local tGuid = UnitGUID("target")
    if not BM.IsSecret(tGuid) and type(tGuid) == "string" and type(pending.victimGUID) == "string" and pending.victimGUID:find("^Player%-") then
        -- Strict GUID verification: if we have the real victim Player-GUID, target MUST match exact GUID!
        return (tGuid == pending.victimGUID) and true or false, "wrong"
    end
    local tName = BM.UnitKey("target")
    if tName and pending.victimName and BM.SamePlayer(tName, pending.victimName) then
        return true
    end
    return false, "wrong"
end

local function EnsureSealFrame()
    if sealFrame then return sealFrame end
    local f = CreateFrame("Frame", "BountyMasterProofSealFrame", UIParent)
    f:SetSize(490, 56)
    f:SetPoint("TOP", UIParent, "TOP", 0, -40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    T.SkinTexture(f, "header_plate", T.C.goldBright, T.C.goldBright)

    f.emb = f:CreateTexture(nil, "ARTWORK")
    f.emb:SetSize(34, 34)
    f.emb:SetPoint("LEFT", 12, 0)
    f.emb:SetTexture(BM.MEDIA .. "emblem")

    f.top = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.top, 12, T.C.goldBright, "OUTLINE")
    f.top:SetPoint("TOPLEFT", f.emb, "TOPRIGHT", 10, -2)

    f.bot = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.bot, 10, T.C.ivory, "OUTLINE")
    f.bot:SetPoint("TOPLEFT", f.top, "BOTTOMLEFT", 0, -3)

    f:Hide()
    sealFrame = f
    return f
end

-- Resolution-independent, JPEG-proof 24-cell calibration strip embedded ONLY during the 0.4s Screenshot()
-- so Companion auto-crops & zooms tightly onto the exact targeted character with ZERO /reload!
local function EnsureBarcodeFrame()
    if barcodeFrame then return barcodeFrame end
    local cellW, cellH, count = 12, 12, 24
    local f = CreateFrame("Frame", "BountyMasterProofBarcode", UIParent)
    f:SetSize(cellW * count, cellH)
    -- Positioned at y = -24 so top-edge addons (y = 0..16) can NEVER overlap Cell 1..2!
    f:SetPoint("TOP", UIParent, "TOP", 0, -24)
    f:SetFrameStrata("TOOLTIP")
    f:SetFrameLevel(999)
    f.cells = {}
    for i = 1, count do
        local t = f:CreateTexture(nil, "OVERLAY")
        t:SetSize(cellW, cellH)
        t:SetPoint("TOPLEFT", (i - 1) * cellW, 0)
        t:SetColorTexture(0, 0, 0, 1)
        f.cells[i] = t
    end
    f:Hide()
    barcodeFrame = f
    return f
end

local function ByteXor(a, b)
    local res, p = 0, 1
    while a > 0 or b > 0 do
        local ra, rb = a % 2, b % 2
        if ra ~= rb then res = res + p end
        a = math.floor(a / 2)
        b = math.floor(b / 2)
        p = p * 2
    end
    return res
end

local function UpdateSealBarcode(cropX, cropY, hasPlate, isPlate)
    local bf = EnsureBarcodeFrame()
    local qx = math.max(0, math.min(255, math.floor((tonumber(cropX) or 0.5) * 255 + 0.5)))
    local qy = math.max(0, math.min(255, math.floor((tonumber(cropY) or 0.46) * 255 + 0.5)))
    local hp = hasPlate and 1 or 0
    local ip = isPlate and 1 or 0
    local chk = ByteXor(ByteXor(qx, qy), ByteXor(hp * 5, ip * 3)) % 8

    -- Finder prefix: Magenta + Cyan
    bf.cells[1]:SetColorTexture(1, 0, 1, 1)
    bf.cells[2]:SetColorTexture(0, 1, 1, 1)

    local bits = {}
    for b = 7, 0, -1 do bits[#bits + 1] = math.floor(qx / (2 ^ b)) % 2 end
    for b = 7, 0, -1 do bits[#bits + 1] = math.floor(qy / (2 ^ b)) % 2 end
    bits[#bits + 1] = hp
    bits[#bits + 1] = ip
    for b = 2, 0, -1 do bits[#bits + 1] = math.floor(chk / (2 ^ b)) % 2 end

    for idx = 1, 21 do
        local v = bits[idx] == 1 and 1 or 0
        bf.cells[idx + 2]:SetColorTexture(v, v, v, 1)
    end
    -- Finder suffix: Magenta
    bf.cells[24]:SetColorTexture(1, 0, 1, 1)
    bf:Show()
end

-- Compact Kill-Proof Target Badge stamped right inside the bottom-left corner of the zoomed crop box
-- during the 0.35s Screenshot() — because WoW hides Nameplates on dead corpses!
-- Shows live Blizzard SetPortraitTexture("target"), exact Target Name, Level, Class, DEAD status & GUID!
local function EnsureCorpseTagFrame()
    if corpseTagFrame then return corpseTagFrame end
    local f = CreateFrame("Frame", "BountyMasterCorpseTag", UIParent)
    f:SetSize(276, 54)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(990)
    T.Box(f, { 0.06, 0.04, 0.08, 0.92 }, T.C.gold, T.C.goldBright)

    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetWidth(4)
    f.accent:SetPoint("TOPLEFT", 1, -1)
    f.accent:SetPoint("BOTTOMLEFT", 1, 1)
    f.accent:SetColorTexture(T.C.crimson[1], T.C.crimson[2], T.C.crimson[3], 1)

    f.port = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.port:SetSize(38, 38)
    f.port:SetPoint("LEFT", 10, 0)
    local mask = f:CreateMaskTexture()
    mask:SetTexture(T.PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(f.port)
    f.port:AddMaskTexture(mask)

    f.ring = f:CreateTexture(nil, "OVERLAY")
    f.ring:SetSize(46, 46)
    f.ring:SetPoint("CENTER", f.port, "CENTER", 0, 0)
    f.ring:SetTexture(BM.MEDIA .. "wanted_frame")

    f.name = f:CreateFontString(nil, "OVERLAY")
    f.name:SetFont(T.FONT, 13, "OUTLINE")
    f.name:SetPoint("TOPLEFT", f.port, "TOPRIGHT", 9, -1)
    f.name:SetWidth(212)
    f.name:SetJustifyH("LEFT")
    f.name:SetWordWrap(false)

    f.meta = f:CreateFontString(nil, "OVERLAY")
    f.meta:SetFont(T.FONT, 10, "OUTLINE")
    f.meta:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -2)
    f.meta:SetWidth(212)
    f.meta:SetJustifyH("LEFT")
    f.meta:SetWordWrap(false)

    f.stamp = f:CreateFontString(nil, "OVERLAY")
    f.stamp:SetFont(T.FONT, 9, "OUTLINE")
    f.stamp:SetPoint("TOPLEFT", f.meta, "BOTTOMLEFT", 0, -2)
    f.stamp:SetWidth(212)
    f.stamp:SetJustifyH("LEFT")
    f.stamp:SetWordWrap(false)

    f:Hide()
    corpseTagFrame = f
    return f
end

local function ShowCorpseTagInsideCrop(job, cropX, cropY, hasPlate, isPlate)
    if not (UIParent and UnitExists("target")) then return end
    local uiW, uiH = UIParent:GetWidth(), UIParent:GetHeight()
    if not (uiW and uiH and uiW > 0 and uiH > 0) then return end

    local f = EnsureCorpseTagFrame()
    if SetPortraitTexture then
        pcall(SetPortraitTexture, f.port, "target")
    end

    local _, clsTok = UnitClass("target")
    local clsName = (clsTok and BM.CLASSES[clsTok]) or ""
    local lvl = UnitLevel and UnitLevel("target") or 0
    local lvlStr = (lvl and lvl > 0) and ("Lv" .. lvl .. " ") or ""
    local isDead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("target")
    local statusTag = isDead and "|cFFFF4444DEAD • VERIFIED|r" or "|cFF38B27ADEMO • VERIFIED|r"
    local shortGuid = (type(job.victimGUID) == "string" and #job.victimGUID > 6)
        and job.victimGUID:sub(-6) or "DEMO"

    f.name:SetText(BM.ColorName(job.victimName or BM.UnitKey("target") or "Target", clsTok))
    f.meta:SetText(("%s%s  •  %s"):format(lvlStr, clsName ~= "" and clsName or "Target", statusTag))
    f.stamp:SetText(("|cFFF2CE74Slain by %s|r |cFFB8AEC4[%s • %s]|r"):format(
        BM.ShortDisplay(job.hunter or BM.Me() or "Bounty Hunter"), shortGuid, date("%H:%M:%S")
    ))

    -- Compute exact same clamped 16:9 crop rectangle as Companion load_zoomed_proof_image()
    local boxW = hasPlate and (isPlate and 0.32 or 0.38) or 0.42
    local aspect = uiW / uiH
    local boxH = boxW * aspect * (9.0 / 16.0)
    local cx = hasPlate and math.max(0.05, math.min(0.95, cropX or 0.50)) or 0.50
    local yShift = hasPlate and (isPlate and 0.045 or 0.025) or 0.0
    local cy = hasPlate and math.max(0.05, math.min(0.95, (cropY or 0.48) + yShift)) or 0.48

    local x1 = math.max(0, math.min(1.0 - boxW, cx - boxW / 2))
    local y1 = math.max(0, math.min(1.0 - boxH, cy - boxH / 2))
    local y2 = math.min(1.0, y1 + boxH)

    local tagX = (x1 + 0.008) * uiW
    local tagBottomY = (1.0 - y2 + 0.010) * uiH

    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", tagX, tagBottomY)
    f:Show()
end

local function RefreshPrompt()
    if not (promptFrame and promptFrame:IsShown() and pending) then return end
    local L = BM.L
    local rem = math.max(0, math.floor((pending.expiresAt or time()) - time()))
    if rem <= 0 then
        local job = pending
        Proof.Cancel()
        if job and not job.isDemo and job.contracts then
            for i = 1, #job.contracts do
                BM.FulfilContract(job.contracts[i], job.hunter, job.zone, true, {
                    victimGUID = job.victimGUID,
                    killerLevel = job.killerLevel,
                    proofPhoto = false,
                    noPhotoPenalty = true,
                })
            end
            BM.Print(BM.L("PROOF_EXPIRED", BM.ShortDisplay(job.victimName or "?")))
        elseif job then
            BM.Print(BM.L("PROOF_EXPIRED", BM.ShortDisplay(job.victimName or "?")))
        end
        return
    end

    promptFrame.title:SetText(L("PROOF_TITLE"))
    promptFrame.timerTxt:SetText(rem .. "s")

    local ok, reason = IsTargetValidCorpse()
    if ok then
        promptFrame.statusBar._bg:SetColorTexture(T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], 0.92)
        T.SetBorderColor(promptFrame.statusBar, T.C.emerald)
        promptFrame.statusTxt:SetText(L("PROOF_READY", BM.ShortDisplay(pending.victimName)))
        promptFrame.snapBtn:Enable()
        promptFrame.snapBtn:SetAlpha(1.0)
        promptFrame.snapBtn:SetLabel(L("PROOF_BTN_SNAP"))
        promptFrame.snapBtn._bg:SetColorTexture(0.66, 0.50, 0.18, 1.0)
        T.SetBorderColor(promptFrame.snapBtn, T.C.goldBright)
    else
        promptFrame.statusBar._bg:SetColorTexture(T.C.crimsonSoft[1], T.C.crimsonSoft[2], T.C.crimsonSoft[3], 0.92)
        T.SetBorderColor(promptFrame.statusBar, T.C.crimson)
        if reason == "alive" then
            promptFrame.statusTxt:SetText(L("PROOF_NEED_DEAD", BM.ShortDisplay(pending.victimName)))
        else
            promptFrame.statusTxt:SetText(L("PROOF_CLICK_CORPSE", BM.ShortDisplay(pending.victimName)))
        end
        promptFrame.snapBtn:Disable()
        promptFrame.snapBtn:SetAlpha(0.55)
        promptFrame.snapBtn:SetLabel(L("PROOF_BTN_LOCKED"))
        promptFrame.snapBtn._bg:SetColorTexture(0.16, 0.14, 0.18, 0.95)
        T.SetBorderColor(promptFrame.snapBtn, T.C.border)
    end
end

local function ExecuteProofSnap()
    if snapping or not pending then return end
    local ok = IsTargetValidCorpse()
    if not ok then
        RefreshPrompt()
        return
    end
    snapping = true
    local job = pending

    -- Ensure enemy nameplates & 3D floating player names above corpses are visible (safe out of combat)
    local prevFriendPlates = nil
    local prevFriendNames = nil
    if not (InCombatLockdown and InCombatLockdown()) and SetCVar then
        pcall(SetCVar, "nameplateShowEnemies", "1")
        pcall(SetCVar, "UnitNameEnemyPlayerName", "1")
        pcall(SetCVar, "UnitNamePlayerGuild", "1")
        if job.isDemo and GetCVar then
            prevFriendPlates = GetCVar("nameplateShowFriends")
            prevFriendNames = GetCVar("UnitNameFriendlyPlayerName")
            pcall(SetCVar, "nameplateShowFriends", "1")
            pcall(SetCVar, "UnitNameFriendlyPlayerName", "1")
        end
    end

    -- Hide prompt card (and main board if open) momentarily so corpse + nameplate are 100% unobstructed!
    if promptFrame then promptFrame:Hide() end
    local reopenBoard = (BountyMasterBoardFrame and BountyMasterBoardFrame:IsShown()) and true or false
    if reopenBoard then BountyMasterBoardFrame:Hide() end

    -- Show verified Bounty Master Proof Watermark Seal at top of screen
    local seal = EnsureSealFrame()
    local ts = date("%Y-%m-%d %H:%M:%S")
    local shortGuid = (type(job.victimGUID) == "string" and #job.victimGUID > 8)
        and job.victimGUID:sub(-8) or "DEMO"
    seal.top:SetText(("BOUNTY MASTER • VERIFIED KILL PROOF  [%s]"):format(shortGuid))
    seal.bot:SetText(("%s  SLAIN BY  %s  •  %s  •  %s"):format(
        BM.ShortDisplay(job.victimName),
        BM.ShortDisplay(job.hunter),
        job.zone or "Azeroth",
        ts
    ))
    seal:Show()

    local snapEpoch = time()

    -- Pre-read target nameplate / click coordinates inside OnClick (guaranteed hardware event!)
    local preCropX, preCropY, preHasPlate, preIsPlate = 0.50, 0.46, false, false
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit and UIParent then
        local plate = C_NamePlate.GetNamePlateForUnit("target")
        if plate and plate.GetCenter then
            local px, py = plate:GetCenter()
            local uiW, uiH = UIParent:GetWidth(), UIParent:GetHeight()
            if px and py and uiW and uiH and uiW > 0 and uiH > 0 then
                local scale = (plate:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
                preCropX = math.max(0.05, math.min(0.95, (px * scale) / uiW))
                preCropY = math.max(0.05, math.min(0.95, 1.0 - ((py * scale) / uiH)))
                preHasPlate = true
                preIsPlate = true
            end
        end
    end
    if not preHasPlate and (job.clickX or lastTargetClickX) and (job.clickY or lastTargetClickY) then
        preCropX = job.clickX or lastTargetClickX
        preCropY = job.clickY or lastTargetClickY
        preHasPlate = true
        preIsPlate = false
    end

    -- Fire real-time zero-reload Companion capture signal during hardware OnClick!
    if BM.ProofBridge and BM.ProofBridge.SignalProofCaptured then
        local _, myCls = UnitClass and UnitClass("player")
        if job.isDemo then
            BM.ProofBridge.SignalProofCaptured({
                key = "demo#proof_" .. tostring(snapEpoch),
                target = job.victimName,
                doneBy = job.hunter,
                zone = job.zone or "Azeroth",
                reward = 25 * 10000,
                victimGUID = job.victimGUID or "Player-DEMO-PROOF123",
                killerLevel = job.killerLevel or 60,
                killerClass = myCls or "",
                proofAt = snapEpoch,
                cropX = preCropX,
                cropY = preCropY,
                hasPlate = preHasPlate,
                isPlate = preIsPlate,
                isDemo = true,
            })
        elseif job.contracts and job.contracts[1] then
            local c0 = job.contracts[1]
            BM.ProofBridge.SignalProofCaptured({
                key = c0.key,
                target = job.victimName,
                doneBy = job.hunter,
                zone = job.zone or c0.zone or "Azeroth",
                reward = BM.TotalPot(c0),
                victimGUID = job.victimGUID or c0.guid or "",
                killerLevel = job.killerLevel or 0,
                killerClass = myCls or "",
                proofAt = snapEpoch,
                cropX = preCropX,
                cropY = preCropY,
                hasPlate = preHasPlate,
                isPlate = preIsPlate,
                isDemo = false,
            })
        end
    end

    C_Timer.After(0.24, function()
        -- Double-check right before Screenshot() so nobody can swap targets during the 0.24s window!
        if not IsTargetValidCorpse() then
            if sealFrame then sealFrame:Hide() end
            if barcodeFrame then barcodeFrame:Hide() end
            if corpseTagFrame then corpseTagFrame:Hide() end
            if prevFriendPlates ~= nil and not (InCombatLockdown and InCombatLockdown()) and SetCVar then
                pcall(SetCVar, "nameplateShowFriends", prevFriendPlates)
            end
            if prevFriendNames ~= nil and not (InCombatLockdown and InCombatLockdown()) and SetCVar then
                pcall(SetCVar, "UnitNameFriendlyPlayerName", prevFriendNames)
            end
            if reopenBoard and BountyMasterBoardFrame then BountyMasterBoardFrame:Show() end
            snapping = false
            if promptFrame then promptFrame:Show() end
            RefreshPrompt()
            BM.Print("|cFFE5484DProof photo cancelled:|r Target changed before screenshot!")
            return
        end

        -- 1) Prefer live Nameplate coordinates if target has an active nameplate
        -- 2) Otherwise use exact cursor click coordinates from clicking the corpse/character in the 3D world!
        local cropX, cropY, hasPlate, isPlate = 0.50, 0.46, false, false
        if C_NamePlate and C_NamePlate.GetNamePlateForUnit and UIParent then
            local plate = C_NamePlate.GetNamePlateForUnit("target")
            if plate and plate.GetCenter then
                local px, py = plate:GetCenter()
                local uiW, uiH = UIParent:GetWidth(), UIParent:GetHeight()
                if px and py and uiW and uiH and uiW > 0 and uiH > 0 then
                    local scale = (plate:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
                    cropX = math.max(0.05, math.min(0.95, (px * scale) / uiW))
                    cropY = math.max(0.05, math.min(0.95, 1.0 - ((py * scale) / uiH)))
                    hasPlate = true
                    isPlate = true
                end
            end
        end
        if not hasPlate and (job.clickX or lastTargetClickX) and (job.clickY or lastTargetClickY) then
            cropX = job.clickX or lastTargetClickX
            cropY = job.clickY or lastTargetClickY
            hasPlate = true
            isPlate = false
        end

        -- Embed live target coordinates in top calibration strip + stamp verified Dead Target Badge inside crop!
        UpdateSealBarcode(cropX, cropY, hasPlate, isPlate)
        ShowCorpseTagInsideCrop(job, cropX, cropY, hasPlate, isPlate)

        C_Timer.After(0.06, function()
            if not IsTargetValidCorpse() then
                if sealFrame then sealFrame:Hide() end
                if barcodeFrame then barcodeFrame:Hide() end
                if corpseTagFrame then corpseTagFrame:Hide() end
                if prevFriendPlates ~= nil and not (InCombatLockdown and InCombatLockdown()) and SetCVar then
                    pcall(SetCVar, "nameplateShowFriends", prevFriendPlates)
                end
                if prevFriendNames ~= nil and not (InCombatLockdown and InCombatLockdown()) and SetCVar then
                    pcall(SetCVar, "UnitNameFriendlyPlayerName", prevFriendNames)
                end
                if reopenBoard and BountyMasterBoardFrame then BountyMasterBoardFrame:Show() end
                snapping = false
                if promptFrame then promptFrame:Show() end
                RefreshPrompt()
                BM.Print("|cFFE5484DProof photo cancelled:|r Target changed before screenshot!")
                return
            end
            if Screenshot then
                pcall(Screenshot)
            end
            C_Timer.After(0.40, function()
                if sealFrame then sealFrame:Hide() end
                if barcodeFrame then barcodeFrame:Hide() end
                if corpseTagFrame then corpseTagFrame:Hide() end
                if prevFriendPlates ~= nil and not (InCombatLockdown and InCombatLockdown()) and SetCVar then
                    pcall(SetCVar, "nameplateShowFriends", prevFriendPlates)
                end
                if prevFriendNames ~= nil and not (InCombatLockdown and InCombatLockdown()) and SetCVar then
                    pcall(SetCVar, "UnitNameFriendlyPlayerName", prevFriendNames)
                end
                if reopenBoard and BountyMasterBoardFrame then BountyMasterBoardFrame:Show() end
                snapping = false
                pending = nil
                if ticker then ticker:Cancel(); ticker = nil end

                if job.isDemo then
                    BM.Print(BM.L("PROOF_DEMO_DONE"))
                    local demoMeta = {
                        key = "demo#proof_" .. tostring(snapEpoch),
                        target = job.victimName,
                        poster = job.hunter,
                        doneBy = job.hunter,
                        zone = job.zone or "Azeroth",
                        reward = 25 * 10000,
                        proofAt = snapEpoch,
                        cropX = math.floor(cropX * 1000) / 1000,
                        cropY = math.floor(cropY * 1000) / 1000,
                        hasPlate = hasPlate,
                        isPlate = isPlate,
                    }
                    if BM.db then BM.db.latestProof = demoMeta end
                    -- Queue a DEMO_PROOF event with exact target coordinates as SavedVariables backup!
                    if BM.QueueCompanionOut then
                        BM.QueueCompanionOut("DEMO_PROOF", demoMeta)
                    end
                    if BM.KillFX then BM.KillFX.PlayDemo() end
                    return
                end

                for i = 1, #job.contracts do
                    BM.FulfilContract(job.contracts[i], job.hunter, job.zone, true, {
                        victimGUID = job.victimGUID,
                        killerLevel = job.killerLevel,
                        proofPhoto = true,
                        proofAt = snapEpoch,
                        cropX = math.floor(cropX * 1000) / 1000,
                        cropY = math.floor(cropY * 1000) / 1000,
                        hasPlate = hasPlate,
                        isPlate = isPlate,
                    })
                end
                if BM.db and job.contracts[1] then
                    BM.db.latestProof = {
                        key = job.contracts[1].key,
                        target = job.victimName,
                        doneBy = job.hunter,
                        zone = job.zone or "Azeroth",
                        reward = BM.TotalPot(job.contracts[1]),
                        at = snapEpoch,
                    }
                end
                BM.Print(BM.L("PROOF_CAPTURED", BM.ShortDisplay(job.victimName)))
            end)
        end)
    end)
end

local function EnsurePromptFrame()
    if promptFrame then return promptFrame end
    local f = CreateFrame("Frame", "BountyMasterProofPrompt", UIParent)
    f:SetSize(486, 152)
    f:SetPoint("TOP", UIParent, "TOP", 0, -195)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 12, T.C.goldBright)

    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetHeight(38)
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(hdr, "header_plate", T.C.goldDim, T.C.goldBright)

    local emb = hdr:CreateTexture(nil, "ARTWORK")
    emb:SetSize(24, 24)
    emb:SetPoint("LEFT", 10, 0)
    emb:SetTexture(BM.MEDIA .. "emblem")

    f.title = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 11, T.C.goldBright)
    f.title:SetPoint("LEFT", emb, "RIGHT", 8, 0)
    f.title:SetWidth(352)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.timerTxt = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.timerTxt, 10, T.C.crimson)
    f.timerTxt:SetPoint("RIGHT", -36, 0)

    local closeBtn = T.Button(hdr, "×", 22, 22, "ghost", function()
        Proof.Cancel()
    end)
    closeBtn:SetPoint("RIGHT", -8, 0)

    f.statusBar = CreateFrame("Frame", nil, f)
    f.statusBar:SetHeight(48)
    f.statusBar:SetPoint("TOPLEFT", 12, -46)
    f.statusBar:SetPoint("TOPRIGHT", -12, -46)
    T.Box(f.statusBar, T.C.crimsonSoft, T.C.crimson)

    f.statusTxt = f.statusBar:CreateFontString(nil, "OVERLAY")
    T.Font(f.statusTxt, 10, T.C.ivory)
    f.statusTxt:SetPoint("LEFT", 10, 0)
    f.statusTxt:SetPoint("RIGHT", -10, 0)
    f.statusTxt:SetJustifyH("LEFT")

    f.snapBtn = T.Button(f, "SNAP PROOF PHOTO", 268, 34, "gold", ExecuteProofSnap)
    f.snapBtn:SetPoint("BOTTOM", 0, 12)

    f:Hide()
    promptFrame = f
    return f
end

function Proof.Cancel()
    pending = nil
    snapping = false
    if ticker then ticker:Cancel(); ticker = nil end
    if promptFrame then promptFrame:Hide() end
    if sealFrame then sealFrame:Hide() end
    if barcodeFrame then barcodeFrame:Hide() end
    if corpseTagFrame then corpseTagFrame:Hide() end
end

function Proof.RequireProof(contracts, victimName, victimGUID, zone, hunter, killerLevel)
    if not contracts or #contracts == 0 then return end
    pending = {
        contracts = contracts,
        victimName = victimName,
        victimGUID = victimGUID,
        zone = zone,
        hunter = hunter,
        killerLevel = killerLevel,
        startedAt = time(),
        expiresAt = time() + PROOF_WINDOW_SEC,
        isDemo = false,
    }
    local f = EnsurePromptFrame()
    f:Show()
    f:Raise()
    BM.PlaySFX("new")
    RefreshPrompt()
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(0.35, RefreshPrompt)
end

function Proof.StartDemo()
    local targetName = UnitExists("target") and (BM.UnitKey("target") or UnitName("target")) or "Skullbreaker"
    pending = {
        contracts = {},
        victimName = targetName,
        victimGUID = "Player-DEMO-PROOF123",
        zone = BM.CurrentZone(),
        hunter = BM.Me() or "You",
        killerLevel = UnitLevel("player") or 60,
        startedAt = time(),
        expiresAt = time() + PROOF_WINDOW_SEC,
        isDemo = true,
    }
    local f = EnsurePromptFrame()
    f:Show()
    f:Raise()
    BM.PlaySFX("new")
    RefreshPrompt()
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(0.35, RefreshPrompt)
end

function Proof.Start()
    BM.On("PLAYER_TARGET_CHANGED", function()
        RecordTargetClickPos()
        RefreshPrompt()
    end)
    BM.Listen("LANG_CHANGED", RefreshPrompt)
end
