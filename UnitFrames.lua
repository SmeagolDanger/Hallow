-- Hallow: pieces attached to Blizzard's own unit frames.
--
--   * Target button: a bar the size of the target frame's health + mana bars,
--     sitting just above them. When you target a friendly player outside your
--     group, it shows the blessing to give them; click it (or its key binding)
--     to cast. It's a child of TargetFrame, so it follows the frame's position
--     and Edit Mode size, and disappears when you have no target.
--
--   * Seal bar: the size of your health + mana bars, just right of your player
--     frame. Drains as your seal runs out, warns when you have none, and casts
--     your seal when clicked.
local ADDON, ns = ...
local H = ns
local UI = H.UI
local UF = {}
H.UnitFrames = UF

local BAR_W, BAR_H = 134, 31     -- target frame: health bar 126x20 + mana bar 134x10, 1px apart
local GAP_ABOVE_BARS = 20        -- clears the target's name, which sits just above the health bar

local floor, format = math.floor, string.format

------------------------------------------------------------------------
-- Target button
------------------------------------------------------------------------

local function TargetBars()
    local main = TargetFrame and TargetFrame.TargetFrameContent and TargetFrame.TargetFrameContent.TargetFrameContentMain
    return main and main.HealthBarsContainer
end

local function Border(frame, r, g, b, a)
    local t = {}
    for i, spec in ipairs({
        { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
        { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil },
    }) do
        local tex = frame:CreateTexture(nil, "BORDER")
        tex:SetColorTexture(r, g, b, a)
        tex:SetPoint(spec[1])
        tex:SetPoint(spec[2])
        if spec[3] then tex:SetWidth(spec[3]) end
        if spec[4] then tex:SetHeight(spec[4]) end
        t[i] = tex
    end
    return t
end

local function ShowTargetTooltip(b)
    local a = b.action
    if not a then return end
    local now = GetTime()
    local tt = GameTooltip
    tt:SetOwner(b, "ANCHOR_TOP")
    tt:AddLine(a.spell or "?", 1, 0.82, 0)
    local who = UI.Colored(a.name, a.class)
    if a.kind == "refresh" then
        tt:AddLine(format("Yours on %s ends in %s.", who, UI.FormatTime((a.expires or now) - now)), 1, 1, 1, true)
    elseif a.kind == "upgrade" then
        local yours = a.replaces and ns.BLESSINGS[a.replaces] and ns.BLESSINGS[a.replaces].label or "blessing"
        tt:AddLine(format("Replaces your %s on %s: %s comes first for them, and nobody else has given it.",
            yours, who, UI.ShortSpell(a)), 1, 1, 1, true)
    else
        tt:AddLine("Missing on " .. who .. ".", 1, 1, 1, true)
    end
    if a.target then tt:AddLine("Has: " .. UI.BlessingSummary(a.target, now), 0.8, 0.8, 0.8, true) end
    if not H.InRange(a.spell, "target") then tt:AddLine("Out of range.", 1, 0.3, 0.3) end
    tt:AddLine(" ")
    local key = GetBindingKey and GetBindingKey("CLICK HallowTargetButton:LeftButton")
    tt:AddLine("Click" .. (key and (" or press " .. key) or "") .. " to cast. Right-click: skip this player for 15 min.",
        0.6, 0.6, 0.6, true)
    tt:Show()
end

function UF.CreateTargetButton()
    if UF.target or not TargetFrame then return end
    local b = CreateFrame("Button", "HallowTargetButton", TargetFrame, "SecureActionButtonTemplate")
    UF.target = b
    b:SetSize(BAR_W, BAR_H)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetFrameLevel(TargetFrame:GetFrameLevel() + 20)
    local bars = TargetBars()
    if bars then
        b:SetPoint("BOTTOMLEFT", bars, "TOPLEFT", 0, GAP_ABOVE_BARS)
    else
        b:SetPoint("BOTTOMLEFT", TargetFrame, "TOPLEFT", 22, -8)
    end

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.08, 0.85)
    b.border = Border(b, 0.85, 0.68, 0.25, 0.9)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMLEFT", 1, 1)
    icon:SetWidth(BAR_H - 2)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.icon = icon

    b.what = UI.Text(b, "GameFontNormal", BAR_W - BAR_H - 8)
    b.what:SetPoint("TOPLEFT", icon, "TOPRIGHT", 5, -2)
    b.who = UI.Text(b, "GameFontHighlightSmall", BAR_W - BAR_H - 8)
    b.who:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 5, 3)

    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)

    -- A soft pulse when a new suggestion appears.
    local flash = b:CreateTexture(nil, "OVERLAY")
    flash:SetAllPoints()
    flash:SetColorTexture(1, 0.85, 0.4, 0)
    local ag = flash:CreateAnimationGroup()
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(0.35)
    fade:SetToAlpha(0)
    fade:SetDuration(0.6)
    b.flash, b.flashAnim = flash, ag

    b:SetScript("OnEnter", ShowTargetTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:HookScript("OnClick", function(self, button, down)
        if button == "RightButton" and not down and self.action then
            H.Snooze(self.action.snoozeId)
            UF.dirty = true
        end
    end)
    b:Hide()
end

local function TargetSignature(a)
    if not a then return "" end
    return (a.kind or "") .. ":" .. (a.spell or "") .. ":" .. (a.guid or "")
end

-- Re-arm and show/hide the target button. Out of combat only.
function UF.RenderTarget(now)
    local b = UF.target
    if not b or InCombatLockdown() or UI.combat then return end
    local a = H.TargetAction(now)
    local sig = TargetSignature(a)
    if sig == UF.targetSig and not UF.dirty then
        if a then b.action = a end           -- fresh timers, same button
        return
    end
    UF.targetSig, UF.dirty = sig, false
    b.action = a
    if a then
        UI.Arm(b, a)
        b.icon:SetTexture(H.SpellIcon(a.spell) or "Interface\\AddOns\\Hallow\\Media\\Lamp")
        b.what:SetText(UI.ShortSpell(a))
        b:Show()
        UF.UpdateTargetVisuals(now or GetTime())
        b.flashAnim:Stop()
        b.flashAnim:Play()
    else
        UI.Arm(b, nil)
        b:Hide()
    end
end

function UF.UpdateTargetVisuals(now)
    local b = UF.target
    local a = b and b.action
    if not a or not b:IsShown() then return end
    local inRange = H.InRange(a.spell, "target")
    b.icon:SetVertexColor(1, inRange and 1 or 0.35, inRange and 1 or 0.35)
    local status
    if a.kind == "refresh" and a.expires and a.expires > 0 then
        status = "|cffffd100" .. UI.FormatTime(a.expires - now) .. " left|r"
    elseif a.kind == "upgrade" and inRange then
        local yours = a.replaces and ns.BLESSINGS[a.replaces] and ns.BLESSINGS[a.replaces].label or "yours"
        status = "|cff9d9d9dreplaces your " .. yours .. "|r"
    else
        status = inRange and "|cff9d9d9dno blessing from you|r" or "|cffff5050out of range|r"
    end
    b.who:SetText(UI.Colored(a.name, a.class) .. "  " .. status)
end

------------------------------------------------------------------------
-- Seal bar beside your player frame
------------------------------------------------------------------------
--
--   [player frame ...]  [icon| Righteousness      23 ]   <- same size as your
--                       [    |######...............  ]      health + mana bars
--
-- Drains as the seal runs out; turns red with "No seal" when you're fighting
-- (or have an enemy targeted) without one. Click it to cast your seal. It is a
-- secure button, so like the lamp it is shown just before combat locks frames
-- and only its look changes mid-fight.

local SEAL_W, SEAL_H = 124, 31   -- player frame: health bar 124x20 + mana bar 124x10, 1px apart
local SEAL_GAP = 31              -- past the frame's right border (bars end 23px before it) + a small gap
local SEAL_FALLBACK_ICON = 132325

local function PlayerBars()
    local main = PlayerFrame and PlayerFrame.PlayerFrameContent and PlayerFrame.PlayerFrameContent.PlayerFrameContentMain
    return main and main.HealthBarsContainer
end

local function ShowSealTooltip(b)
    local tt = GameTooltip
    tt:SetOwner(b, "ANCHOR_TOP")
    local spell = H.SealSpell()
    local now = GetTime()
    local state, exp = H.SealState(now)
    local seal = H.self.seal
    tt:AddLine((state == "active" and seal and seal.name) or spell or "Seal", 1, 0.82, 0)
    if state == "active" then
        tt:AddLine((exp and exp > 0) and ("Ends in " .. UI.FormatTime(exp - now) .. ".") or "Up.", 1, 1, 1)
    elseif state == "missing" then
        tt:AddLine("No seal on.", 1, 0.4, 0.4)
    elseif state == "unknown" then
        tt:AddLine("Can't see your buffs right now (combat restrictions).", 0.7, 0.7, 0.7, true)
    end
    tt:AddLine("Click to cast " .. (spell or "your seal") .. ".", 0.6, 0.6, 0.6, true)
    tt:Show()
end

function UF.CreateSealBar()
    if UF.seal or not PlayerFrame then return end
    local b = CreateFrame("Button", "HallowSealBar", PlayerFrame, "SecureActionButtonTemplate")
    UF.seal = b
    b:SetSize(SEAL_W, SEAL_H)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetFrameLevel(PlayerFrame:GetFrameLevel() + 20)
    local bars = PlayerBars()
    if bars then
        b:SetPoint("TOPLEFT", bars, "TOPRIGHT", SEAL_GAP, 0)
    else
        b:SetPoint("TOPLEFT", PlayerFrame, "TOPRIGHT", 8, -40)
    end

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.08, 0.85)
    b.border = Border(b, 0.85, 0.68, 0.25, 0.9)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMLEFT", 1, 1)
    icon:SetWidth(SEAL_H - 2)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.icon = icon

    local bar = CreateFrame("StatusBar", nil, b)
    bar:SetPoint("TOPLEFT", icon, "TOPRIGHT", 1, 0)
    bar:SetPoint("BOTTOMRIGHT", -1, 1)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:SetStatusBarColor(0.95, 0.75, 0.25)
    b.bar = bar

    b.name = UI.Text(bar, "GameFontHighlightSmall", SEAL_W - SEAL_H - 30)
    b.name:SetPoint("LEFT", bar, "LEFT", 4, 0)
    b.left = bar:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.left:SetPoint("RIGHT", bar, "RIGHT", -4, 0)

    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)

    b:SetScript("OnEnter", ShowSealTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
end

-- "Seal of Righteousness" -> "Righteousness"
local function ShortSeal(name)
    if not name then return "Seal" end
    return (name:gsub("^Seal of the ", ""):gsub("^Seal of ", ""))
end

function UF.SealBarEnabled()
    return UF.seal ~= nil and HallowDB.sealTimer ~= false and H.knowsAnySeal and true or false
end

function UF.UpdateSealBar(now)
    local b = UF.seal
    if not b then return end
    local fighting = UI.combat or InCombatLockdown()
    if not UF.SealBarEnabled() then
        if b:IsShown() and not InCombatLockdown() then UI.Arm(b, nil); b:Hide() end
        return
    end
    -- Keep the click pointed at the seal you use (out of combat only).
    local spell = H.SealSpell()
    if not InCombatLockdown() and b.spell ~= spell then
        b.spell = spell
        UI.Arm(b, { spell = spell, unit = "player" })
    end

    local state, exp = H.SealState(now)
    local wanted = H.SealWanted(now)
    local visible
    if state == "active" then
        local seal = H.self.seal
        local dur = (seal and seal.duration and seal.duration > 0) and seal.duration or 30
        local left = (exp and exp > 0) and (exp - now) or dur
        b.icon:SetTexture(H.SpellIcon(seal and seal.name or spell) or SEAL_FALLBACK_ICON)
        b.icon:SetDesaturated(false)
        b.bar:SetValue(math.max(0, math.min(1, left / dur)))
        b.bar:SetStatusBarColor(left < 5 and 1 or 0.95, left < 5 and 0.35 or 0.75, left < 5 and 0.25 or 0.25)
        b.name:SetText(ShortSeal(seal and seal.name))
        b.left:SetText((exp and exp > 0) and format("%d", math.ceil(left)) or "")
        b.left:SetTextColor(1, 1, 1)
        visible = true
    elseif state == "missing" and wanted then
        b.icon:SetTexture(H.SpellIcon(spell) or SEAL_FALLBACK_ICON)
        b.icon:SetDesaturated(true)
        b.bar:SetValue(0)
        b.name:SetText("|cffff5050No seal|r")
        b.left:SetText("!")
        b.left:SetTextColor(1, 0.3, 0.3)
        visible = true
    elseif state == "unknown" and fighting then
        b.icon:SetTexture(H.SpellIcon(spell) or SEAL_FALLBACK_ICON)
        b.icon:SetDesaturated(true)
        b.bar:SetValue(0)
        b.name:SetText("|cff9d9d9dSeal|r")
        b.left:SetText("?")
        b.left:SetTextColor(0.7, 0.7, 0.7)
        visible = true
    else
        visible = false
    end
    -- Red border when you're about to fight without a seal.
    local alarm = (state == "missing" and wanted)
    for _, t in ipairs(b.border) do
        if alarm then t:SetColorTexture(1, 0.25, 0.2, 1) else t:SetColorTexture(0.85, 0.68, 0.25, 0.9) end
    end

    if InCombatLockdown() then
        b:SetAlpha(visible and 1 or 0.35)        -- can't hide it mid-fight; just fade it
    else
        b:SetAlpha(1)
        if visible ~= b:IsShown() then b:SetShown(visible) end
    end
end

------------------------------------------------------------------------

function UF.Create()
    UF.CreateTargetButton()
    UF.CreateSealBar()
end

-- From PLAYER_REGEN_DISABLED (just before lockdown): the target button can't
-- change its spell once combat starts, so take it away for the fight rather
-- than risk casting the last suggestion on a new target.
function UF.PrepareCombat()
    if InCombatLockdown() then return end
    local b = UF.target
    if b then
        UI.Arm(b, nil)
        b:Hide()
        b.action = nil
    end
    UF.targetSig = nil
    -- The seal bar matters most in a fight: make sure it's there to light up.
    if UF.SealBarEnabled() then UF.seal:Show() end
end

function UF.Update(now)
    UF.RenderTarget(now)
    UF.UpdateTargetVisuals(now)
    UF.UpdateSealBar(now)
end
