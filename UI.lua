-- Blood Tithe: roster window and officer settings window.
local _, ns = ...
local BT = ns.BT

local WIDTH, ROW_H = 420, 18
local BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

local frame, content, settings
local rows = {}

local function colorHex(r, g, b)
    return ("ff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

local function classColored(name, classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if not c then return name end
    return "|c" .. colorHex(c.r, c.g, c.b) .. name .. "|r"
end

local function makeWindow(name, w, h, titleText)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(w, h)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop(BACKDROP)
    f:Hide()
    tinsert(UISpecialFrames, name) -- Escape closes it

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -18)
    title:SetText(titleText)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    return f
end

local function text(parent, template, x, y, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", template)
    fs:SetPoint("TOPLEFT", x, y)
    if width then fs:SetWidth(width) end
    fs:SetJustifyH("LEFT")
    return fs
end

---------------------------------------------------------------------------
-- Roster window
---------------------------------------------------------------------------
local function getRow(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, content)
    row:SetSize(WIDTH - 60, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:EnableMouse(true)

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)

    row.name = text(row, "GameFontHighlightSmall", 4, -3, 170)
    row.kills = text(row, "GameFontHighlightSmall", 180, -3, 70)
    row.status = text(row, "GameFontHighlightSmall", 260, -3, 100)

    row:SetScript("OnEnter", function(self)
        if not self.entry then return end
        local e = self.entry
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(classColored(e.name, e.classFile))
        if e.tip then -- Shame / Leaders rows carry their own lines
            for _, line in ipairs(e.tip) do GameTooltip:AddLine(line, 1, 1, 1, true) end
            GameTooltip:Show()
            return
        end
        if e.rankName then GameTooltip:AddLine(e.rankName, 0.8, 0.8, 0.8) end
        if e.fullName then
            local missed, counted, streak = BT:MemberHistory(e.fullName)
            if counted > 0 then
                GameTooltip:AddDoubleLine("Paid streak", streak, 1, 1, 1, 1, 0.63, 0.25)
                GameTooltip:AddDoubleLine("Missed", ("%d of last %d"):format(missed, counted), 1, 1, 1, 1, 1, 1)
            end
        end
        if e.rec and e.rec.period == BT:GetPeriod() then
            GameTooltip:AddDoubleLine("Honorable kills", e.rec.hk, 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("Killing blows", e.rec.kb, 1, 1, 1, 1, 1, 1)
        end
        if e.rec and e.rec.v then
            GameTooltip:AddLine("Blood Tithe v" .. e.rec.v, 0.6, 0.6, 0.6)
        end
        if e.rec and e.rec.t then
            GameTooltip:AddLine("Last update " .. BT:FormatDuration(GetServerTime() - e.rec.t) .. " ago", 0.6, 0.6, 0.6)
        else
            GameTooltip:AddLine("No Blood Tithe data received yet.", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)

    rows[i] = row
    return row
end

local function createMain()
    frame = makeWindow("BloodTitheFrame", WIDTH, 510, "|cffb00000Blood Tithe|r")
    frame.tab = "roster"
    frame.leaderMode = "current"

    frame.rules = text(frame, "GameFontHighlight", 22, -48, WIDTH - 44)
    frame.reset = text(frame, "GameFontHighlightSmall", 22, -68, WIDTH - 44)
    frame.mine = text(frame, "GameFontNormal", 22, -90, WIDTH - 44)

    -- Tabs
    frame.tabs = {}
    local tabDefs = { { "roster", "Roster" }, { "shame", "Wall of Shame" }, { "leaders", "Leaders" } }
    local x = 20
    for _, def in ipairs(tabDefs) do
        local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        local w = def[1] == "shame" and 110 or 80
        b:SetSize(w, 22)
        b:SetPoint("TOPLEFT", x, -112)
        b:SetText(def[2])
        b:SetScript("OnClick", function()
            frame.tab = def[1]
            BT:RefreshUI()
        end)
        frame.tabs[def[1]] = b
        x = x + w + 4
    end

    -- Leaderboard range (only on the Leaders tab)
    frame.modeBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.modeBtn:SetSize(100, 22)
    frame.modeBtn:SetPoint("TOPRIGHT", -20, -112)
    frame.modeBtn:SetScript("OnClick", function()
        local modes, idx = BT.LEADER_MODES, 1
        for i, m in ipairs(modes) do if m == frame.leaderMode then idx = i end end
        frame.leaderMode = modes[idx % #modes + 1]
        BT:RefreshUI()
    end)

    frame.summary = text(frame, "GameFontHighlightSmall", 22, -142, WIDTH - 44)

    frame.h1 = text(frame, "GameFontNormalSmall", 26, -164)
    frame.h2 = text(frame, "GameFontNormalSmall", 202, -164)
    frame.h3 = text(frame, "GameFontNormalSmall", 282, -164)

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 22, -180)
    scroll:SetPoint("BOTTOMRIGHT", -38, 48)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 60, 1)
    scroll:SetScrollChild(content)

    frame.empty = text(frame, "GameFontDisable", 26, -186, WIDTH - 60)

    local sync = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    sync:SetSize(90, 22)
    sync:SetPoint("BOTTOMLEFT", 20, 18)
    sync:SetText("Sync")
    sync:SetScript("OnClick", function()
        BT:SendHello(true)
        BT:Print("Looking for a guild member to sync with...")
    end)

    frame.settingsBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.settingsBtn:SetSize(110, 22)
    frame.settingsBtn:SetPoint("BOTTOMRIGHT", -20, 18)
    frame.settingsBtn:SetText("Guild Rules")
    frame.settingsBtn:SetScript("OnClick", function() BT:ShowSettings() end)

    frame.reportBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.reportBtn:SetSize(90, 22)
    frame.reportBtn:SetPoint("BOTTOM", 0, 18)
    frame.reportBtn:SetText("Report")
    frame.reportBtn:SetScript("OnClick", function()
        local channel = IsShiftKeyDown() and "GUILD" or "OFFICER"
        if IsControlKeyDown() then
            BT:ReportLastPeriod(channel)
        else
            BT:ReportStandings(channel)
        end
    end)
    frame.reportBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Post standings")
        GameTooltip:AddLine("Click: officer chat", 1, 1, 1)
        GameTooltip:AddLine("Shift-click: guild chat", 1, 1, 1)
        GameTooltip:AddLine("Hold Ctrl: last period's results instead", 1, 1, 1)
        GameTooltip:Show()
    end)
    frame.reportBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    frame:SetScript("OnShow", function()
        BT:RequestRoster()
        BT:RefreshUI()
    end)
end

local function resetText(cfg, ends)
    local at = ("%02d:00 UTC"):format(cfg.resetHour)
    local when
    if cfg.period == "daily" then
        when = "every day at " .. at
    elseif cfg.period == "monthly" then
        when = "on the 1st at " .. at
    else
        when = "every " .. BT.WEEKDAYS[cfg.resetWeekday] .. " at " .. at
    end
    return ("Resets in %s (%s)"):format(BT:FormatDuration(ends - GetServerTime()), when)
end

function BT:BuildEntries()
    local cfg = self:Config()
    local entries = {}
    local source = next(self.roster) and self.roster or self.gdb.members
    for name in pairs(source) do
        local info = self.roster[name] or {}
        local rec = self.gdb.members[name]
        local e = {
            name = self:ShortName(name), fullName = name, rec = rec,
            classFile = info.classFile, rankName = info.rankName, online = info.online,
            kills = self:RecordKills(rec),
            exempt = self:IsExempt(name),
        }
        if e.exempt then
            e.group, e.status = 2, "|cff888888Exempt|r"
        elseif not rec then
            e.group, e.status = 1, "|cff888888No addon|r"
        elseif cfg.quota > 0 and e.kills >= cfg.quota then
            e.group, e.status = 0, "|cff40ff40Paid|r"
        else
            e.group, e.status = 0, ("|cffff6040Owes %d|r"):format(cfg.quota - e.kills)
        end
        entries[#entries + 1] = e
    end
    table.sort(entries, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        if a.kills ~= b.kills then return a.kills > b.kills end
        return a.name < b.name
    end)
    return entries
end

function BT:RefreshUI()
    self:UpdateMinimapIcon()
    if settings and settings:IsShown() then self:RefreshSettingsAccess() end
    if not frame or not frame:IsShown() then return end

    for _, row in ipairs(rows) do row:Hide() end
    if not self.gdb then
        frame.rules:SetText("You are not in a guild.")
        frame.reset:SetText(""); frame.mine:SetText(""); frame.summary:SetText("")
        frame.empty:SetText("")
        frame.settingsBtn:Hide()
        frame.reportBtn:Hide()
        return
    end

    local cfg = self:Config()
    local _, ends = self:GetPeriod()
    frame.rules:SetText(("%s tithe: |cffffffff%d %s|r"):format(
        self.PERIOD_LABEL[cfg.period], cfg.quota, self.KILLTYPE_LABEL[cfg.killType]:lower()))
    frame.reset:SetText(resetText(cfg, ends))

    local myKills = self:RecordKills(self.gdb.members[self:PlayerName()])
    local paid = cfg.quota > 0 and myKills >= cfg.quota
    frame.mine:SetText(("Your tithe: %s%d / %d|r%s"):format(
        paid and "|cff40ff40" or "|cffff6040", myKills, cfg.quota, paid and "  (paid)" or ""))

    -- Tab highlight: the active tab is shown pressed/disabled.
    for key, b in pairs(frame.tabs) do b:SetEnabled(key ~= frame.tab) end
    frame.modeBtn:SetShown(frame.tab == "leaders")
    frame.modeBtn:SetText(self.LEADER_LABEL[frame.leaderMode])

    local entries, emptyText
    if frame.tab == "shame" then
        local last
        entries, last = self:BuildShameEntries()
        frame.h1:SetText("Member"); frame.h2:SetText("Last period"); frame.h3:SetText("Missed")
        if last then
            local n = 0
            for _, e in ipairs(entries) do if e.group == 0 then n = n + 1 end end
            frame.summary:SetText(("%s: %d missed the tithe."):format(last.label, n))
            emptyText = "Nobody has missed a tithe. Glory to the guild!"
        else
            frame.summary:SetText("No finished periods yet.")
            emptyText = "The Wall of Shame fills up once the first period ends."
        end
    elseif frame.tab == "leaders" then
        entries = self:BuildLeaderEntries(frame.leaderMode)
        frame.h1:SetText("Member"); frame.h2:SetText("Kills"); frame.h3:SetText("")
        local scope = frame.leaderMode == "all"
            and ("%d saved periods + this one"):format(#self:History())
            or self.LEADER_LABEL[frame.leaderMode]
        frame.summary:SetText(("Top killers: %s."):format(scope))
        emptyText = frame.leaderMode == "last" and not self:LastPeriod()
            and "No finished periods yet." or "No kills yet. Go get some."
    else
        entries = self:BuildEntries()
        frame.h1:SetText("Member"); frame.h2:SetText("Kills"); frame.h3:SetText("Status")
        local owing, paidCount = 0, 0
        for _, e in ipairs(entries) do
            e.col2 = e.rec and ("%d / %d"):format(e.kills, cfg.quota) or "-"
            e.col3 = e.status
            if e.group == 0 then
                if e.kills >= cfg.quota then paidCount = paidCount + 1 else owing = owing + 1 end
            end
        end
        frame.summary:SetText(("%d paid, %d still owe. Offline members are dimmed."):format(paidCount, owing))
        emptyText = "Loading guild roster..."
    end

    for i, e in ipairs(entries) do
        local row = getRow(i)
        row.entry = e
        row.name:SetText((e.rank or "") .. classColored(e.name, e.classFile))
        row.name:SetAlpha(e.online == false and 0.55 or 1)
        row.kills:SetText(e.col2 or "")
        row.status:SetText(e.col3 or "")
        row:Show()
    end
    content:SetHeight(math.max(1, #entries * ROW_H))
    frame.empty:SetText(#entries == 0 and emptyText or "")
    frame.settingsBtn:SetShown(true)
    frame.settingsBtn:SetText(self:CanEdit() and "Guild Rules" or "View Rules")
    frame.reportBtn:SetShown(self:CanEdit())
end

function BT:ToggleUI()
    if not frame then createMain() end
    frame:SetShown(not frame:IsShown())
end

function BT:ShowTab(tab)
    if not frame then createMain() end
    frame.tab = tab
    if frame:IsShown() then self:RefreshUI() else frame:Show() end
end

---------------------------------------------------------------------------
-- Settings window (Guild Master and officer ranks)
---------------------------------------------------------------------------
local function cycleButton(parent, x, y, width, labelFn)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetPoint("TOPLEFT", x, y)
    b.options = {}
    function b:SetValue(v)
        self.value = v
        self:SetText(labelFn(v))
    end
    b:SetScript("OnClick", function(self)
        local idx = 1
        for i, v in ipairs(self.options) do
            if v == self.value then idx = i end
        end
        self:SetValue(self.options[idx % #self.options + 1])
        if self.onChange then self.onChange(self.value) end
    end)
    return b
end

local function numberBox(parent, x, y, width, maxLetters)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetPoint("TOPLEFT", x + 6, y - 1)
    e:SetAutoFocus(false)
    e:SetNumeric(true)
    e:SetMaxLetters(maxLetters)
    e:SetScript("OnEnterPressed", e.ClearFocus)
    e:SetScript("OnEscapePressed", e.ClearFocus)
    return e
end

local function checkbox(parent, x, y, label)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c:SetPoint("TOPLEFT", x, y + 2)
    c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
    c.label:SetText(label or "")
    return c
end

local function rankName(rankIndex)
    return (GuildControlGetRankName and GuildControlGetRankName(rankIndex + 1)) or ("Rank " .. rankIndex)
end

local function numRanks()
    return (GuildControlGetNumRanks and GuildControlGetNumRanks()) or 0
end

local function createSettings()
    local s = makeWindow("BloodTitheSettings", 360, 470, "Blood Tithe Rules")
    settings = s
    local L, X = 26, 180
    local y = -52

    text(s, "GameFontNormal", L, y - 4):SetText("Kills required")
    s.quota = numberBox(s, X, y, 60, 4)

    y = y - 30
    text(s, "GameFontNormal", L, y - 4):SetText("Period")
    s.period = cycleButton(s, X, y, 140, function(v) return BT.PERIOD_LABEL[v] end)
    s.period.options = { "daily", "weekly", "monthly" }
    s.period.onChange = function(v) s.weekday:SetEnabled(v == "weekly") end

    y = y - 30
    text(s, "GameFontNormal", L, y - 4):SetText("Counts")
    s.killType = cycleButton(s, X, y, 140, function(v) return BT.KILLTYPE_LABEL[v] end)
    s.killType.options = { "hk", "kb" }

    y = y - 30
    text(s, "GameFontNormal", L, y - 4):SetText("Weekly reset day")
    s.weekday = cycleButton(s, X, y, 140, function(v) return BT.WEEKDAYS[v] end)
    s.weekday.options = { 0, 1, 2, 3, 4, 5, 6 }

    y = y - 30
    text(s, "GameFontNormal", L, y - 4):SetText("Reset hour (UTC, 0-23)")
    s.hour = numberBox(s, X, y, 40, 2)

    y = y - 30
    text(s, "GameFontNormal", L, y - 4):SetText("Announce in guild chat")
    s.announce = checkbox(s, X - 2, y)

    y = y - 30
    text(s, "GameFontNormal", L, y - 4):SetText("Who can edit rules")
    s.editRank = cycleButton(s, X, y, 140, function(v) return "Up to " .. rankName(v) end)

    y = y - 36
    text(s, "GameFontNormal", L, y):SetText("Exempt ranks (don't owe a tithe)")
    s.exempt = {}
    for i = 0, 9 do
        local col, line = i % 2, math.floor(i / 2)
        s.exempt[i] = checkbox(s, L + col * 150, y - 18 - line * 24)
    end

    s.note = text(s, "GameFontDisableSmall", L, -400, 310)

    s.save = CreateFrame("Button", nil, s, "UIPanelButtonTemplate")
    s.save:SetSize(110, 22)
    s.save:SetPoint("BOTTOMRIGHT", -20, 18)
    s.save:SetText("Save & Share")
    s.save:SetScript("OnClick", function() BT:SaveSettings() end)

    local cancel = CreateFrame("Button", nil, s, "UIPanelButtonTemplate")
    cancel:SetSize(90, 22)
    cancel:SetPoint("RIGHT", s.save, "LEFT", -8, 0)
    cancel:SetText("Close")
    cancel:SetScript("OnClick", function() s:Hide() end)
end

function BT:RefreshSettingsAccess()
    local s = settings
    local canEdit, isGM = self:CanEdit(), self:IsGM()
    s.save:SetEnabled(canEdit)
    s.editRank:SetEnabled(isGM)
    if not canEdit then
        s.note:SetText(("Only %s and higher ranks can change the rules."):format(rankName(self:Config().editRank)))
    elseif not isGM then
        s.note:SetText("Only the Guild Master can change who may edit rules.")
    else
        s.note:SetText("")
    end
end

function BT:ShowSettings()
    if not self.gdb then
        self:Print("You need to be in a guild to set tithe rules.")
        return
    end
    if not settings then createSettings() end
    local s, cfg = settings, self:Config()

    s.quota:SetText(tostring(cfg.quota))
    s.period:SetValue(cfg.period)
    s.killType:SetValue(cfg.killType)
    s.weekday:SetValue(cfg.resetWeekday)
    s.weekday:SetEnabled(cfg.period == "weekly")
    s.hour:SetText(tostring(cfg.resetHour))
    s.announce:SetChecked(cfg.announce)

    local n = numRanks()
    wipe(s.editRank.options)
    for r = 0, math.max(0, n - 1) do s.editRank.options[#s.editRank.options + 1] = r end
    s.editRank:SetValue(cfg.editRank)

    for r = 0, 9 do
        local c = s.exempt[r]
        if r < n then
            c.label:SetText(rankName(r))
            c:SetChecked(cfg.exempt[r] or false)
            c:Show()
        else
            c:Hide()
        end
    end

    self:RefreshSettingsAccess()
    s:Show()
end

function BT:SaveSettings()
    if not self:CanEdit() then return end
    local s, cur = settings, self:Config()

    local quota = tonumber(s.quota:GetText())
    local hour = tonumber(s.hour:GetText())
    if not quota or quota < 0 then
        self:Print("Kills required must be 0 or more.")
        return
    end
    if not hour or hour > 23 then
        self:Print("Reset hour must be between 0 and 23.")
        return
    end

    local exempt = {}
    for r = 0, 9 do
        if s.exempt[r]:IsShown() and s.exempt[r]:GetChecked() then exempt[r] = true end
    end

    if s.period.value ~= cur.period or s.weekday.value ~= cur.resetWeekday or hour ~= cur.resetHour then
        self:Print("Note: changing the period or reset time starts a new period, so current counts restart.")
    end

    self:ApplyLocalConfig({
        quota = quota,
        period = s.period.value,
        killType = s.killType.value,
        resetWeekday = s.weekday.value,
        resetHour = hour,
        editRank = self:IsGM() and s.editRank.value or cur.editRank,
        announce = s.announce:GetChecked() and true or false,
        exempt = exempt,
    })
    s:Hide()
end
