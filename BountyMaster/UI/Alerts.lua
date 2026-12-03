-- Bounty Master - Slide-in obsidian & burnished gold alert banners
local ADDON, BM = ...
local T = BM.Theme

local Alerts = {}
BM.Alerts = Alerts

local banner
local hideTimer
local queue = {}
local showing = false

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
        if not b then return end
        local pot = tonumber(b.reward) or 0
        local rewardTxt = pot > 0 and BM.MoneyPlain(pot) or "2x REP"
        local posterTxt = BM.ShortDisplay(b.poster or "Unknown")
        local noteTxt = (b.note and b.note ~= "") and (' — "' .. b.note .. '"') or ""
        Alerts.Push({
            kind = "near",
            kicker = BM.L("ALERT_WANTED_K"),
            title = BM.L("ALERT_WANTED_T", posterTxt:upper()),
            sub = BM.L("ALERT_WANTED_S", posterTxt, noteTxt),
            gold = rewardTxt,
            class = b.class or select(2, UnitClass("player")),
            level = b.level or UnitLevel("player"),
            duration = 12,
        })
        if RaidNotice_AddMessage and RaidWarningFrame then
            RaidNotice_AddMessage(RaidWarningFrame,
                BM.L("ALERT_WANTED_RW", posterTxt, rewardTxt),
                ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.25, b = 0.25 })
        end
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
