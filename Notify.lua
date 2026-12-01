-- Blood Tithe: kill toasts, login and deadline reminders, officer standings report.
local _, ns = ...
local BT = ns.BT

---------------------------------------------------------------------------
-- Toast: short message near the top of the screen that fades out.
---------------------------------------------------------------------------
local toast

local function createToast()
    toast = CreateFrame("Frame", "BloodTitheToast", UIParent)
    toast:SetSize(500, 40)
    toast:SetPoint("TOP", 0, -170)
    toast:SetFrameStrata("HIGH")
    toast.text = toast:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    toast.text:SetPoint("CENTER")
    -- Thick outline so it stays readable on dark or busy backgrounds.
    local font, size = toast.text:GetFont()
    toast.text:SetFont(font, size, "THICKOUTLINE")
    toast:Hide()
    toast:SetScript("OnUpdate", function(self, elapsed)
        self.t = self.t + elapsed
        if self.t >= self.hold + 1 then
            self:Hide()
        elseif self.t > self.hold then
            self:SetAlpha(1 - (self.t - self.hold))
        end
    end)
end

function BT:ShowToast(msg, hold)
    if not toast then createToast() end
    toast.text:SetText(msg)
    toast.t, toast.hold = 0, hold or 2.5
    toast:SetAlpha(1)
    toast:Show()
end

-- Called by tracking when the counted kill total goes up.
function BT:OnKillsGained(gained, total)
    local quota = self:Config().quota
    local paidNow = quota > 0 and total >= quota and total - gained < quota
    if self:KillPopupEnabled() then
        self:ShowKillPopup(gained, total, quota, paidNow)
    elseif paidNow then
        self:ShowToast(("|cff40ff40Tithe paid!|r  %d / %d"):format(total, quota), 4)
    else
        self:ShowToast(("|cffff3030+%d tithe|r  |cffffffff%d / %d|r"):format(gained, total, quota))
    end
end

---------------------------------------------------------------------------
-- Reminders
---------------------------------------------------------------------------
-- Kills you still owe this period: nil when not in a guild, 0 when paid or exempt.
function BT:OwedKills()
    if not self.gdb then return nil end
    local cfg = self:Config()
    if cfg.quota <= 0 or self:IsExempt(self:PlayerName()) then return 0 end
    return math.max(0, cfg.quota - self:RecordKills(self.gdb.members[self:PlayerName()]))
end

-- Deadline warnings, smallest first. Each fires once per period.
local THRESHOLDS = { 2 * 3600, 24 * 3600 }

function BT:CheckReminders(atLogin)
    local owed = self:OwedKills()
    if not owed then return end
    local cfg = self:Config()
    local c = BloodTitheCharDB
    c.warned = c.warned or {}
    local _, ends = self:GetPeriod()
    local left = ends - GetServerTime()

    if atLogin then
        -- The login message covers any deadline already passed; don't repeat it.
        for _, th in ipairs(THRESHOLDS) do
            if left <= th then c.warned[th] = true end
        end
        if owed > 0 then
            self:Print(("You owe |cffff6040%d|r kills. %s left to pay your tithe."):format(
                owed, self:FormatDuration(left)))
        end
        return
    end

    if owed == 0 then return end
    for _, th in ipairs(THRESHOLDS) do
        -- A 24h warning makes no sense when the whole period is one day.
        local applies = not (cfg.period == "daily" and th >= 24 * 3600)
        if applies and left <= th and not c.warned[th] then
            for _, other in ipairs(THRESHOLDS) do
                if other >= th then c.warned[other] = true end
            end
            local msg = ("%s left and you still owe %d kills!"):format(self:FormatDuration(left), owed)
            self:Print("|cffff6040" .. msg .. "|r")
            self:ShowToast("|cffff3030Blood Tithe:|r " .. msg, 5)
            PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
            return
        end
    end
end

---------------------------------------------------------------------------
-- Officer standings report
---------------------------------------------------------------------------
local MAX_LEN = 240

local function addList(lines, header, items, maxLines)
    if #items == 0 then return end
    local line, used = header, 0
    for i, item in ipairs(items) do
        local piece = (line == header and "" or ", ") .. item
        if #line + #piece > MAX_LEN then
            lines[#lines + 1] = line
            used = used + 1
            if used >= maxLines then
                lines[#lines] = line .. (" ...and %d more"):format(#items - i + 1)
                return
            end
            line = header .. item
        else
            line = line .. piece
        end
    end
    lines[#lines + 1] = line
end

function BT:ReportStandings(channel)
    if not self.gdb then return end
    if not self:CanEdit() then
        self:Print("Only officers can post the standings report.")
        return
    end
    local cfg = self:Config()
    local _, ends = self:GetPeriod()
    local paid, owe, top, noAddon = 0, {}, {}, 0

    for _, e in ipairs(self:BuildEntries()) do -- sorted by kills, highest first
        if e.group == 0 then
            if cfg.quota > 0 and e.kills >= cfg.quota then
                paid = paid + 1
            else
                owe[#owe + 1] = ("%s (%d)"):format(e.name, cfg.quota - e.kills)
            end
            if #top < 3 and e.kills > 0 then top[#top + 1] = ("%s %d"):format(e.name, e.kills) end
        elseif e.group == 1 then
            noAddon = noAddon + 1
        end
    end

    local lines = {
        ("[Blood Tithe] %s tithe: %d %s, resets in %s. %d paid, %d owe%s."):format(
            self.PERIOD_LABEL[cfg.period], cfg.quota, self.KILLTYPE_LABEL[cfg.killType]:lower(),
            self:FormatDuration(ends - GetServerTime()), paid, #owe,
            noAddon > 0 and (", %d without the addon"):format(noAddon) or ""),
    }
    if #top > 0 then lines[#lines + 1] = "Top: " .. table.concat(top, ", ") end
    addList(lines, "Owe: ", owe, 4)

    for _, line in ipairs(lines) do SendChatMessage(line, channel) end
end

-- Who paid and who missed in the last finished period.
function BT:ReportLastPeriod(channel)
    if not self.gdb then return end
    if not self:CanEdit() then
        self:Print("Only officers can post the standings report.")
        return
    end
    local last = self:LastPeriod()
    if not last then
        self:Print("No finished periods yet.")
        return
    end

    local paid, missed = 0, {}
    for name, r in pairs(last.results) do
        if not r.x and (not next(self.roster) or self.roster[name]) then
            if r.p then
                paid = paid + 1
            else
                missed[#missed + 1] = { name = self:ShortName(name), k = r.k }
            end
        end
    end
    table.sort(missed, function(a, b)
        if a.k ~= b.k then return a.k < b.k end
        return a.name < b.name
    end)
    local items = {}
    for i, m in ipairs(missed) do items[i] = ("%s (%d/%d)"):format(m.name, m.k, last.quota) end

    local lines = {
        ("[Blood Tithe] %s: %d paid, %d missed the tithe of %d %s."):format(
            last.label, paid, #missed, last.quota, self.KILLTYPE_LABEL[last.killType]:lower()),
    }
    addList(lines, "Missed: ", items, 4)
    for _, line in ipairs(lines) do SendChatMessage(line, channel) end
end
