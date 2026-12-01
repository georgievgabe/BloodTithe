-- Blood Tithe: period history, Wall of Shame and leaderboards.
--
-- When a period ends naturally (its end time has passed), every client archives
-- the final result of each member it knows about into gdb.history:
--   { key, ends, label, quota, killType, results = { [name] = { k = kills, p = paid, x = exempt } } }
-- Members who log in after the reset send their final count ("L" message), and
-- receivers patch it into their archive.
local _, ns = ...
local BT = ns.BT

local MAX_HISTORY = 12
BT.MAX_HISTORY = MAX_HISTORY

local function periodLabel(kind, ends)
    local last = ends - 1 -- last second of the period
    if kind == "daily" then return date("!%b %d", last) end
    if kind == "monthly" then return date("!%B %Y", last) end
    return "Week ending " .. date("!%b %d", last)
end

function BT:History()
    self.gdb.history = self.gdb.history or {}
    return self.gdb.history
end

function BT:FindHistory(key)
    for _, h in ipairs(self:History()) do
        if h.key == key then return h end
    end
end

function BT:LastPeriod()
    local h = self:History()
    return h[#h]
end

-- Called before every progress update. Archives the period that just ended.
-- A key change before the end time means officers changed the rules; that
-- period is dropped instead of archived, so nobody gets a fake "missed".
function BT:CheckRollover()
    local g = self.gdb
    local key, ends = self:GetPeriod()
    if g.period == key then return end
    if g.period and g.periodEnds and GetServerTime() >= g.periodEnds then
        self:ArchivePeriod(g.period, g.periodEnds)
    end
    g.period, g.periodEnds = key, ends
end

function BT:ArchivePeriod(key, ends)
    local cfg = self:Config()
    local h = self:History()
    -- A guildmate may already have sent this period through sync; merge into it.
    local entry = self:FindHistory(key)
    if not entry then
        entry = {
            key = key, ends = ends, label = periodLabel(cfg.period, ends),
            quota = cfg.quota, killType = cfg.killType, results = {},
        }
        h[#h + 1] = entry
        table.sort(h, function(a, b) return a.ends < b.ends end)
        while #h > MAX_HISTORY do table.remove(h, 1) end
    end

    local source = next(self.roster) and self.roster or self.gdb.members
    for name in pairs(source) do
        local rec = self.gdb.members[name]
        if rec then -- only members who have the addon
            local kills = 0
            if rec.period == key then kills = (entry.killType == "kb" and rec.kb or rec.hk) or 0 end
            local r = entry.results[name]
            if not r or kills > r.k then
                entry.results[name] = {
                    k = kills,
                    p = entry.quota <= 0 or kills >= entry.quota,
                    x = self:IsExempt(name) or (r and r.x) or nil,
                }
            end
        end
    end
    self:Print(("%s is over. Results saved; see the Shame and Leaders tabs."):format(entry.label))
end

-- A member's final count for a past period arrived late.
function BT:OnLateResult(sender, period, hk, kb)
    local h = self:FindHistory(period)
    if not h then return end
    local kills = h.killType == "kb" and kb or hk
    local r = h.results[sender]
    if r and r.k >= kills then return end
    h.results[sender] = {
        k = kills,
        p = h.quota <= 0 or kills >= h.quota,
        x = (r and r.x) or self:IsExempt(sender) or nil,
    }
    self:RefreshUI()
end

-- missed: periods not paid; counted: periods with data (not exempt);
-- streak: consecutive paid periods, newest first.
function BT:MemberHistory(name)
    local h = self:History()
    local missed, counted, streak, open = 0, 0, 0, true
    for i = #h, 1, -1 do
        local r = h[i].results[name]
        if r and not r.x then
            counted = counted + 1
            if r.p then
                if open then streak = streak + 1 end
            else
                missed = missed + 1
                open = false
            end
        end
    end
    return missed, counted, streak
end

local function inGuild(self, name)
    return not next(self.roster) or self.roster[name] ~= nil
end

local function displayName(self, name)
    local info = self.roster[name]
    return self:ShortName(name), info and info.classFile, info and info.online
end

---------------------------------------------------------------------------
-- Wall of Shame
---------------------------------------------------------------------------
function BT:BuildShameEntries()
    local entries, last = {}, self:LastPeriod()
    if not last then return entries, nil end

    local names = {}
    for _, h in ipairs(self:History()) do
        for name in pairs(h.results) do names[name] = true end
    end

    for name in pairs(names) do
        local missed, counted = self:MemberHistory(name)
        if missed > 0 and inGuild(self, name) then
            local short, classFile, online = displayName(self, name)
            local lr = last.results[name]
            local missedLast = lr and not lr.p and not lr.x
            local lastText = "-"
            if lr then lastText = lr.x and "Exempt" or ("%d / %d"):format(lr.k, last.quota) end
            entries[#entries + 1] = {
                name = short, classFile = classFile, online = online,
                group = missedLast and 0 or 1, sortValue = missed,
                col2 = lastText,
                col3 = (missedLast and "|cffff6040%d of last %d|r" or "|cffaaaaaa%d of last %d|r"):format(missed, counted),
                tip = { missedLast and "Missed the last tithe." or "Paid the last tithe, but has missed before." },
            }
        end
    end
    table.sort(entries, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        if a.sortValue ~= b.sortValue then return a.sortValue > b.sortValue end
        return a.name < b.name
    end)
    return entries, last
end

---------------------------------------------------------------------------
-- Leaderboards: "current" (this period), "last" (last period), "all" (all saved periods)
---------------------------------------------------------------------------
BT.LEADER_MODES = { "current", "last", "all" }
BT.LEADER_LABEL = { current = "This period", last = "Last period", all = "All time" }

function BT:BuildLeaderEntries(mode)
    local totals = {}
    local function add(name, kills)
        if kills and kills > 0 and inGuild(self, name) then
            totals[name] = (totals[name] or 0) + kills
        end
    end

    if mode == "current" or mode == "all" then
        for name, rec in pairs(self.gdb.members) do add(name, self:RecordKills(rec)) end
    end
    if mode == "last" then
        local last = self:LastPeriod()
        if last then
            for name, r in pairs(last.results) do add(name, r.k) end
        end
    elseif mode == "all" then
        for _, h in ipairs(self:History()) do
            for name, r in pairs(h.results) do add(name, r.k) end
        end
    end

    local entries = {}
    for name, kills in pairs(totals) do
        local short, classFile, online = displayName(self, name)
        local _, _, streak = self:MemberHistory(name)
        entries[#entries + 1] = {
            name = short, classFile = classFile, online = online,
            sortValue = kills, col2 = tostring(kills),
            col3 = streak > 1 and ("|cffffa040%d paid in a row|r"):format(streak) or "",
        }
    end
    table.sort(entries, function(a, b)
        if a.sortValue ~= b.sortValue then return a.sortValue > b.sortValue end
        return a.name < b.name
    end)
    local medals = { "|cffffd700", "|cffc0c0c0", "|cffcd7f32" }
    for i, e in ipairs(entries) do
        e.rank = (medals[i] or "|cffffffff") .. i .. ".|r "
    end
    return entries
end
