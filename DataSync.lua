-- Blood Tithe: data sync with one partner.
--
-- On login (or the Sync button) every online member answers our hello with a
-- P message that includes how many saved periods they have. After a short wait
-- we pick ONE partner (most history, then highest rank) and exchange only what
-- is missing, in both directions, over private addon messages:
--
--   Q;isReply;digest            "here is what I have": key=resultCount,key=resultCount,...
--   Y;key;ends;quota;killType;label        one saved period (header)
--   Z;key;name,kills,paid,exempt/...       results of that period (chunked)
--   M;periodKey;name,hk,kb,time,version/...  current-period progress of members (chunked)
--   E                           end of data
--
-- Names on the sender's realm are sent without the realm to save space.
-- Merging is safe to repeat: periods are matched by key, results keep the
-- highest kill count, member progress keeps the newest timestamp.
local _, ns = ...
local BT = ns.BT

local SEP = ";"
local MAX_LEN = 240
local MIN_SYNC_VERSION = "0.3.0"
local SELECT_WAIT = 7 -- seconds to collect partners after hello

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function realmOf(name)
    return name:match("%-(.+)$")
end

local function packName(name, myRealm)
    if realmOf(name) == myRealm then return (name:gsub("%-.+$", "")) end
    return name
end

local function unpackName(name, senderRealm)
    if name:find("-", 1, true) then return name end
    return name .. "-" .. senderRealm
end

---------------------------------------------------------------------------
-- Choosing a partner
---------------------------------------------------------------------------
function BT:BeginPeerSelection(manual)
    self.syncCandidates = {}
    self.syncManual = manual or self.syncManual
    if self.selectingPeer then return end
    self.selectingPeer = true
    C_Timer.After(SELECT_WAIT, function()
        self.selectingPeer = false
        self:ChooseSyncPeer()
        self.syncManual = nil
    end)
end

function BT:NoteSyncCandidate(sender, version, historyCount)
    if not self.selectingPeer then return end
    local v = self.ParseVersion(version)
    if not v or v < self.ParseVersion(MIN_SYNC_VERSION) then return end
    local info = self.roster[sender]
    self.syncCandidates[sender] = { hist = historyCount or 0, rank = info and info.rankIndex or 99 }
end

function BT:ChooseSyncPeer()
    local best, bestC
    for name, c in pairs(self.syncCandidates or {}) do
        local better = not best
            or c.hist > bestC.hist
            or (c.hist == bestC.hist and c.rank < bestC.rank)
            or (c.hist == bestC.hist and c.rank == bestC.rank and name < best)
        if better then best, bestC = name, c end
    end
    if not best then
        if self.syncManual then
            self:Print("Nobody online with Blood Tithe " .. MIN_SYNC_VERSION .. " or newer to sync with.")
        end
        return
    end
    self.syncStats = { peer = best, periods = 0, results = 0, members = 0 }
    self:Print(("Syncing with %s..."):format(self:ShortName(best)))
    self:SendSyncRequest(best, false)
end

---------------------------------------------------------------------------
-- Outgoing
---------------------------------------------------------------------------
function BT:HistoryDigest()
    local parts = {}
    for _, h in ipairs(self:History()) do
        parts[#parts + 1] = h.key .. "=" .. count(h.results)
    end
    return table.concat(parts, ",")
end

function BT:SendSyncRequest(target, isReply)
    self:Send(table.concat({ "Q", isReply and 1 or 0, self:HistoryDigest() }, SEP), "WHISPER", target, true)
end

-- Packs items into as few messages as possible: prefix .. item/item/item
function BT:SendChunked(prefix, items, target)
    local line = ""
    for _, item in ipairs(items) do
        if line ~= "" and #prefix + #line + 1 + #item > MAX_LEN then
            self:Send(prefix .. line, "WHISPER", target, true)
            line = ""
        end
        line = line == "" and item or (line .. "/" .. item)
    end
    if line ~= "" then self:Send(prefix .. line, "WHISPER", target, true) end
end

function BT:SendSyncData(target, theirs)
    local myRealm = self:Realm()

    -- Saved periods they are missing or have a different number of results for.
    for _, h in ipairs(self:History()) do
        if theirs[h.key] ~= count(h.results) then
            self:Send(table.concat({ "Y", h.key, h.ends, h.quota, h.killType, h.label }, SEP),
                "WHISPER", target, true)
            local items = {}
            for name, r in pairs(h.results) do
                items[#items + 1] = table.concat({
                    packName(name, myRealm), r.k, r.p and 1 or 0, r.x and 1 or 0 }, ",")
            end
            self:SendChunked("Z" .. SEP .. h.key .. SEP, items, target)
        end
    end

    -- Current-period progress, including members who are offline right now.
    local key = self:GetPeriod()
    local items = {}
    for name, rec in pairs(self.gdb.members) do
        if rec.period == key and name ~= target then
            items[#items + 1] = table.concat({
                packName(name, myRealm), rec.hk, rec.kb, rec.t, rec.v or "" }, ",")
        end
    end
    self:SendChunked("M" .. SEP .. key .. SEP, items, target)
    self:Send("E", "WHISPER", target, true)
end

---------------------------------------------------------------------------
-- Incoming
---------------------------------------------------------------------------
function BT:OnSyncMessage(sender, kind, f)
    local senderRealm = realmOf(sender) or self:Realm()
    local stats = self.syncStats and self.syncStats.peer == sender and self.syncStats or nil

    if kind == "Q" then
        local theirs = {}
        for key, n in (f[3] or ""):gmatch("([^,=]+)=(%d+)") do theirs[key] = tonumber(n) end
        self:SendSyncData(sender, theirs)
        -- First request: ask for what we are missing in return.
        if f[2] == "0" then self:SendSyncRequest(sender, true) end

    elseif kind == "Y" then
        local ends, quota = tonumber(f[3]), tonumber(f[4])
        if f[2] and ends and quota and self.KILLTYPE_LABEL[f[5]] then
            local added = self:ImportPeriod(f[2], ends, quota, f[5], f[6])
            if added and stats then stats.periods = stats.periods + 1 end
        end

    elseif kind == "Z" then
        local h = f[2] and self:FindHistory(f[2])
        if not h then return end
        for name, k, p, x in (f[3] or ""):gmatch("([^,/]+),(%d+),(%d),(%d)") do
            name = unpackName(name, senderRealm)
            k = tonumber(k)
            local r = h.results[name]
            if not r or k > r.k then
                h.results[name] = {
                    k = k,
                    p = h.quota <= 0 or k >= h.quota,
                    x = (x == "1" or (r and r.x)) or nil,
                }
                if stats then stats.results = stats.results + 1 end
            end
        end

    elseif kind == "M" then
        local key = f[2]
        if key ~= self:GetPeriod() then return end
        local me = self:PlayerName()
        for name, hk, kb, t, v in (f[3] or ""):gmatch("([^,/]+),(%d+),(%d+),(%d+),([^,/]*)") do
            name = unpackName(name, senderRealm)
            t = tonumber(t)
            local rec = self.gdb.members[name]
            if name ~= me and (not rec or not rec.t or rec.t < t) then
                self.gdb.members[name] = {
                    period = key, hk = tonumber(hk), kb = tonumber(kb), t = t,
                    v = v ~= "" and v or (rec and rec.v) or nil,
                }
                if stats then stats.members = stats.members + 1 end
            end
        end

    elseif kind == "E" then
        if stats then
            self.syncStats = nil
            if stats.periods + stats.results + stats.members == 0 then
                self:Print(("Sync with %s complete: already up to date."):format(self:ShortName(sender)))
            else
                self:Print(("Sync with %s complete: %d saved periods added, %d results and %d members updated."):format(
                    self:ShortName(sender), stats.periods, stats.results, stats.members))
            end
        end
        self:RefreshUI()
    end
end

-- Adds a finished period received from a guildmate, keeping history sorted
-- by end time and capped at MAX_HISTORY. Returns true if it was new.
function BT:ImportPeriod(key, ends, quota, killType, label)
    if self:FindHistory(key) then return false end
    if ends > GetServerTime() then return false end -- not finished yet
    local h = self:History()
    if #h >= self.MAX_HISTORY and ends <= h[1].ends then return false end -- older than all we keep

    local pos = #h + 1
    for i, e in ipairs(h) do
        if ends < e.ends then pos = i break end
    end
    table.insert(h, pos, {
        key = key, ends = ends, label = label ~= "" and label or key,
        quota = quota, killType = killType, results = {},
    })
    while #h > self.MAX_HISTORY do table.remove(h, 1) end
    return true
end
