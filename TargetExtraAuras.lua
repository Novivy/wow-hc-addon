-- 1.14 only. The server lists the target's auras that got no 1.12 aura slot (32 buffs / 16 debuffs
-- full, raid bosses mostly) and HermesProxy shows them in the target's 1.14 aura slots 48+, so
-- UnitAura("target") returns more auras than the default target frame draws (MAX_TARGET_BUFFS 32,
-- MAX_TARGET_DEBUFFS 16). After every target aura update, draw the rest on our own buttons. Up to
-- 80 buffs and 80 debuffs on any target (same cap as the player's own frame).
-- Blizzard draws two blocks (friendly target: buffs then debuffs, any other: debuffs then buffs).
-- The extras of the first block go right under it and Blizzard's second block is moved under them
-- (its button 1 only: the rest of the block is chained to it), then the extras of the second block
-- go under that. Blizzard's globals are never written; button 1 is re-anchored after each of its
-- own updates (no secure code reads it).
-- Must stay Lua 5.0 parseable (the 1.12 client loads this file too): no % and no # operators.
if RETAIL ~= 1 or not UnitAura or not TargetFrame or not hooksecurefunc then
    return
end

local SIZE = 17      -- Blizzard's small target aura
local SPACING = 3
local PER_ROW = 6    -- same width as Blizzard's aura rows (AURA_ROW_WIDTH 122)

local BUFFS = { filter = "HELPFUL", prefix = "TargetFrameBuff", blizzMax = MAX_TARGET_BUFFS or 32, last = 80, harmful = false }
local DEBUFFS = { filter = "HARMFUL", prefix = "TargetFrameDebuff", blizzMax = MAX_TARGET_DEBUFFS or 16, last = 80, harmful = true }

local function OnEnter(self)
    if not self.auraIndex then
        return
    end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT", 15, -25)
    GameTooltip:SetUnitAura("target", self.auraIndex, self.filter)
end

local function OnLeave()
    GameTooltip:Hide()
end

local function NewHolder(name)
    local h = CreateFrame("Frame", name, TargetFrame)
    h:SetWidth(PER_ROW * (SIZE + SPACING))
    h:SetHeight(SIZE)
    h:Hide()
    h.buttons = {}
    return h
end

local holders = { NewHolder("WhcTargetExtraAuras1"), NewHolder("WhcTargetExtraAuras2") }

local function GetButton(h, n)
    local b = h.buttons[n]
    if b then
        return b
    end
    b = CreateFrame("Button", h:GetName() .. "Aura" .. n, h)
    b:SetWidth(SIZE)
    b:SetHeight(SIZE)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b)
    b.cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cooldown:SetAllPoints(b)
    b.cooldown:SetReverse(true)
    if b.cooldown.SetHideCountdownNumbers then
        b.cooldown:SetHideCountdownNumbers(true)
    end
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 2, 0)
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetTexture("Interface\\Buttons\\UI-Debuff-Overlays")
    b.border:SetTexCoord(0.296875, 0.5703125, 0, 0.515625)
    b.border:SetWidth(SIZE + 2)
    b.border:SetHeight(SIZE + 2)
    b.border:SetPoint("CENTER", b, "CENTER", 0, 0)
    b:EnableMouse(true)
    b:SetScript("OnEnter", OnEnter)
    b:SetScript("OnLeave", OnLeave)
    h.buttons[n] = b
    return b
end

-- Fills holder h with the auras of kind past Blizzard's cap, returns how many
local function Fill(h, kind)
    local shown = 0
    for i = kind.blizzMax + 1, kind.last do
        local name, icon, count, debuffType, duration, expirationTime = UnitAura("target", i, kind.filter)
        if not name then
            break
        end
        local b = GetButton(h, shown + 1)
        b.auraIndex = i
        b.filter = kind.filter
        b.icon:SetTexture(icon)
        if count and count > 1 then
            b.count:SetText(count)
            b.count:Show()
        else
            b.count:Hide()
        end
        if duration and duration > 0 and expirationTime then
            b.cooldown:SetCooldown(expirationTime - duration, duration)
            b.cooldown:Show()
        else
            b.cooldown:Hide()
        end
        if kind.harmful then
            local color = DebuffTypeColor and (DebuffTypeColor[debuffType or "none"] or DebuffTypeColor["none"])
            if color then
                b.border:SetVertexColor(color.r, color.g, color.b)
            else
                b.border:SetVertexColor(0.8, 0, 0)
            end
            b.border:Show()
        else
            b.border:Hide()
        end
        local col = mod(shown, PER_ROW)
        local row = floor(shown / PER_ROW)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", h, "TOPLEFT", col * (SIZE + SPACING), -row * (SIZE + SPACING))
        b:Show()
        shown = shown + 1
    end

    local n = shown + 1
    while h.buttons[n] do
        h.buttons[n]:Hide()
        h.buttons[n].auraIndex = nil
        n = n + 1
    end

    if shown == 0 then
        h:Hide()
    else
        local rows = floor((shown + PER_ROW - 1) / PER_ROW)
        h:SetHeight(rows * (SIZE + SPACING) - SPACING)
    end
    return shown
end

-- Lowest shown Blizzard button of one block (by screen position, read before anything is moved)
local function LowestButton(kind)
    local lowest, lowestBottom
    for i = 1, kind.blizzMax do
        local b = _G[kind.prefix .. i]
        if not b then
            break
        end
        if b:IsShown() then
            local bottom = b:GetBottom()
            if bottom and (not lowestBottom or bottom < lowestBottom) then
                lowest = b
                lowestBottom = bottom
            end
        end
    end
    return lowest
end

local function PlaceUnder(h, anchor)
    h:ClearAllPoints()
    if anchor then
        h:SetPoint("TOP", anchor, "BOTTOM", 0, -SPACING)
    else
        h:SetPoint("TOP", TargetFrame, "BOTTOM", 0, 0)
    end
    h:SetPoint("LEFT", TargetFrame, "LEFT", 5, 0)
    h:Show()
end

local function UpdateTargetExtraAuras()
    if not UnitExists("target") then
        holders[1]:Hide()
        holders[2]:Hide()
        return
    end

    -- same block order as Blizzard
    local first, second = DEBUFFS, BUFFS
    if UnitIsFriend("player", "target") then
        first, second = BUFFS, DEBUFFS
    end

    -- the anchors are found before the second block moves; holders anchor to the buttons themselves,
    -- so they follow when the block moves
    local firstLowest = LowestButton(first)
    local secondLowest = LowestButton(second)

    local n1 = Fill(holders[1], first)
    local n2 = Fill(holders[2], second)

    if n1 > 0 then
        PlaceUnder(holders[1], firstLowest)
        local secondStart = _G[second.prefix .. "1"]
        if secondStart and secondStart:IsShown() then
            secondStart:ClearAllPoints()
            secondStart:SetPoint("TOPLEFT", holders[1], "BOTTOMLEFT", 0, -SPACING)
        end
    end
    if n2 > 0 then
        -- nothing of the second kind from Blizzard (cannot happen past its cap): under the first extras
        PlaceUnder(holders[2], secondLowest or (n1 > 0 and holders[1]) or firstLowest)
    end
end

if TargetFrame_UpdateAuras then
    hooksecurefunc("TargetFrame_UpdateAuras", function(self)
        if self == TargetFrame then
            UpdateTargetExtraAuras()
        end
    end)
elseif TargetFrame.UpdateAuras then
    hooksecurefunc(TargetFrame, "UpdateAuras", UpdateTargetExtraAuras)
else
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_TARGET_CHANGED")
    events:RegisterEvent("UNIT_AURA")
    events:SetScript("OnEvent", function(self, event, unit)
        if event == "PLAYER_TARGET_CHANGED" or unit == "target" then
            UpdateTargetExtraAuras()
        end
    end)
end
