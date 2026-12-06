-- Hallow: settings, events, the update loop and slash commands.
local ADDON, ns = ...
local H = ns
local UI = H.UI

BINDING_HEADER_HALLOW = "Hallow"
_G["BINDING_NAME_CLICK HallowLamp:LeftButton"] = "Cast next suggested buff"
_G["BINDING_NAME_CLICK HallowSealButton:LeftButton"] = "Cast your seal (lamp button)"
_G["BINDING_NAME_CLICK HallowSealBar:LeftButton"] = "Cast your seal (seal bar)"
_G["BINDING_NAME_CLICK HallowTargetButton:LeftButton"] = "Bless your target"

H.DEFAULTS = {
    point = nil,           -- nil = just above the chat box; otherwise { point, "UIParent", relPoint, x, y }
    scale = 1,
    locked = false,        -- false: drag the lamp to move it (clicks still cast)
    warnMinutes = 5,       -- refresh your blessings when this much is left
    aura = true,           -- remind when no aura is on
    rf = "auto",           -- Righteous Fury: on / off / auto (when you're the group's tank)
    seal = true,           -- seal light (lights up in combat or with an enemy targeted)
    oath = true,           -- Oath of Light (Holy talent)
    greaterMin = 3,        -- use a Greater Blessing when this many of one class need it (0 = never)
    maxButtons = 4,        -- chips beside the lamp (the lamp itself is the next cast)
    grow = "RIGHT",
    idleAlpha = 0.45,      -- lamp opacity when nothing is needed (0 hides it)
    sound = false,
    prio = {},             -- per-class overrides, e.g. prio.WARRIOR = { "KINGS", "MIGHT" }
    targetButton = true,   -- blessing button above the target frame for friendly players outside your group
    rez = true,            -- offer Redemption on dead group members out of combat
    reagentWarn = 10,      -- warn when Symbol of Kings is at or below this (0 = never); only if you use Greater Blessings
    sealTimer = true,      -- seal bar beside the player frame (replaces the lamp's seal button)
}

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Hallow|r: " .. msg)
end
H.Print = Print

local function ApplyDefaults(db, defaults)
    for k, v in pairs(defaults) do
        if db[k] == nil then
            if type(v) == "table" then
                local copy = {}
                for k2, v2 in pairs(v) do copy[k2] = v2 end
                db[k] = copy
            else
                db[k] = v
            end
        end
    end
end

------------------------------------------------------------------------
-- Update loop
------------------------------------------------------------------------

local TICK = 0.2
local REBUILD_EVERY = 1.0

function H.Tick()
    local now = GetTime()
    if UI.previewUntil and now >= UI.previewUntil then
        UI.previewUntil = nil
        UI.pending = true
    end
    H.ProcessDirty()
    if not InCombatLockdown() then
        if H.changed or UI.pending or now - (H.lastBuild or 0) >= REBUILD_EVERY then
            H.changed = false
            H.lastBuild = now
            local list = H.BuildActions(now)
            local _, _, topIndex = UI.Split(list)
            local sig = H.Signature(list) .. "#" .. tostring(topIndex) .. "#" .. tostring(H.SealSpell())
            H.actions = list
            if sig ~= H.lastSig or UI.pending then
                H.lastSig = sig
                UI.Render(list)
            else
                UI.Rebind(list)
            end
        end
    end
    UI.UpdateVisuals(now)
    if H.UnitFrames then H.UnitFrames.Update(now) end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------

local driver = CreateFrame("Frame")
H.driver = driver

local function Listen(event, unit)
    if unit then
        pcall(driver.RegisterUnitEvent, driver, event, unit)
    else
        pcall(driver.RegisterEvent, driver, event)
    end
end

local handlers = {}

function handlers.GROUP_ROSTER_UPDATE()
    H.RebuildRoster()
end
handlers.PLAYER_ROLES_ASSIGNED = handlers.GROUP_ROSTER_UPDATE

function handlers.PLAYER_ENTERING_WORLD()
    H.RebuildRoster()
    H.MarkAllDirty()
    UI.pending = true          -- chat frame is placed by now: re-anchor above it
end

function handlers.UNIT_AURA(unit)
    H.MarkDirty(unit)
end

function handlers.UNIT_CONNECTION()
    H.changed = true
end

function handlers.SPELLS_CHANGED()
    H.RefreshKnown()
    H.changed = true
end
handlers.PLAYER_LEVEL_UP = handlers.SPELLS_CHANGED
handlers.LEARNED_SPELL_IN_TAB = handlers.SPELLS_CHANGED
handlers.CHARACTER_POINTS_CHANGED = handlers.SPELLS_CHANGED

function handlers.BAG_UPDATE_DELAYED()
    H.changed = true
end

function handlers.PLAYER_REGEN_DISABLED()
    UI.PrepareCombat()
    if H.UnitFrames then H.UnitFrames.PrepareCombat() end
end

function handlers.PLAYER_TARGET_CHANGED()
    if H.UnitFrames then
        H.UnitFrames.dirty = true
        H.UnitFrames.RenderTarget(GetTime())
    end
end

function handlers.PLAYER_REGEN_ENABLED()
    UI.EndCombat()
    if H.Options and H.Options.openAfterCombat then H.Options.Open() end
    H.MarkAllDirty()
    H.changed = true
end

function handlers.PLAYER_DEAD()
    H.changed = true
end
handlers.PLAYER_ALIVE = handlers.PLAYER_DEAD
handlers.PLAYER_UNGHOST = handlers.PLAYER_DEAD

function handlers.ADDON_RESTRICTION_STATE_CHANGED()
    H.MarkAllDirty()
    H.playerDirty = true
    H.changed = true
end

function handlers.UPDATE_SHAPESHIFT_FORM()
    H.playerDirty = true
    H.MarkDirty("player")
    H.changed = true
end
handlers.UPDATE_SHAPESHIFT_FORMS = handlers.UPDATE_SHAPESHIFT_FORM

-- Registered for the player only. The unit can be a hidden (secret) value in
-- combat, so it is never compared unless it is readable.
function handlers.UNIT_SPELLCAST_SUCCEEDED(unit, castGUID, spellId)
    if not H.isSecret(unit) and unit ~= "player" then return end
    H.OnPlayerCast(spellId)
    H.OnRezSucceeded(castGUID)
end

function handlers.UNIT_SPELLCAST_SENT(unit, target, castGUID, spellId)
    if not H.isSecret(unit) and unit ~= "player" then return end
    H.OnRezSent(target, castGUID, spellId)
end

function handlers.INCOMING_RESURRECT_CHANGED()
    H.changed = true
end

local function Start()
    HallowDB = HallowDB or {}
    ApplyDefaults(HallowDB, H.DEFAULTS)
    if HallowDB.point and HallowDB.point[2] ~= "UIParent" then HallowDB.point = nil end   -- 0.1.0 anchored to the chat
    HallowCharDB = HallowCharDB or {}
    H.char = HallowCharDB
    HallowDB.lastAura, HallowDB.lastSeal, HallowDB.lastOath = nil, nil, nil             -- now per character
    if (HallowDB.version or 0) < 3 then
        HallowDB.locked = false                                                        -- 0.3: drag to move by default
        HallowDB.version = 3
    end

    local _, class = UnitClass("player")
    if class ~= "PALADIN" then
        H.disabled = true
        return
    end

    H.BuildSpellTables()
    H.RefreshKnown()
    H.RebuildRoster()
    H.MarkAllDirty()
    UI.Create()
    if H.UnitFrames then H.UnitFrames.Create() end
    if H.Options then H.Options.Register() end

    for event in pairs(handlers) do
        if event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_SENT" then Listen(event, "player") else Listen(event) end
    end

    if not HallowDB.introShown then
        HallowDB.introShown = true
        Print("the lantern above your chat lights up when a buff is needed. Click it to cast what it shows; drag it to move it. Hover it for the settings gear, or type /hallow.")
    end

    local acc = 0
    driver:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < TICK then return end
        acc = 0
        H.Tick()
    end)
end

driver:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        Start()
        return
    end
    local fn = handlers[event]
    if fn then fn(...) end
end)
driver:RegisterEvent("PLAYER_LOGIN")

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------

local function OnOff(value, current)
    if value == "on" then return true end
    if value == "off" then return false end
    return not current
end

local HELP = {
    "/hallow  - open the settings window",
    "/hallow preview  - show sample targets for 15 seconds",
    "/hallow lock | unlock  - stop or allow dragging the lamp",
    "/hallow reset  - put it back above the chat box",
    "/hallow scale 1.2  - size (0.5 to 2)",
    "/hallow grow right | left | up  - which way the buttons go",
    "/hallow buttons 4  - how many extra targets to show beside the lamp (0 to 10)",
    "/hallow warn 5  - minutes left before your blessings count as expiring",
    "/hallow aura | seal | oath | sound [on|off]  - toggle a reminder",
    "/hallow target | sealtimer | rez [on|off]  - target blessing button, seal bar, resurrect offers",
    "/hallow reagents 10  - warn when Symbol of Kings drops to this (0 = never)",
    "/hallow rf on | off | auto  - Righteous Fury reminder (auto = when you're the group's tank)",
    "/hallow greater 3 | on | off  - Greater Blessing when this many of one class need it",
    "/hallow prio warrior kings might  - your own blessing order for a class",
    "/hallow prio warrior reset  - back to the default order",
    "/hallow idle 0.45  - lamp opacity when all is well (0 hides it)",
    "/hallow status  - print what everyone has",
}

local function ShowStatus()
    local now = GetTime()
    local count = 0
    for _, u in pairs(H.units) do
        count = count + 1
        local parts = {}
        for _, key in ipairs(ns.BLESSING_TYPES) do
            for _, b in ipairs((u.blessings and u.blessings[key]) or {}) do
                parts[#parts + 1] = ns.BLESSINGS[key].label .. "(" .. (b.mine and "you" or (b.source or "?")) .. ")"
            end
        end
        local order = table.concat(H.PriorityFor(u), ">")
        Print(string.format("%s [%s] has %s; order %s", u.name or "?", u.class or "?",
            #parts > 0 and table.concat(parts, ", ") or "nothing", order:lower()))
    end
    if count == 0 then Print("no group data yet") end
    local list = H.BuildActions(now)
    if #list == 0 then Print("nothing to cast") end
    for _, a in ipairs(list) do
        Print(string.format("next: %s on %s (%s)", a.spell or "?", a.name or "?", a.kind))
    end
end

SLASH_HALLOW1 = "/hallow"
SlashCmdList.HALLOW = function(msg)
    if H.disabled then Print("Hallow only works on paladins.") return end
    local db = HallowDB
    local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if cmd == "" or cmd == "options" or cmd == "config" or cmd == "settings" then
        if H.Options then H.Options.Open() end
        return
    end
    if cmd == "help" then
        for _, line in ipairs(HELP) do Print(line) end
        return
    end
    if cmd == "preview" then
        UI.StartPreview(15)
        H.Tick()
        return
    end
    if InCombatLockdown() and (cmd == "lock" or cmd == "unlock" or cmd == "reset" or cmd == "scale" or cmd == "grow" or cmd == "buttons") then
        Print("can't change the layout in combat")
        return
    end
    if cmd == "lock" then db.locked = true
    elseif cmd == "unlock" then db.locked = false; Print("drag the lamp to move it")
    elseif cmd == "reset" then db.point = nil; db.scale = 1
    elseif cmd == "scale" then
        local n = tonumber(rest)
        if n then db.scale = math.min(math.max(n, 0.5), 2) end
    elseif cmd == "grow" then
        local g = rest:upper()
        if g == "RIGHT" or g == "LEFT" or g == "UP" then db.grow = g end
    elseif cmd == "buttons" then
        local n = tonumber(rest)
        if n then db.maxButtons = math.min(math.max(math.floor(n), 0), 10) end
    elseif cmd == "warn" then
        local n = tonumber(rest)
        if n then db.warnMinutes = math.min(math.max(n, 0), 59) end
    elseif cmd == "aura" or cmd == "seal" or cmd == "oath" or cmd == "sound" then
        db[cmd] = OnOff(rest, db[cmd])
        Print(cmd .. " " .. (db[cmd] and "on" or "off"))
    elseif cmd == "rez" then
        db.rez = OnOff(rest, db.rez)
        Print("resurrect offers " .. (db.rez and "on" or "off"))
    elseif cmd == "reagents" then
        local n = tonumber(rest)
        if n then db.reagentWarn = math.max(math.floor(n), 0) end
        Print("Symbol of Kings warning at " .. (db.reagentWarn > 0 and db.reagentWarn or "never"))
    elseif cmd == "target" or cmd == "sealtimer" then
        local key = (cmd == "target") and "targetButton" or "sealTimer"
        db[key] = OnOff(rest, db[key])
        Print(cmd .. " " .. (db[key] and "on" or "off"))
        if H.UnitFrames then H.UnitFrames.dirty = true end
    elseif cmd == "rf" then
        if rest == "on" or rest == "off" or rest == "auto" then db.rf = rest end
        Print("Righteous Fury reminder: " .. db.rf)
    elseif cmd == "greater" then
        if rest == "off" then db.greaterMin = 0
        elseif rest == "on" then db.greaterMin = (db.greaterMin > 0) and db.greaterMin or 3
        elseif tonumber(rest) then db.greaterMin = math.max(math.floor(tonumber(rest)), 0) end
        Print("Greater Blessings " .. (db.greaterMin > 0 and ("at " .. db.greaterMin .. "+ of a class") or "off"))
    elseif cmd == "idle" then
        local n = tonumber(rest)
        if n then db.idleAlpha = math.min(math.max(n, 0), 1) end
    elseif cmd == "prio" then
        local class, list = rest:match("^(%S+)%s*(.*)$")
        class = class and class:upper()
        if not class or not ns.CLASS_PRIORITY[class] then
            Print("usage: /hallow prio <class> <blessings...>  e.g. /hallow prio hunter might kings")
            return
        end
        if list == "reset" or list == "" then
            db.prio[class] = nil
            Print(class:lower() .. " order reset")
        else
            local keys = {}
            for word in list:gmatch("%a+") do
                local key = word:upper()
                if ns.BLESSINGS[key] then keys[#keys + 1] = key end
            end
            if #keys == 0 then Print("blessings: might, wisdom, kings, light, salvation, sanctuary") return end
            db.prio[class] = keys
            Print(class:lower() .. " order: " .. table.concat(keys, " > "):lower())
        end
    elseif cmd == "status" then
        ShowStatus()
        return
    else
        for _, line in ipairs(HELP) do Print(line) end
        return
    end
    H.changed = true
    UI.pending = true
    H.Tick()
end
