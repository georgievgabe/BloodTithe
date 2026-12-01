-- Blood Tithe: minimap button.
-- Left-click: roster. Right-click: guild rules. Drag: move around the minimap.
-- Position and visibility are saved per account in BloodTitheDB.minimap.
local _, ns = ...
local BT = ns.BT

local ICON = "Interface\\Icons\\Ability_Rogue_Rupture"
local button

local function settings()
    BloodTitheDB.minimap = BloodTitheDB.minimap or {}
    local m = BloodTitheDB.minimap
    if m.angle == nil then m.angle = 225 end -- bottom-left of the minimap
    return m
end

local function updatePosition()
    local angle = math.rad(settings().angle)
    local radius = (Minimap:GetWidth() / 2) + 10
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function onDragUpdate()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    settings().angle = math.deg(math.atan2(py - my, px - mx))
    updatePosition()
end

local function showTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cffb00000Blood Tithe|r")
    if BT.gdb then
        local cfg = BT:Config()
        local kills = BT:RecordKills(BT.gdb.members[BT:PlayerName()])
        local paid = cfg.quota > 0 and kills >= cfg.quota
        local r, g, b = 1, 0.38, 0.25
        if paid then r, g, b = 0.25, 1, 0.25 end
        GameTooltip:AddDoubleLine("Your tithe", ("%d / %d%s"):format(kills, cfg.quota, paid and " (paid)" or ""),
            1, 1, 1, r, g, b)

        local _, ends = BT:GetPeriod()
        GameTooltip:AddDoubleLine("Resets in", BT:FormatDuration(ends - GetServerTime()), 1, 1, 1, 1, 1, 1)

        local paidCount, owing = 0, 0
        for _, e in ipairs(BT:BuildEntries()) do
            if e.group == 0 then
                if cfg.quota > 0 and e.kills >= cfg.quota then paidCount = paidCount + 1 else owing = owing + 1 end
            end
        end
        GameTooltip:AddDoubleLine("Guild", ("%d paid, %d owe"):format(paidCount, owing), 1, 1, 1, 0.8, 0.8, 0.8)
    else
        GameTooltip:AddLine("Not in a guild.", 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: roster", 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Right-click: guild rules", 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Drag: move button", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

function BT:InitMinimap()
    if button then return end
    button = CreateFrame("Button", "BloodTitheMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    icon:SetPoint("TOPLEFT", 7, -6)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then BT:ShowSettings() else BT:ToggleUI() end
    end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", onDragUpdate)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", showTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    updatePosition()
    button:SetShown(not settings().hide)
    self:UpdateMinimapIcon()
end

-- Grey with a red tint while you owe; full colour once paid (or exempt).
function BT:UpdateMinimapIcon()
    if not button then return end
    local owed = self:OwedKills()
    if owed and owed > 0 then
        button.icon:SetDesaturated(true)
        button.icon:SetVertexColor(1, 0.45, 0.45)
    else
        button.icon:SetDesaturated(false)
        button.icon:SetVertexColor(1, 1, 1)
    end
end

function BT:ToggleMinimapButton()
    local m = settings()
    m.hide = not m.hide
    if button then button:SetShown(not m.hide) end
    self:Print(m.hide and "Minimap button hidden. Type /tithe minimap to show it again."
        or "Minimap button shown.")
end
