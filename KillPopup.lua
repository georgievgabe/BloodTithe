-- Blood Tithe: kill popup.
-- An alert card in the style of the game's achievement and loot toasts. It
-- slides in at the top of the screen with an icon, the player you killed and a
-- tithe progress bar that fills up, then fades away. Kills in quick succession
-- update the card that is already showing instead of stacking new ones.
-- Hovering keeps it on screen; clicking dismisses it.
-- Enabled state is saved per account in BloodTitheDB.popup.
local _, ns = ...
local BT = ns.BT

local ICON       = "Interface\\Icons\\Ability_Rogue_Rupture"
local PAID_ICON  = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01"
local BASE_Y     = -110   -- distance from the top of the screen
local SLIDE      = 24     -- how far it slides down while appearing
local SLIDE_IN   = 0.25
local HOLD       = 3.5
local HOLD_PAID  = 6
local FADE_OUT   = 0.8
local BAR_FILL   = 0.5
local VICTIM_WINDOW = 5   -- seconds a killing blow stays linked to the next count change

local RED  = { 0.75, 0.08, 0.06 }
local GOLD = { 1.00, 0.78, 0.25 }

local popup

local function settings()
    BloodTitheDB.popup = BloodTitheDB.popup or {}
    return BloodTitheDB.popup
end

local function playSound(key)
    local id = SOUNDKIT and SOUNDKIT[key]
    if id then PlaySound(id) end
end

local function classColored(name, classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if not c then return name end
    return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, name)
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
local function updateSpark(f)
    local min, max = f.bar:GetMinMaxValues()
    local v = f.bar:GetValue()
    f.spark:SetShown(v > min and v < max)
end

local function onUpdate(f, dt)
    f.t = f.t + dt

    -- Progress bar fill (ease out).
    if f.barT < BAR_FILL then
        f.barT = math.min(BAR_FILL, f.barT + dt)
        local p = 1 - (1 - f.barT / BAR_FILL) ^ 3
        f.bar:SetValue(f.barFrom + (f.barTo - f.barFrom) * p)
        updateSpark(f)
    end

    -- Pulsing glow behind the icon when the tithe is paid.
    if f.glow:IsShown() then
        f.glow:SetAlpha(0.55 + 0.35 * math.sin(f.t * 4))
        f.glow:SetRotation(f.t * 0.6)
    end

    -- Stay fully visible while the mouse is over it.
    if f:IsMouseOver() and f.t > SLIDE_IN then f.t = SLIDE_IN end

    local t = f.t
    if t < SLIDE_IN then
        local p = t / SLIDE_IN
        f:SetAlpha(p)
        f:SetPoint("TOP", UIParent, "TOP", 0, BASE_Y + SLIDE * (1 - p) ^ 2)
    elseif t < SLIDE_IN + f.hold then
        f:SetAlpha(1)
        f:SetPoint("TOP", UIParent, "TOP", 0, BASE_Y)
    elseif t < SLIDE_IN + f.hold + FADE_OUT then
        f:SetAlpha(1 - (t - SLIDE_IN - f.hold) / FADE_OUT)
    else
        f:Hide()
    end
end

local function createPopup()
    local f = CreateFrame("Frame", "BloodTitheKillPopup", UIParent,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(300, 74)
    f:SetPoint("TOP", UIParent, "TOP", 0, BASE_Y)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    f:SetBackdropColor(0.07, 0.01, 0.01, 0.94)
    f:EnableMouse(true)
    f:SetScript("OnMouseUp", function(self) self:Hide() end)
    f:Hide()

    -- Rotating star glow, only shown when the tithe is paid.
    f.glow = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.glow:SetTexture("Interface\\Cooldown\\star4")
    f.glow:SetBlendMode("ADD")
    f.glow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
    f.glow:SetSize(110, 110)

    -- Icon with a coloured frame around it.
    f.iconFrame = f:CreateTexture(nil, "BORDER")
    f.iconFrame:SetSize(46, 46)
    f.iconFrame:SetPoint("LEFT", 12, 0)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(42, 42)
    f.icon:SetPoint("CENTER", f.iconFrame)
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.glow:SetPoint("CENTER", f.iconFrame)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", f.iconFrame, "TOPRIGHT", 10, 0)
    f.title:SetPoint("RIGHT", -12, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetShadowOffset(1, -1)

    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
    f.sub:SetPoint("RIGHT", -12, 0)
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWordWrap(false)

    -- Tithe progress bar.
    f.bar = CreateFrame("StatusBar", nil, f)
    f.bar:SetPoint("BOTTOMLEFT", f.iconFrame, "BOTTOMRIGHT", 10, 1)
    f.bar:SetPoint("RIGHT", -14, 0)
    f.bar:SetHeight(13)
    f.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")

    local bg = f.bar:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", -1, 1)
    bg:SetPoint("BOTTOMRIGHT", 1, -1)
    bg:SetColorTexture(0, 0, 0, 0.75)

    f.spark = f.bar:CreateTexture(nil, "OVERLAY")
    f.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    f.spark:SetBlendMode("ADD")
    f.spark:SetSize(14, 30)
    f.spark:SetPoint("CENTER", f.bar:GetStatusBarTexture(), "RIGHT", 0, 0)

    f.barText = f.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.barText:SetPoint("CENTER", 0, 1)

    f:SetScript("OnUpdate", onUpdate)
    popup = f
end

local function setColor(f, c)
    f:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    f.iconFrame:SetColorTexture(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8, 1)
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------
-- Called by tracking when you land a killing blow on an enemy player, so the
-- popup can name them.
function BT:RememberVictim(guid, name)
    if not name then return end
    local classFile = guid and select(2, GetPlayerInfoByGUID(guid))
    self.lastVictim = { text = classColored(self:ShortName(name), classFile), t = GetTime() }
end

function BT:KillPopupEnabled()
    return not settings().disabled
end

-- gained: kills just added; total: kills this period; paidNow: this kill paid the tithe.
function BT:ShowKillPopup(gained, total, quota, paidNow, victimText)
    if not popup then createPopup() end
    local f = popup

    if not victimText then
        local v = self.lastVictim
        if v and GetTime() - v.t <= VICTIM_WINDOW then victimText = v.text end
    end
    self.lastVictim = nil

    local killWord = self.KILLTYPE_LABEL[self:Config().killType]:lower():gsub("s$", "")
    local paid = quota > 0 and total >= quota
    local max = quota > 0 and quota or math.max(total, 1)

    if paidNow then
        f.title:SetText("Tithe Paid!")
        f.title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        f.sub:SetText("The guild thanks you.")
        f.icon:SetTexture(PAID_ICON)
    else
        f.title:SetText(("+%d Tithe"):format(gained))
        f.title:SetTextColor(1, 0.28, 0.22)
        if victimText then
            f.sub:SetText("Slain: " .. victimText)
        else
            f.sub:SetText(("+%d %s%s"):format(gained, killWord, gained == 1 and "" or "s"))
        end
        f.icon:SetTexture(ICON)
    end
    setColor(f, paid and GOLD or RED)
    f.glow:SetShown(paidNow)

    if paid then
        f.bar:SetStatusBarColor(GOLD[1], GOLD[2], GOLD[3])
    else
        f.bar:SetStatusBarColor(0.80, 0.08, 0.06)
    end
    f.barText:SetText(quota > 0 and ("%d / %d"):format(total, quota) or tostring(total))

    -- Fill the bar from where it was (or from before this kill) to the new total.
    local from = f:IsShown() and f.bar:GetValue() or math.max(0, total - gained)
    f.bar:SetMinMaxValues(0, max)
    f.barFrom, f.barTo, f.barT = math.min(from, max), math.min(total, max), 0
    f.bar:SetValue(f.barFrom)
    updateSpark(f)

    -- A card that's already up stays put and restarts its timer.
    if f:IsShown() then
        f.t = math.min(f.t, SLIDE_IN)
    else
        f.t = 0
        f:SetAlpha(0)
    end
    f.hold = paidNow and HOLD_PAID or HOLD
    f:Show()

    if not paidNow then playSound("LOOT_WINDOW_COIN_SOUND") end -- paying generates its own sound
end

function BT:ToggleKillPopup()
    local s = settings()
    s.disabled = not s.disabled
    self:Print(s.disabled and "Kill popup off. Kills show as a short text message instead."
        or "Kill popup on. Type /tithe popup test to preview it.")
end

-- Preview the popup using your current progress, without counting a kill.
function BT:TestKillPopup(paidVariant)
    local quota = self:Config().quota
    local kills = self:RecordKills(self.gdb and self.gdb.members[self:PlayerName()])
    if paidVariant and quota > 0 then
        self:ShowKillPopup(1, quota, quota, true)
    else
        self:ShowKillPopup(1, kills + 1, quota, false,
            classColored("Practice Target", select(2, UnitClass("player"))))
    end
end
