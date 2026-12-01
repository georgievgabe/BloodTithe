-- Blood Tithe: counting your own kills.
-- Both honorable kills and killing blows are always tracked, so officers can
-- switch the counted type at any time without losing progress.
local _, ns = ...
local BT = ns.BT

local band = bit.band
local HOSTILE = COMBATLOG_OBJECT_REACTION_HOSTILE or 0x00000040
local TYPE_PLAYER = COMBATLOG_OBJECT_TYPE_PLAYER or 0x00000400
local getCombatLogInfo = CombatLogGetCurrentEventInfo
    or (C_CombatLog and C_CombatLog.GetCurrentEventInfo)

local function lifetimeHK()
    if not GetPVPLifetimeStats then return nil end
    local hk = GetPVPLifetimeStats()
    return tonumber(hk)
end

function BT:InitTracking()
    self:RegisterEvent("PLAYER_PVP_KILLS_CHANGED")

    -- Killing blows need the combat log. Some clients restrict it for addons,
    -- so register defensively and fall back to honorable kills only.
    if not getCombatLogInfo then
        self.kbUnavailable = true
        return
    end
    local ok = pcall(self.RegisterEvent, self, "COMBAT_LOG_EVENT_UNFILTERED")
    if not ok then self.kbUnavailable = true end
end

function BT:PLAYER_PVP_KILLS_CHANGED()
    self:UpdateOwnProgress()
end

local function handleCombatLog(self)
    local _, sub, _, srcGUID, _, _, _, dstGUID, _, dstFlags = getCombatLogInfo()
    if sub ~= "PARTY_KILL" or srcGUID ~= self.playerGUID then return end
    if not dstFlags or band(dstFlags, TYPE_PLAYER) == 0 or band(dstFlags, HOSTILE) == 0 then return end
    if not (dstGUID and dstGUID:find("^Player%-")) then return end

    self:UpdateOwnProgress() -- make sure the period is current first
    local c = BloodTitheCharDB
    c.kb = (c.kb or 0) + 1
    self:UpdateOwnProgress()
end

function BT:COMBAT_LOG_EVENT_UNFILTERED()
    local ok, err = pcall(handleCombatLog, self)
    if not ok then
        -- Combat log data is restricted on this client: stop trying.
        self:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
        self.kbUnavailable = true
        self:Print("Killing blows can't be tracked on this client; only honorable kills will count.")
        if BT.debug then self:Print(err) end
    end
end

-- Rolls the character's counters into a new period when needed, then writes
-- this character's record into the guild table and queues a broadcast.
function BT:UpdateOwnProgress(forceBroadcast)
    if not self.gdb then return end
    self:CheckRollover() -- archive the period that just ended, before our record moves on
    local c = BloodTitheCharDB
    local key = self:GetPeriod()
    local hkNow = lifetimeHK()

    if c.period ~= key then
        -- Remember the final count of the period that ended, for guildmates who
        -- archived it without our latest numbers.
        local old = self.gdb.members[self:PlayerName()]
        if old and c.period and old.period == c.period then
            c.last = { period = old.period, hk = old.hk, kb = old.kb }
            if self.loginReminded then self:SendLast() end -- at login, SendHello does it
        end
        c.period, c.kb, c.hkBase, c.paid, c.warned = key, 0, hkNow, false, {}
    elseif c.hkBase == nil then
        c.hkBase = hkNow
    end

    local hk = 0
    if hkNow and c.hkBase then hk = math.max(0, hkNow - c.hkBase) end
    local kb = c.kb or 0

    local name = self:PlayerName()
    local rec = self.gdb.members[name]
    local killType = self:Config().killType
    local before = rec and rec.period == key and (killType == "kb" and rec.kb or rec.hk) or nil
    local changed = not rec or rec.period ~= key or rec.hk ~= hk or rec.kb ~= kb
    if changed then
        self.gdb.members[name] = { period = key, hk = hk, kb = kb, t = GetServerTime(), v = self.VERSION }
    end

    -- Toast on new kills, but not when officers just switched the counted type.
    local after = killType == "kb" and kb or hk
    if before and after > before and self.lastKillType == killType then
        self:OnKillsGained(after - before, after)
    end
    self.lastKillType = killType

    self:CheckPaid()
    if changed or forceBroadcast then
        self:QueueBroadcast()
        self:RefreshUI()
    end
end

function BT:CheckPaid()
    local c = BloodTitheCharDB
    local cfg = self:Config()
    if c.paid or cfg.quota <= 0 then return end
    local kills = self:RecordKills(self.gdb.members[self:PlayerName()])
    if kills >= cfg.quota then
        c.paid = true
        self:Print(("Your tithe is paid: %d / %d. The guild thanks you."):format(kills, cfg.quota))
        PlaySound(SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
        if cfg.announce then
            SendChatMessage(("[Blood Tithe] I have paid my tithe: %d / %d %s."):format(
                kills, cfg.quota, self.KILLTYPE_LABEL[cfg.killType]:lower()), "GUILD")
        end
    end
end
