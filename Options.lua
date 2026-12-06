-- Hallow: the settings page (Options > AddOns > Hallow), built on Blizzard's
-- Settings API. Every control reads and writes HallowDB directly, and any
-- change redraws the lamp straight away (or after combat).
local ADDON, ns = ...
local H = ns
local O = {}
H.Options = O

local LABEL = { MIGHT = "Might", WISDOM = "Wisdom", KINGS = "Kings" }

-- The orders offered per class (the three blessings Forever trains).
local ORDERS = {
    "KINGS,MIGHT,WISDOM", "KINGS,WISDOM,MIGHT",
    "MIGHT,KINGS,WISDOM", "MIGHT,WISDOM,KINGS",
    "WISDOM,KINGS,MIGHT", "WISDOM,MIGHT,KINGS",
}

local CLASSES = {
    { "PALADIN", "Paladins (and you)" },
    { "WARRIOR", "Warriors" },
    { "ROGUE", "Rogues" },
    { "HUNTER", "Hunters" },
    { "DRUID", "Druids" },
    { "SHAMAN", "Shamans" },
    { "PRIEST", "Priests" },
    { "MAGE", "Mages" },
    { "WARLOCK", "Warlocks" },
}

local function Changed()
    H.changed = true
    if H.UI then H.UI.pending = true end
    if H.UnitFrames then H.UnitFrames.dirty = true end
    if not InCombatLockdown() and H.Tick and H.UI and H.UI.lamp then H.Tick() end
end
O.Changed = Changed

-- "KINGS,MIGHT" -> "Kings > Might"; ignores blessings Forever doesn't train.
local function OrderText(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        if LABEL[k] then parts[#parts + 1] = LABEL[k] end
    end
    return table.concat(parts, " > ")
end
O.OrderText = OrderText

local function Split(csv)
    local keys = {}
    for k in csv:gmatch("[^,]+") do keys[#keys + 1] = k end
    return keys
end

function O.Register()
    if O.category then return end
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
    local category, layout = Settings.RegisterVerticalLayoutCategory("Hallow")
    O.category, O.layout = category, layout
    local db = HallowDB
    local D = H.DEFAULTS

    local function Header(text)
        if layout and layout.AddInitializer and CreateSettingsListSectionHeaderInitializer then
            layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
        end
    end

    local function Button(name, text, onClick, tooltip)
        if layout and layout.AddInitializer and CreateSettingsButtonInitializer then
            layout:AddInitializer(CreateSettingsButtonInitializer(name, text, onClick, tooltip, true))
        end
    end

    local function Check(key, name, tooltip)
        local setting = Settings.RegisterProxySetting(category, "HALLOW_" .. key:upper(), Settings.VarType.Boolean,
            name, D[key] and true or false,
            function() return HallowDB[key] and true or false end,
            function(v) HallowDB[key] = v and true or false; Changed() end)
        Settings.CreateCheckbox(category, setting, tooltip)
    end

    -- toDB/fromDB convert between what the slider shows and what is saved.
    local function Slider(key, name, minV, maxV, step, format, tooltip, toDB, fromDB)
        toDB = toDB or function(v) return v end
        fromDB = fromDB or function(v) return v end
        local setting = Settings.RegisterProxySetting(category, "HALLOW_" .. key:upper(), Settings.VarType.Number,
            name, fromDB(D[key]),
            function() return fromDB(HallowDB[key]) end,
            function(v) HallowDB[key] = toDB(v); Changed() end)
        local options = Settings.CreateSliderOptions(minV, maxV, step)
        if options.SetLabelFormatter and MinimalSliderWithSteppersMixin then
            options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, format)
        end
        Settings.CreateSlider(category, setting, options, tooltip)
    end

    -- entries: { { value, label }, ... } or a function returning them
    local function Choice(variable, name, default, get, set, entries, tooltip)
        local setting = Settings.RegisterProxySetting(category, variable, Settings.VarType.String, name, default,
            get, function(v) set(v); Changed() end)
        local function options()
            local container = Settings.CreateControlTextContainer()
            local list = type(entries) == "function" and entries() or entries
            for _, e in ipairs(list) do container:Add(e[1], e[2]) end
            return container:GetData()
        end
        Settings.CreateDropdown(category, setting, options, tooltip)
    end

    local function Percent(v) return string.format("%d%%", v) end

    ------------------------------------------------------------------
    Header("Lamp")
    Check("locked", "Lock position",
        "When off, drag the lamp to move it. Clicking still casts either way.")
    Slider("scale", "Size", 50, 200, 5, Percent, nil,
        function(v) return v / 100 end, function(v) return math.floor((v or 1) * 100 + 0.5) end)
    Choice("HALLOW_GROW", "Other targets go", D.grow,
        function() return HallowDB.grow or "RIGHT" end,
        function(v) HallowDB.grow = v end,
        { { "RIGHT", "To the right" }, { "LEFT", "To the left" }, { "UP", "Upwards" } },
        "Where the rest of the queue sits, next to the lamp.")
    Slider("maxButtons", "Targets beside the lamp", 0, 10, 1, function(v) return tostring(v) end,
        "How many more targets to show next to the lamp. 0 shows the lamp only.")
    Slider("idleAlpha", "Opacity when all buffs are up", 0, 100, 5,
        function(v) return v == 0 and "Hidden" or Percent(v) end,
        "At 0 the lamp disappears until something is needed (it still shows up for combat).",
        function(v) return v / 100 end, function(v) return math.floor((v or 0) * 100 + 0.5) end)
    Check("sound", "Play a sound when it lights up")
    Button("Layout", "Preview", function() H.UI.StartPreview(15); Changed() end,
        "Shows sample targets for 15 seconds so you can see the layout and drag it into place.")
    Button("Position", "Reset to chat box", function()
        if InCombatLockdown() then H.Print("can't move it in combat") return end
        HallowDB.point = nil
        HallowDB.scale = 1
        Changed()
    end, "Puts the lamp back just above your chat box, at normal size.")

    ------------------------------------------------------------------
    Header("Reminders")
    Check("aura", "Aura", "Lights up when you have no aura on.")
    Check("seal", "Seal", "Shows a seal button above the lamp when you have no seal and you're in combat or targeting an enemy.")
    Choice("HALLOW_RF", "Righteous Fury", D.rf,
        function() return HallowDB.rf or "auto" end,
        function(v) HallowDB.rf = v end,
        { { "auto", "When you're the group's tank" }, { "on", "Always" }, { "off", "Never" } },
        "\"When you're the group's tank\" uses the role the game gives you. Right-click the reminder to dismiss it until you cast Righteous Fury again.")
    Check("oath", "Oath of Light", "Holy talent. Warns before your Oath runs out, and suggests a new one on your last Oath target or the tank when you're the group's healer.")
    Check("rez", "Resurrect dead group members",
        "Out of combat, the lantern offers Redemption on dead group members, healers first. "
            .. "It skips anyone already being resurrected, and anyone you just resurrected while they decide.")
    Check("sealTimer", "Seal bar beside your player frame",
        "A bar the size of your health and mana bars, just right of your player frame. It drains as your seal runs out, "
            .. "warns when you're fighting without one, and casts your seal when clicked. When off, a small seal button sits above the lamp instead.")
    Slider("warnMinutes", "Renew your blessings with", 1, 30, 1,
        function(v) return v .. " min left" end,
        "Your blessings count as running out when this much time is left (or a quarter of a short buff).")

    ------------------------------------------------------------------
    Header("Blessings")
    Check("targetButton", "Blessing button for your target",
        "When you target a friendly player outside your group, a button above their target frame offers the "
            .. "blessing to give them. It hides during combat.")
    Slider("reagentWarn", "Warn when Symbol of Kings is at", 0, 50, 1,
        function(v) return v == 0 and "Never" or (v .. " or fewer") end,
        "Only if you use Greater Blessings. Shows the count under the lantern and says so in chat once you drop to this many.")
    Choice("HALLOW_GREATER", "Greater Blessings", tostring(D.greaterMin),
        function() return tostring(HallowDB.greaterMin or 3) end,
        function(v) HallowDB.greaterMin = tonumber(v) or 3 end,
        { { "0", "Never" }, { "2", "When 2+ of a class need it" }, { "3", "When 3+ of a class need it" },
          { "4", "When 4+ of a class need it" }, { "5", "When 5+ of a class need it" } },
        "One Greater Blessing (Symbol of Kings) covers a whole class. Renewing one is always a single cast.")

    for _, c in ipairs(CLASSES) do
        local class, label = c[1], c[2]
        local default = "Default: " .. OrderText(ns.CLASS_PRIORITY[class] or ns.FALLBACK_PRIORITY)
        Choice("HALLOW_PRIO_" .. class, label, "default",
            function()
                local p = HallowDB.prio and HallowDB.prio[class]
                return (p and #p > 0) and table.concat(p, ",") or "default"
            end,
            function(v)
                HallowDB.prio = HallowDB.prio or {}
                HallowDB.prio[class] = (v ~= "default") and Split(v) or nil
            end,
            function()
                local list = { { "default", default } }
                local current = HallowDB.prio and HallowDB.prio[class]
                local seen = {}
                for _, o in ipairs(ORDERS) do
                    list[#list + 1] = { o, OrderText(Split(o)) }
                    seen[o] = true
                end
                if current and #current > 0 and not seen[table.concat(current, ",")] then
                    list[#list + 1] = { table.concat(current, ","), OrderText(current) .. " (custom)" }
                end
                return list
            end,
            "Hallow gives the first blessing in this order that no other paladin has already given them. "
                .. "Default follows the group role when the game sets one: tanks get Kings first, healers Wisdom.")
    end
    Button("Blessing order", "Reset all", function()
        HallowDB.prio = {}
        Changed()
    end, "Go back to the default order for every class.")

    Settings.RegisterAddOnCategory(category)
end

function O.Open()
    if InCombatLockdown() then
        O.openAfterCombat = true
        H.Print("settings will open when combat ends")
        return
    end
    O.openAfterCombat = nil
    if O.category and Settings and Settings.OpenToCategory then
        local ok = pcall(Settings.OpenToCategory, O.category:GetID())
        if ok then return end
    end
    H.Print("settings are under Options > AddOns > Hallow. Type /hallow help for commands.")
end
