-- Bounty Master - Personal Player Note Modal (Target Auto-Fill + Large Scrollable Multi-Line Note)
-- Works 100% locally (even solo!) for BOTH allies & enemies.
local ADDON, BM = ...
local T = BM.Theme

local modal
local selectedTarget = nil -- { name, guid, side, class, race, level }
local selectedTag = "neutral"

local TAG_DEFS = {
    { id = "neutral", lk = "NOTE_TAG_NEUTRAL", col = T.C.goldBright, bg = { 0.24, 0.20, 0.12, 0.95 }, border = T.C.gold },
    { id = "friend",  lk = "NOTE_TAG_FRIEND",  col = T.C.emerald,    bg = T.C.emeraldSoft,            border = T.C.emerald },
    { id = "avoid",   lk = "NOTE_TAG_AVOID",   col = T.C.violet,     bg = T.C.violetSoft,             border = T.C.violet },
    { id = "kos",     lk = "NOTE_TAG_KOS",     col = T.C.crimson,    bg = T.C.crimsonSoft,            border = T.C.crimson },
}

local function RefreshQuickPicks(f)
    local recent = BM.Tracker and BM.Tracker.RecentPlayers(4) or {}
    for i = 1, 4 do
        local btn = f.recBtns[i]
        local r = recent[i]
        if r and r.name then
            btn._info = r
            btn:SetLabel(BM.ShortDisplay(r.name))
            btn:Show()
        else
            btn._info = nil
            btn:Hide()
        end
    end
end

local function BuildNoteModal()
    if modal then return modal end
    local MW, MH = 584, 620
    local pad = 18
    local innerW = MW - pad * 2 -- 548

    local f = CreateFrame("Frame", "BountyMasterNoteModal", UIParent)
    f:SetSize(MW, MH)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 15)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BountyMasterNoteModal")

    T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 16, T.C.goldBright)

    -- Header bar
    f.head = CreateFrame("Frame", nil, f)
    f.head:SetHeight(54)
    f.head:SetPoint("TOPLEFT", 1, -1)
    f.head:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(f.head, "header_plate", T.C.goldDim, T.C.goldBright)

    f.logo = f.head:CreateTexture(nil, "ARTWORK")
    f.logo:SetSize(28, 28)
    f.logo:SetPoint("LEFT", 14, 0)
    f.logo:SetTexture(BM.MEDIA .. "emblem")

    f.title = f.head:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 14, T.C.goldBright)
    f.title:SetPoint("LEFT", f.logo, "RIGHT", 10, 8)
    f.title:SetWidth(472)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)

    f.sub = f.head:CreateFontString(nil, "OVERLAY")
    T.Font(f.sub, 10, T.C.muted)
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.sub:SetWidth(472)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)

    f.close = T.Button(f.head, "×", 28, 28, "ghost", function() f:Hide() end)
    f.close:SetPoint("RIGHT", -10, 0)

    local y = -66

    -- ==================== TARGET PREVIEW CARD (EXACTLY LIKE POST BOUNTY) ====================
    f.preview = CreateFrame("Frame", nil, f)
    f.preview:SetSize(innerW, 88)
    f.preview:SetPoint("TOPLEFT", pad, y)
    T.SkinTexture(f.preview, "card_parchment", T.C.gold, T.C.goldBright)

    f.prevAvatar = T.ClassAvatar(f.preview, 62)
    f.prevAvatar:SetPoint("LEFT", 12, 0)

    f.prevName = f.preview:CreateFontString(nil, "OVERLAY")
    T.Font(f.prevName, 16, T.C.ivory, "OUTLINE")
    f.prevName:SetPoint("TOPLEFT", f.prevAvatar, "TOPRIGHT", 12, -2)
    f.prevName:SetWidth(310)
    f.prevName:SetJustifyH("LEFT")
    f.prevName:SetWordWrap(false)

    f.prevInfo = f.preview:CreateFontString(nil, "OVERLAY")
    T.Font(f.prevInfo, 11, T.C.muted)
    f.prevInfo:SetPoint("TOPLEFT", f.prevName, "BOTTOMLEFT", 0, -4)
    f.prevInfo:SetWidth(310)
    f.prevInfo:SetJustifyH("LEFT")
    f.prevInfo:SetWordWrap(false)

    f.prevHint = f.preview:CreateFontString(nil, "OVERLAY")
    T.Font(f.prevHint, 9, T.C.emerald)
    f.prevHint:SetPoint("TOPLEFT", f.prevInfo, "BOTTOMLEFT", 0, -4)
    f.prevHint:SetWidth(330)
    f.prevHint:SetJustifyH("LEFT")
    f.prevHint:SetWordWrap(false)

    f.prevPill = T.Pill(f.preview, "WAITING", T.C.inset, T.C.muted, T.C.border)
    f.prevPill:SetPoint("TOPRIGHT", -12, -12)

    f.useTargetBtn = T.Button(f.preview, "Read Target", 112, 26, "dark", function()
        local info = BM.Tracker and BM.Tracker.ReadPlayerUnit("target")
        if info and info.name then
            BM.FillNoteTarget(info)
        else
            f.status:SetText("|cFFE5484D" .. BM.L("NOTE_ERR_NO_TARGET") .. "|r")
        end
    end)
    f.useTargetBtn:SetPoint("BOTTOMRIGHT", -12, 10)

    y = y - 100

    -- ==================== RECENT NEARBY PLAYERS QUICK PICKS ====================
    f.recLbl = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.recLbl, 9, T.C.gold)
    f.recLbl:SetPoint("TOPLEFT", pad, y)

    f.recBtns = {}
    local bw = math.floor((innerW - 18) / 4)
    for i = 1, 4 do
        local b = T.Button(f, "", bw, 24, "ghost", function(self)
            if self._info then BM.FillNoteTarget(self._info) end
        end)
        b:SetPoint("TOPLEFT", pad + (i - 1) * (bw + 6), y - 16)
        b:Hide()
        f.recBtns[i] = b
    end

    y = y - 54

    -- ==================== CATEGORY TAG SELECTOR ====================
    f.tagLbl = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.tagLbl, 9, T.C.gold)
    f.tagLbl:SetPoint("TOPLEFT", pad, y)

    f.tagBtns = {}
    local tw = math.floor((innerW - 18) / 4)
    for i, td in ipairs(TAG_DEFS) do
        local tb = T.Button(f, BM.L(td.lk), tw, 28, "ghost", function()
            selectedTag = td.id
            f:RefreshTags()
        end)
        tb:SetPoint("TOPLEFT", pad + (i - 1) * (tw + 6), y - 18)
        tb._def = td
        f.tagBtns[td.id] = tb
    end

    function f:RefreshTags()
        for _, td in ipairs(TAG_DEFS) do
            local tb = self.tagBtns[td.id]
            if tb then
                tb:SetLabel(BM.L(td.lk))
                if selectedTag == td.id then
                    tb._bg:SetColorTexture(td.bg[1], td.bg[2], td.bg[3], td.bg[4] or 0.95)
                    T.SetBorderColor(tb, td.border, T.C.goldBright)
                    tb.label:SetTextColor(td.col[1], td.col[2], td.col[3], 1)
                else
                    tb._bg:SetColorTexture(0.11, 0.10, 0.14, 0.55)
                    T.SetBorderColor(tb, T.C.border)
                    tb.label:SetTextColor(T.C.muted[1], T.C.muted[2], T.C.muted[3], 1)
                end
            end
        end
    end

    y = y - 62

    -- ==================== LARGE SCROLLABLE MULTILINE NOTE EDITOR ====================
    f.noteLbl = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.noteLbl, 9, T.C.gold)
    f.noteLbl:SetPoint("TOPLEFT", pad, y)

    f.charCount = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.charCount, 9, T.C.muted)
    f.charCount:SetPoint("TOPRIGHT", -pad, y)

    local boxH = 224
    f.noteWrap = CreateFrame("Frame", nil, f)
    f.noteWrap:SetSize(innerW, boxH)
    f.noteWrap:SetPoint("TOPLEFT", pad, y - 18)
    T.Box(f.noteWrap, T.C.inset, T.C.goldDim, T.C.gold)

    f.noteScroll = CreateFrame("ScrollFrame", "BountyMasterNoteEditScroll", f.noteWrap, "UIPanelScrollFrameTemplate")
    f.noteScroll:SetPoint("TOPLEFT", 10, -10)
    f.noteScroll:SetPoint("BOTTOMRIGHT", -28, 10)

    local eb = CreateFrame("EditBox", "BountyMasterNoteEditBox", f.noteScroll)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(BM.NOTE_MAX_LEN or 1000)
    eb:SetWidth(innerW - 44)
    eb:SetHeight(boxH - 20)
    eb:SetTextInsets(2, 2, 2, 6)
    T.Font(eb, 12, T.C.ivory)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    f.notePh = f.noteWrap:CreateFontString(nil, "OVERLAY")
    T.Font(f.notePh, 11, T.C.dim)
    f.notePh:SetPoint("TOPLEFT", 14, -12)
    f.notePh:SetWidth(innerW - 48)
    f.notePh:SetJustifyH("LEFT")

    local function UpdateCounter()
        local txt = eb:GetText() or ""
        f.notePh:SetShown(txt == "")
        f.charCount:SetText(("%d / %d"):format(#txt, BM.NOTE_MAX_LEN or 1000))
    end
    eb:SetScript("OnTextChanged", function(self)
        UpdateCounter()
        if f.noteScroll and f.noteScroll.UpdateScrollChildRect then
            f.noteScroll:UpdateScrollChildRect()
        end
    end)
    eb:SetScript("OnCursorChanged", function(_, _, cy, _, ch)
        if not f.noteScroll then return end
        local scrollH = f.noteScroll:GetHeight() or 180
        local curScroll = f.noteScroll:GetVerticalScroll() or 0
        local topY = -cy
        local botY = topY + (ch or 18)
        if topY < curScroll then
            f.noteScroll:SetVerticalScroll(math.max(0, topY))
        elseif botY > curScroll + scrollH then
            f.noteScroll:SetVerticalScroll(math.max(0, botY - scrollH))
        end
    end)
    f.noteScroll:SetScrollChild(eb)
    f.noteWrap:EnableMouse(true)
    f.noteWrap:SetScript("OnMouseDown", function() eb:SetFocus() end)
    f.noteBox = eb
    f.UpdateCounter = UpdateCounter

    -- Status line
    f.status = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.status, 10, T.C.muted)
    f.status:SetPoint("BOTTOMLEFT", pad, 56)
    f.status:SetWidth(innerW)
    f.status:SetJustifyH("LEFT")

    -- Action buttons
    f.cancelBtn = T.Button(f, "Cancel", 98, 34, "ghost", function() f:Hide() end)
    f.cancelBtn:SetPoint("BOTTOMLEFT", pad, 14)

    f.delBtn = T.Button(f, BM.L("BTN_DEL_NOTE"), 98, 34, "crimson", function()
        if selectedTarget and selectedTarget.name then
            local rec = BM.GetPlayerNote(selectedTarget.name, selectedTarget.guid)
            if rec and BM.DeletePlayerNote(rec.key) then
                BM.PlaySFX("click")
                BM.Print(BM.L("NOTE_DELETED_MSG", BM.ColorName(rec.name, rec.class)))
                f:Hide()
            end
        end
    end)
    f.delBtn:SetPoint("LEFT", f.cancelBtn, "RIGHT", 8, 0)
    f.delBtn:Hide()

    f.saveBtn = T.Button(f, BM.L("BTN_SAVE_NOTE"), 178, 34, "gold", function()
        local rec, err = BM.SavePlayerNote(selectedTarget, f.noteBox:GetText(), selectedTag)
        if not rec then
            f.status:SetText("|cFFE5484D" .. tostring(err) .. "|r")
            return
        end
        BM.PlaySFX("new")
        BM.Print(BM.L("NOTE_SAVED_MSG", BM.ColorName(rec.name, rec.class)))
        f:Hide()
        if BM.OpenBoard then BM.OpenBoard("notes") end
    end)
    f.saveBtn:SetPoint("BOTTOMRIGHT", -pad, 14)

    function f:RefreshPreview()
        self.title:SetText(BM.L("NOTE_MODAL_TITLE"))
        self.sub:SetText(BM.L("NOTE_MODAL_SUB"))
        self.useTargetBtn:SetLabel(BM.L("POST_BTN_READ"))
        self.recLbl:SetText(BM.L("POST_RECENT_HDR"))
        self.tagLbl:SetText(BM.L("NOTE_TAG_HDR"))
        self.noteLbl:SetText(BM.L("NOTE_TEXT_HDR"))
        self.notePh:SetText(BM.L("NOTE_TEXT_PH"))
        self.saveBtn:SetLabel(BM.L("BTN_SAVE_NOTE"))
        self.delBtn:SetLabel(BM.L("BTN_DEL_NOTE"))
        self:RefreshTags()

        local t = selectedTarget
        if not (t and t.name and t.name ~= "") then
            self.prevAvatar:SetClass(nil, nil)
            self.prevName:SetText(BM.L("NOTE_WAIT_NAME"))
            self.prevInfo:SetText(BM.L("NOTE_WAIT_INFO"))
            self.prevHint:SetText(BM.L("NOTE_WAIT_HINT"))
            self.prevPill:SetPill("WAITING", T.C.inset, T.C.muted, T.C.border)
            self.delBtn:Hide()
            return
        end

        self.prevAvatar:SetClass(t.class, t.level)
        self.prevName:SetText(BM.ColorName(t.name, t.class))
        local parts = {}
        if t.level and t.level > 0 then parts[#parts + 1] = "Level " .. t.level end
        if t.race then parts[#parts + 1] = t.race end
        if t.class and BM.CLASSES[t.class] then
            parts[#parts + 1] = "|c" .. BM.ClassHex(t.class) .. BM.CLASSES[t.class] .. "|r"
        end
        self.prevInfo:SetText(#parts > 0 and table.concat(parts, " ") or "Player")
        local existing = BM.GetPlayerNote and BM.GetPlayerNote(t.name, t.guid) or nil
        if existing then
            self.prevHint:SetText("|cFFF2CE74Editing existing note|r  •  Last updated " .. BM.Ago(existing.updated or time()))
            self.delBtn:Show()
        else
            self.prevHint:SetText("|cFF38B27AReady|r  •  Saved locally & shown on hover tooltip")
            self.delBtn:Hide()
        end
        if t.side == "friendly" then
            self.prevPill:SetPill(BM.L("TAG_SAME_FACTION"), T.C.violetSoft, T.C.violet, T.C.violet)
        elseif t.side == "enemy" then
            self.prevPill:SetPill(BM.L("TAG_ENEMY"), T.C.crimsonSoft, T.C.ivory, T.C.crimson)
        else
            self.prevPill:SetPill("PLAYER", T.C.inset, T.C.goldBright, T.C.goldDim)
        end
    end

    -- Auto-update target card live when user clicks a player while Note modal is open!
    BM.On("PLAYER_TARGET_CHANGED", function()
        if f:IsShown() and not f._lockedEdit then
            local info = BM.Tracker and BM.Tracker.ReadPlayerUnit("target")
            if info and info.name then
                BM.FillNoteTarget(info)
            end
        end
    end)

    f:Hide()
    modal = f
    return f
end

function BM.FillNoteTarget(info)
    local f = BuildNoteModal()
    selectedTarget = info
    local existing = (info and info.name and BM.GetPlayerNote) and BM.GetPlayerNote(info.name, info.guid) or nil
    if existing then
        selectedTag = existing.tag or "neutral"
        f.noteBox:SetText(existing.note or "")
    else
        if info and info.side == "enemy" then
            selectedTag = "kos"
        elseif info and info.side == "friendly" then
            selectedTag = "neutral"
        else
            selectedTag = "neutral"
        end
        f.noteBox:SetText("")
    end
    f.status:SetText("")
    f:RefreshPreview()
    f.UpdateCounter()
end

function BM.OpenNoteModal(prefill)
    local f = BuildNoteModal()
    f._lockedEdit = (prefill ~= nil)
    if prefill and prefill.name then
        BM.FillNoteTarget(prefill)
    else
        local targetInfo = BM.Tracker and BM.Tracker.ReadPlayerUnit("target")
        if targetInfo and targetInfo.name then
            BM.FillNoteTarget(targetInfo)
        else
            selectedTarget = nil
            selectedTag = "neutral"
            f.noteBox:SetText("")
            f.status:SetText("")
            f:RefreshPreview()
            f.UpdateCounter()
        end
    end
    RefreshQuickPicks(f)
    f:Show()
    f:Raise()
end
