-- Blood Tithe: core state, guild config, permissions and period math.
local ADDON, ns = ...

local BT = CreateFrame("Frame")
ns.BT = BT
_G.BloodTithe = BT

BT.PREFIX = "BloodTithe"
BT.VERSION = "0.4.0"

-- Guild rules. Officers edit these in game; they are shared over guild sync.
BT.DEFAULTS = {
    quota        = 25,
    period       = "weekly",  -- "daily" | "weekly" | "monthly"
    killType     = "hk",      -- "hk" (honorable kills) | "kb" (killing blows)
    resetWeekday = 1,         -- 0 = Sunday ... 6 = Saturday (weekly only)
    resetHour    = 0,         -- hour of day the period rolls over, in UTC
    editRank     = 1,         -- rank indexes 0..editRank may edit rules (0 = Guild Master)
    exempt       = {},        -- [rankIndex] = true
    announce     = false,     -- announce in guild chat when someone pays their tithe
    version      = 0,         -- server time of the last edit; newest wins
    setBy        = "",
}

BT.WEEKDAYS = { [0] = "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
BT.KILLTYPE_LABEL = { hk = "Honorable kills", kb = "Killing blows" }
BT.PERIOD_LABEL = { daily = "Daily", weekly = "Weekly", monthly = "Monthly" }

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
function BT:Print(msg)
    print("|cffb00000Blood Tithe:|r " .. tostring(msg))
end

local function deepcopy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = deepcopy(v) end
    return out
end
BT.deepcopy = deepcopy

function BT:Realm()
    return GetNormalizedRealmName() or (GetRealmName() or ""):gsub("[%s%-]", "")
end

function BT:NormalizeName(name)
    if not name or name == "" then return nil end
    if not name:find("-", 1, true) then
        name = name .. "-" .. self:Realm()
    end
    return name
end

function BT:PlayerName()
    if not self.playerName then
        local name, realm = UnitFullName("player")
        if not realm or realm == "" then realm = self:Realm() end
        self.playerName = name .. "-" .. realm
    end
    return self.playerName
end

function BT:ShortName(fullName)
    if Ambiguate then return Ambiguate(fullName, "guild") end
    return (fullName:gsub("%-.*$", ""))
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
-- BloodTitheDB (account): guilds[guildKey] = { config = {...}, members = { [name] = record } }
-- record = { period = key, hk = n, kb = n, t = serverTime }
-- BloodTitheCharDB (character): { period = key, kb = n, hk = n, hkLast = n, paid = bool }
--   hk = honorable kills this period, hkLast = last trusted lifetime HK reading

function BT:InitGuild()
    if not IsInGuild() then
        self.gdb, self.guildKey = nil, nil
        return false
    end
    local gname = GetGuildInfo("player")
    if not gname then return false end -- guild info not loaded yet

    local key = gname .. "-" .. self:Realm()
    if self.guildKey == key and self.gdb then return true end

    BloodTitheDB.guilds = BloodTitheDB.guilds or {}
    local g = BloodTitheDB.guilds[key]
    if not g then
        g = { config = deepcopy(self.DEFAULTS), members = {} }
        BloodTitheDB.guilds[key] = g
    end
    for k, v in pairs(self.DEFAULTS) do
        if g.config[k] == nil then g.config[k] = deepcopy(v) end
    end
    g.members = g.members or {}

    self.gdb, self.guildKey = g, key
    return true
end

function BT:Config()
    return (self.gdb and self.gdb.config) or self.DEFAULTS
end

---------------------------------------------------------------------------
-- Guild roster and permissions
---------------------------------------------------------------------------
BT.roster = {}

function BT:RequestRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
end

function BT:ScanRoster()
    wipe(self.roster)
    for i = 1, (GetNumGuildMembers() or 0) do
        local name, rankName, rankIndex, _, _, _, _, _, online, _, classFile = GetGuildRosterInfo(i)
        name = self:NormalizeName(name)
        if name then
            self.roster[name] = {
                rankName = rankName, rankIndex = rankIndex,
                online = online, classFile = classFile,
            }
        end
    end
end

function BT:PlayerRankIndex()
    local _, _, rankIndex = GetGuildInfo("player")
    return rankIndex
end

function BT:IsGM()
    return self:PlayerRankIndex() == 0
end

function BT:CanEdit()
    local r = self:PlayerRankIndex()
    return r ~= nil and r <= self:Config().editRank
end

-- Is a remote sender allowed to change the rules?
function BT:SenderCanEdit(sender)
    local info = self.roster[sender]
    if not info then return false end
    return info.rankIndex <= self:Config().editRank, info.rankIndex == 0
end

function BT:IsExempt(name)
    local info = self.roster[name]
    return info and self:Config().exempt[info.rankIndex] or false
end

---------------------------------------------------------------------------
-- Periods
---------------------------------------------------------------------------
local DAY = 86400
local MDAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local function daysInMonth(y, m)
    if m == 2 and ((y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0) then return 29 end
    return MDAYS[m]
end

-- Returns a key identifying the current period and the server time it ends.
-- All clients use server time (UTC), so everyone agrees on the boundaries.
function BT:GetPeriod(t)
    local c = self:Config()
    t = t or GetServerTime()
    local hourShift = c.resetHour * 3600
    local shifted = t - hourShift
    local day = math.floor(shifted / DAY) -- day 0 = Thursday 1970-01-01

    if c.period == "daily" then
        return ("D%d:%d"):format(c.resetHour, day), (day + 1) * DAY + hourShift
    elseif c.period == "monthly" then
        local d = date("!*t", shifted)
        local nextStart = day - (d.day - 1) + daysInMonth(d.year, d.month)
        return ("M%d:%d-%d"):format(c.resetHour, d.year, d.month), nextStart * DAY + hourShift
    else
        local R = c.resetWeekday
        local week = math.floor((day + 4 - R) / 7)
        local nextStart = (week + 1) * 7 - 4 + R
        return ("W%d.%d:%d"):format(R, c.resetHour, week), nextStart * DAY + hourShift
    end
end

function BT:FormatDuration(sec)
    sec = math.max(0, sec)
    local d = math.floor(sec / DAY)
    local h = math.floor((sec % DAY) / 3600)
    local m = math.floor((sec % 3600) / 60)
    if d > 0 then return ("%dd %dh"):format(d, h) end
    if h > 0 then return ("%dh %dm"):format(h, m) end
    return ("%dm"):format(m)
end

-- Kills that count toward the tithe for a stored record (0 if from an old period).
function BT:RecordKills(rec)
    if not rec or rec.period ~= self:GetPeriod() then return 0 end
    return (self:Config().killType == "kb" and rec.kb or rec.hk) or 0
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
BT:SetScript("OnEvent", function(self, event, ...)
    if self[event] then self[event](self, ...) end
end)
BT:RegisterEvent("ADDON_LOADED")

function BT:ADDON_LOADED(name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    BloodTitheDB = BloodTitheDB or {}
    BloodTitheCharDB = BloodTitheCharDB or {}

    self:RegisterEvent("PLAYER_LOGIN")
end

function BT:PLAYER_LOGIN()
    self.playerGUID = UnitGUID("player")
    self:RegisterEvent("PLAYER_GUILD_UPDATE")
    self:RegisterEvent("GUILD_ROSTER_UPDATE")
    self:InitSync()
    self:InitTracking()
    self:InitMinimap()
    self:RequestRoster()
    self:TryStart()

    -- Periodic housekeeping: period rollover, HK polling, UI refresh.
    C_Timer.NewTicker(30, function()
        if self.gdb then
            self:UpdateOwnProgress()
            if self.loginReminded then self:CheckReminders() end
            self:RefreshUI()
        end
    end)
end

-- Guild info arrives a little after login; start once it is available.
function BT:TryStart()
    local wasReady = self.gdb ~= nil
    if not self:InitGuild() then return end
    if not wasReady then
        self:UpdateOwnProgress(true)
        self:SendHello()
        -- Wait for chat, the roster and the HK counter to settle before reminding.
        C_Timer.After(10, function()
            if not self.gdb or self.loginReminded then return end
            self:UpdateOwnProgress()
            self:CheckReminders(true)
            self.loginReminded = true
        end)
    end
    self:RefreshUI()
end

function BT:PLAYER_GUILD_UPDATE()
    if not IsInGuild() then
        self.gdb, self.guildKey = nil, nil
        self:RefreshUI()
        return
    end
    self:RequestRoster()
    self:TryStart()
end

function BT:GUILD_ROSTER_UPDATE()
    self:ScanRoster()
    self:TryStart()
    self:RefreshUI()
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_BLOODTITHE1 = "/tithe"
SLASH_BLOODTITHE2 = "/bloodtithe"
SlashCmdList.BLOODTITHE = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "" or msg == "show" then
        BT:ToggleUI()
    elseif msg == "config" or msg == "settings" then
        BT:ShowSettings()
    elseif msg == "report" or msg == "report guild" then
        BT:ReportStandings(msg == "report guild" and "GUILD" or "OFFICER")
    elseif msg == "report last" or msg == "report last guild" then
        BT:ReportLastPeriod(msg == "report last guild" and "GUILD" or "OFFICER")
    elseif msg == "shame" or msg == "top" then
        BT:ShowTab(msg == "shame" and "shame" or "leaders")
    elseif msg == "minimap" then
        BT:ToggleMinimapButton()
    elseif msg == "popup" then
        BT:ToggleKillPopup()
    elseif msg == "popup test" or msg == "popup test paid" then
        BT:TestKillPopup(msg == "popup test paid")
    elseif msg == "sync" then
        BT:SendHello(true)
        BT:Print("Looking for a guild member to sync with...")
    elseif msg == "status" then
        local key, ends = BT:GetPeriod()
        local mine = BT.gdb and BT.gdb.members[BT:PlayerName()]
        BT:Print(("%d / %d %s. Period resets in %s."):format(
            BT:RecordKills(mine), BT:Config().quota,
            BT.KILLTYPE_LABEL[BT:Config().killType]:lower(),
            BT:FormatDuration(ends - GetServerTime())))
        if BT.kbUnavailable then
            BT:Print("Killing blow tracking is unavailable on this client (combat log blocked).")
        end
    else
        BT:Print("/tithe - open the roster")
        BT:Print("/tithe status - your progress this period")
        BT:Print("/tithe config - edit guild rules (officers)")
        BT:Print("/tithe sync - ask online members to resend their data")
        BT:Print("/tithe shame - open the Wall of Shame")
        BT:Print("/tithe top - open the leaderboards")
        BT:Print("/tithe report - post standings to officer chat (add 'guild' for guild chat)")
        BT:Print("/tithe report last - post last period's results (add 'guild' for guild chat)")
        BT:Print("/tithe minimap - show or hide the minimap button")
        BT:Print("/tithe popup - turn the kill popup on or off ('popup test' to preview it)")
    end
end
