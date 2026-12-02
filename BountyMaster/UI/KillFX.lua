-- Bounty Master - Cinematic "CONTRACT FULFILLED" Kill Animation
-- Displays large ornate portraits of BOTH Hunter & Slain Target, slams a forged dagger into the target,
-- desaturates their portrait, and stamps a painted crimson brushstroke X + SLAIN seal!
local ADDON, BM = ...
local T = BM.Theme

local KillFX = {}
BM.KillFX = KillFX

local stage
local timers = {}

local function ClearTimers()
    for i = 1, #timers do
        if timers[i] then timers[i]:Cancel() end
    end
    wipe(timers)
end

local function After(sec, fn)
    timers[#timers + 1] = C_Timer.NewTimer(sec, fn)
end

local function PlayKit(kitFallback)
    if not (BM.db and BM.db.sound) or not PlaySound then return end
    if kitFallback then pcall(PlaySound, kitFallback, "Master") end
end

local function BuildPortraitUnit(parent, size)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(size, size)

    box.backing = box:CreateTexture(nil, "BACKGROUND", nil, 1)
    box.backing:SetSize(size - 22, size - 22)
    box.backing:SetPoint("CENTER")
    box.backing:SetColorTexture(0.08, 0.06, 0.06, 0.96)

    box.portrait = box:CreateTexture(nil, "ARTWORK", nil, 1)
    box.portrait:SetSize(size - 24, size - 24)
    box.portrait:SetPoint("CENTER")

    local mask = box:CreateMaskTexture()
    mask:SetTexture(T.PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(box.portrait)
    box.portrait:AddMaskTexture(mask)

    box.frame = box:CreateTexture(nil, "ARTWORK", nil, 4)
    box.frame:SetAllPoints()
    box.frame:SetTexture(BM.MEDIA .. "wanted_frame")

    -- Role pill above portrait
    box.role = T.Pill(box, "BOUNTY HUNTER", T.C.header, T.C.goldBright, T.C.gold)
    box.role:SetPoint("BOTTOM", box, "TOP", 0, -4)

    -- Name plate below portrait
    box.nameBg = CreateFrame("Frame", nil, box)
    box.nameBg:SetSize(214, 46)
    box.nameBg:SetPoint("TOP", box, "BOTTOM", 0, -4)
    T.Box(box.nameBg, { 0.08, 0.06, 0.06, 0.92 }, T.C.goldDim, T.C.gold)

    box.nameText = box.nameBg:CreateFontString(nil, "OVERLAY")
    T.Font(box.nameText, 13, T.C.ivory, "OUTLINE")
    box.nameText:SetPoint("TOP", 0, -6)
    box.nameText:SetWidth(200)
    box.nameText:SetWordWrap(false)

    box.subText = box.nameBg:CreateFontString(nil, "OVERLAY")
    T.Font(box.subText, 10, T.C.muted)
    box.subText:SetPoint("BOTTOM", 0, 6)
    box.subText:SetWidth(200)
    box.subText:SetWordWrap(false)

    function box:SetIdentity(name, classToken, level, roleLabel, roleBg, roleBorder, liveUnit)
        self.portrait:SetDesaturated(false)
        self.portrait:SetVertexColor(1, 1, 1, 1)
        local usedLive = false
        if liveUnit and UnitExists(liveUnit) and SetPortraitTexture then
            local ok = pcall(SetPortraitTexture, self.portrait, liveUnit)
            if ok then
                self.portrait:SetTexCoord(0, 1, 0, 1)
                usedLive = true
            end
        end
        if not usedLive then
            local coords = classToken and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classToken]
            if coords then
                self.portrait:SetTexture(T.CLASS_ICONS)
                self.portrait:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
            else
                self.portrait:SetTexture(BM.MEDIA .. "emblem")
                self.portrait:SetTexCoord(0, 1, 0, 1)
            end
        end
        self.role:SetPill(roleLabel, roleBg, T.C.goldBright, roleBorder)
        self.nameText:SetText(BM.ColorName(name or "?", classToken))
        local cls = (classToken and BM.CLASSES[classToken]) or "Combatant"
        local lvl = (level and level > 0) and ("Lvl " .. level .. " ") or ""
        self.subText:SetText(lvl .. cls)
    end

    return box
end

local function EnsureStage()
    if stage then return stage end
    local f = CreateFrame("Frame", "BountyMasterKillFXStage", UIParent)
    f:SetSize(640, 320)
    f:SetPoint("TOP", UIParent, "TOP", 0, -110)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(false)

    -- Soft dark smoky vignette plate behind the duel portraits
    f.backdrop = f:CreateTexture(nil, "BACKGROUND", nil, -5)
    f.backdrop:SetSize(560, 210)
    f.backdrop:SetPoint("CENTER", 0, -18)
    f.backdrop:SetTexture(BM.MEDIA .. "board_bg")
    f.backdrop:SetAlpha(0.88)

    -- Heraldic Crimson-Gold Ribbon Banner at Top
    f.ribbon = f:CreateTexture(nil, "ARTWORK", nil, 2)
    f.ribbon:SetSize(440, 88)
    f.ribbon:SetPoint("TOP", f, "TOP", 0, 8)
    f.ribbon:SetTexture(BM.MEDIA .. "banner_ribbon")

    f.ribbonTitle = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.ribbonTitle, 18, T.C.goldBright, "OUTLINE")
    f.ribbonTitle:SetPoint("CENTER", f.ribbon, "CENTER", 0, 8)
    f.ribbonTitle:SetText("CONTRACT FULFILLED")

    f.ribbonSub = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.ribbonSub, 12, T.C.ivory, "OUTLINE")
    f.ribbonSub:SetPoint("TOP", f.ribbonTitle, "BOTTOM", 0, -2)

    -- Left Large Portrait: THE HUNTER
    f.hunter = BuildPortraitUnit(f, 134)
    f.hunter:SetPoint("CENTER", f, "CENTER", -142, -16)

    -- Right Large Portrait: THE SLAIN TARGET
    f.target = BuildPortraitUnit(f, 134)
    f.target:SetPoint("CENTER", f, "CENTER", 142, -16)

    -- Center Heraldic Crest between Hunter and Target
    f.vsBadge = CreateFrame("Frame", nil, f)
    f.vsBadge:SetSize(66, 66)
    f.vsBadge:SetPoint("CENTER", f, "CENTER", 0, -16)
    f.vsIcon = f.vsBadge:CreateTexture(nil, "ARTWORK")
    f.vsIcon:SetAllPoints()
    f.vsIcon:SetTexture(BM.MEDIA .. "emblem")

    -- White-gold impact flash over target portrait
    f.flash = f.target:CreateTexture(nil, "OVERLAY", nil, 1)
    f.flash:SetSize(160, 160)
    f.flash:SetPoint("CENTER")
    f.flash:SetColorTexture(1, 0.88, 0.60, 0.85)
    f.flash:SetBlendMode("ADD")
    f.flash:Hide()

    -- Painted Crimson Brushstroke X over slain target portrait
    f.slashX = f.target:CreateTexture(nil, "OVERLAY", nil, 3)
    f.slashX:SetSize(148, 148)
    f.slashX:SetPoint("CENTER", f.target, "CENTER", 0, 0)
    f.slashX:SetTexture(BM.MEDIA .. "slash_x")
    f.slashX:Hide()

    -- Forged Assassin's Dagger slamming diagonally into slain target portrait
    f.dagger = f.target:CreateTexture(nil, "OVERLAY", nil, 6)
    f.dagger:SetSize(168, 168)
    f.dagger:SetPoint("CENTER", f.target, "CENTER", 10, 8)
    f.dagger:SetTexture(BM.MEDIA .. "dagger")
    f.dagger:Hide()

    -- "SLAIN" stamped crimson seal across bottom of target frame
    f.slainStamp = CreateFrame("Frame", nil, f.target)
    f.slainStamp:SetSize(108, 28)
    f.slainStamp:SetPoint("BOTTOM", f.target, "BOTTOM", 0, 4)
    f.slainStamp:SetFrameLevel(f.target:GetFrameLevel() + 12)
    T.Box(f.slainStamp, { 0.56, 0.08, 0.10, 0.96 }, T.C.goldBright)
    f.slainText = f.slainStamp:CreateFontString(nil, "OVERLAY")
    T.Font(f.slainText, 12, T.C.goldBright, "OUTLINE")
    f.slainText:SetPoint("CENTER", 0, 0)
    f.slainText:SetText("SLAIN")
    f.slainStamp:Hide()

    -- Bottom reward / payout encouragement strip
    f.footerBox = CreateFrame("Frame", nil, f)
    f.footerBox:SetSize(560, 34)
    f.footerBox:SetPoint("BOTTOM", f, "BOTTOM", 0, 0)
    T.Box(f.footerBox, { 0.09, 0.07, 0.06, 0.94 }, T.C.gold)
    f.footerText = f.footerBox:CreateFontString(nil, "OVERLAY")
    T.Font(f.footerText, 11, T.C.goldBright)
    f.footerText:SetPoint("CENTER", 0, 0)
    f.footerText:SetWidth(540)
    f.footerText:SetWordWrap(false)

    -- ==================== ANIMATION GROUPS ====================
    -- 1. Stage fade-in
    f.fadeIn = f:CreateAnimationGroup()
    local fi = f.fadeIn:CreateAnimation("Alpha")
    fi:SetFromAlpha(0); fi:SetToAlpha(1); fi:SetDuration(0.32); fi:SetSmoothing("OUT")

    -- 2. Stage fade-out
    f.fadeOut = f:CreateAnimationGroup()
    local fo = f.fadeOut:CreateAnimation("Alpha")
    fo:SetFromAlpha(1); fo:SetToAlpha(0); fo:SetDuration(0.65); fo:SetSmoothing("IN")
    f.fadeOut:SetScript("OnFinished", function() f:Hide() end)

    -- 3. Hunter portrait slide in from left
    f.hunterIn = f.hunter:CreateAnimationGroup()
    local ht = f.hunterIn:CreateAnimation("Translation")
    ht:SetOffset(-90, 0); ht:SetDuration(0.01); ht:SetOrder(1)
    local ht2 = f.hunterIn:CreateAnimation("Translation")
    ht2:SetOffset(90, 0); ht2:SetDuration(0.35); ht2:SetOrder(2); ht2:SetSmoothing("OUT")

    -- 4. Target portrait slide in from right
    f.targetIn = f.target:CreateAnimationGroup()
    local tt = f.targetIn:CreateAnimation("Translation")
    tt:SetOffset(90, 0); tt:SetDuration(0.01); tt:SetOrder(1)
    local tt2 = f.targetIn:CreateAnimation("Translation")
    tt2:SetOffset(-90, 0); tt2:SetDuration(0.35); tt2:SetOrder(2); tt2:SetSmoothing("OUT")

    -- 5. Dagger fly-in & SLAM animation (flies from top-right straight into portrait!)
    f.daggerAnim = f.dagger:CreateAnimationGroup()
    local da1 = f.daggerAnim:CreateAnimation("Translation")
    da1:SetOffset(115, 115); da1:SetDuration(0.01); da1:SetOrder(1)
    local ds1 = f.daggerAnim:CreateAnimation("Scale")
    ds1:SetScaleFrom(1.65, 1.65); ds1:SetScaleTo(1.0, 1.0); ds1:SetDuration(0.24); ds1:SetOrder(2); ds1:SetSmoothing("IN")
    local dt2 = f.daggerAnim:CreateAnimation("Translation")
    dt2:SetOffset(-115, -115); dt2:SetDuration(0.24); dt2:SetOrder(2); dt2:SetSmoothing("IN")
    local dal = f.daggerAnim:CreateAnimation("Alpha")
    dal:SetFromAlpha(0); dal:SetToAlpha(1); dal:SetDuration(0.14); dal:SetOrder(2)

    -- 6. Target impact micro-shake on dagger hit
    f.targetShake = f.target:CreateAnimationGroup()
    local sh1 = f.targetShake:CreateAnimation("Translation"); sh1:SetOffset(-10, -7); sh1:SetDuration(0.05); sh1:SetOrder(1)
    local sh2 = f.targetShake:CreateAnimation("Translation"); sh2:SetOffset(18, 12); sh2:SetDuration(0.06); sh2:SetOrder(2)
    local sh3 = f.targetShake:CreateAnimation("Translation"); sh3:SetOffset(-12, -8); sh3:SetDuration(0.05); sh3:SetOrder(3)
    local sh4 = f.targetShake:CreateAnimation("Translation"); sh4:SetOffset(4, 3); sh4:SetDuration(0.05); sh4:SetOrder(4)

    -- 7. Impact flash fade
    f.flashAnim = f.flash:CreateAnimationGroup()
    local fa1 = f.flashAnim:CreateAnimation("Alpha")
    fa1:SetFromAlpha(0.95); fa1:SetToAlpha(0); fa1:SetDuration(0.38); fa1:SetSmoothing("OUT")
    f.flashAnim:SetScript("OnFinished", function() f.flash:Hide() end)

    -- 8. Crimson X dramatic scale-slam stamp
    f.xAnim = f.slashX:CreateAnimationGroup()
    local xs = f.xAnim:CreateAnimation("Scale")
    xs:SetScaleFrom(1.9, 1.9); xs:SetScaleTo(1.0, 1.0); xs:SetDuration(0.22); xs:SetSmoothing("IN")
    local xa = f.xAnim:CreateAnimation("Alpha")
    xa:SetFromAlpha(0); xa:SetToAlpha(1); xa:SetDuration(0.16)

    f:Hide()
    stage = f
    return f
end

function KillFX.Play(data)
    if not data then return end
    ClearTimers()
    local f = EnsureStage()

    -- Reset animated elements
    f.fadeIn:Stop(); f.fadeOut:Stop()
    f.daggerAnim:Stop(); f.xAnim:Stop(); f.targetShake:Stop(); f.flashAnim:Stop()
    f.dagger:Hide(); f.slashX:Hide(); f.slainStamp:Hide(); f.flash:Hide()
    f:SetAlpha(1)

    local pot = tonumber(data.pot) or 0
    local moneyTxt = BM.MoneyText(pot, true)
    f.ribbonTitle:SetText(data.title or "CONTRACT FULFILLED")
    f.ribbonSub:SetText("Bounty Reward: " .. moneyTxt .. (data.zone and ("  •  " .. data.zone) or ""))

    local hunterIsMe = data.hunter and BM.IsMe(data.hunter)
    local hunterClass = data.hunterClass or (hunterIsMe and select(2, UnitClass("player"))) or nil
    local hunterLvl = data.hunterLevel or (hunterIsMe and UnitLevel("player")) or nil

    f.hunter:SetIdentity(
        data.hunter or "Bounty Hunter", hunterClass, hunterLvl,
        "BOUNTY HUNTER", T.C.emeraldSoft, T.C.emerald,
        hunterIsMe and "player" or nil
    )
    f.target:SetIdentity(
        data.target or "Target", data.targetClass, data.targetLevel,
        (data.side == "friendly") and "MARKED TARGET" or "WANTED TARGET",
        (data.side == "friendly") and T.C.violetSoft or T.C.crimsonSoft,
        (data.side == "friendly") and T.C.violet or T.C.crimson,
        nil
    )

    if data.isMyPosted then
        f.footerText:SetText(("Slain by %s  •  Open any Mailbox to pay %s in 1 click!"):format(
            BM.ShortDisplay(data.hunter or "Bounty Hunter"), moneyTxt))
    elseif hunterIsMe then
        f.footerText:SetText(("Well hunted!  •  Reward %s owed by %s"):format(
            moneyTxt, BM.ShortDisplay(data.poster or "Poster")))
    else
        f.footerText:SetText(("%s claimed %s's %s bounty!"):format(
            BM.ShortDisplay(data.hunter or "Bounty Hunter"), BM.ShortDisplay(data.poster or "Poster"), moneyTxt))
    end

    f:Show()
    f.fadeIn:Play()
    f.hunterIn:Play()
    f.targetIn:Play()
    PlayKit((SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_COMPLETE) or 878)

    -- Stage 2 (0.60s): Forged Dagger flies in & SLAMS into target portrait!
    After(0.60, function()
        if not f:IsShown() then return end
        f.dagger:Show()
        f.daggerAnim:Play()
        PlayKit((SOUNDKIT and SOUNDKIT.UI_LEGENDARY_LOOT_TOAST) or 63971)
    end)

    -- Stage 3 (0.84s): Impact flash, portrait micro-shake, target desaturation + Crimson Brushstroke X + SLAIN stamp!
    After(0.84, function()
        if not f:IsShown() then return end
        f.flash:Show()
        f.flashAnim:Play()
        f.targetShake:Play()
        f.target.portrait:SetDesaturated(true)
        f.target.portrait:SetVertexColor(0.55, 0.32, 0.32, 1)
        f.slashX:Show()
        f.xAnim:Play()
        f.slainStamp:Show()
        PlayKit((SOUNDKIT and SOUNDKIT.UI_EPICLOOT_TOAST) or 31578)
    end)

    -- Stage 4 (5.0s): Smooth fade out
    After(5.0, function()
        if f:IsShown() then f.fadeOut:Play() end
    end)
end

function KillFX.PlayDemo()
    local me = BM.Me() or "Caner"
    local _, myCls = UnitClass("player")
    local myLvl = UnitLevel and UnitLevel("player") or 60
    KillFX.Play({
        title = "CONTRACT FULFILLED",
        hunter = me,
        hunterClass = myCls or "WARRIOR",
        hunterLevel = myLvl,
        target = "Vexblade",
        targetClass = "ROGUE",
        targetLevel = 60,
        poster = "Kaelen Voss",
        pot = 25 * 10000,
        zone = BM.CurrentZone(),
        isMyPosted = true,
    })
end

function KillFX.Start()
    BM.Listen("CONTRACT_FULFILLED", function(c, isLocalKill)
        if not (BM.db and BM.db.alertClaim) then return end
        local isMyPosted = BM.Me() and BM.SamePlayer(c.poster, BM.Me()) and not isLocalKill
        -- Play the big cinematic kill FX when YOU slew the target OR someone slew YOUR posted bounty!
        if isLocalKill or isMyPosted then
            KillFX.Play({
                title = isLocalKill and "BOUNTY CLAIMED!" or "YOUR BOUNTY FULFILLED!",
                hunter = c.doneBy,
                target = c.target,
                targetClass = c.class,
                targetLevel = c.level,
                side = c.side,
                poster = c.poster,
                pot = BM.TotalPot(c),
                zone = c.doneZone or c.zone,
                isMyPosted = isMyPosted,
            })
        end
    end)
end
