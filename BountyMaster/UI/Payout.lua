-- Bounty Master - Auto-Popup Mailbox Payout Assistant + Inbox/Trade Receipt Verification
-- 1. When ANY bounty you posted/backed is fulfilled, opening ANY Mailbox automatically pops up an
--    eye-catching "BOUNTY FULFILLED — PAYOUT DUE!" card beside the Mailbox with a chime.
-- 2. Clicking "1-Click Fill Mail" fills Recipient, Subject, Body & exact Gold/Silver (Send Money mode).
-- 3. Pressing Send (or trading gold face-to-face) automatically marks the bounty PAID!
-- 4. On the hunter's side, collecting gold from Inbox (TakeInboxMoney / AutoLootMailItem) or Trade
--    automatically broadcasts VERIFIED RECEIPT ("r"), or flags a DISPUTE ("n") if unpaid 24h after marked paid.
local ADDON, BM = ...
local T = BM.Theme

local Payout = {}
BM.Payout = Payout

local panel
local rows = {}
local mailOpen = false
local previewMode = false
local mailMoney = 0
local pendingMail = nil   -- { to, copper, at }
local activeTrade = nil   -- { who, before, give, get, closedAt }
local inboxCache = {}     -- [index] = { from, money }
local lastTake = nil      -- { index, from, money, at }

local SEND_WINDOW = 45
local TRADE_WINDOW = 8
local TAKE_AGAIN = 5

local function FillMailFor(entry)
    if not (MailFrame and MailFrame:IsShown()) then
        BM.Print("Open any Mailbox in-game first, then click Fill Mail to see it auto-fill!")
        return
    end
    local c = entry.contract
    -- In Demo Mode, use a safe placeholder recipient so real gold can never be sent accidentally
    local to = BM.demoMode and "DEMO_HUNTER_TEST" or BM.WhisperTarget(entry.to)
    local subj = ("Bounty Master: %s"):format(BM.ShortDisplay(c.target))
    local body = ("Bounty payout for fulfilling the contract on %s. Well hunted!"):format(BM.ShortDisplay(c.target))

    if MailFrameTab2 then MailFrameTab2:Click() end
    if SendMailNameEditBox then SendMailNameEditBox:SetText(to) end
    if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText(subj) end
    if SendMailBodyEditBox then SendMailBodyEditBox:SetText(body) end
    if SendMailRadioButton_OnClick then SendMailRadioButton_OnClick(1) end -- Send Money, NOT C.O.D.
    if MoneyInputFrame_SetCopper and SendMailMoney then
        MoneyInputFrame_SetCopper(SendMailMoney, entry.amount)
    end
    mailMoney = entry.amount
    if BM.demoMode then
        BM.Print(("Demo Mail filled (%s for %s)! Recipient is set to DEMO_HUNTER_TEST so no real gold can be sent."):format(
            BM.MoneyText(entry.amount), BM.ShortDisplay(c.target)))
    else
        BM.Print(("Mail ready for %s (%s). Press Send to complete payout and earn Verified Payer status!"):format(
            BM.ShortDisplay(entry.to), BM.MoneyText(entry.amount)))
    end
end

local function EnsurePanel()
    if panel then return panel end
    local f = CreateFrame("Frame", "BountyMasterPayoutPanel", UIParent)
    f:SetSize(372, 160)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    T.SkinTexture(f, "board_bg", T.C.gold, T.C.goldBright)
    T.AddCornerFiligree(f, 14, T.C.goldBright)

    f.head = CreateFrame("Frame", nil, f)
    f.head:SetHeight(42)
    f.head:SetPoint("TOPLEFT", 1, -1)
    f.head:SetPoint("TOPRIGHT", -1, -1)
    T.SkinTexture(f.head, "header_plate", T.C.goldDim, T.C.goldBright)

    f.icon = f.head:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(24, 24)
    f.icon:SetPoint("LEFT", 10, 0)
    f.icon:SetTexture(BM.MEDIA .. "emblem")

    f.title = f.head:CreateFontString(nil, "OVERLAY")
    T.Font(f.title, 12, T.C.goldBright)
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 8, 5)
    f.title:SetText(BM.L("PAY_TITLE"))

    f.subTitle = f.head:CreateFontString(nil, "OVERLAY")
    T.Font(f.subTitle, 9, T.C.emerald)
    f.subTitle:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.subTitle:SetText(BM.L("PAY_SUB"))

    f.close = T.Button(f.head, "×", 22, 22, "ghost", function()
        previewMode = false
        f:Hide()
    end)
    f.close:SetPoint("RIGHT", -8, 0)

    -- Encouraging callout strip inside the Mailbox payout card
    f.callout = CreateFrame("Frame", nil, f)
    f.callout:SetHeight(32)
    f.callout:SetPoint("TOPLEFT", 12, -48)
    f.callout:SetPoint("TOPRIGHT", -12, -48)
    T.Box(f.callout, T.C.emeraldSoft, T.C.emerald)
    f.calloutText = f.callout:CreateFontString(nil, "OVERLAY")
    T.Font(f.calloutText, 9, T.C.ivory)
    f.calloutText:SetPoint("LEFT", 8, 0)
    f.calloutText:SetPoint("RIGHT", -8, 0)
    f.calloutText:SetJustifyH("LEFT")
    f.calloutText:SetText(BM.L("PAY_CALLOUT"))

    f.footer = f:CreateFontString(nil, "OVERLAY")
    T.Font(f.footer, 9, T.C.muted)
    f.footer:SetPoint("BOTTOMLEFT", 12, 8)
    f.footer:SetPoint("BOTTOMRIGHT", -12, 8)
    f.footer:SetJustifyH("CENTER")
    f.footer:SetText(BM.L("PAY_FOOTER"))

    BM.Listen("LANG_CHANGED", function()
        if panel then
            panel.title:SetText(BM.L("PAY_TITLE"))
            panel.subTitle:SetText(BM.L("PAY_SUB"))
            panel.calloutText:SetText(BM.L("PAY_CALLOUT"))
            panel.footer:SetText(BM.L("PAY_FOOTER"))
            for _, r in ipairs(rows) do
                r.fillBtn:SetLabel(BM.L("PAY_BTN_FILL"))
                r.paidBtn:SetLabel(BM.L("PAY_BTN_PAID"))
            end
        end
    end)

    f:Hide()
    panel = f
    return f
end

local function AcquireRow(parent, idx)
    local r = rows[idx]
    if r then return r end
    r = CreateFrame("Frame", nil, parent)
    r:SetSize(348, 58)
    T.SkinTexture(r, "card_parchment", T.C.goldDim, T.C.gold)

    r.avatar = T.ClassAvatar(r, 38)
    r.avatar:SetPoint("LEFT", 8, 0)

    r.hunter = r:CreateFontString(nil, "OVERLAY")
    T.Font(r.hunter, 12, T.C.ivory)
    r.hunter:SetPoint("TOPLEFT", r.avatar, "TOPRIGHT", 8, -2)
    r.hunter:SetWidth(182)
    r.hunter:SetJustifyH("LEFT")
    r.hunter:SetWordWrap(false)

    r.detail = r:CreateFontString(nil, "OVERLAY")
    T.Font(r.detail, 10, T.C.muted)
    r.detail:SetPoint("TOPLEFT", r.hunter, "BOTTOMLEFT", 0, -2)
    r.detail:SetWidth(182)
    r.detail:SetJustifyH("LEFT")
    r.detail:SetWordWrap(false)

    r.timer = r:CreateFontString(nil, "OVERLAY")
    T.Font(r.timer, 9, T.C.goldBright)
    r.timer:SetPoint("TOPLEFT", r.detail, "BOTTOMLEFT", 0, -2)
    r.timer:SetWidth(182)
    r.timer:SetJustifyH("LEFT")

    r.fillBtn = T.Button(r, "Fill Mail", 72, 26, "gold")
    r.fillBtn:SetPoint("TOPRIGHT", -8, -7)

    r.paidBtn = T.Button(r, "Mark Paid", 72, 18, "ghost")
    r.paidBtn:SetPoint("BOTTOMRIGHT", -8, 6)

    rows[idx] = r
    return r
end

local function DockPanel(f)
    f:ClearAllPoints()
    if MailFrame and MailFrame:IsShown() then
        f:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 8, 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 250, 50)
    end
end

function Payout.Refresh(justOpened)
    local owed = BM.OwedByMe()
    if previewMode and #owed == 0 then
        owed = {
            {
                contract = { target = "Vexblade", class = "ROGUE", level = 60, doneAt = time() - 1800 },
                to = "Lyra Dawn",
                amount = 25 * 10000,
                isPoster = true,
                isPreview = true,
            },
        }
    end

    if (not mailOpen and not previewMode) or #owed == 0 then
        if panel then panel:Hide() end
        return
    end

    local f = EnsurePanel()
    local maxShow = math.min(#owed, 5)
    for i = 1, #rows do rows[i]:Hide() end

    local now = time()
    local anyOverdue = false
    for i = 1, maxShow do
        local e = owed[i]
        local r = AcquireRow(f, i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 12, -(88 + (i - 1) * 64))
        r.avatar:SetClass(e.contract.class, e.contract.level)
        local proofTag = (e.contract.killVerified ~= false) and "|cFF38B27A[GUID Verified]|r" or "|cFFF2CE74[Unverified]|r"
        r.hunter:SetText("Pay " .. BM.ShortDisplay(e.to) .. "  " .. BM.MoneyText(e.amount, true))
        r.detail:SetText("Slew " .. BM.ColorName(e.contract.target, e.contract.class) .. " " .. proofTag)

        local lockAt = (e.contract.doneAt or now) + (BM.OWED_LOCK or (3 * BM.DAY))
        local left = lockAt - now
        if e.contract.killVerified == false then
            r.timer:SetText("|cFFF2CE74No GUID proof — pay if valid or Reject Fake|r")
            r.paidBtn:SetLabel("Reject Fake")
        elseif left <= 0 then
            anyOverdue = true
            r.timer:SetText("|cFFE5484DOVERDUE — Strike issued! 2 strikes = BAN|r")
            r.paidBtn:SetLabel("Mark Paid")
        else
            r.timer:SetText("|cFF38B27A" .. BM.TimeLeft(lockAt) .. " before Strike / Lock|r")
            r.paidBtn:SetLabel("Mark Paid")
        end

        r.fillBtn:SetScript("OnClick", function()
            BM.PlaySFX("click")
            FillMailFor(e)
        end)
        r.paidBtn:SetScript("OnClick", function()
            BM.PlaySFX("click")
            if e.isPreview then
                previewMode = false
                f:Hide()
            elseif e.contract.killVerified == false then
                BM.RejectUnverifiedClaim(e.contract)
                Payout.Refresh(false)
            else
                BM.MarkPaid(e.contract)
                Payout.Refresh(false)
            end
        end)
        r:Show()
    end

    local myStrikes = BM.Me() and BM.StrikeCount(BM.Me()) or 0
    if anyOverdue or myStrikes >= 1 then
        T.Box(f.callout, T.C.crimsonSoft, T.C.crimson)
        f.calloutText:SetText(("|cFFFFD2D2STRIKE %d/2 WARNING:|r Pay promptly! A 2nd unpaid bounty (>3d) causes a PERMANENT BAN!"):format(math.max(1, myStrikes)))
    else
        T.Box(f.callout, T.C.emeraldSoft, T.C.emerald)
        f.calloutText:SetText("Pay promptly for |cFF38B27AVerified Payer|r status. 1st unpaid (>3d) = Lock • 2nd = Permanent Ban.")
    end

    f:SetHeight(112 + maxShow * 64)
    DockPanel(f)
    f:Show()
    f:Raise()
    if justOpened then
        BM.PlaySFX("claim")
    end
end

function Payout.TogglePreview()
    previewMode = not previewMode
    Payout.Refresh(previewMode)
end

-- ---------------------------------------------------------------------------
-- Hunter Inbox Verification (reads real Blizzard Inbox gold receipts!)
-- ---------------------------------------------------------------------------
local function ReadInboxRow(index)
    if not GetInboxHeaderInfo then return nil end
    local _, _, sender, _, money, cod = GetInboxHeaderInfo(index)
    if BM.IsSecret(sender) or type(sender) ~= "string" or sender == "" then return nil end
    money = tonumber(money) or 0
    cod = tonumber(cod) or 0
    if money > 0 and cod == 0 then
        return BM.PlainName(sender), money
    end
    return nil
end

local function OnInboxUpdate()
    if not (mailOpen and GetInboxNumItems) then return end
    wipe(inboxCache)
    local shown, total = GetInboxNumItems()
    shown = tonumber(shown) or 0
    local waitingFrom = {}
    for i = 1, shown do
        local from, money = ReadInboxRow(i)
        if from then
            inboxCache[i] = { from = from, money = money }
            waitingFrom[#waitingFrom + 1] = from
        end
    end
    -- Only check for missing-payment disputes when the full inbox is visible
    if (tonumber(total) or shown) > shown then return end
    local now = time()
    for _, due in ipairs(BM.OwedToMe()) do
        local c = due.contract
        if c.state == "p" and c.paidAt and (now - c.paidAt) >= BM.DAY and not c.verified then
            local found = false
            for _, w in ipairs(waitingFrom) do
                if BM.SamePlayer(w, due.from) then found = true break end
            end
            if not found then
                BM.SetReceipt(c, "n", false)
            end
        end
    end
end

local function OnTakeInbox(index)
    local i = tonumber(index)
    if not i then return end
    local from, money = ReadInboxRow(i)
    if not from and inboxCache[i] then
        from, money = inboxCache[i].from, inboxCache[i].money
    end
    inboxCache[i] = nil
    if not (from and money and money > 0) then return end
    local now = GetTime()
    if lastTake and lastTake.index == i and lastTake.from == from and lastTake.money == money and (now - lastTake.at) < TAKE_AGAIN then
        return
    end
    lastTake = { index = i, from = from, money = money, at = now }
    BM.RecordReceipt(from, money)
end

-- ---------------------------------------------------------------------------
-- Automatic detection of gold sent/received via Mail or Trade
-- ---------------------------------------------------------------------------
local function HookMailAndTrade()
    if hooksecurefunc then
        if SetSendMailMoney then
            hooksecurefunc("SetSendMailMoney", function(copper)
                mailMoney = tonumber(copper) or 0
            end)
        end
        if SendMail then
            hooksecurefunc("SendMail", function(recipient)
                local amt = mailMoney
                if (not amt or amt == 0) and GetSendMailMoney then
                    amt = tonumber(GetSendMailMoney()) or 0
                end
                if type(recipient) == "string" and recipient ~= "" and amt and amt > 0 then
                    pendingMail = { to = BM.PlainName(recipient) or recipient, copper = amt, at = GetTime() }
                else
                    pendingMail = nil
                end
            end)
        end
        if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", OnTakeInbox) end
        if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", OnTakeInbox) end
    end

    BM.On("MAIL_SHOW", function()
        mailOpen = true
        Payout.Refresh(true)
    end)
    BM.On("MAIL_CLOSED", function()
        mailOpen = false
        mailMoney = 0
        if not previewMode and panel then panel:Hide() end
    end)
    BM.On("MAIL_INBOX_UPDATE", OnInboxUpdate)
    BM.On("MAIL_SEND_SUCCESS", function()
        if pendingMail and (GetTime() - pendingMail.at) <= SEND_WINDOW then
            local p = pendingMail
            pendingMail = nil
            mailMoney = 0
            BM.RecordPayout(p.to, p.copper)
            Payout.Refresh(false)
        end
    end)
    BM.On("MAIL_FAILED", function()
        pendingMail = nil
    end)

    -- Face-to-face Trade detection (both sending payout & receiving verified payment!)
    BM.On("TRADE_SHOW", function()
        local who = BM.UnitKey("npc") or (GetUnitName and GetUnitName("npc", false))
        if who and not BM.IsSecret(who) then
            activeTrade = { who = BM.PlainName(who) or who, before = GetMoney and GetMoney() or 0, give = 0, get = 0 }
        end
    end)
    local function TrackTradeMoney()
        if not activeTrade or activeTrade.closedAt then return end
        if GetPlayerTradeMoney then activeTrade.give = tonumber(GetPlayerTradeMoney()) or 0 end
        if GetTargetTradeMoney then activeTrade.get = tonumber(GetTargetTradeMoney()) or 0 end
    end
    BM.On("TRADE_MONEY_CHANGED", TrackTradeMoney)
    BM.On("PLAYER_TRADE_MONEY", TrackTradeMoney)
    BM.On("TRADE_ACCEPT_UPDATE", TrackTradeMoney)
    BM.On("TRADE_CLOSED", function()
        if activeTrade then activeTrade.closedAt = GetTime() end
    end)
    BM.On("PLAYER_MONEY", function()
        if not (activeTrade and activeTrade.closedAt) then return end
        if GetTime() - activeTrade.closedAt > TRADE_WINDOW then
            activeTrade = nil
            return
        end
        local nowMoney = GetMoney and GetMoney() or 0
        local t = activeTrade
        if (t.give > 0 or t.get > 0) and nowMoney == (t.before - t.give + t.get) then
            activeTrade = nil
            if t.give > 0 then BM.RecordPayout(t.who, t.give) end
            if t.get > 0 then BM.RecordReceipt(t.who, t.get) end
            Payout.Refresh(false)
        end
    end)
end

function Payout.Start()
    HookMailAndTrade()
    BM.Listen("CONTRACTS_CHANGED", function() Payout.Refresh(false) end)
end
