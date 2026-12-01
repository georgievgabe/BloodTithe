-- Blood Tithe: guild sync over hidden addon messages.
--
-- Broadcast messages (GUILD channel, fields separated by ";"):
--   P;period;hk;kb;time;addonVersion;historyCount   my progress
--   C;version;setBy;quota;period;killType;weekday;hour;editRank;announce;exempt
--                               guild rules (only accepted from editor ranks)
--   H;configVersion;addonVersion       hello: I just came online, please send your data
--   L;period;hk;kb              my final count for the previous period (late results)
-- Data sync messages (WHISPER to one partner) are described in DataSync.lua.
-- Older clients ignore trailing fields, so new fields are always appended.
local _, ns = ...
local BT = ns.BT

local SendAddon = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
local RegisterPrefix = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
local SEP = ";"
BT.SEP = SEP

local function split(msg)
    local out = {}
    for field in (msg .. SEP):gmatch("([^" .. SEP .. "]*)" .. SEP) do out[#out + 1] = field end
    return out
end

function BT:InitSync()
    RegisterPrefix(self.PREFIX)
    self:RegisterEvent("CHAT_MSG_ADDON")
end

---------------------------------------------------------------------------
-- Send queue
-- The game throttles addon messages, and anything over the limit is dropped.
-- Everything goes through a queue sent at about one message per second.
-- Small live messages (progress, rules) jump ahead of bulk sync data.
---------------------------------------------------------------------------
local fastQueue, bulkQueue = {}, {}
local ticker
local SEND_INTERVAL = 1.0

local function pump()
    local item = table.remove(fastQueue, 1) or table.remove(bulkQueue, 1)
    if not item then
        if ticker then ticker:Cancel() end
        ticker = nil
        return
    end
    if item.channel == "GUILD" and not IsInGuild() then return end
    local result = SendAddon(BT.PREFIX, item.msg, item.channel, item.target)
    -- Newer clients return a result code (0 = sent). Retry a throttled message a few times.
    if type(result) == "number" and result ~= 0 and item.tries < 3 then
        item.tries = item.tries + 1
        table.insert(item.bulk and bulkQueue or fastQueue, 1, item)
    end
end

function BT:Send(msg, channel, target, bulk)
    channel = channel or "GUILD"
    if channel == "GUILD" and not IsInGuild() then return end
    local queue = bulk and bulkQueue or fastQueue
    queue[#queue + 1] = { msg = msg, channel = channel, target = target, bulk = bulk, tries = 0 }
    if not ticker then
        ticker = C_Timer.NewTicker(SEND_INTERVAL, pump)
        pump() -- send the first one right away
    end
end

function BT:QueuedBulkMessages()
    return #bulkQueue
end

---------------------------------------------------------------------------
-- Outgoing
---------------------------------------------------------------------------
function BT:SendProgress()
    local rec = self.gdb and self.gdb.members[self:PlayerName()]
    if not rec then return end
    self:Send(table.concat({ "P", rec.period, rec.hk, rec.kb, rec.t, self.VERSION, #self:History() }, SEP))
end

-- Batch rapid changes (several kills in a fight) into one message.
function BT:QueueBroadcast()
    if self.broadcastQueued then return end
    self.broadcastQueued = true
    C_Timer.After(3, function()
        self.broadcastQueued = false
        self:SendProgress()
    end)
end

function BT:SerializeConfig(c)
    local exempt = {}
    for rank in pairs(c.exempt) do exempt[#exempt + 1] = rank end
    table.sort(exempt)
    return table.concat({
        "C", c.version, c.setBy, c.quota, c.period, c.killType,
        c.resetWeekday, c.resetHour, c.editRank, c.announce and 1 or 0,
        table.concat(exempt, ","),
    }, SEP)
end

function BT:SendConfig()
    if self.gdb then self:Send(self:SerializeConfig(self.gdb.config)) end
end

-- manual = true when the player pressed Sync (reports "nobody to sync with").
function BT:SendHello(manual)
    if not self.gdb then return end
    self:Send(table.concat({ "H", self:Config().version, self.VERSION }, SEP))
    self:SendLast()
    self:BeginPeerSelection(manual)
end

function BT:SendLast()
    local last = BloodTitheCharDB.last
    if not last then return end
    self:Send(table.concat({ "L", last.period, last.hk, last.kb }, SEP))
end

function BT.ParseVersion(v)
    local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.(%d+)")
    if not a then return nil end
    return tonumber(a) * 1000000 + tonumber(b) * 1000 + tonumber(c)
end

-- Tell the player once per session if a guildmate runs a newer Blood Tithe.
function BT:CheckVersion(sender, version)
    if self.newerVersionNotified then return end
    local theirs, mine = self.ParseVersion(version), self.ParseVersion(self.VERSION)
    if theirs and mine and theirs > mine then
        self.newerVersionNotified = true
        self:Print(("%s is using a newer Blood Tithe (%s, you have %s). Please update."):format(
            self:ShortName(sender), version, self.VERSION))
    end
end

-- Called by the settings window after an officer saves.
function BT:ApplyLocalConfig(newConfig)
    newConfig.version = GetServerTime()
    newConfig.setBy = self:PlayerName()
    self.gdb.config = newConfig
    self:SendConfig()
    self:UpdateOwnProgress(true)
    self:RefreshUI()
    self:Print("Guild rules saved and shared with online members.")
end

---------------------------------------------------------------------------
-- Incoming
---------------------------------------------------------------------------
local BROADCAST = { P = true, C = true, H = true, L = true }
local DIRECT = { Q = true, Y = true, Z = true, M = true, E = true }

function BT:CHAT_MSG_ADDON(prefix, msg, channel, sender)
    if prefix ~= self.PREFIX or not self.gdb then return end
    sender = self:NormalizeName(sender)
    if not sender or sender == self:PlayerName() then return end

    local f = split(msg)
    local kind = f[1]

    if channel == "GUILD" and BROADCAST[kind] then
        if kind == "P" then
            self:OnProgress(sender, f)
        elseif kind == "C" then
            self:OnConfig(sender, f)
        elseif kind == "H" then
            self:OnHello(sender, f)
        elseif kind == "L" then
            local hk, kb = tonumber(f[3]), tonumber(f[4])
            if f[2] and hk and kb then self:OnLateResult(sender, f[2], hk, kb) end
        end
    elseif channel == "WHISPER" and DIRECT[kind] then
        -- Whispers can come from anyone: only guild members may sync data.
        if not self.roster[sender] then self:ScanRoster() end
        if not self.roster[sender] then return end
        self:OnSyncMessage(sender, kind, f)
    end
end

function BT:OnProgress(sender, f)
    local period, hk, kb, t = f[2], tonumber(f[3]), tonumber(f[4]), tonumber(f[5])
    if not (period and hk and kb and t) then return end
    local version = f[6] ~= "" and f[6] or nil
    self:CheckVersion(sender, version)
    self:NoteSyncCandidate(sender, version, tonumber(f[7]))
    local rec = self.gdb.members[sender]
    if rec and rec.t and rec.t > t then return end -- we already have newer data
    self.gdb.members[sender] = { period = period, hk = hk, kb = kb, t = t, v = version }
    self:RefreshUI()
end

function BT:OnConfig(sender, f)
    local version = tonumber(f[2])
    local current = self.gdb.config
    if not version then return end
    if version >= current.version then self.configSeenAt = GetTime() end
    if version <= current.version then return end

    if not next(self.roster) then self:ScanRoster() end
    local allowed, isGM = self:SenderCanEdit(sender)
    if not allowed then return end

    local quota, weekday, hour = tonumber(f[4]), tonumber(f[7]), tonumber(f[8])
    local period, killType = f[5], f[6]
    if not (quota and weekday and hour and self.PERIOD_LABEL[period] and self.KILLTYPE_LABEL[killType]) then return end

    local exempt = {}
    for rank in (f[11] or ""):gmatch("%d+") do exempt[tonumber(rank)] = true end

    local new = {
        version = version, setBy = f[3] or sender,
        quota = quota, period = period, killType = killType,
        resetWeekday = weekday, resetHour = hour,
        -- Only the Guild Master may change who is allowed to edit.
        editRank = isGM and (tonumber(f[9]) or current.editRank) or current.editRank,
        announce = f[10] == "1",
        exempt = exempt,
    }
    self.gdb.config = new
    self.configSeenAt = GetTime()
    self:UpdateOwnProgress(true)
    self:RefreshUI()
    self:Print(("Guild rules updated by %s."):format(self:ShortName(new.setBy)))
end

function BT:OnHello(sender, f)
    self:CheckVersion(sender, f[3])
    -- Reply with my progress after a random delay to spread out the traffic.
    C_Timer.After(1 + math.random() * 4, function() self:SendProgress() end)

    -- If the newcomer has older rules, an online officer sends ours (rules are
    -- only accepted from editor ranks). Several officers may be online, so wait
    -- a random moment and skip if someone else answered first.
    local theirVersion = tonumber(f[2]) or 0
    if self:CanEdit() and self.gdb.config.version > theirVersion then
        local askedAt = GetTime()
        C_Timer.After(2 + math.random() * 6, function()
            if self.configSeenAt and self.configSeenAt >= askedAt then return end
            self.configSeenAt = GetTime()
            self:SendConfig()
        end)
    end
end
