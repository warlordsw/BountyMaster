-- Bounty Master - Live Sync Companion Info & Limitations Modal
local ADDON, BM = ...
local T = BM.Theme

local modal

local function BuildCompanionModal()
    if modal then return modal end

    local f = CreateFrame("Frame", "BountyMasterCompanionModal", UIParent)
    f:SetSize(620, 504)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 24)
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
    hdr:SetHeight(50)
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(hdr, "header_plate", T.C.goldDim, T.C.goldBright)

    local emb = hdr:CreateTexture(nil, "ARTWORK")
    emb:SetSize(30, 30)
    emb:SetPoint("LEFT", 14, 0)
    emb:SetTexture(BM.MEDIA .. "emblem")

    local title = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(title, 15, T.C.goldBright)
    title:SetPoint("LEFT", emb, "RIGHT", 10, 6)
    title:SetText("BOUNTY MASTER  •  |cFFEFE8DALIVE SYNC COMPANION|r")

    local subtitle = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(subtitle, 9, T.C.muted)
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    subtitle:SetText("100% OPEN SOURCE ON GITHUB  •  FREE FOREVER  •  ZERO MEMORY READING")

    local closeBtn = T.Button(hdr, "×", 26, 26, "ghost", function() f:Hide() end)
    closeBtn:SetPoint("RIGHT", -12, 0)

    -- Status banner right under header
    f.statusBar = CreateFrame("Frame", nil, f)
    f.statusBar:SetHeight(34)
    f.statusBar:SetPoint("TOPLEFT", 18, -62)
    f.statusBar:SetPoint("TOPRIGHT", -18, -62)
    T.Box(f.statusBar, T.C.crimsonSoft, T.C.crimson)

    f.statusTxt = f.statusBar:CreateFontString(nil, "OVERLAY")
    T.Font(f.statusTxt, 11, T.C.ivory)
    f.statusTxt:SetPoint("LEFT", 12, 0)
    f.statusTxt:SetPoint("RIGHT", -12, 0)
    f.statusTxt:SetJustifyH("LEFT")

    -- Side-by-side comparison panels
    local colW = 286
    local colH = 224

    -- LEFT: Addon-Only Limitations
    local leftBox = CreateFrame("Frame", nil, f)
    leftBox:SetSize(colW, colH)
    leftBox:SetPoint("TOPLEFT", 18, -106)
    T.Box(leftBox, T.C.inset, T.C.crimson)

    local leftHdr = leftBox:CreateFontString(nil, "OVERLAY")
    T.Font(leftHdr, 11, T.C.crimson)
    leftHdr:SetPoint("TOPLEFT", 12, -11)
    leftHdr:SetText("WITHOUT COMPANION (ADDON-ONLY LIMITS)")

    local limits = {
        "|cFFFF6666×|r  |cFFEFE8DAOnline-Only Sync:|r Bounties only sync while same-faction addon users are online in #BountyMaster or nearby.",
        "|cFFFF6666×|r  |cFFEFE8DANo Offline Persistence:|r If everyone logs off, new remote contracts cannot arrive until someone returns.",
        "|cFFFF6666×|r  |cFFEFE8DANo 'Bounty On You' Alert:|r Blizzard blocks enemy faction messages, so you won't know when a bounty is placed on your head.",
        "|cFFFF6666×|r  |cFFEFE8DANo Cross-Faction Betrayal:|r Placing a bounty on a same-faction player for enemy hunters (2x Rep) stays locked.",
    }
    local ly = -34
    for _, line in ipairs(limits) do
        local fs = leftBox:CreateFontString(nil, "OVERLAY")
        T.Font(fs, 10, T.C.muted)
        fs:SetPoint("TOPLEFT", 12, ly)
        fs:SetWidth(colW - 24)
        fs:SetJustifyH("LEFT")
        fs:SetText(line)
        ly = ly - 46
    end

    -- RIGHT: With Live Sync Companion
    local rightBox = CreateFrame("Frame", nil, f)
    rightBox:SetSize(colW, colH)
    rightBox:SetPoint("TOPRIGHT", -18, -106)
    T.SkinTexture(rightBox, "card_parchment", T.C.gold, T.C.goldBright)

    local rightHdr = rightBox:CreateFontString(nil, "OVERLAY")
    T.Font(rightHdr, 11, T.C.emerald)
    rightHdr:SetPoint("TOPLEFT", 12, -11)
    rightHdr:SetText("WITH LIVE SYNC COMPANION (UNLOCKS ALL)")

    local perks = {
        "|cFF38B27A+|r  |cFFF2CE7424/7 Global Board:|r Every bounty stays live even if posters are offline or across the world.",
        "|cFF38B27A+|r  |cFFF2CE74Instant 'WANTED' Overlay:|r Immediate on-screen alert the moment a bounty is placed on your head — with poster & gold!",
        "|cFF38B27A+|r  |cFFF2CE74Cross-Faction 2x Rep Contracts:|r Mark a same-faction player and let enemy-faction hunters collect +20 Rep!",
        "|cFF38B27A+|r  |cFFF2CE74Zero Extra Windows:|r Auto-finds WoW, runs silently in system tray, 100% open-source SavedVariables sync.",
    }
    local ry = -34
    for _, line in ipairs(perks) do
        local fs = rightBox:CreateFontString(nil, "OVERLAY")
        T.Font(fs, 10, T.C.ivory)
        fs:SetPoint("TOPLEFT", 12, ry)
        fs:SetWidth(colW - 24)
        fs:SetJustifyH("LEFT")
        fs:SetText(line)
        ry = ry - 46
    end

    -- Download & Trust Box (WoW sandbox requires copyable link — cannot execute installers)
    local dlBox = CreateFrame("Frame", nil, f)
    dlBox:SetHeight(98)
    dlBox:SetPoint("TOPLEFT", 18, -340)
    dlBox:SetPoint("TOPRIGHT", -18, -340)
    T.Box(dlBox, T.C.rail, T.C.goldDim, T.C.gold)

    local dlTitle = dlBox:CreateFontString(nil, "OVERLAY")
    T.Font(dlTitle, 11, T.C.goldBright)
    dlTitle:SetPoint("TOPLEFT", 12, -10)
    dlTitle:SetText("OFFICIAL OPEN-SOURCE SITE & DOWNLOAD (15-SECOND SETUP)")

    local dlHint = dlBox:CreateFontString(nil, "OVERLAY")
    T.Font(dlHint, 9, T.C.muted)
    dlHint:SetPoint("TOPLEFT", dlTitle, "BOTTOMLEFT", 0, -3)
    dlHint:SetWidth(560)
    dlHint:SetJustifyH("LEFT")
    dlHint:SetText("WoW addons cannot open browsers directly for security. Click 'Select Link', press Ctrl+C, and open it in your browser — full source code is public on GitHub.")

    f.urlBox = T.Input(dlBox, 424, 28, 120, "")
    f.urlBox:SetPoint("BOTTOMLEFT", 12, 12)
    f.urlBox.eb:SetText(BM.DOWNLOAD_URL or "https://warlordsw.github.io/BountyMaster/#download")
    f.urlBox.eb:SetScript("OnTextChanged", function(eb, userInput)
        if userInput then
            eb:SetText(BM.DOWNLOAD_URL or "https://warlordsw.github.io/BountyMaster/#download")
            eb:HighlightText()
        end
    end)
    f.urlBox.eb:SetScript("OnEditFocusGained", function(eb)
        eb:HighlightText()
    end)

    f.copyBtn = T.Button(dlBox, "Select Link (Ctrl+C)", 134, 28, "gold", function()
        f.urlBox.eb:SetText(BM.DOWNLOAD_URL or "https://warlordsw.github.io/BountyMaster/#download")
        f.urlBox.eb:SetFocus()
        f.urlBox.eb:HighlightText()
        f.copyFeedback:SetText("|cFF38B27ALink highlighted! Press Ctrl+C now and paste in your browser.|r")
        BM.Print("Official Download URL: |cFFF2CE74" .. (BM.DOWNLOAD_URL or "") .. "|r")
    end)
    f.copyBtn:SetPoint("LEFT", f.urlBox, "RIGHT", 8, 0)

    f.copyFeedback = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.copyFeedback, 10, T.C.muted)
    f.copyFeedback:SetPoint("TOPLEFT", dlBox, "BOTTOMLEFT", 2, -6)
    f.copyFeedback:SetText("Source code: |cFFD4A84B" .. (BM.REPO_URL or "https://github.com/warlordsw/BountyMaster") .. "|r")

    -- Footer: checkbox + buttons
    f.dontShow = T.Check(f, "Don't show this reminder automatically on login", false, function(val)
        if BM.db then BM.db.hideCompanionPrompt = val end
    end)
    f.dontShow:SetPoint("BOTTOMLEFT", 18, 16)

    f.testWantedBtn = T.Button(f, "Preview 'Wanted' Alert", 148, 28, "dark", function()
        if BM.Alerts and BM.Alerts.TestBountyOnYou then
            BM.Alerts.TestBountyOnYou()
        end
    end)
    f.testWantedBtn:SetPoint("BOTTOMRIGHT", -190, 16)

    f.skipBtn = T.Button(f, "Continue Addon-Only", 164, 28, "ghost", function()
        f:Hide()
    end)
    f.skipBtn:SetPoint("BOTTOMRIGHT", -18, 16)

    f:Hide()
    modal = f
    return f
end

function BM.OpenCompanionModal()
    local f = BuildCompanionModal()
    local connected = BM.IsCompanionConnected and BM.IsCompanionConnected()
    if connected then
        local ver = (BM.db and BM.db.companion and BM.db.companion.version) or "1.0"
        f.statusBar._bg:SetColorTexture(T.C.emeraldSoft[1], T.C.emeraldSoft[2], T.C.emeraldSoft[3], T.C.emeraldSoft[4])
        T.SetBorderColor(f.statusBar, T.C.emerald)
        f.statusTxt:SetText("|cFF38B27A● LIVE SYNC CONNECTED|r  (Companion v" .. tostring(ver) .. ")  •  Offline Board, Cross-Faction 2x Rep & Wanted Alerts ACTIVE!")
        f.skipBtn:SetLabel("Close")
    else
        f.statusBar._bg:SetColorTexture(T.C.crimsonSoft[1], T.C.crimsonSoft[2], T.C.crimsonSoft[3], T.C.crimsonSoft[4])
        T.SetBorderColor(f.statusBar, T.C.crimson)
        f.statusTxt:SetText("|cFFFF6666○ ADDON-ONLY MODE|r  —  Live Sync Companion is not connected yet. See limitations & free 15s setup below.")
        f.skipBtn:SetLabel("Continue Addon-Only")
    end
    if BM.db then
        f.dontShow:SetChecked(BM.db.hideCompanionPrompt)
    end
    f.urlBox.eb:SetText(BM.DOWNLOAD_URL or "https://warlordsw.github.io/BountyMaster/#download")
    f:Show()
    f:Raise()
end
