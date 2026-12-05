-- Minimal WoW: Forever client mock for running Hallow under LuaJIT.
local M = {}

M.now = 1000
-- Hidden values: an opaque userdata that errors on indexing, maths, concat,
-- ordering and length, like the real client's secret values do for addons.
M.SECRET = newproxy(true)
do
    local mt = getmetatable(M.SECRET)
    local function boom() error("attempt to use a secret value", 2) end
    mt.__index, mt.__newindex, mt.__concat, mt.__lt, mt.__le, mt.__len = boom, boom, boom, boom, boom, boom
    mt.__add, mt.__sub, mt.__mul, mt.__div, mt.__unm, mt.__call = boom, boom, boom, boom, boom, boom
    mt.__tostring = function() return "<secret>" end
end
M.restricted = false     -- C_Secrets.ShouldAurasBeSecret()
M.lockdown = false       -- InCombatLockdown()
M.inCombat = false       -- UnitAffectingCombat("player")
M.raid = false
M.units = {}             -- token -> { guid, name, class, role, dead, offline, visible, range, auras = {} }
M.known = {}             -- spellId -> true
M.items = {}
M.form = 0
M.target = nil           -- { hostile = true }
M.chat = {}
M.frames = {}
M.sounds = 0

------------------------------------------------------------------------
-- Spell names (built from the addon's own data, plus a few extras)
------------------------------------------------------------------------
M.spellNames = {}
local function nameAll(ids, name) for _, id in ipairs(ids) do M.spellNames[id] = name end end

function M.BuildSpellNames(ns)
    for key, b in pairs(ns.BLESSINGS) do
        nameAll(b.single, "Blessing of " .. b.label)
        nameAll(b.greater, "Greater Blessing of " .. b.label)
    end
    nameAll({ 1022, 5599, 10278 }, "Blessing of Protection")
    nameAll({ 1044 }, "Blessing of Freedom")
    nameAll({ 6940, 20729 }, "Blessing of Sacrifice")
    nameAll({ 465, 10290, 643, 10291, 1032, 10292, 10293 }, "Devotion Aura")
    nameAll({ 7294, 10298, 10299, 10300, 10301 }, "Retribution Aura")
    nameAll({ 19746 }, "Concentration Aura")
    nameAll({ 19876, 19895, 19896 }, "Shadow Resistance Aura")
    nameAll({ 19888, 19897, 19898 }, "Frost Resistance Aura")
    nameAll({ 19891, 19899, 19900 }, "Fire Resistance Aura")
    nameAll({ 20218 }, "Sanctity Aura")
    nameAll({ 32223 }, "Crusader Aura")
    nameAll({ 21084, 20154, 20287, 20288, 20289, 20290, 20291, 20292, 20293 }, "Seal of Righteousness")
    nameAll({ 21082, 20162, 20305, 20306, 20307, 20308 }, "Seal of the Crusader")
    nameAll({ 1311649, 1311656, 20163, 20419, 20421, 20422, 20423 }, "Seal of Fury")
    nameAll({ 20164 }, "Seal of Justice")
    nameAll({ 20165, 20347, 20348, 20349 }, "Seal of Light")
    nameAll({ 20166, 20356, 20357 }, "Seal of Wisdom")
    nameAll({ 20375, 20915, 20918, 20919, 20920 }, "Seal of Command")
    M.spellNames[25780] = "Righteous Fury"
    M.spellNames[1328548] = "Oath of Light"
    nameAll({ 7328, 10322, 10324, 20772, 20773 }, "Redemption")
end

------------------------------------------------------------------------
-- Frames
------------------------------------------------------------------------
local Obj = {}
Obj.__index = function(t, k)
    local v = rawget(Obj, k)
    if v ~= nil then return v end
    if type(k) == "string" and k:match("^%u") then
        return function() end        -- any other widget method (CamelCase) is a no-op
    end
    return nil                       -- plain fields stay nil
end

local function New(kind, name)
    local o = setmetatable({ kind = kind, name = name, attrs = {}, scripts = {}, hooks = {},
        shown = true, points = {}, alpha = 1, text = "" }, Obj)
    M.frames[#M.frames + 1] = o
    if name then _G[name] = o end
    return o
end
M.New = New

function Obj:CreateTexture() local t = New("Texture"); t.shown = true; return t end
function Obj:CreateFontString() return New("FontString") end
function Obj:CreateAnimationGroup() local g = New("AnimationGroup"); g.playing = false; return g end
function Obj:CreateAnimation() return New("Animation") end
function Obj:Play() self.playing = true end
function Obj:Stop() self.playing = false end
function Obj:IsPlaying() return self.playing end
function Obj:GetEffectiveScale() return self.scale or 1 end
function Obj:SetScale(s)
    if M.lockdown and self.secure then error("ADDON_ACTION_BLOCKED: SetScale in combat on " .. tostring(self.name)) end
    self.scale = s
end
function Obj:GetLeft() return self.left end
function Obj:GetFrameLevel() return self.level or 1 end
function Obj:SetFrameLevel(l) self.level = l end
function Obj:IsMouseOver() return self.mouseOver or false end
function Obj:SetValue(v) self.value = v end
function Obj:GetValue() return self.value end
function Obj:GetStringWidth() return self.stringWidth or (#(self.text or "") * 6) end
function Obj:GetTop() return self.top end
function Obj:StartMoving() self.isMoving = true end
function Obj:StopMovingOrSizing() self.isMoving = false end
function Obj:SetAttribute(k, v)
    if M.lockdown and self.secure then error("ADDON_ACTION_BLOCKED: SetAttribute in combat on " .. tostring(self.name)) end
    self.attrs[k] = v
end
function Obj:GetAttribute(k) return self.attrs[k] end
function Obj:Show()
    if M.lockdown and self.secure then error("ADDON_ACTION_BLOCKED: Show in combat on " .. tostring(self.name)) end
    self.shown = true
end
function Obj:Hide()
    if M.lockdown and self.secure then error("ADDON_ACTION_BLOCKED: Hide in combat on " .. tostring(self.name)) end
    self.shown = false
end
function Obj:SetShown(v) if v then self:Show() else self:Hide() end end
function Obj:IsShown() return self.shown end
function Obj:SetScript(k, f) self.scripts[k] = f end
function Obj:GetScript(k) return self.scripts[k] end
function Obj:HookScript(k, f) self.hooks[k] = self.hooks[k] or {}; table.insert(self.hooks[k], f) end
function Obj:SetPoint(...)
    if M.lockdown and self.secure then error("ADDON_ACTION_BLOCKED: SetPoint in combat on " .. tostring(self.name)) end
    self.points[#self.points + 1] = { ... }
end
function Obj:ClearAllPoints()
    if M.lockdown and self.secure then error("ADDON_ACTION_BLOCKED: ClearAllPoints in combat on " .. tostring(self.name)) end
    self.points = {}
end
function Obj:GetPoint(i) local p = self.points[i or 1]; if p then return p[1], p[2], p[3], p[4], p[5] end end
function Obj:SetAlpha(a) self.alpha = a end
function Obj:GetAlpha() return self.alpha end
function Obj:SetText(t) self.text = t or "" end
function Obj:GetText() return self.text end
function Obj:SetTexture(t) self.texture = t end
function Obj:SetDesaturated(d) self.desaturated = d end
function Obj:RegisterEvent(e)
    if e == "LEARNED_SPELL_IN_TAB" then error("Attempt to register unknown event") end
    self.events = self.events or {}; self.events[e] = true
end
function Obj:RegisterUnitEvent(e) self.events = self.events or {}; self.events[e] = true end
function Obj:Click(button, down)
    button = button or "LeftButton"
    local suffix = (button == "LeftButton") and "1" or (button == "RightButton" and "2" or "")
    local t = self.attrs["type" .. suffix] or self.attrs.type
    if t == "spell" and not down then
        M.casts = M.casts or {}
        table.insert(M.casts, { spell = self.attrs["spell" .. suffix], unit = self.attrs["unit" .. suffix] })
    end
    for _, f in ipairs(self.hooks.OnClick or {}) do f(self, button, down) end
end

function M.CreateFrame(kind, name, parent, template)
    local o = New(kind, name)
    o.parent = parent
    o.secure = template and template:find("Secure") ~= nil
    return o
end

------------------------------------------------------------------------
-- Auras
------------------------------------------------------------------------
-- aura spec: { id = 19740, mine = true, source = "party1", left = 3000, dur = 3600 }
local function AuraData(spec)
    local secret = M.restricted or spec.secret
    local expires = spec.dur == 0 and 0 or (M.now + (spec.left or 3600))
    local name = spec.name or M.spellNames[spec.id] or ("Spell " .. spec.id)
    return {
        spellId = secret and M.SECRET or spec.id,
        name = secret and M.SECRET or name,
        expirationTime = secret and M.SECRET or expires,
        duration = secret and M.SECRET or (spec.dur or 3600),
        sourceUnit = secret and M.SECRET or (spec.mine and "player" or spec.source),
        isFromPlayerOrPlayerPet = secret and M.SECRET or (spec.mine and true or false),
    }
end

------------------------------------------------------------------------
-- Install globals
------------------------------------------------------------------------
function M.Install()
    _G.issecretvalue = function(v) return v == M.SECRET end
    _G.GetTime = function() return M.now end
    _G.InCombatLockdown = function() return M.lockdown end
    _G.CreateFrame = M.CreateFrame
    _G.UIParent = New("Frame", "UIParent")
    _G.ChatFrame1 = New("Frame", "ChatFrame1")
    ChatFrame1.left, ChatFrame1.top = 35, 300
    -- Blizzard's player and target frames (Mainline layout used by Forever)
    _G.PlayerFrame = New("Button", "PlayerFrame")
    PlayerFrame.secure = true
    PlayerFrame.PlayerFrameContent = { PlayerFrameContentMain = { HealthBarsContainer = New("Frame") } }
    _G.PlayerName = New("FontString", "PlayerName")
    PlayerName.text = "Gruesomedeath"
    _G.TargetFrame = New("Button", "TargetFrame")
    TargetFrame.secure = true
    TargetFrame.TargetFrameContent = { TargetFrameContentMain = { HealthBarsContainer = New("Frame") } }
    _G.GameTooltip = New("GameTooltip", "GameTooltip")
    GameTooltip.lines = {}
    GameTooltip.AddLine = function(self, t) table.insert(self.lines, tostring(t)) end
    GameTooltip.AddDoubleLine = function(self, a, b) table.insert(self.lines, tostring(a) .. " | " .. tostring(b)) end
    GameTooltip.SetOwner = function(self) self.lines = {} end
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(M.chat, m) end }
    _G.SlashCmdList = {}
    _G.RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1 } end })
    _G.SOUNDKIT = { ALARM_CLOCK_WARNING_3 = 12889 }
    _G.PlaySound = function() M.sounds = M.sounds + 1 end
    _G.unpack = _G.unpack or table.unpack

    -- Blizzard Settings API (just enough to record what Hallow registers)
    M.settings, M.settingsOpened, M.settingsInits = {}, nil, {}
    _G.Settings = {
        VarType = { Boolean = "boolean", Number = "number", String = "string" },
        RegisterVerticalLayoutCategory = function(name)
            local cat = { name = name, GetID = function() return 42 end }
            local layout = { AddInitializer = function(_, init) table.insert(M.settingsInits, init) end }
            return cat, layout
        end,
        RegisterProxySetting = function(_, var, vt, name, default, get, set)
            local st = { var = var, vt = vt, name = name, default = default, get = get, set = set }
            M.settings[var] = st
            return st
        end,
        CreateCheckbox = function(_, st) st.control = "checkbox" end,
        CreateSlider = function(_, st, opts) st.control = "slider"; st.opts = opts end,
        CreateDropdown = function(_, st, optionsFn) st.control = "dropdown"; st.optionsFn = optionsFn end,
        CreateSliderOptions = function(lo, hi, step)
            return { lo = lo, hi = hi, step = step, SetLabelFormatter = function(self, _, f) self.fmt = f end }
        end,
        CreateControlTextContainer = function()
            local c = { data = {} }
            function c:Add(v, l) table.insert(self.data, { value = v, label = l }) end
            function c:GetData() return self.data end
            return c
        end,
        RegisterAddOnCategory = function(cat) M.settingsRegistered = cat end,
        OpenToCategory = function(id) M.settingsOpened = id end,
    }
    _G.MinimalSliderWithSteppersMixin = { Label = { Right = 2 } }
    _G.CreateSettingsListSectionHeaderInitializer = function(name) return { header = name } end
    _G.CreateSettingsButtonInitializer = function(name, text, onClick) return { button = name, text = text, onClick = onClick } end

    local function U(token)
        if token == "target" then return (M.target and M.target.guid) and M.target or nil end
        if token == "player" and M.raid then
            for t, u in pairs(M.units) do if u.isPlayer then return u end end
        end
        return M.units[token]
    end
    M.U = U
    _G.UnitExists = function(t) if t == "target" then return M.target ~= nil end return U(t) ~= nil end
    _G.UnitGUID = function(t) local u = U(t); return u and u.guid end
    _G.UnitName = function(t) local u = U(t); return u and u.name end
    _G.UnitClass = function(t) local u = U(t); if u then return u.class:sub(1, 1) .. u.class:sub(2):lower(), u.class end end
    _G.UnitLevel = function(t) local u = U(t); return u and u.level or 60 end
    _G.UnitGroupRolesAssigned = function(t) local u = U(t); return u and u.role or "NONE" end
    _G.UnitIsDeadOrGhost = function(t) local u = U(t); return u and u.dead or false end
    _G.UnitIsDead = function(t) if t == "target" then return M.target and M.target.dead or false end return false end
    _G.UnitIsConnected = function(t) local u = U(t); return u and not u.offline end
    _G.UnitIsVisible = function(t) local u = U(t); return u and u.visible ~= false end
    _G.UnitIsUnit = function(a, b) local x, y = U(a), U(b); return x ~= nil and x == y end
    _G.UnitAffectingCombat = function() return M.inCombat end
    _G.UnitCanAttack = function(_, t) return t == "target" and M.target and M.target.hostile or false end
    _G.UnitHasIncomingResurrection = function(t) local u = U(t); return u ~= nil and u.incomingRez == true end
    _G.UnitCanAssist = function(_, t) local u = U(t); return u ~= nil and not u.hostile end
    _G.UnitIsPlayer = function(t) local u = U(t); return u ~= nil and (u.npc ~= true) end
    _G.UnitInRange = function(t) local u = U(t); return u and u.range ~= false end
    _G.IsInRaid = function() return M.raid end
    _G.GetNumGroupMembers = function()
        local n = 0; for _ in pairs(M.units) do n = n + 1 end
        if n <= 1 and not M.raid then return 0 end
        return n
    end
    _G.GetNumSubgroupMembers = function()
        local n = 0; for t in pairs(M.units) do if t:match("^party") then n = n + 1 end end
        return n
    end
    _G.GetShapeshiftForm = function() return M.form end
    _G.C_Item = { GetItemCount = function(id) return M.items[id] or 0 end }
    _G.C_Spell = {
        GetSpellName = function(id) return M.spellNames[id] end,
        GetSpellTexture = function(s) return 1000 + (type(s) == "number" and s or #tostring(s)) end,
        IsSpellInRange = function(_, t) local u = U(t); if not u then return nil end; return u.range ~= false end,
    }
    _G.C_SpellBook = { IsSpellKnown = function(id) return M.known[id] == true end }
    _G.C_Secrets = { ShouldAurasBeSecret = function() return M.restricted end }
    _G.C_UnitAuras = {
        GetUnitAuras = function(t, filter)
            local u = U(t)
            if not u or u.visible == false then return {} end
            local out = {}
            for i, spec in ipairs(u.auras or {}) do out[i] = AuraData(spec) end
            return out
        end,
    }
end

------------------------------------------------------------------------
-- Helpers for tests
------------------------------------------------------------------------
local guidN = 0
function M.AddUnit(token, spec)
    guidN = guidN + 1
    spec.guid = spec.guid or ("Player-1-" .. guidN)
    spec.auras = spec.auras or {}
    M.units[token] = spec
    return spec
end

function M.Reset()
    M.units, M.known, M.items, M.chat, M.casts = {}, {}, {}, {}, {}
    _G.HallowCharDB = nil
    M.restricted, M.lockdown, M.inCombat, M.raid, M.target, M.form = false, false, false, false, nil, 0
    M.now = 1000
    M.sounds = 0
end

function M.Know(ids) for _, id in ipairs(ids) do M.known[id] = true end end

return M
