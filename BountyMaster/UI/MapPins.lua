-- Bounty Master - World Map & Zone Map sighting pins (WoW: Forever 1.60.1 safe)
local ADDON, BM = ...

local TEMPLATE = "BountyMasterMapPinTemplate"
local MAX_PINS = 100
local SIZE_IDLE, SIZE_HOVER = 28, 34

BountyMasterMapPinMixin = MapCanvasPinMixin and CreateFromMixins(MapCanvasPinMixin) or {}

-- Required on WoW: Forever 1.60.1 so Blizzard's canvas doesn't trigger a protected call on addon pins
function BountyMasterMapPinMixin:CheckMouseButtonPassthrough()
end

function BountyMasterMapPinMixin:OnLoad()
    pcall(self.UseFrameLevelType, self, "PIN_FRAME_LEVEL_GROUP_MEMBER")
    self.ignoreGlobalPinScale = true
    if self.SetScalingLimits then pcall(self.SetScalingLimits, self, 1, 1, 1) end
end

function BountyMasterMapPinMixin:Setup(contract)
    self.contract = contract
    self:SetSize(SIZE_IDLE, SIZE_IDLE)
    if self.Texture then
        self.Texture:SetTexture(BM.MEDIA .. (contract.side == "friendly" and "mark_friendly" or "pin"))
    end
end

function BountyMasterMapPinMixin:OnMouseEnter()
    local c = self.contract
    if not c then return end
    self:SetSize(SIZE_HOVER, SIZE_HOVER)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local tag = (c.side == "friendly") and "|cFFD088FFSAME FACTION|r" or "|cFFE5484DWANTED|r"
    GameTooltip:AddLine("|cFFD4A84BBOUNTY MASTER|r  •  " .. tag)
    GameTooltip:AddLine(BM.ColorName(c.target, c.class))
    local cls = c.class and BM.CLASSES[c.class] or "Player"
    local lvl = (c.level and c.level > 0) and ("Level " .. c.level .. " ") or ""
    GameTooltip:AddLine(lvl .. (c.race and (c.race .. " ") or "") .. cls, 0.9, 0.88, 0.82)
    GameTooltip:AddLine("Bounty: " .. BM.MoneyText(BM.TotalPot(c)), 0.95, 0.80, 0.35)
    if c.seen and c.seen.t then
        local where = (c.seen.sub and c.seen.sub ~= "") and c.seen.sub or (c.seen.zone or c.zone or "")
        local coords = (c.seen.x and c.seen.y) and (" (" .. math.floor(c.seen.x / 10) .. ", " .. math.floor(c.seen.y / 10) .. ")") or ""
        GameTooltip:AddLine(("Spotted at %s%s — %s"):format(where, coords, BM.TimeAgo(c.seen.t)), 0.78, 0.74, 0.82)
    elseif c.zone and c.zone ~= "" then
        GameTooltip:AddLine("Last known zone: " .. c.zone, 0.78, 0.74, 0.82)
    end
    GameTooltip:AddLine("Click to open bounty details", 0.55, 0.85, 0.65)
    GameTooltip:Show()
end

function BountyMasterMapPinMixin:OnMouseLeave()
    self:SetSize(SIZE_IDLE, SIZE_IDLE)
    GameTooltip:Hide()
end

function BountyMasterMapPinMixin:OnMouseClickAction(button)
    if button == "LeftButton" and BM.OpenBoard then
        BM.OpenBoard("global", self.contract and self.contract.key or nil)
    end
end

function BountyMasterMapPinMixin:OnClick(button)
    if button == "LeftButton" and BM.OpenBoard then
        BM.OpenBoard("global", self.contract and self.contract.key or nil)
    end
end

local function PositionOnMap(m, x, y, targetMapID)
    if m == targetMapID then return x, y end
    if not (C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
    local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(x, y))
    if not (ok and cont and world) then return nil end
    local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, world, targetMapID)
    if not (ok2 and pos) then return nil end
    local px, py = pos:GetXY()
    if not px or px < 0 or px > 1 or py < 0 or py > 1 then return nil end
    return px, py
end

local providers = {}

local function CreateProvider()
    local provider = CreateFromMixins(MapCanvasDataProviderMixin)

    function provider:RemoveAllData()
        self:GetMap():RemoveAllPinsByTemplate(TEMPLATE)
    end

    function provider:RefreshAllData()
        self:RemoveAllData()
        if not (BM.db and BM.db.mapPins) then return end
        local map = self:GetMap()
        local mapID = map:GetMapID()
        if not mapID then return end

        local now = time()
        local list = {}
        for _, c in pairs(BM.ActiveMap()) do
            local allow = (BM.ALLOW_SAME_FACTION or BM.demoMode or BM.ValidSide(c.side) ~= "friendly")
            local notExpired = (not c.expires or c.expires == 0 or c.expires > now)
            if c.state == "o" and allow and notExpired then
                local s = c.seen
                local m = (s and s.m and s.m > 0) and s.m or c.mapID
                if m and m > 0 then
                    list[#list + 1] = c
                end
            end
        end
        table.sort(list, function(a, b)
            local ta = (a.seen and a.seen.t) or a.created or 0
            local tb = (b.seen and b.seen.t) or b.created or 0
            return ta > tb
        end)

        local drawn = 0
        for i = 1, #list do
            local c = list[i]
            local s = c.seen
            local m = (s and s.m and s.m > 0) and s.m or c.mapID
            local x = (s and s.x and s.x > 0) and (s.x / 1000) or 0.50
            local y = (s and s.y and s.y > 0) and (s.y / 1000) or 0.50
            local px, py = PositionOnMap(m, x, y, mapID)
            if px then
                local pin = map:AcquirePin(TEMPLATE)
                pin:Setup(c)
                pin:SetPosition(px, py)
                drawn = drawn + 1
                if drawn >= MAX_PINS then break end
            end
        end
    end

    function provider:OnMapChanged()
        MapCanvasDataProviderMixin.OnMapChanged(self)
        self:RefreshAllData()
    end

    return provider
end

local function AttachCanvas(canvas)
    if not (canvas and canvas.AddDataProvider) or providers[canvas] then return end
    local p = CreateProvider()
    providers[canvas] = p
    canvas:AddDataProvider(p)
    canvas:HookScript("OnShow", function() pcall(p.RefreshAllData, p) end)
end

function BM.RefreshMapPins()
    for canvas, p in pairs(providers) do
        if canvas:IsShown() then pcall(p.RefreshAllData, p) end
    end
end

function BM.StartMapPins()
    if not (MapCanvasPinMixin and MapCanvasDataProviderMixin and CreateFromMixins) then return end
    AttachCanvas(WorldMapFrame)
    AttachCanvas(BattlefieldMapFrame)
    if not BattlefieldMapFrame then
        BM.On("ADDON_LOADED", function(name)
            if name == "Blizzard_BattlefieldMap" then AttachCanvas(BattlefieldMapFrame) end
        end)
    end
    BM.Listen("CONTRACTS_CHANGED", BM.RefreshMapPins)
end
