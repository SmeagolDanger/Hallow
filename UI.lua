-- Hallow: the lamp, the seal light and the queue of click-to-cast chips.
--
-- Layout (default, growing right), sitting just above the chat box:
--
--            [seal]
--   [ LAMP ] Thrall            [i] Jaina   [i] You   +2
--            Might  3m
--
-- The lamp is the next cast: click it (or its key binding) to cast exactly
-- what it shows. The chips are the rest of the queue, one per target. When
-- nothing is needed the lamp shows Hallow's lantern, greyed out. Drag the lamp
-- to move everything (unless locked); hover it for the settings gear.
--
-- Every button is a secure action button, so spell/target/visibility can only
-- change out of combat. Just before combat starts (PLAYER_REGEN_DISABLED) the
-- lamp and seal are shown so they can still light up mid-fight; during combat
-- only textures, text and alpha change.
local ADDON, ns = ...
local H = ns
local UI = {}
H.UI = UI

local LAMP = 36          -- lamp icon size
local CHIP = 24          -- chip icon size
local CHIP_W = 104       -- chip icon + name
local CAPTION_W = 110    -- text beside the lamp
local SEAL = 26
local GAP = 6
local MAX_CHIPS = 10
local MEDIA = "Interface\\AddOns\\Hallow\\Media\\"
local IDLE_ICON = MEDIA .. "Lamp"
local GEAR_ICON = MEDIA .. "Gear"
local SEAL_ICON = 132325 -- Seal of Righteousness

local floor, max, min, format = math.floor, math.max, math.min, string.format

------------------------------------------------------------------------
-- Text helpers
------------------------------------------------------------------------

local function ClassColor(class)
    local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
    local c = class and colors and colors[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function Colored(text, class)
    local r, g, b = ClassColor(class)
    return format("|cff%02x%02x%02x%s|r", floor(r * 255), floor(g * 255), floor(b * 255), text or "?")
end

local function ClassLabel(class)
    local n = LOCALIZED_CLASS_NAMES_MALE and class and LOCALIZED_CLASS_NAMES_MALE[class]
    if n then return n end
    if not class then return "?" end
    return class:sub(1, 1) .. class:sub(2):lower()
end

function UI.FormatTime(sec)
    sec = max(0, sec or 0)
    if sec >= 3600 then return format("%dh", floor(sec / 3600)) end
    if sec >= 60 then return format("%dm", floor(sec / 60)) end
    return format("%ds", floor(sec))
end
local FormatTime = UI.FormatTime

-- "Might", "Greater Wisdom", "Devotion Aura"...
function UI.ShortSpell(a)
    if a.key and ns.BLESSINGS[a.key] then
        return (a.greater and "Greater " or "") .. ns.BLESSINGS[a.key].label
    end
    return a.spell or "?"
end

-- "Thrall", "You", "Mage x5" (class coloured)
function UI.WhoText(a)
    if a.covers and #a.covers > 1 then return Colored(ClassLabel(a.class) .. " x" .. #a.covers, a.class) end
    if a.isPlayer then return Colored("You", "PALADIN") end
    return Colored(a.name, a.class)
end

------------------------------------------------------------------------
-- Building blocks
------------------------------------------------------------------------

local function AddGlow(btn, size)
    local glow = btn:CreateTexture(nil, "OVERLAY")
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetBlendMode("ADD")
    glow:SetPoint("CENTER", btn, "CENTER", 0, 0)
    glow:SetSize(size * 1.9, size * 1.9)
    glow:SetVertexColor(1, 0.82, 0.25)
    glow:Hide()
    local ag = glow:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(0.25)
    a:SetToAlpha(1)
    a:SetDuration(0.7)
    if a.SetSmoothing then a:SetSmoothing("IN_OUT") end
    btn.glow, btn.glowAnim = glow, ag
end

-- on: show the glow; pulse: animate it (otherwise a steady glow)
local function SetGlow(btn, on, pulse)
    local glow, anim = btn.glow, btn.glowAnim
    if not on then
        if glow:IsShown() then anim:Stop(); glow:Hide() end
        return
    end
    if not glow:IsShown() then glow:Show() end
    if pulse then
        if not anim:IsPlaying() then anim:Play() end
    else
        if anim:IsPlaying() then anim:Stop() end
        glow:SetAlpha(0.7)
    end
end
UI.SetGlow = SetGlow

local function Text(parent, template, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", template)
    if width then fs:SetWidth(width) end
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function MakeButton(name, parent, size)
    local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
    b:SetSize(size, size)
    b:RegisterForClicks("AnyUp", "AnyDown")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0, 0, 0, 0.85)
    bg:SetPoint("TOPLEFT", -1, 1)
    bg:SetPoint("BOTTOMRIGHT", 1, -1)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.icon = icon

    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.18)

    local timer = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    timer:SetPoint("BOTTOM", b, "BOTTOM", 0, 1)
    b.timer = timer

    AddGlow(b, size)
    return b
end

-- Point a secure button at an action (or clear it). Out of combat only.
local function Arm(b, action)
    if action and action.spell and not action.demo then
        b:SetAttribute("type1", "spell")
        b:SetAttribute("spell1", action.spell)
        b:SetAttribute("unit1", action.unit or "player")
    else
        b:SetAttribute("type1", nil)
        b:SetAttribute("spell1", nil)
        b:SetAttribute("unit1", nil)
    end
end

UI.Arm, UI.Text, UI.Colored, UI.ClassColor, UI.AddGlow = Arm, Text, Colored, ClassColor, AddGlow

local function SetTimer(fs, expires, now)
    if expires and expires > 0 then
        local left = expires - now
        fs:SetText(FormatTime(left))
        if left < 60 then fs:SetTextColor(1, 0.3, 0.3) else fs:SetTextColor(1, 0.9, 0.3) end
    else
        fs:SetText("")
    end
end

------------------------------------------------------------------------
-- Tooltips
------------------------------------------------------------------------

local function BlessingSummary(u, now)
    if not u.scanned then return "|cff888888not checked yet|r" end
    local parts = {}
    for _, key in ipairs(ns.BLESSING_TYPES) do
        for _, b in ipairs((u.blessings and u.blessings[key]) or {}) do
            local who = b.mine and "you" or (b.source or "other")
            local t = (b.expires > 0) and (", " .. FormatTime(b.expires - now)) or ""
            parts[#parts + 1] = format("%s%s (%s%s)", b.greater and "Greater " or "", ns.BLESSINGS[key].label, who, t)
        end
    end
    if #parts == 0 then return "|cffff6060none|r" end
    return table.concat(parts, ", ")
end

UI.BlessingSummary = BlessingSummary

local function Headline(a, now)
    if a.what == "aura" then return "You have no aura on." end
    if a.what == "rez" then return Colored(a.name, a.class) .. " is dead." end
    if a.what == "rf" then
        if a.expires and a.expires > 0 then return "Righteous Fury ends in " .. FormatTime(a.expires - now) .. "." end
        return "Righteous Fury is off."
    end
    local who = a.isPlayer and "you" or Colored(a.name, a.class)
    if a.covers and #a.covers > 1 then
        local verb = (a.kind == "refresh") and "Renews" or "Covers"
        return verb .. " every " .. ClassLabel(a.class) .. ": " .. table.concat(a.covers, ", ")
    end
    if a.kind == "refresh" then
        return format("Yours on %s ends in %s.", who, FormatTime((a.expires or now) - now))
    end
    return "Missing on " .. who .. "."
end

local function Hints(tt, isLamp, action)
    tt:AddLine(" ")
    local right = (action and H.IsDismissable(action.snoozeId))
        and "Right-click: stop reminding me until I cast it again."
        or "Right-click: snooze 15 min."
    if isLamp then
        local key = GetBindingKey and GetBindingKey("CLICK HallowLamp:LeftButton")
        if key then
            tt:AddLine("Click or press " .. key .. " to cast it. " .. right, 0.6, 0.6, 0.6, true)
        else
            tt:AddLine("Click to cast it. " .. right, 0.6, 0.6, 0.6, true)
            tt:AddLine("Tip: bind a key in Key Bindings > AddOns > Hallow.", 0.6, 0.6, 0.6, true)
        end
    else
        tt:AddLine("Click to cast. " .. right, 0.6, 0.6, 0.6, true)
    end
    if isLamp and not HallowDB.locked then
        tt:AddLine("Drag to move. Hover for the gear to open settings.", 0.6, 0.6, 0.6, true)
    end
    if InCombatLockdown() then
        tt:AddLine("In combat: suggestions update when combat ends.", 0.6, 0.6, 0.6, true)
    end
end

function UI.ShowActionTooltip(b)
    local a = b.action
    if not a or b:GetAlpha() < 0.05 then return end
    local now = GetTime()
    local tt = GameTooltip
    tt:SetOwner(b, "ANCHOR_TOP")
    if a.demo then
        tt:AddLine("Hallow", 1, 0.82, 0)
        tt:AddLine("Sample button for the layout preview. Drag the lamp to move everything.", 1, 1, 1, true)
        tt:Show()
        return
    end
    tt:AddLine(a.spell or "?", 1, 0.82, 0)
    tt:AddLine(Headline(a, now), 1, 1, 1, true)
    local u = a.guid and H.units[a.guid]
    if u and a.what ~= "oath" and a.what ~= "rez" and not (a.covers and #a.covers > 1) then
        tt:AddLine("Has: " .. BlessingSummary(u, now), 0.8, 0.8, 0.8, true)
    end
    if not H.InRange(a.spell, a.unit) then tt:AddLine("Out of range.", 1, 0.3, 0.3) end
    Hints(tt, b == UI.lamp, a)
    tt:Show()
end

function UI.ShowLampTooltip(b)
    if b:GetAlpha() < 0.05 then return end
    local now = GetTime()
    local tt = GameTooltip
    if b.action and b.action.demo then
        UI.ShowActionTooltip(b)
        return
    end
    if b.action then
        UI.ShowActionTooltip(b)
        tt:AddLine(" ")
    else
        tt:SetOwner(b, "ANCHOR_TOP")
        tt:AddLine("Hallow", 1, 0.82, 0)
        tt:AddLine("All your buffs are up.", 0.4, 1, 0.4)
        Hints(tt, true)
        tt:AddLine(" ")
    end
    local list = {}
    for _, u in pairs(H.units) do list[#list + 1] = u end
    if #list > 1 then
        table.sort(list, function(x, y) return (x.name or "") < (y.name or "") end)
        for _, u in ipairs(list) do
            local r, g, bl = ClassColor(u.class)
            local status = BlessingSummary(u, now)
            if u.scanned and not H.Eligible(u) then status = status .. " |cff888888(away)|r" end
            tt:AddDoubleLine(u.isPlayer and "You" or (u.name or "?"), status, r, g, bl, 0.85, 0.85, 0.85)
        end
    end
    if H.UsesGreater() then
        local n = H.Reagents()
        local low = n <= (HallowDB.reagentWarn or 0)
        tt:AddDoubleLine("Symbol of Kings", tostring(n), 0.7, 0.7, 0.7, low and 1 or 1, low and 0.35 or 1, low and 0.3 or 1)
    end
    tt:AddLine("/hallow for options", 0.5, 0.5, 0.5)
    tt:Show()
end

local function ShowSealTooltip(self)
    if self:GetAlpha() < 0.05 then return end
    local tt = GameTooltip
    tt:SetOwner(self, "ANCHOR_TOP")
    tt:AddLine(self.spell or "Seal", 1, 0.82, 0)
    local now = GetTime()
    local state, exp = H.SealState(now)
    local lines = {
        active = "Seal is up" .. ((exp and exp > 0) and (" for " .. FormatTime(exp - now)) or "") .. ".",
        missing = "No seal on. This lights up in combat, or when you target an enemy.",
        unknown = "Can't see your buffs right now (combat restrictions).",
    }
    tt:AddLine(lines[state] or "", 1, 1, 1, true)
    tt:AddLine("Click to cast " .. (self.spell or "your seal") .. ".", 0.6, 0.6, 0.6, true)
    tt:Show()
end

------------------------------------------------------------------------
-- Frames
------------------------------------------------------------------------

-- Default spot: just above the chat box. Computed in screen coordinates and
-- anchored to UIParent, so ChatFrame1 never gets tied to a secure frame.
function UI.ApplyPosition()
    if InCombatLockdown() then return end
    local lamp, db = UI.lamp, HallowDB
    lamp:SetScale(db.scale or 1)
    lamp:ClearAllPoints()
    local p = db.point
    if p and p[2] == "UIParent" then
        lamp:SetPoint(p[1], UIParent, p[3], p[4], p[5])
        return
    end
    local cf = ChatFrame1
    local left, top = cf and cf:GetLeft(), cf and cf:GetTop()
    local cs, ls = cf and cf:GetEffectiveScale(), lamp:GetEffectiveScale()
    if left and top and cs and ls and ls > 0 then
        local s = cs / ls
        lamp:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", floor(left * s + 0.5), floor(top * s + 0.5) + 40)
    else
        lamp:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 40, 300)
    end
end

local function OnRightClick(b, button, down)
    if button == "RightButton" and not down and b.action and not b.action.demo then
        H.Snooze(b.action.snoozeId)
        b.icon:SetDesaturated(true)
        b:SetAlpha(0.4)
    end
end

function UI.Create()
    if UI.lamp then return end
    local lamp = MakeButton("HallowLamp", UIParent, LAMP)
    UI.lamp = lamp
    lamp:SetClampedToScreen(true)
    lamp:SetMovable(true)
    lamp:RegisterForDrag("LeftButton")
    if lamp.SetDontSavePosition then lamp:SetDontSavePosition(true) end
    -- Drag to move (unless locked). The button is disarmed while dragging so
    -- letting go doesn't cast; the next update re-arms it.
    lamp:SetScript("OnDragStart", function(self)
        if HallowDB.locked or InCombatLockdown() then return end
        self.moving = true
        Arm(self, nil)
        GameTooltip:Hide()
        self:StartMoving()
    end)
    lamp:SetScript("OnDragStop", function(self)
        if not self.moving then return end      -- the client fires this even if we refused to move
        self.moving = false
        self:StopMovingOrSizing()
        local p1, _, p3, x, y = self:GetPoint(1)
        if p1 then
            HallowDB.point = { p1, "UIParent", p3, floor((x or 0) + 0.5), floor((y or 0) + 0.5) }
        end
        if self.SetUserPlaced then self:SetUserPlaced(false) end
        UI.ApplyPosition()
        UI.pending = true
    end)
    lamp:SetScript("OnEnter", UI.ShowLampTooltip)
    lamp:SetScript("OnLeave", function() GameTooltip:Hide() end)
    lamp:HookScript("OnClick", OnRightClick)

    -- Settings gear: appears in the lamp's corner while the mouse is over it.
    local gear = CreateFrame("Button", "HallowGearButton", lamp)
    gear:SetSize(16, 16)
    gear:SetPoint("TOPLEFT", lamp, "TOPLEFT", -5, 5)
    gear:SetFrameLevel(lamp:GetFrameLevel() + 10)
    local gt = gear:CreateTexture(nil, "ARTWORK")
    gt:SetAllPoints()
    gt:SetTexture(GEAR_ICON)
    gear.icon = gt
    gear:Hide()
    gear:SetScript("OnClick", function() if H.Options then H.Options.Open() end end)
    gear:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(1, 0.85, 0.4)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Hallow settings", 1, 0.82, 0)
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function(self)
        self.icon:SetVertexColor(1, 1, 1)
        GameTooltip:Hide()
    end)
    gear:SetScript("OnUpdate", function(self)
        if not (lamp:IsMouseOver() or self:IsMouseOver()) then self:Hide() end
    end)
    lamp:HookScript("OnEnter", function(self)
        if self:GetAlpha() >= 0.05 then gear:Show() end
    end)
    UI.gear = gear

    lamp.badge = lamp:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    lamp.badge:SetPoint("TOPRIGHT", lamp, "TOPRIGHT", -1, -2)
    lamp.who = Text(lamp, "GameFontHighlightSmallLeft", CAPTION_W)
    lamp.who:SetPoint("TOPLEFT", lamp, "TOPRIGHT", GAP, -4)
    lamp.what = Text(lamp, "GameFontDisableSmall", CAPTION_W)
    lamp.what:SetPoint("TOPLEFT", lamp.who, "BOTTOMLEFT", 0, -3)

    -- Symbol of Kings badge under the lamp, shown when you're running low.
    local reagent = CreateFrame("Frame", nil, lamp)
    reagent:SetSize(44, 14)
    reagent:SetPoint("TOP", lamp, "BOTTOM", 0, -2)
    reagent.icon = reagent:CreateTexture(nil, "ARTWORK")
    reagent.icon:SetSize(13, 13)
    reagent.icon:SetPoint("LEFT")
    reagent.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    reagent.text = reagent:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    reagent.text:SetPoint("LEFT", reagent.icon, "RIGHT", 3, 0)
    reagent:Hide()
    lamp.reagent = reagent

    local unlocked = lamp:CreateTexture(nil, "OVERLAY")
    unlocked:SetPoint("TOPLEFT", -3, 3)
    unlocked:SetPoint("BOTTOMRIGHT", 3, -3)
    unlocked:SetColorTexture(0.2, 1, 0.2, 0.35)
    unlocked:Hide()
    lamp.unlocked = unlocked

    -- The seal sits above the lamp. Parented to UIParent so it can show
    -- while the lamp itself is hidden (idle opacity 0).
    local seal = MakeButton("HallowSealButton", UIParent, SEAL)
    UI.seal = seal
    seal:SetScale(1)
    seal.icon:SetTexture(SEAL_ICON)
    seal:SetScript("OnEnter", ShowSealTooltip)
    seal:SetScript("OnLeave", function() GameTooltip:Hide() end)
    seal:Hide()

    UI.chips = {}
    for i = 1, MAX_CHIPS do
        local b = MakeButton("HallowButton" .. i, lamp, CHIP)
        b.name = Text(b, "GameFontHighlightSmallLeft", CHIP_W - CHIP - 4)
        b.name:SetPoint("LEFT", b, "RIGHT", 4, 0)
        b:SetHitRectInsets(0, -(CHIP_W - CHIP - 2), 0, 0)   -- the name is clickable too
        b:Hide()
        b:SetScript("OnEnter", UI.ShowActionTooltip)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:HookScript("OnClick", OnRightClick)
        UI.chips[i] = b
    end
    UI.buttons = UI.chips    -- older name, used by tests

    UI.more = Text(lamp, "GameFontDisableSmall")

    UI.ApplyPosition()
    UI.pending = true
end

-- Where chip i goes (i can be one past the last chip, for the "+N" text).
local function ChipPoint(i, grow, sealReserved)
    if grow == "LEFT" then
        return "LEFT", "LEFT", -i * (CHIP_W + GAP), 0
    elseif grow == "UP" then
        local base = sealReserved and (SEAL + GAP) or 0
        return "BOTTOMLEFT", "TOPLEFT", (LAMP - CHIP) / 2, base + GAP + (i - 1) * (CHIP + GAP)
    end
    return "LEFT", "RIGHT", GAP + CAPTION_W + GAP + (i - 1) * (CHIP_W + GAP), 0
end

-- Lamp gets the first action in range (else the first); chips get the rest.
function UI.Split(list)
    local topIndex = 0
    for i, a in ipairs(list) do
        if H.InRange(a.spell, a.unit) then topIndex = i; break end
    end
    if topIndex == 0 and #list > 0 then topIndex = 1 end
    local rest = {}
    for i, a in ipairs(list) do
        if i ~= topIndex then rest[#rest + 1] = a end
    end
    return list[topIndex], rest, topIndex
end

function UI.PickTop(list)
    local top, _, i = UI.Split(list)
    return top, i
end

function UI.Previewing()
    return UI.previewUntil ~= nil and GetTime() < UI.previewUntil
end

-- Show sample chips for a few seconds so the layout can be seen and placed.
function UI.StartPreview(seconds)
    UI.previewUntil = GetTime() + (seconds or 15)
    UI.pending = true
    H.changed = true
end

local function DemoList()
    local out = {}
    local samples = {
        { key = "MIGHT", name = "Warrior", class = "WARRIOR" },
        { key = "WISDOM", name = "Mage", class = "MAGE" },
        { key = "WISDOM", name = "Priest", class = "PRIEST" },
    }
    for _, s in ipairs(samples) do
        out[#out + 1] = { demo = true, kind = "missing", key = s.key, name = s.name, class = s.class,
            spell = (H.known[s.key] and H.known[s.key].single) or ("Blessing of " .. ns.BLESSINGS[s.key].label) }
    end
    return out
end

-- Re-arm every secure button. Out of combat only.
function UI.Render(list)
    if not UI.lamp then return end
    if InCombatLockdown() then UI.pending = true; return end
    UI.pending = false
    local db = HallowDB
    local grow = db.grow or "RIGHT"
    local maxChips = min(max(db.maxButtons or 4, 0), MAX_CHIPS)
    local preview = UI.Previewing()
    if preview and #list == 0 then list = DemoList() end
    UI.count = (list[1] and list[1].demo) and 0 or #list

    local lamp = UI.lamp
    if not lamp.moving then UI.ApplyPosition() end
    local top, rest = UI.Split(list)
    lamp.action = top
    if not lamp.moving then Arm(lamp, top) end
    lamp.unlocked:SetShown(preview)
    lamp.icon:SetTexture((top and H.SpellIcon(top.spell)) or IDLE_ICON)

    local seal = UI.seal
    -- The seal bar beside the player frame replaces this button when it's on.
    local bar = H.UnitFrames and H.UnitFrames.SealBarEnabled and H.UnitFrames.SealBarEnabled()
    seal.enabled = (db.seal ~= false) and H.knowsAnySeal and not bar or false
    if seal.enabled then
        local spell = H.SealSpell()
        seal.spell = spell
        Arm(seal, { spell = spell, unit = "player" })
        seal.icon:SetTexture(H.SpellIcon(spell) or SEAL_ICON)
        seal:SetScale(db.scale or 1)
        seal:ClearAllPoints()
        seal:SetPoint("BOTTOM", lamp, "TOP", 0, GAP)
    else
        Arm(seal, nil)
        seal:Hide()
    end

    local shown = 0
    for i = 1, MAX_CHIPS do
        local b = UI.chips[i]
        local a = (i <= maxChips) and rest[i] or nil
        if a then
            shown = i
            b.action = a
            Arm(b, a)
            b.icon:SetTexture(H.SpellIcon(a.spell) or IDLE_ICON)
            b.icon:SetDesaturated(false)
            b:SetAlpha(1)
            b.name:SetText(UI.WhoText(a))
            b:ClearAllPoints()
            local p, rp, x, y = ChipPoint(i, grow, seal.enabled)
            b:SetPoint(p, lamp, rp, x, y)
            b:Show()
        else
            b.action = nil
            Arm(b, nil)
            b:Hide()
        end
    end

    local hidden = #rest - shown
    UI.more:ClearAllPoints()
    if hidden > 0 then
        local p, rp, x, y = ChipPoint(shown + 1, grow, seal.enabled)
        UI.more:SetPoint(p, lamp, rp, x, y)
        UI.more:SetText("+" .. hidden)
    else
        UI.more:SetText("")
    end
    UI.UpdateVisuals(GetTime())
end

-- Swap in fresh action tables (same layout) without touching secure attributes.
function UI.Rebind(list)
    if not UI.lamp or UI.Previewing() then return end
    local top, rest = UI.Split(list)
    if UI.lamp.action and top then UI.lamp.action = top end
    for i = 1, MAX_CHIPS do
        local b = UI.chips[i]
        if b.action and rest[i] then b.action = rest[i] end
    end
end

-- Call from PLAYER_REGEN_DISABLED, which fires just before combat lockdown:
-- the last chance to show secure frames so they can light up mid-fight.
function UI.PrepareCombat()
    UI.combat = true
    if not UI.lamp or InCombatLockdown() then return end
    UI.lamp:Show()
    if UI.seal.enabled then UI.seal:Show() end
end

function UI.EndCombat()
    UI.combat = false
end

-- Symbol of Kings: badge under the lamp when low, and one chat note each
-- time you drop to the warning level (and again at 0).
function UI.UpdateReagents()
    local badge = UI.lamp.reagent
    local warnAt = HallowDB.reagentWarn or 0
    if not H.UsesGreater() or warnAt <= 0 then
        if badge:IsShown() then badge:Hide() end
        UI.lastReagents = nil
        return
    end
    local n = H.Reagents()
    if n <= warnAt then
        if not badge.icon:GetTexture() then
            badge.icon:SetTexture(H.Safe(H.Call(C_Item and C_Item.GetItemIconByID, ns.SYMBOL_OF_KINGS)) or ns.SYMBOL_OF_KINGS_ICON)
        end
        badge.text:SetText(tostring(n))
        if n == 0 then badge.text:SetTextColor(1, 0.3, 0.3) else badge.text:SetTextColor(1, 0.82, 0) end
        if not badge:IsShown() then badge:Show() end
    elseif badge:IsShown() then
        badge:Hide()
    end
    local last = UI.lastReagents
    if last and n < last then
        if n == 0 then
            H.Print("out of Symbol of Kings. Greater Blessings are paused until you restock.")
        elseif last > warnAt and n <= warnAt then
            H.Print(string.format("Symbol of Kings is running low: %d left.", n))
        end
    end
    UI.lastReagents = n
end

local function PlayAlert()
    local kit = SOUNDKIT and (SOUNDKIT.ALARM_CLOCK_WARNING_3 or SOUNDKIT.RAID_WARNING)
    if kit then pcall(PlaySound, kit, "Master") end
end

-- Show/hide the lamp and seal. Out of combat only.
local function UpdateShown(lampVisible, sealVisible)
    if InCombatLockdown() then return end
    local lamp, seal = UI.lamp, UI.seal
    if lampVisible ~= lamp:IsShown() then lamp:SetShown(lampVisible) end
    if sealVisible ~= seal:IsShown() then seal:SetShown(sealVisible) end
end

-- Cosmetic refresh: timers, range tint, glows, captions. Safe in combat.
function UI.UpdateVisuals(now)
    if not UI.lamp then return end
    local db = HallowDB
    local preview = UI.Previewing()
    local fighting = UI.combat or InCombatLockdown()

    for i = 1, MAX_CHIPS do
        local b = UI.chips[i]
        local a = b.action
        if a and b:IsShown() then
            local snoozed = a.snoozeId and H.snooze[a.snoozeId] and H.snooze[a.snoozeId] > now
            SetTimer(b.timer, a.expires, now)
            local inRange = a.demo or H.InRange(a.spell, a.unit)
            b.icon:SetVertexColor(1, inRange and 1 or 0.35, inRange and 1 or 0.35)
            b.name:SetAlpha(inRange and 1 or 0.5)
            b.icon:SetDesaturated(snoozed and true or false)
            b:SetAlpha(snoozed and 0.4 or 1)
        end
    end

    local lamp = UI.lamp
    local top = lamp.action
    local topSnoozed = top and top.snoozeId and H.snooze[top.snoozeId] and H.snooze[top.snoozeId] > now
    local lit = top ~= nil and not topSnoozed and not top.demo

    local sealOn = UI.seal.enabled
    local sealLit = false
    if sealOn then
        local state, exp = H.SealState(now)
        sealLit = state == "missing" and H.SealWanted(now)
        local seal = UI.seal
        if state == "active" then SetTimer(seal.timer, exp, now)
        else
            seal.timer:SetText(state == "unknown" and "?" or "")
            seal.timer:SetTextColor(0.7, 0.7, 0.7)
        end
        seal.icon:SetDesaturated(not sealLit)
        seal:SetAlpha(sealLit and 1 or 0.35)
        SetGlow(seal, sealLit, true)
    end

    if top then
        local inRange = top.demo or H.InRange(top.spell, top.unit)
        lamp.icon:SetDesaturated(topSnoozed and true or false)
        lamp.icon:SetVertexColor(1, inRange and 1 or 0.35, inRange and 1 or 0.35)
        lamp.who:SetText(UI.WhoText(top))
        local what = UI.ShortSpell(top)
        if top.greater and not top.demo then what = what .. "  |cff9d9d9d(" .. H.Reagents() .. " symbols)|r" end
        if top.expires and top.expires > 0 then what = what .. "  " .. FormatTime(top.expires - now) end
        if not inRange then what = what .. "  |cffff5050(far)|r" end
        lamp.what:SetText(what)
        SetTimer(lamp.timer, top.expires, now)
    else
        lamp.icon:SetDesaturated(true)
        lamp.icon:SetVertexColor(1, 1, 1)
        lamp.who:SetText("")
        lamp.what:SetText("")
        lamp.timer:SetText("")
    end
    if top and top.demo then
        lamp.icon:SetDesaturated(false)
        lamp.who:SetText("|cffffd100Preview|r")
        lamp.what:SetText("drag the lamp to move")
    end

    local count = UI.count or 0
    lamp.badge:SetText(count > 1 and tostring(count) or "")
    lamp:SetAlpha((lit or preview) and 1 or (db.idleAlpha or 0.45))
    -- Steady glow in combat; only the seal keeps pulsing there.
    SetGlow(lamp, lit, not fighting)

    if lit and not UI.wasLit and db.sound then PlayAlert() end
    UI.wasLit = lit
    UI.UpdateReagents()

    local idleHidden = (db.idleAlpha or 0.45) <= 0
    UpdateShown(lit or preview or not idleHidden or fighting,
        sealOn and (sealLit or preview or fighting))
end
