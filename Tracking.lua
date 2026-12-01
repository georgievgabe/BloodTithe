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

-- A jump this big from a reading of 0 means that 0 was bogus, not that this
-- many kills just happened.
local BOGUS_ZERO_JUMP = 50

-- Honorable kills come from the lifetime counter, which never goes down.
-- Around loading screens it can briefly read 0 or be unavailable. Treating that
-- as a drop would wipe this period's count, and the next good reading would
-- then "gain" all those kills back, causing a kill toast out of nowhere.
-- So only real increases since the last good reading are added to c.hk.
local function readHonorKills(c)
    local now = lifetimeHK()
    if not now then return end

    if c.hkBase then
        -- 0.3.0 stored a baseline instead: convert once a sane reading arrives.
        if now < c.hkBase then return end
        c.hk, c.hkLast, c.hkBase = now - c.hkBase, now, nil
        return
    end

    local last = c.hkLast
    if last == nil then
        c.hkLast = now -- first reading on this character
    elseif now > last then
        if not (last == 0 and now - last >= BOGUS_ZERO_JUMP) then
            c.hk = (c.hk or 0) + (now - last)
        end
        c.hkLast = now
    end
    -- now < last: a bogus reading; ignore it.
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
    local _, sub, _, srcGUID, _, _, _, dstGUID, dstName, dstFlags = getCombatLogInfo()
    if sub ~= "PARTY_KILL" or srcGUID ~= self.playerGUID then return end
    if not dstFlags or band(dstFlags, TYPE_PLAYER) == 0 or band(dstFlags, HOSTILE) == 0 then return end
    if not (dstGUID and dstGUID:find("^Player%-")) then return end
    self:RememberVictim(dstGUID, dstName) -- so the kill popup can name them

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
    -- Read first, so kills since the last reading still belong to the period they happened in.
    readHonorKills(c)

    if c.period ~= key then
        -- Remember the final count of the period that ended, for guildmates who
        -- archived it without our latest numbers.
        local old = self.gdb.members[self:PlayerName()]
        if old and c.period and old.period == c.period then
            c.last = { period = old.period, hk = old.hk, kb = old.kb }
            if self.loginReminded then self:SendLast() end -- at login, SendHello does it
        end
        c.period, c.kb, c.hk, c.paid, c.warned = key, 0, 0, false, {}
    end

    local hk = c.hk or 0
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
