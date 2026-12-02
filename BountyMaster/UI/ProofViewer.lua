-- Bounty Master - True 1-Click Zero-Reload Companion Proof Bridge
-- Left-clicking "VIEW KILL SCREENSHOT" flashes a tiny 24-cell calibration signal for 0.06s
-- and triggers WoW's native Screenshot() — Companion reads the signal in ~0.25s, deletes the
-- temporary trigger image automatically, and immediately pops open the zoomed Kill Proof
-- Screenshot ALWAYS ON TOP over WoW! (Zero /reload, zero Ctrl+C, zero memory reading.)
local ADDON, BM = ...
local T = BM.Theme

local Bridge = {}
BM.ProofBridge = Bridge

local openBarcodeFrame
local fallbackModal
local openingLock = false

local function CleanField(v, maxLen)
    local s = BM.Sanitize(tostring(v or ""), maxLen or 42)
    s = s:gsub("[%[%]|]", "")
    return s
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

local function KeyHash16(s)
    s = tostring(s or "")
    local h = 5381
    for i = 1, #s do
        h = (h * 33 + s:byte(i)) % 65536
    end
    return h
end

local function EnsureOpenBarcodeFrame()
    if openBarcodeFrame then return openBarcodeFrame end
    local cellW, cellH, count = 12, 12, 24
    local f = CreateFrame("Frame", "BountyMasterOpenProofBarcode", UIParent)
    f:SetSize(cellW * count, cellH)
    -- Positioned at y = -24 so top-edge addons (y = 0..16) can NEVER overlap!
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
    openBarcodeFrame = f
    return f
end

local function SendOneClickOpenSignal(info)
    if openingLock then return true, "oneclick" end
    if not Screenshot then return false, "no_screenshot_api" end
    openingLock = true

    local bf = EnsureOpenBarcodeFrame()
    local h16 = KeyHash16(info.key or "latest")
    local hi = math.floor(h16 / 256) % 256
    local lo = h16 % 256
    local isDemo = BM.demoMode and 1 or 0
    local chk = ByteXor(ByteXor(hi, lo), isDemo * 5) % 8

    -- Finder prefix: Cyan + Magenta (distinct from ProofCapture's Magenta + Cyan!)
    bf.cells[1]:SetColorTexture(0, 1, 1, 1)
    bf.cells[2]:SetColorTexture(1, 0, 1, 1)

    local bits = {}
    for b = 15, 0, -1 do bits[#bits + 1] = math.floor(h16 / (2 ^ b)) % 2 end
    bits[#bits + 1] = isDemo
    bits[#bits + 1] = 0
    for b = 2, 0, -1 do bits[#bits + 1] = math.floor(chk / (2 ^ b)) % 2 end

    for idx = 1, 21 do
        local v = bits[idx] == 1 and 1 or 0
        bf.cells[idx + 2]:SetColorTexture(v, v, v, 1)
    end
    -- Finder suffix: Cyan
    bf.cells[24]:SetColorTexture(0, 1, 1, 1)
    bf:Show()

    C_Timer.After(0.06, function()
        pcall(Screenshot)
        C_Timer.After(0.18, function()
            if openBarcodeFrame then openBarcodeFrame:Hide() end
            openingLock = false
        end)
    end)
    return true, "oneclick"
end

local function BuildProofToken(info)
    local key = CleanField(info.key or "latest", 52)
    local target = CleanField(BM.ShortDisplay(info.target or "Target"), 32)
    local hunter = CleanField(BM.ShortDisplay(info.hunter or info.doneBy or "Hunter"), 32)
    local zone = CleanField(info.zone or "Azeroth", 32)
    local reward = math.max(0, math.floor(tonumber(info.reward) or 0))
    local ts = math.floor(tonumber(info.at or info.doneAt) or time())
    return ("BMPROOF|%s|%s|%s|%s|%d|%d"):format(key, target, hunter, zone, reward, ts)
end

-- ---------------------------------------------------------------------------
-- Emergency Ctrl+C Backup Modal (only shown on Right-Click if ever needed)
-- ---------------------------------------------------------------------------
local function EnsureFallbackModal()
    if fallbackModal then return fallbackModal end
    local f = CreateFrame("Frame", "BountyMasterProofFallback", UIParent)
    f:SetSize(480, 206)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BountyMasterProofFallback")

    T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 14, T.C.goldBright)

    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetHeight(44)
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(hdr, "header_plate", T.C.goldDim, T.C.goldBright)

    local emb = hdr:CreateTexture(nil, "ARTWORK")
    emb:SetSize(24, 24)
    emb:SetPoint("LEFT", 12, 0)
    emb:SetTexture(BM.MEDIA .. "emblem")

    f.title = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 12, T.C.goldBright)
    f.title:SetPoint("LEFT", emb, "RIGHT", 8, 5)

    f.sub = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.sub, 9, T.C.emerald)
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.sub:SetWidth(372)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)

    local closeBtn = T.Button(hdr, "×", 24, 24, "ghost", function() f:Hide() end)
    closeBtn:SetPoint("RIGHT", -10, 0)

    f.hint = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.hint, 10, T.C.ivory)
    f.hint:SetPoint("TOPLEFT", 18, -56)
    f.hint:SetPoint("TOPRIGHT", -18, -56)
    f.hint:SetJustifyH("LEFT")

    f.box = T.Input(f, 444, 30, 220, nil)
    f.box:SetPoint("TOPLEFT", 18, -100)
    f.box:SetScript("OnEditFocusGained", function(eb)
        T.SetBorderColor(eb, T.C.goldBright)
        eb:HighlightText()
    end)
    f.box:SetScript("OnTextChanged", function(eb, userInput)
        if userInput and f._token then
            eb:SetText(f._token)
            eb:HighlightText()
        end
    end)
    f.box:SetScript("OnKeyDown", function(_, key)
        if (key == "C" or key == "c") and (IsControlKeyDown() or IsMetaKeyDown()) then
            BM.PlaySFX("claim")
            f.status:SetText(BM.L("PROOF_COPY_DONE"))
            f.status:SetTextColor(T.C.emerald[1], T.C.emerald[2], T.C.emerald[3], 1)
            C_Timer.After(0.9, function()
                if f and f:IsShown() then f:Hide() end
            end)
        end
    end)

    f.status = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.status, 10, T.C.goldBright)
    f.status:SetPoint("TOPLEFT", f.box, "BOTTOMLEFT", 2, -8)
    f.status:SetPoint("RIGHT", -18, 0)
    f.status:SetJustifyH("LEFT")

    f.compBtn = T.Button(f, BM.L("PROOF_BTN_SETUP"), 186, 28, "dark", function()
        f:Hide()
        if BM.OpenCompanionModal then BM.OpenCompanionModal() end
    end)
    f.compBtn:SetPoint("BOTTOMLEFT", 18, 12)

    f.closeBottom = T.Button(f, BM.L("COMP_BTN_CLOSE"), 96, 28, "gold", function()
        f:Hide()
    end)
    f.closeBottom:SetPoint("BOTTOMRIGHT", -18, 12)

    f:Hide()
    fallbackModal = f
    return f
end

function BM.OpenProofClipboardFallback(info)
    if type(info) ~= "table" then return end
    local token = BuildProofToken(info)
    local f = EnsureFallbackModal()
    f._token = token
    f.title:SetText(BM.L("PROOF_FALLBACK_TITLE"))
    local rewardTxt = (tonumber(info.reward) or 0) > 0 and BM.MoneyPlain(info.reward) or "2x REP"
    f.sub:SetText(BM.L("PROOF_VIEW_SUB",
        BM.ShortDisplay(info.target or "?"),
        BM.ShortDisplay(info.hunter or info.doneBy or "?"),
        info.zone or "Azeroth",
        rewardTxt
    ))
    f.hint:SetText(BM.L("PROOF_FALLBACK_HINT"))
    f.status:SetText(BM.L("PROOF_FALLBACK_PRESS"))
    f.status:SetTextColor(T.C.goldBright[1], T.C.goldBright[2], T.C.goldBright[3], 1)
    f.compBtn:SetLabel(BM.L("PROOF_BTN_SETUP"))
    f.closeBottom:SetLabel(BM.L("COMP_BTN_CLOSE"))
    f.box:SetText(token)
    f:Show()
    f:Raise()
    f.box:SetFocus()
    f.box:HighlightText()
end

-- Primary Entry Point:
--   Left-Click: TRUE 1-CLICK (no Ctrl+C, no /reload!) -> Companion pops open Always-On-Top!
--   Right-Click: Ctrl+C emergency fallback.
function BM.OpenProofInCompanion(info, forceClipboard)
    if type(info) ~= "table" then return false end
    if forceClipboard then
        BM.OpenProofClipboardFallback(info)
        return true, "clipboard"
    end

    local ok, mode = SendOneClickOpenSignal(info)
    if ok then
        BM.PlaySFX("claim")
        return true, mode
    end

    BM.OpenProofClipboardFallback(info)
    return true, "clipboard"
end

function BM.OpenProofViewer(info)
    if type(info) ~= "table" or not info.key then
        BM.Print(BM.L("PROOF_VIEW_NONE"))
        return
    end
    BM.OpenProofInCompanion(info, false)
end

-- Kept as a no-op hook for backwards compatibility (ProofCapture now embeds coordinates directly inside Screenshot!)
function Bridge.SignalProofCaptured()
    return true
end

function Bridge.Start()
end
