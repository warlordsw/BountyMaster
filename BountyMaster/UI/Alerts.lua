-- Bounty Master - Slide-in obsidian & burnished gold alert banners
local ADDON, BM = ...
local T = BM.Theme

local Alerts = {}
BM.Alerts = Alerts

local banner
local hideTimer
local wantedBanner
local wantedFlash
local wantedHideTimer
local queue = {}
local showing = false

-- ---------------------------------------------------------------------------
-- Dramatic Full-Screen Crimson Edge Pulse + Huge "YOU ARE WANTED!" Poster
-- Triggered whenever ANY enemy OR same-faction player puts a bounty on YOU!
-- ---------------------------------------------------------------------------
local function EnsureWantedFlash()
    if wantedFlash then return wantedFlash end
    local vf = CreateFrame("Frame", "BountyMasterWantedEdgeFlash", UIParent)
    vf:SetAllPoints(UIParent)
    vf:SetFrameStrata("FULLSCREEN_DIALOG")
    vf:EnableMouse(false)

    local function ApplyEdgeGradient(tex, orientation, aMin, aMax)
        if tex.SetGradient and CreateColor then
            local ok = pcall(tex.SetGradient, tex, orientation, CreateColor(0.90, 0.06, 0.08, aMin), CreateColor(0.95, 0.08, 0.10, aMax))
            if ok then return end
        end
        tex:SetColorTexture(0.90, 0.08, 0.10, 0.38)
    end

    local function MakeEdge(side)
        local tex = vf:CreateTexture(nil, "BACKGROUND")
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        tex:SetBlendMode("ADD")
        if side == "TOP" then
            tex:SetPoint("TOPLEFT", 0, 0)
            tex:SetPoint("TOPRIGHT", 0, 0)
            tex:SetHeight(72)
            ApplyEdgeGradient(tex, "VERTICAL", 0, 0.72)
        elseif side == "BOTTOM" then
            tex:SetPoint("BOTTOMLEFT", 0, 0)
            tex:SetPoint("BOTTOMRIGHT", 0, 0)
            tex:SetHeight(72)
            ApplyEdgeGradient(tex, "VERTICAL", 0.72, 0)
        elseif side == "LEFT" then
            tex:SetPoint("TOPLEFT", 0, 0)
            tex:SetPoint("BOTTOMLEFT", 0, 0)
            tex:SetWidth(72)
            ApplyEdgeGradient(tex, "HORIZONTAL", 0.72, 0)
        else
            tex:SetPoint("TOPRIGHT", 0, 0)
            tex:SetPoint("BOTTOMRIGHT", 0, 0)
            tex:SetWidth(72)
            ApplyEdgeGradient(tex, "HORIZONTAL", 0, 0.72)
        end
        return tex
    end

    MakeEdge("TOP")
    MakeEdge("BOTTOM")
    MakeEdge("LEFT")
    MakeEdge("RIGHT")

    vf.pulse = vf:CreateAnimationGroup()
    vf.pulse:SetLooping("REPEAT")
    local a1 = vf.pulse:CreateAnimation("Alpha")
    a1:SetFromAlpha(0.10); a1:SetToAlpha(0.95); a1:SetDuration(0.45); a1:SetOrder(1); a1:SetSmoothing("OUT")
    local a2 = vf.pulse:CreateAnimation("Alpha")
    a2:SetFromAlpha(0.95); a2:SetToAlpha(0.10); a2:SetDuration(0.55); a2:SetOrder(2); a2:SetSmoothing("IN")

    vf:Hide()
    wantedFlash = vf
    return vf
end

local function EnsureWantedBanner()
    if wantedBanner then return wantedBanner end
    local f = CreateFrame("Frame", "BountyMasterWantedBanner", UIParent)
    f:SetSize(612, 152)
    f:SetPoint("TOP", UIParent, "TOP", 0, -96)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    T.SkinTexture(f, "board_bg", T.C.crimson, T.C.goldBright)
    T.AddCornerFiligree(f, 16, T.C.crimson)

    -- Crimson danger glow strip along top + both sides
    f.topStrip = f:CreateTexture(nil, "ARTWORK")
    f.topStrip:SetHeight(4)
    f.topStrip:SetPoint("TOPLEFT", 1, -1)
    f.topStrip:SetPoint("TOPRIGHT", -1, -1)
    f.topStrip:SetColorTexture(0.95, 0.16, 0.20, 1)

    f.leftStrip = f:CreateTexture(nil, "ARTWORK")
    f.leftStrip:SetWidth(5)
    f.leftStrip:SetPoint("TOPLEFT", 1, -1)
    f.leftStrip:SetPoint("BOTTOMLEFT", 1, 1)
    f.leftStrip:SetColorTexture(0.95, 0.16, 0.20, 1)

    f.rightStrip = f:CreateTexture(nil, "ARTWORK")
    f.rightStrip:SetWidth(5)
    f.rightStrip:SetPoint("TOPRIGHT", -1, -1)
    f.rightStrip:SetPoint("BOTTOMRIGHT", -1, 1)
    f.rightStrip:SetColorTexture(0.95, 0.16, 0.20, 1)

    -- Crimson wash inside card so it immediately screams DANGER
    f.dangerWash = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.dangerWash:SetAllPoints()
    f.dangerWash:SetColorTexture(0.45, 0.04, 0.06, 0.42)

    -- Large player portrait inside ornate wanted_frame
    f.portBox = CreateFrame("Frame", nil, f)
    f.portBox:SetSize(92, 92)
    f.portBox:SetPoint("LEFT", 18, 0)

    f.portTex = f.portBox:CreateTexture(nil, "ARTWORK", nil, 1)
    f.portTex:SetSize(74, 74)
    f.portTex:SetPoint("CENTER")
    local mask = f.portBox:CreateMaskTexture()
    mask:SetTexture(T.PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(f.portTex)
    f.portTex:AddMaskTexture(mask)

    f.portRing = f.portBox:CreateTexture(nil, "ARTWORK", nil, 4)
    f.portRing:SetAllPoints()
    f.portRing:SetTexture(BM.MEDIA .. "wanted_frame")
    f.portRing:SetVertexColor(1.0, 0.35, 0.35, 1)

    f.kicker = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.kicker, 11, T.C.crimson, "OUTLINE")
    f.kicker:SetPoint("TOPLEFT", f.portBox, "TOPRIGHT", 14, -4)
    f.kicker:SetWidth(355)
    f.kicker:SetJustifyH("LEFT")
    f.kicker:SetWordWrap(false)

    f.title = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 18, T.C.goldBright, "OUTLINE")
    f.title:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -5)
    f.title:SetWidth(355)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.sub = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.sub, 11, T.C.ivory)
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
    f.sub:SetWidth(355)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(true)
    f.sub:SetSpacing(2)
    if f.sub.SetMaxLines then f.sub:SetMaxLines(2) end

    f.warnLine = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.warnLine, 10, T.C.goldBright)
    f.warnLine:SetPoint("BOTTOMLEFT", f.portBox, "BOTTOMRIGHT", 14, -6)
    f.warnLine:SetWidth(355)
    f.warnLine:SetJustifyH("LEFT")
    f.warnLine:SetWordWrap(false)

    f.rewardPill = T.Pill(f, "2x REP", T.C.crimsonSoft, T.C.goldBright, T.C.crimson)
    f.rewardPill:SetPoint("TOPRIGHT", -32, -16)

    f.openBtn = T.Button(f, "Open Board", 112, 30, "gold", function()
        if BM.OpenBoard then BM.OpenBoard("global") end
        f:Hide()
    end)
    f.openBtn:SetPoint("BOTTOMRIGHT", -16, 16)

    f.close = CreateFrame("Button", nil, f)
    f.close:SetSize(20, 20)
    f.close:SetPoint("TOPRIGHT", -6, -6)
    f.close.txt = f.close:CreateFontString(nil, "OVERLAY")
    T.Font(f.close.txt, 14, T.C.ivory)
    f.close.txt:SetPoint("CENTER")
    f.close.txt:SetText("×")
    f.close:SetScript("OnClick", function()
        f:Hide()
        if wantedFlash then wantedFlash.pulse:Stop(); wantedFlash:Hide() end
    end)

    -- Slam-in scale + micro-shake animation
    f.slam = f:CreateAnimationGroup()
    local sc = f.slam:CreateAnimation("Scale")
    sc:SetScaleFrom(1.25, 1.25); sc:SetScaleTo(1.0, 1.0); sc:SetDuration(0.22); sc:SetOrder(1); sc:SetSmoothing("OUT")
    local s1 = f.slam:CreateAnimation("Translation"); s1:SetOffset(-8, 0); s1:SetDuration(0.05); s1:SetOrder(2)
    local s2 = f.slam:CreateAnimation("Translation"); s2:SetOffset(16, 0); s2:SetDuration(0.05); s2:SetOrder(3)
    local s3 = f.slam:CreateAnimation("Translation"); s3:SetOffset(-10, 0); s3:SetDuration(0.05); s3:SetOrder(4)
    local s4 = f.slam:CreateAnimation("Translation"); s4:SetOffset(2, 0); s4:SetDuration(0.04); s4:SetOrder(5)

    f:Hide()
    wantedBanner = f
    return f
end

local function ShowWantedDrama(b)
    if not b then return end
    local pot = tonumber(b.reward) or 0
    local rewardTxt = pot > 0 and BM.MoneyPlain(pot) or "2x REP"
    local posterTxt = BM.ShortDisplay(b.poster or "Unknown")
    local isBetray = (b.side == "friendly")
    local noteTxt = (b.note and b.note ~= "") and (' — "' .. b.note .. '"') or ""

    -- 1) Multi-hit unmistakable Master-channel danger alarm
    BM.PlaySFX("wanted")

    -- 2) Full-screen crimson edge pulse (4 seconds, non-blocking)
    local vf = EnsureWantedFlash()
    vf:Show()
    vf.pulse:Stop()
    vf.pulse:Play()
    C_Timer.After(4.2, function()
        if vf then
            vf.pulse:Stop()
            vf:Hide()
        end
    end)

    -- 3) Huge dramatic center-top WANTED poster banner
    local f = EnsureWantedBanner()
    if SetPortraitTexture then
        local ok = pcall(SetPortraitTexture, f.portTex, "player")
        if ok then
            f.portTex:SetTexCoord(0, 1, 0, 1)
        else
            f.portTex:SetTexture(BM.MEDIA .. "emblem")
            f.portTex:SetTexCoord(0, 1, 0, 1)
        end
    end
    f.kicker:SetText(isBetray and BM.L("ALERT_WANTED_K_BETRAY") or BM.L("ALERT_WANTED_K"))
    f.title:SetText(BM.L("ALERT_WANTED_T", posterTxt:upper()))
    f.sub:SetText(BM.L("ALERT_WANTED_S", posterTxt, noteTxt))
    f.warnLine:SetText(BM.L("ALERT_WANTED_WARN"))
    f.rewardPill:SetPill(rewardTxt, isBetray and T.C.violetSoft or T.C.crimsonSoft, T.C.goldBright, isBetray and T.C.violet or T.C.crimson)
    f.openBtn:SetLabel(BM.GetLang() == "tr" and "Tahtayı Aç" or "Open Board")

    f:SetAlpha(1)
    f:Show()
    f.slam:Stop()
    f.slam:Play()
    if wantedHideTimer then wantedHideTimer:Cancel() end
    wantedHideTimer = C_Timer.NewTimer(12.0, function()
        if f and f:IsShown() then
            if UIFrameFadeOut then
                UIFrameFadeOut(f, 0.5, 1, 0)
                C_Timer.After(0.55, function() if f then f:Hide(); f:SetAlpha(1) end end)
            else
                f:Hide()
            end
        end
    end)

    -- 4) Native Blizzard Raid Warning across center screen + bold chat log
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame,
            BM.L("ALERT_WANTED_RW", posterTxt, rewardTxt),
            ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.25, b = 0.25 })
    end
    BM.Print(BM.L("ALERT_WANTED_RW", posterTxt, rewardTxt) .. noteTxt)
end

local function EnsureBanner()
    if banner then return banner end
    local f = CreateFrame("Frame", "BountyMasterAlertBanner", UIParent)
    f:SetSize(544, 110)
    f:SetPoint("TOP", UIParent, "TOP", 0, -110)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    T.SkinTexture(f, "card_parchment", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 12, T.C.goldBright)

    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetWidth(4)
    f.accent:SetPoint("TOPLEFT", 1, -1)
    f.accent:SetPoint("BOTTOMLEFT", 1, 1)
    f.accent:SetColorTexture(0.83, 0.66, 0.29, 1)

    f.avatar = T.ClassAvatar(f, 48)
    f.avatar:SetPoint("LEFT", 14, 0)

    f.kicker = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.kicker, 10, T.C.goldBright)
    f.kicker:SetPoint("TOPLEFT", f.avatar, "TOPRIGHT", 12, 12)
    f.kicker:SetWidth(324)
    f.kicker:SetJustifyH("LEFT")
    f.kicker:SetWordWrap(false)

    f.title = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 14, T.C.ivory)
    f.title:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -4)
    f.title:SetWidth(324)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.sub = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.sub, 10, T.C.ivory)
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
    f.sub:SetWidth(324)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(true)
    f.sub:SetSpacing(3)
    if f.sub.SetMaxLines then f.sub:SetMaxLines(2) end

    f.goldPill = T.Pill(f, "", T.C.inset, T.C.goldBright, T.C.goldDim)
    f.goldPill:SetPoint("TOPRIGHT", -30, -12)

    f.actionBtn = T.Button(f, "Take Job", 126, 30, "gold", function()
        if f._onAction then f._onAction() end
        Alerts.Dismiss()
    end)
    f.actionBtn:SetPoint("BOTTOMRIGHT", -12, 12)
    f.actionBtn:Hide()

    f.close = CreateFrame("Button", nil, f)
    f.close:SetSize(18, 18)
    f.close:SetPoint("TOPRIGHT", -5, -5)
    f.close.txt = f.close:CreateFontString(nil, "OVERLAY")
    T.Font(f.close.txt, 12, T.C.muted)
    f.close.txt:SetPoint("CENTER")
    f.close.txt:SetText("×")
    f.close:SetScript("OnClick", function() Alerts.Dismiss() end)
    f.close:SetScript("OnEnter", function(s) s.txt:SetTextColor(1, 0.85, 0.45, 1) end)
    f.close:SetScript("OnLeave", function(s) s.txt:SetTextColor(0.60, 0.57, 0.65, 1) end)

    f:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" then
            Alerts.Dismiss()
        elseif btn == "LeftButton" and BM.OpenBoard then
            BM.OpenBoard(f._openTab)
        end
    end)

    f:Hide()
    banner = f
    return f
end

local function NextInQueue()
    if showing or #queue == 0 then return end
    local item = table.remove(queue, 1)
    local f = EnsureBanner()
    showing = true

    local accentCol = T.C.gold
    local borderCol = T.C.gold
    if item.kind == "near" then
        accentCol = T.C.crimson
        borderCol = T.C.crimson
    elseif item.kind == "group" or item.kind == "friendly" then
        accentCol = T.C.violet
        borderCol = T.C.violet
    elseif item.kind == "claim" then
        accentCol = T.C.emerald
        borderCol = T.C.emerald
    elseif item.kind == "note" then
        accentCol = T.C.goldBright
        borderCol = T.C.goldBright
    end

    f.accent:SetColorTexture(accentCol[1], accentCol[2], accentCol[3], 1)
    T.SetBorderColor(f, borderCol, T.C.goldBright)
    f.avatar:SetClass(item.class, item.level)
    f.kicker:SetText(item.kicker or "BOUNTY MASTER")
    f.title:SetText(item.title or "")
    f.sub:SetText(item.sub or "")

    if item.gold and item.gold ~= "" then
        f.goldPill:SetPill(item.gold, T.C.inset, T.C.goldBright, T.C.goldDim)
        f.goldPill:Show()
    else
        f.goldPill:Hide()
    end

    f._openTab = item.openTab
    if item.actionLabel and item.onAction then
        f._onAction = item.onAction
        f.actionBtn:SetLabel(item.actionLabel)
        f.actionBtn:Show()
    else
        f._onAction = nil
        f.actionBtn:Hide()
    end

    BM.PlaySFX(item.sfx or item.kind or "new")
    f:SetAlpha(0)
    f:Show()
    if UIFrameFadeIn then
        UIFrameFadeIn(f, 0.22, 0, 1)
    else
        f:SetAlpha(1)
    end

    if hideTimer then hideTimer:Cancel() end
    hideTimer = C_Timer.NewTimer(item.duration or 6.5, function()
        Alerts.Dismiss()
    end)
end

function Alerts.Dismiss()
    if hideTimer then hideTimer:Cancel(); hideTimer = nil end
    if banner and banner:IsShown() then
        banner:Hide()
    end
    showing = false
    if #queue > 0 then
        C_Timer.After(0.2, NextInQueue)
    end
end

function Alerts.Push(item)
    if #queue >= 5 then table.remove(queue, 1) end
    queue[#queue + 1] = item
    NextInQueue()
end

function Alerts.Start()
    local function FormatNoteTagPill(tag)
        if tag == "kos" then return BM.L("NOTE_TAG_KOS"):upper()
        elseif tag == "avoid" then return BM.L("NOTE_TAG_AVOID"):upper()
        elseif tag == "friend" then return BM.L("NOTE_TAG_FRIEND"):upper()
        end
        return BM.L("NOTE_TAG_NEUTRAL"):upper()
    end

    local function NoteSnippet(text, maxLen)
        local s = tostring(text or ""):gsub("\n+", " ")
        if #s > (maxLen or 110) then s = s:sub(1, (maxLen or 110) - 3) .. "..." end
        return s
    end

    BM.Listen("NEW_BOUNTY", function(c)
        if not c then return end
        -- ALWAYS fire the full dramatic YOU ARE WANTED alarm when ANY player (enemy OR same-faction!) puts a bounty on YOU!
        if c.target and BM.IsMe and BM.IsMe(c.target) then
            if BM.db then
                BM.db.seenOnMeKeys = BM.db.seenOnMeKeys or {}
                if c.key and BM.db.seenOnMeKeys[c.key] then return end
                if c.key then BM.db.seenOnMeKeys[c.key] = time() end
            end
            BM.Fire("BOUNTY_ON_YOU", c)
            return
        end
        if not (BM.db and BM.db.alertNew) then return end
        local isF = (c.side == "friendly")
        local noteRec = BM.GetPlayerNote and BM.GetPlayerNote(c.target, c.guid) or nil
        if noteRec then
            -- Clearly distinct alert when a bounty is posted on a player YOU took a personal note on (gentler SFX than BOUNTY_ON_YOU!)
            local snip = NoteSnippet(noteRec.note, 88)
            Alerts.Push({
                kind = "note",
                sfx = "note",
                kicker = BM.L("NOTE_ALERT_BOUNTY_K"),
                title = BM.ColorName(c.target, c.class) .. "  |cFFF2CE74[" .. FormatNoteTagPill(noteRec.tag) .. "]|r",
                sub = ("Bounty by %s (%s) • Your note: \"%s\""):format(
                    BM.ShortDisplay(c.poster), BM.MoneyPlain(BM.TotalPot(c)), snip),
                gold = BM.MoneyPlain(BM.TotalPot(c)),
                class = c.class or noteRec.class,
                level = c.level or noteRec.level,
                duration = 8.5,
                openTab = "notes",
                actionLabel = BM.L("NOTE_BTN_VIEW"),
                onAction = function()
                    if BM.OpenNoteModal then BM.OpenNoteModal(noteRec) end
                end,
            })
            return
        end
        Alerts.Push({
            kind = isF and "friendly" or "new",
            kicker = (isF and "NEW SAME-FACTION MARK • " or "NEW GLOBAL BOUNTY • ") .. (c.zone or "WORLD"):upper(),
            title = BM.ColorName(c.target, c.class),
            sub = ("Posted by %s%s"):format(BM.ShortDisplay(c.poster), (c.note and c.note ~= "") and (" — " .. c.note) or ""),
            gold = BM.MoneyPlain(BM.TotalPot(c)),
            class = c.class,
            level = c.level,
            duration = 6.5,
        })
    end)

    BM.Listen("NOTE_SPOTTED_NEAR", function(noteRec, subzone, x, y)
        if not noteRec then return end
        local loc = (subzone and subzone ~= "") and subzone or (noteRec.zone or "Nearby")
        if x and y then loc = ("%s (%d, %d)"):format(loc, math.floor(x / 10), math.floor(y / 10)) end
        local snip = NoteSnippet(noteRec.note, 96)
        Alerts.Push({
            kind = (noteRec.tag == "avoid") and "group" or ((noteRec.tag == "friend") and "claim" or "note"),
            sfx = "note",
            kicker = BM.L("NOTE_ALERT_NEAR_K"),
            title = BM.ColorName(noteRec.name, noteRec.class) .. "  |cFF9A92A6• " .. loc .. "|r",
            sub = '"' .. snip .. '"',
            gold = FormatNoteTagPill(noteRec.tag),
            class = noteRec.class,
            level = noteRec.level,
            duration = 8.0,
            openTab = "notes",
            actionLabel = BM.L("NOTE_BTN_VIEW"),
            onAction = function()
                if BM.OpenNoteModal then BM.OpenNoteModal(noteRec) end
            end,
        })
    end)

    BM.Listen("NOTE_GROUP_WARNING", function(noteRec)
        if not noteRec then return end
        local snip = NoteSnippet(noteRec.note, 110)
        Alerts.Push({
            kind = (noteRec.tag == "avoid") and "group" or ((noteRec.tag == "friend") and "claim" or "note"),
            sfx = "note",
            kicker = BM.L("NOTE_ALERT_GROUP_K"),
            title = BM.ColorName(noteRec.name, noteRec.class),
            sub = '"' .. snip .. '"',
            gold = FormatNoteTagPill(noteRec.tag),
            class = noteRec.class,
            level = noteRec.level,
            duration = 9.0,
            openTab = "notes",
            actionLabel = BM.L("NOTE_BTN_VIEW"),
            onAction = function()
                if BM.OpenNoteModal then BM.OpenNoteModal(noteRec) end
            end,
        })
    end)

    BM.Listen("TARGET_SPOTTED_NEAR", function(c, subzone, x, y)
        local loc = (subzone and subzone ~= "") and subzone or (c.zone or "Nearby")
        if x and y then loc = ("%s (%d, %d)"):format(loc, math.floor(x / 10), math.floor(y / 10)) end
        local isF = (c.side == "friendly")
        local me = BM.Me()
        local isMine = me and BM.SamePlayer(c.poster, me)
        local myJob = me and BM.GetMyJob and BM.GetMyJob(c, me)
        local iHaveJob = myJob and myJob.state == "active" and (myJob.expiresAt or 0) > time()
        local hCount = 0
        if BM.GetActiveHunters then
            local _, cnt = BM.GetActiveHunters(c)
            hCount = cnt or 0
        end
        local canTake = (not isF) and (c.state == "o") and (not isMine) and (not iHaveJob) and (hCount < (BM.MAX_HUNTERS or 10))
        Alerts.Push({
            kind = isF and "friendly" or "near",
            kicker = isF and "MARKED SAME-FACTION PLAYER NEARBY!" or "WANTED TARGET NEARBY!",
            title = BM.ColorName(c.target, c.class),
            sub = "Spotted at " .. loc .. " • by " .. BM.ShortDisplay(c.poster),
            gold = BM.MoneyPlain(BM.TotalPot(c)),
            class = c.class,
            level = c.level,
            duration = canTake and 9.5 or 7.5,
            actionLabel = canTake and BM.L("BTN_TAKE_JOB") or nil,
            onAction = canTake and function()
                local ok, err = BM.TakeJob(c)
                if not ok and err then BM.Print("|cFFE5484D" .. tostring(err) .. "|r") end
            end or nil,
        })
    end)

    BM.Listen("LAYER_HOP_REQUEST", function(rawSender, sender, reqLid, reqLnum, reqTarget, reqZone, reqCls, reqLvl, isDemo)
        local locTxt = (reqZone and reqZone ~= "") and reqZone or "your layer"
        local plainSender = BM.ShortDisplay(sender or rawSender or "Bounty Hunter")
        local senderDisp = reqCls and BM.ColorName(sender or rawSender or "Bounty Hunter", reqCls) or plainSender
        local targetColored = "|cFFF2CE74" .. tostring(reqTarget or "target") .. "|r"
        Alerts.Push({
            kind = "claim",
            kicker = BM.L("ALERT_LAYER_HOP_K"),
            title = senderDisp .. "  |cFF9A92A6• " .. locTxt .. "|r",
            sub = BM.L("ALERT_LAYER_HOP_SUB", plainSender, targetColored),
            gold = "+2 REP",
            class = reqCls,
            level = (reqLvl and reqLvl > 0) and reqLvl or nil,
            duration = 12.0,
            actionLabel = BM.L("BTN_INVITE_REP"),
            onAction = function()
                if isDemo then
                    BM.Print(("|cFF38B27A(Demo) +%d Reputation!|r Party invite sent to %s — they transfer to your layer in ~1s to hunt %s!"):format(
                        BM.REP_LAYER_HOP or 2, BM.ShortDisplay(sender or "Lyra Dawn"), tostring(reqTarget or "Vexblade")
                    ))
                    return
                end
                local invTarget = rawSender or sender
                if invTarget and invTarget ~= "" then
                    if C_PartyInfo and C_PartyInfo.InviteUnit then
                        pcall(C_PartyInfo.InviteUnit, invTarget)
                    elseif InviteUnit then
                        pcall(InviteUnit, invTarget)
                    end
                    local awarded = BM.AwardLayerScoutRep and BM.AwardLayerScoutRep(sender or rawSender)
                    if awarded then
                        BM.Print(("|cFF38B27A+%d Reputation!|r Invited %s to your layer in %s for a bounty hunt."):format(
                            BM.REP_LAYER_HOP or 2, BM.ShortDisplay(sender or rawSender), locTxt
                        ))
                    else
                        BM.Print(("Invited %s to your layer in %s for a bounty hunt."):format(BM.ShortDisplay(sender or rawSender), locTxt))
                    end
                end
            end,
        })
    end)

    BM.Listen("LAYER_HOP_SENT", function(hostNames, zoneName, c)
        local isTr = BM.GetLang and BM.GetLang() == "tr"
        local tColored = "|cFFF2CE74" .. tostring((c and c.target) or "Target") .. "|r"
        local sub = isTr
            and BM.L("ALERT_HOP_SENT_SUB", tostring(zoneName or ""), "|cFFF2CE74" .. tostring(hostNames or "") .. "|r", tColored)
            or BM.L("ALERT_HOP_SENT_SUB", "|cFFF2CE74" .. tostring(hostNames or "") .. "|r", tostring(zoneName or ""), tColored)
        Alerts.Push({
            kind = "claim",
            kicker = BM.L("ALERT_HOP_SENT_K"),
            title = BM.L("ALERT_HOP_SENT_T"),
            sub = sub,
            gold = "LAYER HOP",
            class = c and c.class or nil,
            level = c and c.level or nil,
            duration = 8.0,
        })
    end)

    BM.Listen("LAYER_HOP_WRONG_ZONE", function(targetZone, c)
        local zTxt = tostring(targetZone or "Target Zone")
        Alerts.Push({
            kind = "new",
            kicker = BM.L("ALERT_HOP_ZONE_K"),
            title = BM.L("ALERT_HOP_ZONE_T", zTxt),
            sub = BM.L("ALERT_HOP_ZONE_SUB", "|cFFF2CE74" .. zTxt .. "|r"),
            gold = "ZONE",
            class = c and c.class or nil,
            level = c and c.level or nil,
            duration = 8.0,
        })
    end)

    BM.Listen("GROUP_BOUNTY_WARNING", function(c)
        Alerts.Push({
            kind = "group",
            kicker = "BOUNTY TARGET IN YOUR GROUP!",
            title = BM.ColorName(c.target, c.class),
            sub = (c.note and c.note ~= "") and ('"' .. c.note .. '"') or ("Marked by " .. BM.ShortDisplay(c.poster)),
            gold = BM.MoneyPlain(BM.TotalPot(c)),
            class = c.class,
            level = c.level,
            duration = 8.5,
        })
    end)

    BM.Listen("SLAIN_BY_PLAYER", function(killer)
        if not killer then return end
        Alerts.Push({
            kind = "near",
            kicker = BM.L("ALERT_SLAIN_K"),
            title = BM.ColorName(killer.name, killer.class),
            sub = BM.L("ALERT_SLAIN_S"),
            gold = "REVENGE",
            class = killer.class,
            level = killer.level,
            duration = 12,
            actionLabel = BM.L("BTN_POST_BOUNTY"):gsub("^%+ ", ""),
            onAction = function()
                if BM.OpenPostModal then BM.OpenPostModal(killer) end
            end,
        })
    end)

    BM.Listen("CONTRACT_FULFILLED", function(c, isLocalKill)
        if not (BM.db and BM.db.alertClaim) then return end
        local pot = BM.TotalPot(c)
        local isMyPosted = BM.Me() and BM.SamePlayer(c.poster, BM.Me()) and not isLocalKill
        local kickerText = isLocalKill and BM.L("ALERT_CLAIM_YOU_K")
            or (isMyPosted and BM.L("ALERT_CLAIM_MINE_K") or BM.L("ALERT_CLAIM_GLOB_K"))
        local subText = isMyPosted
            and ("Slain by %s • Open any Mailbox to pay %s in 1 click!"):format(BM.ShortDisplay(c.doneBy or "?"), BM.MoneyPlain(c.reward or pot))
            or ("Slain by %s • Contact %s for payout"):format(BM.ShortDisplay(c.doneBy or "?"), BM.ShortDisplay(c.poster))
        local item = {
            kind = "claim",
            kicker = kickerText,
            title = BM.ColorName(c.target, c.class) .. " |cFF38B27Aslain!|r",
            sub = subText,
            gold = BM.MoneyPlain(pot),
            class = c.class,
            level = c.level,
            duration = (isLocalKill or isMyPosted) and 12 or 6.5,
            openTab = "history",
        }
        if isMyPosted then
            item.actionLabel = BM.L("BTN_OPEN_COMPLETED")
            item.onAction = function()
                if BM.OpenBoard then BM.OpenBoard("history") end
            end
        elseif isLocalKill and BM.Sync then
            item.actionLabel = "Announce"
            item.onAction = function()
                local ok, info = BM.Sync.SendToBountyChannel(BM.Sync.FormatChannelClaim(c))
                if ok then BM.Print("Kill announced in " .. tostring(info or "#BountyMaster") .. ".")
                elseif info then BM.Print(info) end
            end
        end
        Alerts.Push(item)
    end)

    BM.Listen("BOUNTY_ON_YOU", function(b)
        ShowWantedDrama(b)
    end)

    BM.Listen("JOB_TAKEN_ON_MY_BOUNTY", function(c, h)
        if not (c and h and h.name) then return end
        local hunterDisp = BM.ColorName(h.name, h.class)
        local targetDisp = BM.ColorName(c.target, c.class)
        local hunterPlain = BM.ShortDisplay(h.name)
        local activeCount = 1
        if BM.ActiveHunters then
            local _, cnt = BM.ActiveHunters(c)
            activeCount = cnt or 1
        end
        local pillTxt = ("%d/%d HUNTERS"):format(tonumber(activeCount) or 1, BM.MAX_HUNTERS or 10)
        local clsTxt = (h.class and BM.CLASSES[h.class]) and (" " .. BM.CLASSES[h.class]) or ""
        local lvlTxt = (h.level and h.level > 0) and ("  |cFF9A92A6Lvl " .. h.level .. clsTxt .. "|r") or ""
        Alerts.Push({
            kind = "claim",
            sfx = "job_taken",
            kicker = BM.L("ALERT_JOB_TAKEN_K"),
            title = hunterDisp .. lvlTxt,
            sub = BM.L("ALERT_JOB_TAKEN_S", hunterPlain, targetDisp),
            gold = pillTxt,
            class = h.class,
            level = h.level,
            duration = 9.5,
            openTab = "mine",
            actionLabel = BM.L("ALERT_JOB_TAKEN_BTN"),
            onAction = function()
                if BM.OpenBoard then BM.OpenBoard("mine", c.key) end
            end,
        })
        BM.Print(("|cFF38B27A%s|r %s"):format(BM.L("ALERT_JOB_TAKEN_K"), BM.L("ALERT_JOB_TAKEN_S", hunterDisp, targetDisp)))
    end)

    BM.Listen("JOB_FAILED", function(c, reason, winnerName)
        if not c then return end
        local isClaimed = (reason == "claimed")
        Alerts.Push({
            kind = "near",
            kicker = isClaimed and BM.L("ALERT_JOB_FAIL_CLAIM_K") or BM.L("ALERT_JOB_FAIL_TIME_K"),
            title = BM.ColorName(c.target, c.class) .. " |cFFE5484D[FAILED]|r",
            sub = isClaimed
                and BM.L("ALERT_JOB_FAIL_CLAIM_S", BM.ShortDisplay(winnerName or "?"))
                or BM.L("ALERT_JOB_FAIL_TIME_S"),
            gold = "FAILED",
            class = c.class,
            level = c.level,
            duration = 9.5,
        })
    end)

    BM.Listen("PAYOUT_SENT", function(c)
        if not c then return end
        local amt = BM.MoneyPlain(c.reward or BM.TotalPot(c))
        Alerts.Push({
            kind = "claim",
            kicker = BM.L("ALERT_PAY_SENT_K"),
            title = BM.ColorName(c.poster, nil) .. " -> |cFFF2CE74" .. amt .. "|r",
            sub = BM.L("ALERT_PAY_SENT_S", BM.ShortDisplay(c.poster), amt, BM.ShortDisplay(c.target)),
            gold = "~1h MAIL",
            class = c.class,
            level = c.level,
            duration = 11,
        })
    end)
end

function Alerts.TestBountyOnYou()
    local _, cls = UnitClass("player")
    BM.Fire("BOUNTY_ON_YOU", {
        key = "demo#wanted",
        poster = "Vexblade",
        target = BM.Me() or "You",
        reward = 25 * 10000,
        note = "Camped me in Stranglethorn — finish them!",
        class = cls,
        level = UnitLevel("player") or 60,
    })
end

function Alerts.TestNoteAlert()
    BM.Fire("NOTE_SPOTTED_NEAR", {
        key = "vexblade",
        name = "Vexblade",
        class = "ROGUE",
        level = 60,
        tag = "kos",
        zone = BM.CurrentZone(),
        note = "Always camps Nesingwary around 21:00. Opens Cheap Shot + Kidney — disarm right away!",
    }, "Booty Bay", 280, 760)
end
