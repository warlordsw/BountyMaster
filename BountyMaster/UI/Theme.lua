-- Bounty Master - Custom Obsidian, Forged Iron & Burnished Gold UI Theme Kit
local ADDON, BM = ...

local Theme = {}
BM.Theme = Theme

Theme.FONT = BM.MEDIA .. "BountyFont.ttf"
Theme.FONT_FALLBACK = "Fonts\\FRIZQT__.TTF"
Theme.CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
Theme.PORTRAIT_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

Theme.C = {
    bg          = { 0.067, 0.063, 0.082, 0.96 }, -- Deep Obsidian
    rail        = { 0.047, 0.043, 0.063, 0.98 }, -- Darker Left Rail
    header      = { 0.090, 0.082, 0.114, 1.00 }, -- Forged Slate Header
    card        = { 0.106, 0.098, 0.133, 0.96 }, -- Elevated Card
    cardHover   = { 0.145, 0.133, 0.180, 0.98 },
    inset       = { 0.055, 0.051, 0.071, 0.90 }, -- Input / Quote inset
    border      = { 0.220, 0.196, 0.260, 0.90 }, -- Muted Iron border
    gold        = { 0.831, 0.659, 0.294, 1.00 }, -- Burnished Gold (#D4A84B)
    goldBright  = { 0.949, 0.808, 0.455, 1.00 }, -- Highlight Gold (#F2CE74)
    goldDim     = { 0.480, 0.380, 0.175, 0.85 },
    crimson     = { 0.784, 0.196, 0.220, 1.00 }, -- Enemy Wanted (#C83238)
    crimsonSoft = { 0.360, 0.100, 0.120, 0.78 },
    violet      = { 0.710, 0.440, 0.940, 1.00 }, -- Same-Faction Marked (#B570F0)
    violetSoft  = { 0.240, 0.125, 0.340, 0.82 },
    emerald     = { 0.220, 0.698, 0.478, 1.00 }, -- Synced / Claimed (#38B27A)
    emeraldSoft = { 0.090, 0.270, 0.190, 0.78 },
    ivory       = { 0.960, 0.935, 0.885, 1.00 }, -- Crisp Primary text
    muted       = { 0.775, 0.750, 0.825, 1.00 }, -- Readable Secondary text
    dim         = { 0.650, 0.625, 0.705, 1.00 }, -- Readable Tertiary text
}

local function Unpack(col, aOverride)
    return col[1], col[2], col[3], aOverride or col[4] or 1
end

-- Scale small UI font sizes upward so everything reads effortlessly at 1080p/1440p/4K
local function ReadableSize(sz)
    sz = tonumber(sz) or 12
    if sz <= 9 then return 11.5 end
    if sz == 10 then return 12 end
    if sz == 11 then return 13 end
    if sz == 12 then return 13.5 end
    if sz <= 15 then return sz + 1.5 end
    return sz + 1
end

function Theme.Font(fs, size, color, flags)
    local finalSize = ReadableSize(size)
    local ok = fs:SetFont(Theme.FONT, finalSize, flags or "")
    if not ok then
        fs:SetFont(Theme.FONT_FALLBACK, finalSize, flags or "")
    end
    local c = color or Theme.C.ivory
    fs:SetTextColor(Unpack(c))
    if not flags or flags == "" then
        fs:SetShadowColor(0, 0, 0, 0.88)
        fs:SetShadowOffset(1, -1)
    end
    return fs
end

function Theme.Box(frame, bgCol, borderCol, topTrimCol)
    if not frame._bg then
        frame._bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        frame._bg:SetAllPoints()
    end
    frame._bg:SetColorTexture(Unpack(bgCol or Theme.C.card))

    local bc = borderCol or Theme.C.border
    if not frame._edges then
        frame._edges = {}
        local specs = {
            { "TOPLEFT", "TOPRIGHT", 1, true },
            { "BOTTOMLEFT", "BOTTOMRIGHT", 1, true },
            { "TOPLEFT", "BOTTOMLEFT", 1, false },
            { "TOPRIGHT", "BOTTOMRIGHT", 1, false },
        }
        for i, sp in ipairs(specs) do
            local t = frame:CreateTexture(nil, "BORDER", nil, 1)
            t:SetPoint(sp[1], frame, sp[1], 0, 0)
            t:SetPoint(sp[2], frame, sp[2], 0, 0)
            if sp[4] then t:SetHeight(sp[3]) else t:SetWidth(sp[3]) end
            frame._edges[i] = t
        end
    end
    for i = 1, 4 do
        local col = (i == 1 and topTrimCol) or bc
        frame._edges[i]:SetColorTexture(Unpack(col))
    end
end

-- Rich textured medieval-iron & aged-vellum skin helpers
function Theme.SkinTexture(frame, textureName, borderCol, topTrimCol)
    Theme.Box(frame, Theme.C.bg, borderCol or Theme.C.goldDim, topTrimCol or Theme.C.gold)
    frame._bg:SetTexture(BM.MEDIA .. textureName)
    frame._bg:SetTexCoord(0, 1, 0, 1)
    frame._bg:SetVertexColor(1, 1, 1, 1)
end

function Theme.SetBorderColor(frame, col, topCol)
    if not frame._edges then return end
    for i = 1, 4 do
        frame._edges[i]:SetColorTexture(Unpack((i == 1 and topCol) or col))
    end
end

function Theme.AddCornerFiligree(frame, len, col)
    len = len or 14
    col = col or Theme.C.gold
    local corners = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
    for _, pt in ipairs(corners) do
        local h = frame:CreateTexture(nil, "OVERLAY", nil, 4)
        h:SetColorTexture(Unpack(col))
        h:SetSize(len, 2)
        h:SetPoint(pt, frame, pt, 0, 0)
        local v = frame:CreateTexture(nil, "OVERLAY", nil, 4)
        v:SetColorTexture(Unpack(col))
        v:SetSize(2, len)
        v:SetPoint(pt, frame, pt, 0, 0)
    end
end

local function ResolveButtonPalette(style)
    if style == "gold" then
        return { 0.620, 0.465, 0.165, 1.00 }, { 0.780, 0.600, 0.230, 1.00 }, Theme.C.goldBright, { 0.07, 0.05, 0.03, 1 }
    elseif style == "crimson" then
        return { 0.480, 0.125, 0.145, 1.00 }, { 0.660, 0.175, 0.200, 1.00 }, Theme.C.crimson, Theme.C.ivory
    elseif style == "violet" then
        return { 0.340, 0.165, 0.480, 1.00 }, { 0.460, 0.235, 0.640, 1.00 }, Theme.C.violet, Theme.C.ivory
    elseif style == "emerald" then
        return { 0.110, 0.390, 0.265, 1.00 }, { 0.160, 0.520, 0.355, 1.00 }, Theme.C.emerald, Theme.C.ivory
    elseif style == "ghost" then
        return { 0.110, 0.102, 0.140, 0.45 }, { 0.180, 0.165, 0.230, 0.90 }, Theme.C.border, Theme.C.ivory
    else
        return { 0.135, 0.125, 0.170, 1.00 }, { 0.200, 0.185, 0.255, 1.00 }, Theme.C.goldDim, Theme.C.ivory
    end
end

function Theme.Button(parent, label, w, h, style, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w or 100, h or 28)
    style = style or "dark"

    local bg, bgHover, border, textCol = ResolveButtonPalette(style)

    Theme.Box(b, bg, border)
    b.label = b:CreateFontString(nil, "OVERLAY")
    Theme.Font(b.label, (h and h <= 22) and 10 or 11, textCol)
    if style == "gold" then
        b.label:SetShadowColor(0, 0, 0, 0)
    end
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetText(label or "")

    b._style = style
    b._bgIdle, b._bgHover, b._border = bg, bgHover, border
    b:SetScript("OnEnter", function(self)
        if not self:IsEnabled() then return end
        self._bg:SetColorTexture(Unpack(self._bgHover))
        Theme.SetBorderColor(self, Theme.C.goldBright)
    end)
    b:SetScript("OnLeave", function(self)
        self._bg:SetColorTexture(Unpack(self._bgIdle))
        Theme.SetBorderColor(self, self._border)
    end)
    b:SetScript("OnMouseDown", function(self)
        if self:IsEnabled() then self.label:SetPoint("CENTER", 0, -1) end
    end)
    b:SetScript("OnMouseUp", function(self)
        self.label:SetPoint("CENTER", 0, 0)
    end)
    if onClick then
        b:SetScript("OnClick", function(self, btn)
            BM.PlaySFX("click")
            onClick(self, btn)
        end)
    end
    function b:SetLabel(t) self.label:SetText(t or "") end
    function b:SetColors(idleCol, hoverCol, borderCol, labelCol)
        if idleCol then self._bgIdle = idleCol end
        if hoverCol then self._bgHover = hoverCol elseif idleCol then self._bgHover = idleCol end
        if borderCol then self._border = borderCol end
        if self._bgIdle then self._bg:SetColorTexture(Unpack(self._bgIdle)) end
        if self._border then Theme.SetBorderColor(self, self._border) end
        if labelCol then self.label:SetTextColor(Unpack(labelCol)) end
    end
    function b:SetStyle(newStyle)
        local s = newStyle or "dark"
        local nBg, nHover, nBorder, nText = ResolveButtonPalette(s)
        self._style = s
        self:SetColors(nBg, nHover, nBorder, nText)
        if s == "gold" then
            self.label:SetShadowColor(0, 0, 0, 0)
        else
            self.label:SetShadowColor(0, 0, 0, 0.9)
        end
    end
    return b
end

function Theme.Pill(parent, text, bgCol, textCol, borderCol)
    local p = CreateFrame("Frame", nil, parent)
    p:SetHeight(20)
    Theme.Box(p, bgCol or Theme.C.inset, borderCol or Theme.C.border)
    p.text = p:CreateFontString(nil, "OVERLAY")
    Theme.Font(p.text, 10, textCol or Theme.C.ivory)
    p.text:SetPoint("CENTER", 0, 0)
    function p:SetPill(str, bg, tc, bc)
        self.text:SetText(str or "")
        if bg then self._bg:SetColorTexture(Unpack(bg)) end
        if tc then self.text:SetTextColor(Unpack(tc)) end
        if bc then Theme.SetBorderColor(self, bc) end
        self:SetWidth(math.max(36, (self.text:GetStringWidth() or 20) + 16))
    end
    p:SetPill(text)
    return p
end

function Theme.Input(parent, w, h, maxLetters, placeholder, numeric)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(w or 200, h or 30)
    e:SetAutoFocus(false)
    e:SetMaxLetters(maxLetters or 64)
    e:SetTextInsets(8, 8, 0, 0)
    if not e:SetFont(Theme.FONT, 13.5, "") then
        e:SetFont(Theme.FONT_FALLBACK, 13.5, "")
    end
    e:SetTextColor(Unpack(Theme.C.ivory))
    if numeric then
        e:SetNumeric(true)
        e:SetJustifyH("RIGHT")
    end
    Theme.Box(e, Theme.C.inset, Theme.C.border)

    if placeholder then
        e.hint = e:CreateFontString(nil, "OVERLAY")
        Theme.Font(e.hint, 11, Theme.C.dim)
        e.hint:SetPoint("LEFT", 8, 0)
        e.hint:SetPoint("RIGHT", -8, 0)
        e.hint:SetJustifyH("LEFT")
        e.hint:SetWordWrap(false)
        e.hint:SetText(placeholder)
        e:SetScript("OnTextChanged", function(self)
            self.hint:SetShown((self:GetText() or "") == "")
            if self._onChange then self._onChange(self, self:GetText()) end
        end)
    else
        e:SetScript("OnTextChanged", function(self)
            if self._onChange then self._onChange(self, self:GetText()) end
        end)
    end

    e:SetScript("OnEditFocusGained", function(self)
        Theme.SetBorderColor(self, Theme.C.gold)
        if numeric then self:HighlightText() end
    end)
    e:SetScript("OnEditFocusLost", function(self)
        Theme.SetBorderColor(self, Theme.C.border)
    end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return e
end

function Theme.ClassAvatar(parent, size)
    size = size or 42
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)

    f.back = f:CreateTexture(nil, "BACKGROUND")
    f.back:SetSize(size - 6, size - 6)
    f.back:SetPoint("CENTER")
    f.back:SetColorTexture(0.08, 0.07, 0.10, 1)

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(size - 8, size - 8)
    f.icon:SetPoint("CENTER")
    f.icon:SetTexture(BM.MEDIA .. "emblem")

    local mask = f:CreateMaskTexture()
    mask:SetTexture(Theme.PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(f.icon)
    f.icon:AddMaskTexture(mask)

    f.ring = f:CreateTexture(nil, "OVERLAY")
    f.ring:SetAllPoints()
    f.ring:SetTexture(BM.MEDIA .. "wanted_frame")

    f.lvlBg = CreateFrame("Frame", nil, f)
    f.lvlBg:SetSize(22, 15)
    f.lvlBg:SetPoint("BOTTOMRIGHT", 3, -3)
    f.lvlBg:SetFrameLevel(f:GetFrameLevel() + 5)
    Theme.Box(f.lvlBg, Theme.C.rail, Theme.C.gold)
    f.lvlText = f.lvlBg:CreateFontString(nil, "OVERLAY")
    Theme.Font(f.lvlText, 9, Theme.C.goldBright)
    f.lvlText:SetPoint("CENTER", 0, 0)

    function f:SetClass(classToken, level)
        local coords = classToken and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classToken]
        if coords then
            self.icon:SetTexture(Theme.CLASS_ICONS)
            self.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        else
            self.icon:SetTexture(BM.MEDIA .. "emblem")
            self.icon:SetTexCoord(0, 1, 0, 1)
        end
        if level and level ~= 0 then
            self.lvlText:SetText(level == -1 and "??" or tostring(level))
            self.lvlBg:Show()
        else
            self.lvlBg:Hide()
        end
    end
    return f
end

function Theme.ToggleRow(parent, label, desc, checked, onToggle)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(desc and 46 or 30)

    row.box = CreateFrame("Frame", nil, row)
    row.box:SetSize(20, 20)
    row.box:SetPoint("LEFT", 0, desc and 7 or 0)
    Theme.Box(row.box, Theme.C.inset, Theme.C.goldDim)

    row.fill = row.box:CreateTexture(nil, "ARTWORK")
    row.fill:SetPoint("TOPLEFT", 3, -3)
    row.fill:SetPoint("BOTTOMRIGHT", -3, 3)
    row.fill:SetColorTexture(Unpack(Theme.C.gold))

    row.title = row:CreateFontString(nil, "OVERLAY")
    Theme.Font(row.title, 11, Theme.C.ivory)
    row.title:SetPoint("LEFT", row.box, "RIGHT", 10, 0)
    row.title:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)
    row.title:SetText(label or "")

    if desc then
        row.desc = row:CreateFontString(nil, "OVERLAY")
        Theme.Font(row.desc, 9, Theme.C.muted)
        row.desc:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
        row.desc:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.desc:SetJustifyH("LEFT")
        row.desc:SetWordWrap(false)
        row.desc:SetText(desc)
    end

    local state = checked and true or false
    local function Refresh()
        row.fill:SetShown(state)
        Theme.SetBorderColor(row.box, state and Theme.C.goldBright or Theme.C.border)
    end
    Refresh()

    function row:SetChecked(v)
        state = v and true or false
        Refresh()
    end
    function row:GetChecked() return state end

    row:SetScript("OnClick", function()
        state = not state
        BM.PlaySFX("click")
        Refresh()
        if onToggle then onToggle(state) end
    end)
    row:SetScript("OnEnter", function() row.title:SetTextColor(Unpack(Theme.C.goldBright)) end)
    row:SetScript("OnLeave", function() row.title:SetTextColor(Unpack(Theme.C.ivory)) end)
    return row
end
