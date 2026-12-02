-- Bounty Master - Hybrid Zero-Reload Companion Proof Bridge (1-Click WoWChatLog + Ctrl+C Fallback)
-- Opens Kill Proof Screenshots directly in the Desktop Companion App (Always-On-Top)
-- with ZERO /reload required and ZERO memory reading (100% Blizzard ToS compliant).
local ADDON, BM = ...
local T = BM.Theme

local Bridge = {}
BM.ProofBridge = Bridge

local fallbackModal
local filterInstalled = false
local suppressLogSysUntil = 0
local pendingFlush = nil -- { wasLogging = bool, timer = timerObj }

local function CleanField(v, maxLen)
    local s = BM.Sanitize(tostring(v or ""), maxLen or 42)
    s = s:gsub("[%[%]|]", "")
    return s
end

local function FlushChatLogNow()
    if not pendingFlush then return end
    local st = pendingFlush
    pendingFlush = nil
    if st.timer then
        st.timer:Cancel()
        st.timer = nil
    end
    if LoggingChat then
        suppressLogSysUntil = GetTime() + 1.5
        pcall(LoggingChat, false)
        if st.wasLogging then
            C_Timer.After(0.08, function()
                suppressLogSysUntil = GetTime() + 1.5
                pcall(LoggingChat, true)
            end)
        end
    end
end

local function InstallChatFilters()
    if filterInstalled then return end
    filterInstalled = true

    if ChatFrame_AddMessageEventFilter then
        local function FilterProtocol(_, _, msg)
            if type(msg) == "string" and not BM.IsSecret(msg) then
                if msg:find("^%[BMPROOF|") or msg:find("^%[BMFULFILL|") then
                    return true
                end
            end
            return false
        end
        pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_WHISPER", FilterProtocol)
        pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_WHISPER_INFORM", FilterProtocol)

        -- Suppress yellow "Chat being logged to Logs\WoWChatLog.txt" system lines ONLY during our brief flush
        pcall(ChatFrame_AddMessageEventFilter, "CHAT_MSG_SYSTEM", function(_, _, msg)
            if GetTime() > suppressLogSysUntil then return false end
            if type(msg) ~= "string" or BM.IsSecret(msg) then return false end
            if (CHATLOGENABLED and msg == CHATLOGENABLED) or (CHATLOGDISABLED and msg == CHATLOGDISABLED) then
                return true
            end
            local low = msg:lower()
            if low:find("wowchatlog", 1, true) or low:find("chat being logged", 1, true) or low:find("chat is not being logged", 1, true) then
                return true
            end
            return false
        end)
    end

    BM.On("CHAT_MSG_WHISPER_INFORM", function(msg)
        if type(msg) == "string" and not BM.IsSecret(msg) then
            if msg:find("^%[BMPROOF|") or msg:find("^%[BMFULFILL|") then
                if pendingFlush then
                    C_Timer.After(0.18, FlushChatLogNow)
                end
            end
        end
    end)
end

-- Sends a 100% silent self-whisper + flushes Logs\WoWChatLog.txt so the Companion opens/uploads instantly!
local function SendSilentChatLogSignal(tokenLine)
    InstallChatFilters()
    local me = BM.Me()
    if not me or me == "" then return false, "no_player" end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return false, "lockdown"
    end
    local sendFn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not sendFn or not LoggingChat then
        return false, "no_api"
    end

    local wasLogging = false
    local okGet, curLog = pcall(LoggingChat)
    if okGet and curLog then wasLogging = true end

    suppressLogSysUntil = GetTime() + 2.5
    pcall(LoggingChat, true)

    local target = BM.WhisperTarget(me)
    local okSend = pcall(sendFn, tokenLine, "WHISPER", nil, target)
    if not okSend then
        if not wasLogging then
            pcall(LoggingChat, false)
        end
        return false, "send_failed"
    end

    if pendingFlush and pendingFlush.timer then
        pendingFlush.timer:Cancel()
    end
    pendingFlush = {
        wasLogging = wasLogging,
        timer = C_Timer.NewTimer(0.95, FlushChatLogNow),
    }
    return true, "chatlog"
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
-- Compact Ctrl+C Fallback Modal (used on Right-Click / [Ctrl+C] or if chat is locked)
-- ---------------------------------------------------------------------------
local function EnsureFallbackModal()
    if fallbackModal then return fallbackModal end
    local f = CreateFrame("Frame", "BountyMasterProofFallback", UIParent)
    f:SetSize(468, 198)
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
    hdr:SetHeight(42)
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
    f.sub:SetWidth(360)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)

    local closeBtn = T.Button(hdr, "×", 22, 22, "ghost", function() f:Hide() end)
    closeBtn:SetPoint("RIGHT", -10, 0)

    f.hint = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.hint, 10, T.C.ivory)
    f.hint:SetPoint("TOPLEFT", 18, -54)
    f.hint:SetPoint("TOPRIGHT", -18, -54)
    f.hint:SetJustifyH("LEFT")

    f.box = T.Input(f, 432, 30, 220, nil)
    f.box:SetPoint("TOPLEFT", 18, -96)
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

    f.compBtn = T.Button(f, BM.L("PROOF_BTN_SETUP"), 176, 26, "dark", function()
        f:Hide()
        if BM.OpenCompanionModal then BM.OpenCompanionModal() end
    end)
    f.compBtn:SetPoint("BOTTOMLEFT", 18, 12)

    f.closeBottom = T.Button(f, BM.L("COMP_BTN_CLOSE"), 96, 26, "gold", function()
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

-- Primary Hybrid Entry Point:
--   Left-Click (default): 1-Click silent WoWChatLog signal -> Companion pops open Always-On-Top window!
--   Right-Click / forceClipboard / chat locked: instant Ctrl+C Clipboard fallback!
function BM.OpenProofInCompanion(info, forceClipboard)
    if type(info) ~= "table" then return false end
    if forceClipboard then
        BM.OpenProofClipboardFallback(info)
        return true, "clipboard"
    end

    local token = BuildProofToken(info)
    local ok = SendSilentChatLogSignal("[" .. token .. "]")
    if ok then
        BM.PlaySFX("claim")
        BM.Print(BM.L("PROOF_OPENING_MSG", BM.ShortDisplay(info.target or "?")))
        return true, "chatlog"
    end

    -- Seamless fallback if WoW chat is locked down or unavailable
    BM.OpenProofClipboardFallback(info)
    return true, "clipboard"
end

-- Backwards-compatible alias for /bm viewproof
function BM.OpenProofViewer(info)
    if type(info) ~= "table" or not info.key then
        BM.Print(BM.L("PROOF_VIEW_NONE"))
        return
    end
    BM.OpenProofInCompanion(info, false)
end

-- Real-time Hunter upload signal right on SNAP PROOF PHOTO click (zero /reload on hunter side too!)
function Bridge.SignalProofCaptured(data)
    if type(data) ~= "table" then return false end
    local line = ("[BMFULFILL|%s|%s|%s|%s|%d|%s|%d|%s|%d|%.3f|%.3f|%d|%d|%d]"):format(
        CleanField(data.key or "", 48),
        CleanField(data.target or "Target", 28),
        CleanField(data.doneBy or BM.Me() or "Hunter", 28),
        CleanField(data.zone or "Azeroth", 28),
        math.max(0, math.floor(tonumber(data.reward) or 0)),
        CleanField(data.victimGUID or "", 36),
        math.max(0, math.floor(tonumber(data.killerLevel) or 0)),
        CleanField(data.killerClass or "", 14),
        math.floor(tonumber(data.proofAt) or time()),
        tonumber(data.cropX) or 0.5,
        tonumber(data.cropY) or 0.46,
        data.hasPlate and 1 or 0,
        data.isPlate and 1 or 0,
        data.isDemo and 1 or 0
    )
    local ok = SendSilentChatLogSignal(line)
    return ok
end

function Bridge.Start()
    InstallChatFilters()
end
