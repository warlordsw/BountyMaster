-- Bounty Master - Live Sync Companion Info & Limitations Modal (Bilingual EN/TR)
local ADDON, BM = ...
local T = BM.Theme

local modal
local openBoardOnFinish = false

local function FinishAndProceed(f)
    f:Hide()
end

local function RefreshCompanionTexts(f)
    if not f then return end
    local L = BM.L
    f.title:SetText(L("COMP_TITLE"))
    f.subtitle:SetText(L("COMP_SUB"))
    f.leftHdr:SetText(L("COMP_LEFT_HDR"))
    f.rightHdr:SetText(L("COMP_RIGHT_HDR"))
    for i = 1, 4 do
        f.limLines[i]:SetText(L("COMP_LIM_" .. i))
        f.perkLines[i]:SetText(L("COMP_PERK_" .. i))
    end
    f.dlTitle:SetText(L("COMP_DL_TITLE"))
    f.dlHint:SetText(L("COMP_DL_HINT"))
    if f.trustHdr then f.trustHdr:SetText(L("COMP_TRUST_HDR")) end
    if f.trustBody then f.trustBody:SetText(L("COMP_TRUST_BODY")) end
    f.copyBtn:SetLabel(L("COMP_BTN_COPY"))
    f.copyFeedback:SetText(L("COMP_SRC_LINE"))
    if f.dontShow and f.dontShow.title then
        f.dontShow.title:SetText(L("COMP_DONT_SHOW"))
    end
    f.reloadBtn:SetLabel(L("COMP_BTN_RELOAD"))

    local isTr = BM.GetLang and BM.GetLang() == "tr"
    f.langBtn:SetLabel(isTr and "|cFF9A92A6EN|r / |cFFF2CE74TR|r" or "|cFFF2CE74EN|r / |cFF9A92A6TR|r")

    local connected = BM.IsCompanionConnected and BM.IsCompanionConnected()
    if connected then
        local ver = (BM.db and BM.db.companion and BM.db.companion.version) or "1.0"
        f.statusBar._bg:SetColorTexture(T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], T.C.emeraldSoft[4])
        T.SetBorderColor(f.statusBar, T.C.emerald)
        f.statusTxt:SetText(L("COMP_STATUS_ON", tostring(ver)))
        f.skipBtn:SetLabel(L("COMP_BTN_CLOSE"))
    else
        f.statusBar._bg:SetColorTexture(T.C.crimsonSoft[1], T.C.crimsonSoft[2], T.C.crimsonSoft[3], T.C.crimsonSoft[4])
        T.SetBorderColor(f.statusBar, T.C.crimson)
        f.statusTxt:SetText(L("COMP_STATUS_OFF"))
        f.skipBtn:SetLabel(L("COMP_BTN_SKIP"))
    end
end

local function BuildCompanionModal()
    if modal then return modal end

    local f = CreateFrame("Frame", "BountyMasterCompanionModal", UIParent)
    f:SetSize(768, 706)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BountyMasterCompanionModal")

    T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 16, T.C.goldBright)

    -- Header
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetHeight(56)
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(hdr, "header_plate", T.C.goldDim, T.C.goldBright)

    local emb = hdr:CreateTexture(nil, "ARTWORK")
    emb:SetSize(30, 30)
    emb:SetPoint("LEFT", 14, 0)
    emb:SetTexture(BM.MEDIA .. "emblem")

    f.title = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 14, T.C.goldBright)
    f.title:SetPoint("LEFT", emb, "RIGHT", 10, 8)
    f.title:SetWidth(580)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.subtitle = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.subtitle, 9, T.C.muted)
    f.subtitle:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.subtitle:SetWidth(580)
    f.subtitle:SetJustifyH("LEFT")
    f.subtitle:SetWordWrap(false)

    local closeBtn = T.Button(hdr, "×", 28, 28, "ghost", function() FinishAndProceed(f) end)
    closeBtn:SetPoint("RIGHT", -12, 0)

    f.langBtn = T.Button(hdr, "EN / TR", 68, 26, "dark", function()
        BM.ToggleLang()
    end)
    f.langBtn:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)

    -- Status banner
    f.statusBar = CreateFrame("Frame", nil, f)
    f.statusBar:SetHeight(44)
    f.statusBar:SetPoint("TOPLEFT", 18, -66)
    f.statusBar:SetPoint("TOPRIGHT", -18, -66)
    T.Box(f.statusBar, T.C.crimsonSoft, T.C.crimson)

    f.statusTxt = f.statusBar:CreateFontString(nil, "OVERLAY")
    T.Font(f.statusTxt, 10, T.C.ivory)
    f.statusTxt:SetPoint("LEFT", 12, 0)
    f.statusTxt:SetPoint("RIGHT", -12, 0)
    f.statusTxt:SetJustifyH("LEFT")

    local colW = 360
    local colH = 304

    -- LEFT: Addon-Only Limitations
    local leftBox = CreateFrame("Frame", nil, f)
    leftBox:SetSize(colW, colH)
    leftBox:SetPoint("TOPLEFT", 18, -120)
    T.Box(leftBox, T.C.inset, T.C.crimson)

    f.leftHdr = leftBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.leftHdr, 10, T.C.crimson)
    f.leftHdr:SetPoint("TOPLEFT", 12, -12)
    f.leftHdr:SetWidth(colW - 24)
    f.leftHdr:SetJustifyH("LEFT")
    f.leftHdr:SetWordWrap(false)

    f.limLines = {}
    local ly = -38
    for i = 1, 4 do
        local fs = leftBox:CreateFontString(nil, "OVERLAY")
        T.Font(fs, 10, T.C.muted)
        fs:SetPoint("TOPLEFT", 12, ly)
        fs:SetWidth(colW - 24)
        fs:SetJustifyH("LEFT")
        fs:SetSpacing(2)
        f.limLines[i] = fs
        ly = ly - 65
    end

    -- RIGHT: With Live Sync Companion
    local rightBox = CreateFrame("Frame", nil, f)
    rightBox:SetSize(colW, colH)
    rightBox:SetPoint("TOPRIGHT", -18, -120)
    T.SkinTexture(rightBox, "card_parchment", T.C.gold, T.C.goldBright)

    f.rightHdr = rightBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.rightHdr, 10, T.C.emerald)
    f.rightHdr:SetPoint("TOPLEFT", 12, -12)
    f.rightHdr:SetWidth(colW - 24)
    f.rightHdr:SetJustifyH("LEFT")
    f.rightHdr:SetWordWrap(false)

    f.perkLines = {}
    local ry = -38
    for i = 1, 4 do
        local fs = rightBox:CreateFontString(nil, "OVERLAY")
        T.Font(fs, 10, T.C.ivory)
        fs:SetPoint("TOPLEFT", 12, ry)
        fs:SetWidth(colW - 24)
        fs:SetJustifyH("LEFT")
        fs:SetSpacing(2)
        f.perkLines[i] = fs
        ry = ry - 65
    end

    -- Download & Trust Box
    local dlBox = CreateFrame("Frame", nil, f)
    dlBox:SetHeight(188)
    dlBox:SetPoint("TOPLEFT", 18, -434)
    dlBox:SetPoint("TOPRIGHT", -18, -434)
    T.Box(dlBox, T.C.rail, T.C.goldDim, T.C.gold)

    f.dlTitle = dlBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.dlTitle, 11, T.C.goldBright)
    f.dlTitle:SetPoint("TOPLEFT", 12, -10)

    f.dlHint = dlBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.dlHint, 9, T.C.muted)
    f.dlHint:SetPoint("TOPLEFT", f.dlTitle, "BOTTOMLEFT", 0, -4)
    f.dlHint:SetWidth(708)
    f.dlHint:SetJustifyH("LEFT")

    -- Prominent VirusTotal & Open-Source Security Verification Strip
    f.trustBox = CreateFrame("Frame", nil, dlBox)
    f.trustBox:SetHeight(64)
    f.trustBox:SetPoint("TOPLEFT", 12, -62)
    f.trustBox:SetPoint("TOPRIGHT", -12, -62)
    T.Box(f.trustBox, T.C.emeraldSoft, T.C.emerald)

    f.trustHdr = f.trustBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.trustHdr, 10, T.C.emerald)
    f.trustHdr:SetPoint("TOPLEFT", 10, -7)
    f.trustHdr:SetWidth(688)
    f.trustHdr:SetJustifyH("LEFT")
    f.trustHdr:SetWordWrap(false)

    f.trustBody = f.trustBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.trustBody, 9, T.C.ivory)
    f.trustBody:SetPoint("TOPLEFT", f.trustHdr, "BOTTOMLEFT", 0, -4)
    f.trustBody:SetWidth(688)
    f.trustBody:SetJustifyH("LEFT")
    f.trustBody:SetSpacing(2)

    -- Note: T.Input returns the EditBox frame directly!
    f.urlBox = T.Input(dlBox, 518, 30, 120, nil)
    f.urlBox:SetPoint("BOTTOMLEFT", 12, 12)
    f.urlBox:SetText(BM.DOWNLOAD_URL or "https://warlordsw.github.io/BountyMaster/#download")
    f.urlBox:SetScript("OnTextChanged", function(eb, userInput)
        if userInput then
            eb:SetText(BM.DOWNLOAD_URL or "https://warlordsw.github.io/BountyMaster/#download")
            eb:HighlightText()
        end
    end)
    f.urlBox:SetScript("OnEditFocusGained", function(eb)
        T.SetBorderColor(eb, T.C.gold)
        eb:HighlightText()
    end)
    f.urlBox:SetScript("OnKeyDown", function(eb, key)
        if (key == "C" or key == "c") and (IsControlKeyDown() or IsMetaKeyDown()) then
            BM.PlaySFX("claim")
            f.copyBtn:SetLabel(BM.L("COMP_BTN_COPIED"))
            f.copyBtn._bg:SetColorTexture(T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], 0.95)
            T.SetBorderColor(f.copyBtn, T.C.emerald)
            f.copyFeedback:SetText(BM.L("COMP_COPIED_DONE"))
            C_Timer.After(2.8, function()
                if f and f.copyBtn then
                    f.copyBtn:SetLabel(BM.L("COMP_BTN_COPY"))
                    f.copyBtn._bg:SetColorTexture(f.copyBtn._bgIdle[1], f.copyBtn._bgIdle[2], f.copyBtn._bgIdle[3], f.copyBtn._bgIdle[4])
                    T.SetBorderColor(f.copyBtn, f.copyBtn._border)
                end
            end)
        end
    end)

    f.copyBtn = T.Button(dlBox, "Select Link (Ctrl+C)", 182, 30, "gold", function()
        f.urlBox:SetText(BM.DOWNLOAD_URL or "https://warlordsw.github.io/BountyMaster/#download")
        f.urlBox:SetFocus()
        f.urlBox:HighlightText()
        f.copyBtn:SetLabel(BM.L("COMP_BTN_PRESS"))
        f.copyFeedback:SetText(BM.L("COMP_COPIED"))
        BM.Print("Official Download URL: |cFFF2CE74" .. (BM.DOWNLOAD_URL or "") .. "|r")
    end)
    f.copyBtn:SetPoint("LEFT", f.urlBox, "RIGHT", 8, 0)

    f.copyFeedback = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.copyFeedback, 10, T.C.muted)
    f.copyFeedback:SetPoint("TOPLEFT", dlBox, "BOTTOMLEFT", 2, -8)
    f.copyFeedback:SetWidth(730)
    f.copyFeedback:SetJustifyH("LEFT")
    f.copyFeedback:SetWordWrap(false)

    -- Footer: ToggleRow checkbox + buttons
    f.dontShow = T.ToggleRow(f, "", nil, false, function(val)
        if BM.db then BM.db.hideCompanionPrompt = val end
    end)
    f.dontShow:SetSize(310, 28)
    f.dontShow:SetPoint("BOTTOMLEFT", 18, 14)
    if f.dontShow.title then
        T.Font(f.dontShow.title, 10, T.C.muted)
    end

    f.reloadBtn = T.Button(f, "Reload UI & Connect", 192, 32, "emerald", function()
        if C_UI and C_UI.Reload then
            C_UI.Reload()
        elseif ReloadUI then
            ReloadUI()
        end
    end)
    f.reloadBtn:SetPoint("BOTTOMRIGHT", -222, 14)

    f.skipBtn = T.Button(f, "Continue Addon-Only", 196, 32, "ghost", function()
        FinishAndProceed(f)
    end)
    f.skipBtn:SetPoint("BOTTOMRIGHT", -18, 14)

    f:SetScript("OnHide", function()
        if openBoardOnFinish then
            openBoardOnFinish = false
            C_Timer.After(0.05, function()
                if BM.OpenBoard then BM.OpenBoard("global") end
            end)
        end
    end)

    BM.Listen("LANG_CHANGED", function()
        if modal and modal:IsShown() then
            RefreshCompanionTexts(modal)
        end
    end)

    f:Hide()
    modal = f
    return f
end

function BM.OpenCompanionModal(opts)
    local f = BuildCompanionModal()
    openBoardOnFinish = (type(opts) == "table" and opts.openBoardAfter) and true or false
    -- Ensure main board stays hidden while onboarding popup is active
    if openBoardOnFinish and BountyMasterBoardFrame and BountyMasterBoardFrame:IsShown() then
        BountyMasterBoardFrame:Hide()
    end
    RefreshCompanionTexts(f)
    if BM.db and f.dontShow and f.dontShow.SetChecked then
        f.dontShow:SetChecked(BM.db.hideCompanionPrompt)
    end
    f.urlBox:SetText(BM.DOWNLOAD_URL or "https://warlordsw.github.io/BountyMaster/#download")
    f:Show()
    f:Raise()
end
