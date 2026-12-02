-- Bounty Master - In-Game Kill Proof Photo Viewer Modal (512x256 Pre-Allocated TGA Slots 1..20)
local ADDON, BM = ...
local T = BM.Theme

local viewer

local function BuildViewer()
    if viewer then return viewer end

    local f = CreateFrame("Frame", "BountyMasterProofViewer", UIParent)
    f:SetSize(564, 392)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 26)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BountyMasterProofViewer")

    T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 16, T.C.goldBright)

    -- Header
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetHeight(52)
    hdr:SetPoint("TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(hdr, "header_plate", T.C.goldDim, T.C.goldBright)

    local emb = hdr:CreateTexture(nil, "ARTWORK")
    emb:SetSize(30, 30)
    emb:SetPoint("LEFT", 14, 0)
    emb:SetTexture(BM.MEDIA .. "emblem")

    f.kicker = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.kicker, 10, T.C.emerald)
    f.kicker:SetPoint("LEFT", emb, "RIGHT", 10, 8)

    f.sub = hdr:CreateFontString(nil, "OVERLAY")
    T.Font(f.sub, 12, T.C.goldBright)
    f.sub:SetPoint("TOPLEFT", f.kicker, "BOTTOMLEFT", 0, -2)
    f.sub:SetWidth(445)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)

    local closeBtn = T.Button(hdr, "×", 26, 26, "ghost", function() f:Hide() end)
    closeBtn:SetPoint("RIGHT", -12, 0)

    -- Framed 512x256 In-Game Proof Texture Canvas
    f.canvas = CreateFrame("Frame", nil, f)
    f.canvas:SetSize(520, 264)
    f.canvas:SetPoint("TOP", 0, -64)
    T.Box(f.canvas, { 0.03, 0.02, 0.04, 1 }, T.C.gold, T.C.goldBright)

    f.img = f.canvas:CreateTexture(nil, "ARTWORK")
    f.img:SetSize(512, 256)
    f.img:SetPoint("CENTER", 0, 0)
    f.img:SetTexCoord(0, 1, 0, 1)

    -- Footer
    f.footNote = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.footNote, 10, T.C.muted)
    f.footNote:SetPoint("BOTTOMLEFT", 22, 20)
    f.footNote:SetWidth(380)
    f.footNote:SetJustifyH("LEFT")
    f.footNote:SetWordWrap(false)

    f.okBtn = T.Button(f, "Close", 112, 28, "gold", function() f:Hide() end)
    f.okBtn:SetPoint("BOTTOMRIGHT", -22, 14)

    f:Hide()
    viewer = f
    return f
end

function BM.OpenProofViewer(info)
    if type(info) ~= "table" then return end
    local slot = tonumber(info.slot)
    if not slot or slot < 1 or slot > 20 then
        BM.Print(BM.L("PROOF_VIEW_NONE"))
        return
    end
    local f = BuildViewer()
    f.kicker:SetText(BM.L("PROOF_VIEW_KICKER"))
    local rewardTxt = (tonumber(info.reward) or 0) > 0 and BM.MoneyPlain(info.reward) or "2x REP"
    f.sub:SetText(BM.L("PROOF_VIEW_SUB",
        BM.ShortDisplay(info.target or "?"),
        BM.ShortDisplay(info.hunter or info.doneBy or "?"),
        info.zone or "Azeroth",
        rewardTxt
    ))
    f.footNote:SetText(BM.L("PROOF_VIEW_FOOT", slot))
    f.okBtn:SetLabel(BM.L("COMP_BTN_CLOSE"))

    f.img:SetTexture(nil)
    f.img:SetTexture(BM.MEDIA .. "proof_slot_" .. tostring(slot))

    BM.PlaySFX("claim")
    f:Show()
    f:Raise()
end
