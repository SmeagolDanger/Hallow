-- Run with: luajit tests/run.lua   (from the repo root)
package.path = "./tests/?.lua;" .. package.path
local M = require("mock")

local FILES = { "Data.lua", "Core.lua", "UI.lua", "UnitFrames.lua", "Options.lua", "Hallow.lua" }
local passed, failed = 0, 0

local function check(cond, msg)
    if cond then passed = passed + 1 else failed = failed + 1; print("  FAIL: " .. msg) end
end

-- Fresh client + fresh addon load. setup(M) runs before PLAYER_LOGIN.
local function boot(setup, db, charDB)
    M.Reset()
    M.Install()
    _G.HallowDB = db
    _G.HallowCharDB = charDB
    local ns = {}
    for _, f in ipairs(FILES) do
        local chunk = assert(loadfile(f))
        chunk("Hallow", ns)
    end
    M.BuildSpellNames(ns)
    if setup then setup(M) end
    ns.driver:GetScript("OnEvent")(ns.driver, "PLAYER_LOGIN")
    if not ns.disabled then
        ns.driver:GetScript("OnEvent")(ns.driver, "PLAYER_ENTERING_WORLD")
        ns.Tick()
    end
    return ns
end

local function fire(ns, event, ...) ns.driver:GetScript("OnEvent")(ns.driver, event, ...) end
local function tick(ns, seconds)
    M.now = M.now + (seconds or 1.1)
    ns.Tick()
end

local function actions(ns)
    local out = {}
    for _, a in ipairs(ns.BuildActions(M.now)) do
        out[#out + 1] = string.format("%s:%s>%s%s", a.kind, a.spell or "?", a.name or "?", a.greater and "(G)" or "")
    end
    return out
end

local function has(list, s)
    for _, v in ipairs(list) do if v == s then return true end end
    return false
end

local function count(list, pattern)
    local n = 0
    for _, s in ipairs(list) do if s:find(pattern) then n = n + 1 end end
    return n
end

local function chips(ns)
    local out = {}
    for _, b in ipairs(ns.UI.chips) do
        if b.shown then out[#out + 1] = b end
    end
    return out
end

local LOW = { 19740, 19834, 19835, 19742, 19850, 465, 10290, 643, 20154, 20287, 25780, 21082 }   -- level ~24
local SIXTY = { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 19742, 19850, 19852, 19853, 19854, 25290,
    25782, 25916, 25894, 25918, 25898, 465, 10293, 20154, 20293, 25780 }

local function paladin(extra)
    local p = { name = "Me", class = "PALADIN", isPlayer = true, auras = {} }
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end
local DEVO = { id = 643, mine = true, dur = 0 }
local MIGHT_ON_ME = { id = 19835, mine = true, left = 3000 }

------------------------------------------------------------------------
print("1. solo paladin, no buffs: lamp is the next cast, chips the rest")
do
    local ns = boot(function(m) m.Know(LOW); m.AddUnit("player", paladin()) end)
    local a = actions(ns)
    check(a[1] == "self:Devotion Aura>Me", "aura reminder first, got " .. tostring(a[1]))
    check(a[2] == "missing:Blessing of Might>Me", "might on self, got " .. tostring(a[2]))
    local lamp = ns.UI.lamp
    check(lamp.attrs.type1 == "spell" and lamp.attrs.spell1 == "Devotion Aura" and lamp.attrs.unit1 == "player",
        "lamp casts Devotion Aura on you")
    check(lamp.who.text:find("You", 1, true) and lamp.what.text == "Devotion Aura", "lamp caption: You / Devotion Aura")
    check(lamp.glow.shown and lamp.glowAnim.playing, "lamp pulses out of combat")
    check(lamp.badge.text == "2", "badge shows 2 things to do, got " .. tostring(lamp.badge.text))
    local c = chips(ns)
    check(#c == 1 and c[1].attrs.spell1 == "Blessing of Might" and c[1].attrs.unit1 == "player", "one chip: Might on you")
    check(c[1].attrs.type2 == nil and c[1].attrs.type == nil, "right-click does not cast")
    check(not ns.UI.seal.shown, "seal hidden out of combat with no enemy targeted")
    check(ns.SealState(M.now) == "missing", "seal state missing")
    local p = lamp.points[1]
    check(p and p[2] == UIParent and p[4] == 35 and p[5] == 340, "lamp sits 40px above the chat box, anchored to UIParent")
end

------------------------------------------------------------------------
print("2. everything up, then a blessing runs low")
do
    local ns = boot(function(m) m.Know(LOW); m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } })) end)
    local lamp = ns.UI.lamp
    check(#actions(ns) == 0, "nothing to do")
    check(lamp.action == nil and lamp.attrs.type1 == nil, "idle lamp casts nothing")
    check(not lamp.glow.shown and lamp.alpha == 0.45 and lamp.icon.desaturated, "idle lamp is dim and grey")
    check(lamp.who.text == "" and lamp.badge.text == "", "idle lamp has no caption")
    check(lamp.icon.texture == "Interface\\AddOns\\Hallow\\Media\\Lamp", "idle lamp shows Hallow's lantern, got " .. tostring(lamp.icon.texture))
    M.now = M.now + 46 * 60 + 30
    tick(ns)
    check(lamp.action and lamp.action.kind == "refresh" and lamp.attrs.spell1 == "Blessing of Might", "lamp: refresh Might")
    check(lamp.timer.text == "3m", "lamp timer 3m, got " .. tostring(lamp.timer.text))
    check(lamp.what.text:find("Might", 1, true) and lamp.what.text:find("3m", 1, true), "caption shows Might and time")
end

------------------------------------------------------------------------
print("3. party: respects other paladins and class priorities")
do
    local ns = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { { id = 465, mine = true, dur = 0 }, { id = 19834, mine = true, left = 3000 } } }))
        m.AddUnit("party1", { name = "Tank", class = "WARRIOR", auras = { { id = 19838, source = "party4", left = 3000 } } })
        m.AddUnit("party2", { name = "Magey", class = "MAGE" })
        m.AddUnit("party3", { name = "Holy", class = "PRIEST", auras = { { id = 19850, mine = true, left = 1800 } } })
        m.AddUnit("party4", { name = "Bow", class = "HUNTER", dead = true })
    end)
    local a = actions(ns)
    check(#a == 1 and a[1] == "missing:Blessing of Wisdom>Magey", "only Wisdom for the mage: " .. table.concat(a, ", "))
    M.units.party1.auras = {}
    fire(ns, "UNIT_AURA", "party1"); tick(ns)
    check(has(actions(ns), "missing:Blessing of Might>Tank"), "Might for the warrior once the other paladin's is gone")
    M.units.party2.range = false
    tick(ns)
    check(ns.UI.lamp.attrs.unit1 == "party1", "lamp prefers the in-range warrior, got " .. tostring(ns.UI.lamp.attrs.unit1))
    local c = chips(ns)
    check(#c == 1 and c[1].attrs.unit1 == "party2", "far mage is a chip")
end

------------------------------------------------------------------------
print("4. level 60 raid: Greater Blessings")
do
    local ns = boot(function(m)
        m.Know(SIXTY)
        m.items[21177] = 20
        m.raid = true
        m.AddUnit("raid1", paladin({ auras = { { id = 10293, mine = true, dur = 0 }, { id = 25291, mine = true, left = 3000 } } }))
        for i = 2, 6 do m.AddUnit("raid" .. i, { name = "Mage" .. i, class = "MAGE" }) end
        m.AddUnit("raid7", { name = "WarA", class = "WARRIOR" })
        m.AddUnit("raid8", { name = "WarB", class = "WARRIOR" })
        m.AddUnit("raid9", { name = "MT", class = "WARRIOR", role = "TANK" })
    end)
    local a = actions(ns)
    check(count(a, "Greater Blessing of Wisdom") == 1, "one Greater Wisdom for 5 mages: " .. table.concat(a, ", "))
    check(count(a, "Greater Blessing of Kings") == 0, "no Greater Kings while dps warriors want Might")
    check(count(a, "Greater Blessing of Might") == 1, "one Greater Might for 3 warriors")
    check(#a == 2, "two casts cover 8 people, got " .. #a)
    check(ns.UI.lamp.who.text:find(" x", 1, true) ~= nil, "lamp caption names the class and count, got " .. ns.UI.lamp.who.text)
    -- your own raid slot is still "You"
    M.units.raid1.auras = { { id = 10293, mine = true, dur = 0 } }
    fire(ns, "UNIT_AURA", "raid1"); tick(ns)
    local mine
    for _, act in ipairs(ns.BuildActions(M.now)) do if act.isPlayer then mine = act end end
    check(mine and mine.unit == "player", "your own blessing targets 'player' in a raid")
    M.units.raid1.auras = { { id = 10293, mine = true, dur = 0 }, { id = 25291, mine = true, left = 3000 } }
    fire(ns, "UNIT_AURA", "raid1"); tick(ns)
    -- two tanks, no dps warriors: one Greater Kings
    M.units.raid7 = { name = "OT", class = "WARRIOR", role = "TANK", guid = "Player-1-OT", auras = {} }
    M.units.raid8 = M.units.raid9
    M.units.raid9 = nil
    fire(ns, "GROUP_ROSTER_UPDATE"); tick(ns)
    a = actions(ns)
    check(count(a, "Greater Blessing of Kings") == 1, "two tanks share one Greater Kings: " .. table.concat(a, ", "))
    -- greater off: no Greater Kings at all, tanks fall back to Might
    SlashCmdList.HALLOW("greater off")
    a = actions(ns)
    check(count(a, "Greater") == 0, "greater off means no Greater Blessings: " .. table.concat(a, ", "))
    check(has(a, "missing:Blessing of Might>MT"), "tank gets Might with greater off")
    SlashCmdList.HALLOW("greater on")
    check(HallowDB.greaterMin == 3, "greater on restores 3")
    -- a dead dps warrior doesn't block Greater Kings
    M.units.raid9 = { name = "DeadWar", class = "WARRIOR", guid = "Player-1-DW", dead = true, auras = {} }
    fire(ns, "GROUP_ROSTER_UPDATE"); tick(ns)
    check(count(actions(ns), "Greater Blessing of Kings") == 1, "dead warrior ignored for clash")
    -- no reagents
    M.items[21177] = 0
    a = actions(ns)
    check(count(a, "^missing:Blessing of Wisdom") == 5, "five single Wisdoms without reagents")
    check(has(a, "missing:Blessing of Might>MT"), "tank falls back to Might without reagents")
end

------------------------------------------------------------------------
print("4b. Greater refreshes: one cast per class, never wipe a classmate")
do
    local ns = boot(function(m)
        m.Know(SIXTY); m.items[21177] = 20
        m.AddUnit("player", paladin({ auras = { { id = 10293, mine = true, dur = 0 }, { id = 25291, mine = true, left = 3000 } } }))
        m.AddUnit("party1", { name = "RogA", class = "ROGUE", auras = { { id = 25916, mine = true, left = 120 } } })
        m.AddUnit("party2", { name = "RogB", class = "ROGUE", auras = { { id = 25916, mine = true, left = 120 } } })
        m.AddUnit("party3", { name = "MT", class = "WARRIOR", role = "TANK", auras = { { id = 25898, mine = true, left = 120 } } })
        m.AddUnit("party4", { name = "Dps", class = "WARRIOR", auras = { { id = 25291, mine = true, left = 3000 } } })
    end)
    local a = actions(ns)
    check(count(a, "Greater Blessing of Might") == 1, "one Greater Might refresh for both rogues: " .. table.concat(a, ", "))
    check(count(a, "Greater Blessing of Kings") == 0, "no Greater Kings refresh (would wipe Dps's Might)")
    check(has(a, "refresh:Blessing of Might>MT"), "tank's expiring Kings is replaced by Might")
end

------------------------------------------------------------------------
print("5. combat: hidden data, frozen buttons, no blocked actions")
do
    local ns = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { DEVO } }))
        m.AddUnit("party1", { name = "Magey", class = "MAGE" })
    end, { sealTimer = false })     -- this test covers the lamp's own seal button
    check(has(actions(ns), "missing:Blessing of Wisdom>Magey"), "mage needs Wisdom before combat")
    local lampSpell = ns.UI.lamp.attrs.spell1
    fire(ns, "PLAYER_REGEN_DISABLED")             -- fires before lockdown
    check(ns.UI.seal.shown, "seal shown for the fight")
    M.lockdown, M.restricted, M.inCombat = true, true, true
    M.units.party1.auras = { { id = 19850, mine = true, left = 3600 } }
    local ok, err = pcall(function()
        fire(ns, "UNIT_AURA", "party1")
        fire(ns, "UNIT_AURA", M.SECRET)
        for _ = 1, 10 do tick(ns, 0.2) end
        fire(ns, "UNIT_SPELLCAST_SUCCEEDED", M.SECRET, "cast-0", M.SECRET)
        ns.UI.lamp:GetScript("OnEnter")(ns.UI.lamp)
        ns.UI.seal:GetScript("OnEnter")(ns.UI.seal)
    end)
    check(ok, "nothing in combat errors or touches a secure frame: " .. tostring(err))
    check(ns.units[M.units.party1.guid].mine == nil, "hidden data was not read")
    check(ns.UI.lamp.attrs.spell1 == lampSpell, "lamp keeps its pre-combat spell")
    check(ns.UI.lamp.glow.shown and not ns.UI.lamp.glowAnim.playing, "lamp glow is steady in combat")
    check(ns.SealState(M.now) == "unknown", "seal unknown while hidden, got " .. ns.SealState(M.now))
    fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 20287)
    check(ns.SealState(M.now) == "active", "seal active after seeing the cast")
    tick(ns, 31)
    check(ns.SealState(M.now) == "missing", "casts visible + 30s gone = seal missing")
    check(ns.UI.seal.glow.shown and ns.UI.seal.glowAnim.playing, "seal pulses in combat when it runs out")
    M.lockdown, M.restricted, M.inCombat = false, false, false
    fire(ns, "PLAYER_REGEN_ENABLED")
    tick(ns)
    check(ns.units[M.units.party1.guid].mine ~= nil, "rescanned after combat")
    check(ns.UI.lamp.attrs.spell1 == "Blessing of Might" and ns.UI.lamp.attrs.unit1 == "player", "lamp re-armed: Might on you")
    check(#chips(ns) == 0, "no chips left")
    check(not ns.UI.seal.shown, "seal hidden again after combat")
end

------------------------------------------------------------------------
print("6. lamp seal button (seal bar off) with an enemy targeted")
do
    local ns = boot(function(m) m.Know(LOW); m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } })) end,
        { sealTimer = false })
    check(not ns.UI.seal.shown, "no seal button with no target")
    M.target = { hostile = true }
    tick(ns, 0.2)
    check(ns.UI.seal.shown and ns.UI.seal.glow.shown, "seal appears and pulses with an enemy targeted")
    check(ns.UI.seal.attrs.spell1 == "Seal of Righteousness", "casts Seal of Righteousness")
    M.units.player.auras[3] = { id = 21082, mine = true, left = 30, dur = 30 }
    fire(ns, "UNIT_AURA", "player"); tick(ns)
    check(not ns.UI.seal.shown, "seal button goes away once a seal is up")
    check(HallowCharDB.lastSeal == "Seal of the Crusader", "remembers the seal (per character)")
    M.units.player.auras[3] = nil
    fire(ns, "UNIT_AURA", "player"); tick(ns)
    check(ns.UI.seal.attrs.spell1 == "Seal of the Crusader", "seal button now casts Crusader")
end

------------------------------------------------------------------------
print("7. Righteous Fury and Oath of Light")
do
    local ns = boot(function(m)
        m.Know(LOW); m.Know({ 1328548 })
        m.AddUnit("player", paladin({ role = "TANK", auras = { DEVO, MIGHT_ON_ME } }))
        m.AddUnit("party1", { name = "Bigtank", class = "WARRIOR", role = "TANK", auras = { { id = 19835, mine = true, left = 3000 } } })
    end)
    local a = actions(ns)
    check(a[1] == "self:Righteous Fury>Me", "RF reminder when you're the tank, got " .. tostring(a[1]))
    check(not has(a, "missing:Oath of Light>Bigtank"), "no new Oath suggested when you're not the healer")
    M.units.player.auras[3] = { id = 25780, mine = true, left = 200, dur = 1800 }
    fire(ns, "UNIT_AURA", "player"); tick(ns)
    check(has(actions(ns), "self:Righteous Fury>Me"), "RF refresh when under 5 min")
    -- as the healer: Oath of Light on the tank
    M.units.player.role = "HEALER"
    a = actions(ns)
    check(not has(a, "self:Righteous Fury>Me"), "no RF reminder when you're not the tank")
    check(has(a, "missing:Oath of Light>Bigtank"), "healer: Oath of Light on the tank")
    M.units.party1.auras[2] = { id = 1328548, mine = true, left = 300, dur = 300 }
    fire(ns, "UNIT_AURA", "party1"); tick(ns)
    check(not has(actions(ns), "missing:Oath of Light>Bigtank"), "Oath up")
    M.now = M.now + 250
    check(has(actions(ns), "refresh:Oath of Light>Bigtank"), "Oath refresh under 60s")
end

------------------------------------------------------------------------
print("8. click to cast, right-click to snooze")
do
    local ns = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
        m.AddUnit("party1", { name = "Magey", class = "MAGE" })
    end)
    local lamp = ns.UI.lamp
    check(lamp.attrs.spell1 == "Blessing of Wisdom", "lamp: Wisdom for the mage")
    lamp:Click("LeftButton", true); lamp:Click("LeftButton", false)
    check(M.casts[1] and M.casts[1].spell == "Blessing of Wisdom" and M.casts[1].unit == "party1", "click casts on the mage")
    lamp:Click("RightButton", true); lamp:Click("RightButton", false)
    check(#M.casts == 1, "right-click doesn't cast")
    tick(ns, 0.2)
    check(lamp.action == nil and lamp.attrs.type1 == nil, "snoozed: lamp idle")
    tick(ns, 15 * 60 + 1)
    check(lamp.attrs.spell1 == "Blessing of Wisdom", "back after 15 minutes")
end

------------------------------------------------------------------------
print("9. slash commands and layout")
do
    local ns = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
        m.AddUnit("party1", { name = "Bow", class = "HUNTER" })
        m.AddUnit("party2", { name = "Frost", class = "MAGE" })
        m.AddUnit("party3", { name = "Holy", class = "PRIEST" })
    end, { sealTimer = false })
    check(has(actions(ns), "missing:Blessing of Wisdom>Bow"), "hunter defaults to Wisdom")
    SlashCmdList.HALLOW("prio hunter might wisdom")
    check(has(actions(ns), "missing:Blessing of Might>Bow"), "hunter override to Might")
    SlashCmdList.HALLOW("prio hunter reset")
    check(has(actions(ns), "missing:Blessing of Wisdom>Bow"), "override reset")
    -- chips sit side by side without overlapping, after the lamp caption
    local c = chips(ns)
    check(#c == 2, "two chips beside the lamp, got " .. #c)
    local x1, x2 = c[1].points[1][4], c[2].points[1][4]
    check(x2 - x1 >= 104, "chips are a full name-width apart (" .. x1 .. ", " .. x2 .. ")")
    SlashCmdList.HALLOW("buttons 1")
    check(#chips(ns) == 1 and ns.UI.more.text == "+1", "chip limit shows +1")
    SlashCmdList.HALLOW("buttons 4")
    SlashCmdList.HALLOW("grow left")
    local p = chips(ns)[1].points[1]
    check(p[1] == "LEFT" and p[3] == "LEFT" and p[4] < 0, "grows left")
    SlashCmdList.HALLOW("grow up")
    p = chips(ns)[1].points[1]
    check(p[1] == "BOTTOMLEFT" and p[5] > 26, "grows up, above the seal row")
    SlashCmdList.HALLOW("grow right")
    check(not HallowDB.locked, "drag to move is on by default")
    check(ns.UI.lamp.attrs.type1 == "spell" and chips(ns)[1].attrs.type1 == "spell", "unlocked still casts")
    SlashCmdList.HALLOW("lock")
    check(HallowDB.locked and ns.UI.lamp.attrs.type1 == "spell", "locked: still armed")
    SlashCmdList.HALLOW("unlock")
    SlashCmdList.HALLOW("seal off")
    M.target = { hostile = true }; tick(ns, 0.2)
    check(not ns.UI.seal.shown, "seal off hides it even with an enemy targeted")
    SlashCmdList.HALLOW("status")
    local saw = false
    for _, line in ipairs(M.chat) do if line:find("next: Blessing of Wisdom on Bow", 1, true) then saw = true end end
    check(saw, "status prints the next cast")
    M.lockdown = true
    check(pcall(SlashCmdList.HALLOW, "unlock"), "layout commands refuse politely in combat")
    M.lockdown = false
end

------------------------------------------------------------------------
print("9b. preview shows a sample layout for 15 seconds")
do
    local ns = boot(function(m) m.Know(LOW); m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } })) end,
        { idleAlpha = 0 })
    check(not ns.UI.lamp.shown, "idle and hidden before the preview")
    SlashCmdList.HALLOW("preview")
    check(ns.UI.lamp.shown and ns.UI.lamp.alpha == 1, "preview shows the lamp")
    check(#chips(ns) == 2, "sample chips shown")
    check(ns.UI.lamp.who.text:find("Preview", 1, true) ~= nil, "lamp says Preview")
    check(ns.UI.lamp.attrs.type1 == nil, "sample lamp doesn't cast")
    for _, b in ipairs(chips(ns)) do check(b.attrs.type1 == nil, "sample chips don't cast") end
    tick(ns, 16)
    check(#chips(ns) == 0 and ns.UI.lamp.action == nil and not ns.UI.lamp.shown, "samples gone after 15 seconds")
end

------------------------------------------------------------------------
print("10. recognition by name and non-paladins")
do
    local ns = boot(function(m) m.Know(LOW); m.AddUnit("player", paladin()) end)
    local e = ns.Classify(999001, "Blessing of Might")
    check(e and e.kind == "blessing" and e.key == "MIGHT", "unknown rank of Might recognised by name")
    e = ns.Classify(999002, "Greater Blessing of Kings")
    check(e and e.key == "KINGS" and e.greater, "Greater Kings by name")
    check(ns.Classify(999003, "Blessing of Freedom").kind == "short", "Freedom is a short blessing")
    check(ns.Classify(999004, "Seal of Vengeance").kind == "seal", "any 'Seal of' is a seal")
    check(ns.Classify(999005, "Power Word: Fortitude") == nil, "other buffs ignored")
    local ns2 = boot(function(m) m.AddUnit("player", { name = "Bob", class = "MAGE", isPlayer = true }) end)
    check(ns2.disabled and ns2.UI.lamp == nil, "disabled on a mage, no frames")
end

------------------------------------------------------------------------
print("11. level 1 paladin, far-away and offline members")
do
    local ns = boot(function(m)
        m.Know({ 465, 20154 })
        m.AddUnit("player", paladin({ auras = { { id = 465, mine = true, dur = 0 } } }))
        m.AddUnit("party1", { name = "Far", class = "WARRIOR", visible = false })
        m.AddUnit("party2", { name = "Gone", class = "MAGE", offline = true })
    end)
    check(#actions(ns) == 0, "no blessings known yet: nothing to suggest")
    M.Know({ 19740 }); fire(ns, "SPELLS_CHANGED"); ns.Tick()
    local a = actions(ns)
    check(has(a, "missing:Blessing of Might>Me"), "learned Might: suggest on self")
    check(not has(a, "missing:Blessing of Might>Far"), "skip members out of sight")
    M.units.party1.visible = true; ns.Tick()
    check(has(actions(ns), "missing:Blessing of Might>Far"), "scanned once visible")
end

------------------------------------------------------------------------
print("12. tooltips and dragging")
do
    local ns = boot(function(m)
        m.Know(SIXTY); m.items[21177] = 5
        m.AddUnit("player", paladin({ auras = { { id = 10293, mine = true, dur = 0 } } }))
        m.AddUnit("party1", { name = "Tank", class = "WARRIOR", role = "TANK", auras = { { id = 25290, source = "party2", left = 900 } } })
        m.AddUnit("party2", { name = "Pal", class = "PALADIN", auras = { { id = 25898, mine = true, left = 120 } } })
    end)
    local ok, err = pcall(function()
        ns.UI.lamp:GetScript("OnEnter")(ns.UI.lamp)
        for _, b in ipairs(chips(ns)) do b:GetScript("OnEnter")(b) end
        ns.UI.seal:GetScript("OnEnter")(ns.UI.seal)
    end)
    check(ok, "tooltips render: " .. tostring(err))
    ns.UI.lamp:GetScript("OnEnter")(ns.UI.lamp)
    local text = table.concat(GameTooltip.lines, "\n")
    check(text:find("Wisdom (Pal", 1, true) ~= nil, "lamp tooltip names the other paladin's blessing")
    check(text:find("Greater Kings (you, 2m)", 1, true) ~= nil, "lamp tooltip shows our Greater Kings timer")
    check(text:find("bind a key", 1, true) ~= nil, "lamp tooltip suggests a key binding")
    -- a drag while locked must not move or save anything
    local lamp = ns.UI.lamp
    SlashCmdList.HALLOW("lock")
    lamp:GetScript("OnDragStart")(lamp)
    lamp:GetScript("OnDragStop")(lamp)
    check(HallowDB.point == nil, "locked drag saves nothing")
    SlashCmdList.HALLOW("unlock")
    local armed = lamp.attrs.spell1
    check(armed ~= nil, "lamp armed before the drag")
    lamp:GetScript("OnDragStart")(lamp)
    check(lamp.attrs.type1 == nil, "disarmed while dragging, so letting go doesn't cast")
    lamp:Click("LeftButton", false)
    check(#M.casts == 0, "release after a drag casts nothing")
    fire(ns, "UNIT_AURA", "party1"); tick(ns, 0.2)
    check(lamp.attrs.type1 == nil, "an update mid-drag doesn't re-arm or move it")
    lamp.points = { { "BOTTOMLEFT", nil, "BOTTOMLEFT", 300.4, 220.6 } }
    lamp:GetScript("OnDragStop")(lamp)
    check(HallowDB.point and HallowDB.point[4] == 300 and HallowDB.point[5] == 221 and HallowDB.point[2] == "UIParent",
        "drag saves the position")
    tick(ns, 0.2)
    check(lamp.attrs.spell1 == armed, "re-armed after the drag")
    -- settings gear appears on hover and opens the settings
    lamp:GetScript("OnEnter")(lamp)
    for _, f in ipairs(lamp.hooks.OnEnter or {}) do f(lamp) end
    check(ns.UI.gear.shown, "gear appears when hovering the lamp")
    ns.UI.gear:GetScript("OnClick")(ns.UI.gear)
    check(M.settingsOpened == 42, "gear opens Hallow's settings")
    SlashCmdList.HALLOW("reset")
    check(HallowDB.point == nil, "reset goes back above the chat")
end

------------------------------------------------------------------------
print("13. per-character memory and old saved data")
do
    local ns = boot(function(m) m.Know(LOW); m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } })) end,
        { lastSeal = "Seal of Command", lastAura = "Retribution Aura", point = { "BOTTOMLEFT", "ChatFrame1", "TOPLEFT", 0, 34 } },
        { lastSeal = "Seal of Command", lastAura = "Retribution Aura" })
    check(HallowDB.lastSeal == nil and HallowDB.point == nil, "old account-wide values cleared")
    check(ns.SealSpell() == "Seal of Righteousness", "an unknown remembered seal falls back to Righteousness")
    check(ns.AuraSpell() == "Devotion Aura", "an unknown remembered aura falls back to Devotion")
    check(HallowDB.introShown and M.chat[1] and M.chat[1]:find("lantern", 1, true), "first-run hint printed")
    check(HallowDB.version == 3 and HallowDB.locked == false, "0.3 migration: drag to move on")
end

------------------------------------------------------------------------
print("14. hidden auras out of combat, short buffs, being dead")
do
    local ns = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
        m.AddUnit("party1", { name = "Magey", class = "MAGE", auras = {
            { id = 19850, mine = true, left = 3000 }, { id = 77777, secret = true } } })
        m.AddUnit("party2", { name = "Short", class = "WARRIOR", auras = { { id = 19835, mine = true, left = 290, dur = 300 } } })
    end)
    local a = actions(ns)
    check(not has(a, "missing:Blessing of Wisdom>Magey"), "one always-hidden aura doesn't hide the rest")
    check(not has(a, "refresh:Blessing of Might>Short"), "a 5-minute buff isn't 'expiring' the moment it lands")
    M.now = M.now + 230
    check(has(actions(ns), "refresh:Blessing of Might>Short"), "...but is near the end")
    M.units.player.dead = true
    fire(ns, "PLAYER_DEAD"); tick(ns)
    check(#actions(ns) == 0 and ns.UI.lamp.action == nil, "nothing suggested while you're dead")
    M.target = { hostile = true }; tick(ns, 0.2)
    check(not ns.UI.seal.shown, "no seal nag while dead")
end

------------------------------------------------------------------------
print("15. idle opacity 0 hides the lamp, combat brings it back")
do
    local ns = boot(function(m) m.Know(LOW); m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } })) end,
        { idleAlpha = 0, sealTimer = false })
    check(not ns.UI.lamp.shown, "idle lamp hidden out of combat (can't be clicked)")
    fire(ns, "PLAYER_REGEN_DISABLED")
    M.lockdown, M.inCombat = true, true
    local ok, err = pcall(function() for _ = 1, 5 do tick(ns, 0.2) end end)
    check(ok, "combat ticks fine: " .. tostring(err))
    check(ns.UI.lamp.shown and ns.UI.lamp.alpha == 0, "shown but invisible in combat, ready to light")
    check(ns.UI.seal.shown, "seal ready in combat")
    M.lockdown, M.inCombat = false, false
    fire(ns, "PLAYER_REGEN_ENABLED"); tick(ns)
    check(not ns.UI.lamp.shown, "hidden again after combat")
end

------------------------------------------------------------------------
print("16. settings window")
do
    local ns = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
        m.AddUnit("party1", { name = "Bow", class = "HUNTER" })
        m.AddUnit("party2", { name = "Frost", class = "MAGE" })
        m.AddUnit("party3", { name = "Stab", class = "ROGUE" })
    end)
    check(M.settingsRegistered and M.settingsRegistered.name == "Hallow", "registered under Options > AddOns")
    local S = M.settings
    for _, var in ipairs({ "HALLOW_LOCKED", "HALLOW_SCALE", "HALLOW_GROW", "HALLOW_MAXBUTTONS", "HALLOW_IDLEALPHA",
        "HALLOW_SOUND", "HALLOW_AURA", "HALLOW_SEAL", "HALLOW_RF", "HALLOW_OATH", "HALLOW_WARNMINUTES",
        "HALLOW_GREATER", "HALLOW_PRIO_PALADIN", "HALLOW_PRIO_WARRIOR", "HALLOW_PRIO_WARLOCK" }) do
        check(S[var] ~= nil, "setting " .. var)
    end
    check(S.HALLOW_SCALE.get() == 100 and S.HALLOW_IDLEALPHA.get() == 45, "sliders show percent")
    S.HALLOW_SCALE.set(150)
    check(HallowDB.scale == 1.5 and ns.UI.lamp.scale == 1.5, "size slider resizes the lamp straight away")
    S.HALLOW_GROW.set("LEFT")
    check(chips(ns)[1].points[1][4] < 0, "direction dropdown moves the chips straight away")
    S.HALLOW_MAXBUTTONS.set(1)
    check(#chips(ns) == 1 and ns.UI.more.text == "+1", "chip count slider applies")
    check(S.HALLOW_PRIO_HUNTER.get() == "default", "class order starts at default")
    local opts = S.HALLOW_PRIO_HUNTER.optionsFn()
    check(#opts == 7 and opts[1].label == "Default: Wisdom > Kings > Might", "7 choices, default labelled: " .. tostring(opts[1].label))
    S.HALLOW_PRIO_HUNTER.set("MIGHT,KINGS,WISDOM")
    check(has(actions(ns), "missing:Blessing of Might>Bow"), "hunter order from the dropdown")
    SlashCmdList.HALLOW("prio rogue wisdom")
    opts = S.HALLOW_PRIO_ROGUE.optionsFn()
    check(opts[#opts].label == "Wisdom (custom)" and S.HALLOW_PRIO_ROGUE.get() == "WISDOM", "a slash-command order shows as custom")
    for _, init in ipairs(M.settingsInits) do
        if init.button == "Blessing order" then init.onClick() end
    end
    check(next(HallowDB.prio) == nil, "Reset all clears every class order")
    S.HALLOW_GREATER.set("0")
    check(HallowDB.greaterMin == 0 and S.HALLOW_GREATER.get() == "0", "greater dropdown")
    S.HALLOW_SEAL.set(false)
    check(HallowDB.seal == false and not ns.UI.seal.shown, "seal checkbox")
    M.lockdown = true
    SlashCmdList.HALLOW("")
    check(M.settingsOpened == nil, "not opened in combat")
    M.lockdown = false
    fire(ns, "PLAYER_REGEN_ENABLED")
    check(M.settingsOpened == 42, "opens when combat ends")
    M.settingsOpened = nil
    SlashCmdList.HALLOW("")
    check(M.settingsOpened == 42, "/hallow opens the settings window")
    local headers = 0
    for _, init in ipairs(M.settingsInits) do if init.header then headers = headers + 1 end end
    check(headers == 3, "three sections, got " .. headers)
end

------------------------------------------------------------------------
print("17. Blessing of Kings (trained at 20)")
do
    local ns = boot(function(m)
        m.Know(LOW); m.Know({ 20217 })
        m.AddUnit("player", paladin({ auras = { DEVO } }))
        m.AddUnit("party1", { name = "Stab", class = "ROGUE" })
        m.AddUnit("party2", { name = "MT", class = "WARRIOR", role = "TANK" })
        m.AddUnit("party3", { name = "Pal", class = "PALADIN", auras = { { id = 20217, source = "party3", left = 3000 } } })
    end)
    local a = actions(ns)
    check(has(a, "missing:Blessing of Kings>Me"), "Kings on yourself: " .. table.concat(a, ", "))
    check(has(a, "missing:Blessing of Might>Stab"), "Might for the rogue")
    check(has(a, "missing:Blessing of Kings>MT"), "Kings for the tank")
    check(has(a, "missing:Blessing of Might>Pal"), "other paladin already has Kings from someone else: Might")
    M.units.player.auras[2] = { id = 20217, mine = true, left = 3000 }
    fire(ns, "UNIT_AURA", "player"); tick(ns)
    check(not has(actions(ns), "missing:Blessing of Kings>Me"), "done once Kings is on you")
end

------------------------------------------------------------------------
print("18. blessing button for your target")
do
    local KINGS = { 20217 }
    local ns = boot(function(m)
        m.Know(LOW); m.Know(KINGS)
        m.AddUnit("player", paladin({ auras = { DEVO, { id = 20217, mine = true, left = 3000 } } }))
        m.AddUnit("party1", { name = "Buddy", class = "MAGE", auras = { { id = 19850, mine = true, left = 3000 } } })
    end)
    local UF = ns.UnitFrames
    local b = UF.target
    check(b and b.parent == TargetFrame and b.secure, "secure button on the target frame")
    check(b.points[1][1] == "BOTTOMLEFT" and b.points[1][2] == TargetFrame.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer
        and b.points[1][5] == 20, "sits just above the target's health bar")
    check(not b.shown, "hidden with no target")
    check(_G["BINDING_NAME_CLICK HallowTargetButton:LeftButton"] ~= nil, "has a key binding")

    M.target = { name = "Stranger", class = "MAGE", guid = "Player-2-1", auras = {} }
    fire(ns, "PLAYER_TARGET_CHANGED")
    check(b.shown and b.attrs.spell1 == "Blessing of Wisdom" and b.attrs.unit1 == "target", "Wisdom for a stranger mage")
    check(b.what.text == "Wisdom" and b.who.text:find("Stranger", 1, true), "shows the blessing and their name")
    b:Click("LeftButton", false)
    check(M.casts[1] and M.casts[1].spell == "Blessing of Wisdom" and M.casts[1].unit == "target", "click casts on your target")

    M.target.auras = { { id = 19850, mine = true, left = 3000 } }
    tick(ns, 0.2)
    check(not b.shown, "gone once they have your blessing")
    M.target.auras = { { id = 19850, source = "other", left = 3000 } }
    tick(ns, 0.2)
    check(b.shown and b.attrs.spell1 == "Blessing of Kings", "another paladin's Wisdom: offers Kings")
    M.target = { name = "Swordy", class = "WARRIOR", guid = "Player-2-2", auras = {} }
    fire(ns, "PLAYER_TARGET_CHANGED")
    check(b.attrs.spell1 == "Blessing of Might", "Might for a warrior")
    M.target.auras = { { id = 19835, mine = true, left = 200, dur = 3600 } }
    tick(ns, 0.2)
    check(b.shown and b.action.kind == "refresh" and b.who.text:find("3m left", 1, true), "renews yours when it's running out")

    M.target = M.units.party1
    fire(ns, "PLAYER_TARGET_CHANGED")
    check(not b.shown, "group members are the lamp's job")
    M.target = { hostile = true }
    fire(ns, "PLAYER_TARGET_CHANGED")
    check(not b.shown, "nothing for an enemy")
    M.target = { name = "Npc", class = "PALADIN", guid = "Creature-1", npc = true, auras = {} }
    fire(ns, "PLAYER_TARGET_CHANGED")
    check(not b.shown, "nothing for NPCs")

    -- combat: taken away before lockdown, back afterwards
    M.target = { name = "Stranger", class = "MAGE", guid = "Player-2-1", auras = {} }
    fire(ns, "PLAYER_TARGET_CHANGED")
    check(b.shown, "shown before combat")
    fire(ns, "PLAYER_REGEN_DISABLED")
    check(not b.shown and b.attrs.type1 == nil, "hidden and disarmed as combat starts")
    M.lockdown, M.inCombat, M.restricted = true, true, true
    local ok, err = pcall(function()
        M.target = { name = "Other", class = "ROGUE", guid = "Player-2-3", auras = {} }
        fire(ns, "PLAYER_TARGET_CHANGED")
        for _ = 1, 5 do tick(ns, 0.2) end
    end)
    check(ok, "changing target in combat is safe: " .. tostring(err))
    check(not b.shown, "stays hidden in combat")
    M.lockdown, M.inCombat, M.restricted = false, false, false
    fire(ns, "PLAYER_REGEN_ENABLED"); tick(ns, 0.2)
    check(b.shown and b.attrs.spell1 == "Blessing of Might", "back after combat for the new target")

    b:Click("RightButton", false)
    tick(ns, 0.2)
    check(not b.shown, "right-click skips this player")
    M.target = { name = "Stranger", class = "MAGE", guid = "Player-2-1", auras = {} }
    fire(ns, "PLAYER_TARGET_CHANGED")
    check(b.shown, "other players still offered")
    M.settings.HALLOW_TARGETBUTTON.set(false)
    tick(ns, 0.2)
    check(not b.shown, "setting turns it off")
end

------------------------------------------------------------------------
print("19. seal bar beside your player frame")
do
    local ns = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
    end)
    local b = ns.UnitFrames.seal
    check(b and b.parent == PlayerFrame and b.secure, "secure bar on the player frame")
    local p = b.points[1]
    check(p[1] == "TOPLEFT" and p[2] == PlayerFrame.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer
        and p[3] == "TOPRIGHT" and p[4] == 31 and p[5] == 0, "level with your health bar, right of the frame")
    check(not ns.UI.seal.shown and not ns.UI.seal.enabled, "the lamp's seal button steps aside")
    check(b.attrs.type1 == "spell" and b.attrs.spell1 == "Seal of Righteousness" and b.attrs.unit1 == "player", "click casts your seal")
    check(not b.shown, "hidden with no seal and nothing to fight")

    M.units.player.auras[3] = { id = 20287, mine = true, left = 30, dur = 30 }
    fire(ns, "UNIT_AURA", "player"); tick(ns, 0.2)
    check(b.shown and b.left.text == "30" and b.name.text == "Righteousness", "counts down: " .. tostring(b.left.text))
    check(b.bar.value and b.bar.value > 0.99, "bar full at the start")
    tick(ns, 26)
    check(b.left.text == "4" and b.bar.value < 0.15, "drains: " .. tostring(b.left.text) .. " " .. tostring(b.bar.value))
    M.units.player.auras[3] = nil          -- the seal buff falls off
    fire(ns, "UNIT_AURA", "player"); tick(ns, 5)
    check(not b.shown, "hidden when it runs out and nothing needs it")
    M.target = { hostile = true }; tick(ns, 0.2)
    check(b.shown and b.left.text == "!" and b.name.text:find("No seal", 1, true), "warns: no seal with an enemy targeted")

    fire(ns, "PLAYER_REGEN_DISABLED")
    check(b.shown, "shown as combat starts")
    M.lockdown, M.inCombat, M.restricted = true, true, true
    local ok, err = pcall(function()
        fire(ns, "UNIT_AURA", M.SECRET); tick(ns, 0.2)
    end)
    check(ok, "combat update is safe: " .. tostring(err))
    check(b.left.text == "?", "shows ? when combat hides your buffs")
    fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "c", 21082); tick(ns, 0.2)
    check(b.left.text == "30" and b.name.text == "Crusader", "a seen seal cast restarts it in combat")
    tick(ns, 31)
    check(b.shown and b.left.text == "!" and b.alpha == 1, "runs out mid-fight: red warning")
    M.lockdown, M.inCombat, M.restricted = false, false, false
    M.target = nil
    fire(ns, "PLAYER_REGEN_ENABLED"); tick(ns, 0.2)
    check(not b.shown, "goes away after the fight")
    check(b.attrs.spell1 == "Seal of the Crusader", "click now casts the seal you used")
    SlashCmdList.HALLOW("sealtimer off"); tick(ns, 0.2)
    M.target = { hostile = true }; tick(ns, 0.2)
    check(not b.shown and ns.UI.seal.shown, "off: the lamp's seal button comes back")
end

------------------------------------------------------------------------
print("20. target button: next blessing in their class order")
do
    local ns = boot(function(m)
        m.Know(LOW); m.Know({ 20217 })
        m.AddUnit("player", paladin({ auras = { DEVO, { id = 20217, mine = true, left = 3000 } } }))
    end)
    local b = ns.UnitFrames.target
    local function target(class, auras)
        M.target = { name = "Someone", class = class, guid = "Player-3-" .. class .. #auras, auras = auras }
        fire(ns, "PLAYER_TARGET_CHANGED")
        return b.shown and b.attrs.spell1 or nil
    end
    local OTHER_MIGHT = { id = 19838, source = "other", left = 3000 }
    local OTHER_KINGS = { id = 20217, source = "other", left = 3000 }
    local OTHER_WIS = { id = 19854, source = "other", left = 3000 }
    check(target("WARRIOR", {}) == "Blessing of Might", "warrior: Might first")
    check(target("WARRIOR", { OTHER_MIGHT }) == "Blessing of Kings", "warrior with Might: Kings next")
    check(target("WARRIOR", { OTHER_MIGHT, OTHER_KINGS }) == nil, "warrior with both: nothing useful left (no Wisdom for rage users)")
    check(target("PALADIN", { OTHER_KINGS }) == "Blessing of Might", "paladin with Kings: Might next")
    check(target("PALADIN", { OTHER_KINGS, OTHER_MIGHT }) == "Blessing of Wisdom", "paladin with Kings and Might: Wisdom")
    check(target("PRIEST", { OTHER_WIS }) == "Blessing of Kings", "priest with Wisdom: Kings next")
    check(target("HUNTER", { OTHER_WIS, OTHER_KINGS }) == "Blessing of Might", "hunter with Wisdom and Kings: Might")

    -- one of yours that isn't the best: offer to swap
    local spell = target("WARRIOR", { { id = 19850, mine = true, left = 3000 } })
    check(spell == "Blessing of Might" and b.action.kind == "upgrade" and b.action.replaces == "WISDOM",
        "your Wisdom on a warrior: swap for Might")
    check(b.who.text:find("replaces your Wisdom", 1, true) ~= nil, "says what it replaces")
    spell = target("WARRIOR", { { id = 19835, mine = true, left = 3000 }, OTHER_MIGHT })
    check(spell == "Blessing of Kings" and b.action.kind == "upgrade", "your Might is redundant with another paladin's: Kings instead")
    check(target("WARRIOR", { { id = 19835, mine = true, left = 3000 } }) == nil, "your Might on a warrior: already right")
    check(target("WARRIOR", { { id = 19850, mine = true, left = 100 }, OTHER_MIGHT, OTHER_KINGS }) == nil,
        "nothing better and yours is useless for them: don't renew it")

    -- your own order from settings
    M.settings.HALLOW_PRIO_WARRIOR.set("KINGS,MIGHT,WISDOM")
    check(target("WARRIOR", {}) == "Blessing of Kings", "custom order: Kings first")
    check(target("WARRIOR", { OTHER_KINGS }) == "Blessing of Might", "custom order: Might next")
    check(target("WARRIOR", { OTHER_KINGS, OTHER_MIGHT }) == "Blessing of Wisdom", "custom order: Wisdom last")
end

------------------------------------------------------------------------
print("21. resurrect dead group members")
do
    local ns = boot(function(m)
        m.Know(LOW); m.Know({ 7328, 10322 })
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
        m.AddUnit("party1", { name = "Stab", class = "ROGUE", dead = true })
        m.AddUnit("party2", { name = "Heals", class = "PRIEST", role = "HEALER", dead = true })
        m.AddUnit("party3", { name = "Tank", class = "WARRIOR", role = "TANK", dead = true })
        m.AddUnit("party4", { name = "Magey", class = "MAGE" })
    end)
    local a = actions(ns)
    check(a[1] == "rez:Redemption>Heals" and a[2] == "rez:Redemption>Tank" and a[3] == "rez:Redemption>Stab",
        "rez first, healer then tank then the rest: " .. table.concat(a, ", "))
    check(a[4] == "missing:Blessing of Wisdom>Magey", "then blessings for the living")
    check(ns.UI.lamp.attrs.spell1 == "Redemption" and ns.UI.lamp.attrs.unit1 == "party2", "lamp: rez the healer")
    check(ns.UI.lamp.what.text == "Redemption" and ns.UI.lamp.who.text:find("Heals", 1, true), "caption names them")

    M.units.party2.incomingRez = true
    tick(ns)
    check(not has(actions(ns), "rez:Redemption>Heals"), "someone else is already resurrecting the healer")

    -- we resurrect the rogue: not offered again while they decide
    fire(ns, "UNIT_SPELLCAST_SENT", "player", "Stab", "cast-9", 10322)
    fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "cast-9", 10322)
    tick(ns)
    check(not has(actions(ns), "rez:Redemption>Stab"), "just resurrected: waiting for them to accept")
    tick(ns, 61)
    check(has(actions(ns), "rez:Redemption>Stab"), "offered again if they let it expire")
    M.units.party1.dead = false
    tick(ns)
    check(not has(actions(ns), "rez:Redemption>Stab"), "gone once they're alive")

    M.units.party3.offline = true
    tick(ns)
    check(not has(actions(ns), "rez:Redemption>Tank"), "skip offline players")

    local ok, err = pcall(function()
        fire(ns, "PLAYER_REGEN_DISABLED")
        M.lockdown, M.inCombat, M.restricted = true, true, true
        fire(ns, "UNIT_SPELLCAST_SENT", M.SECRET, M.SECRET, M.SECRET, M.SECRET)
        fire(ns, "UNIT_SPELLCAST_SUCCEEDED", M.SECRET, M.SECRET, M.SECRET)
        tick(ns, 0.2)
        M.lockdown, M.inCombat, M.restricted = false, false, false
        fire(ns, "PLAYER_REGEN_ENABLED")
    end)
    check(ok, "hidden cast events in combat are safe: " .. tostring(err))

    M.units.party3.offline = false
    M.units.player.dead = true
    check(#actions(ns) == 0, "nothing while you're dead yourself")
    M.units.player.dead = false
    SlashCmdList.HALLOW("rez off")
    check(not has(actions(ns), "rez:Redemption>Tank"), "can be turned off")
    M.settings.HALLOW_REZ.set(true)
    check(has(actions(ns), "rez:Redemption>Tank"), "settings checkbox turns it back on")

    local ns2 = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
        m.AddUnit("party1", { name = "Stab", class = "ROGUE", dead = true })
    end)
    check(#actions(ns2) == 0, "no Redemption trained yet: nothing offered")
end

------------------------------------------------------------------------
print("22. Symbol of Kings")
do
    local ns = boot(function(m)
        m.Know(SIXTY); m.items[21177] = 12
        m.AddUnit("player", paladin({ auras = { { id = 10293, mine = true, dur = 0 }, { id = 25291, mine = true, left = 3000 } } }))
        for i = 1, 3 do m.AddUnit("party" .. i, { name = "Mage" .. i, class = "MAGE" }) end
    end)
    local lamp = ns.UI.lamp
    local badge = lamp.reagent
    check(not badge.shown, "no badge with plenty")
    check(lamp.what.text:find("Greater Wisdom", 1, true) and lamp.what.text:find("12 symbols", 1, true),
        "lamp shows the count with a Greater Blessing: " .. lamp.what.text)
    lamp:GetScript("OnEnter")(lamp)
    check(table.concat(GameTooltip.lines, "\n"):find("Symbol of Kings | 12", 1, true), "tooltip shows the count")

    M.chat = {}
    M.items[21177] = 10
    fire(ns, "BAG_UPDATE_DELAYED"); tick(ns, 0.2)
    check(badge.shown and badge.text.text == "10", "badge at the warning level")
    check(M.chat[1] and M.chat[1]:find("running low: 10 left", 1, true), "one chat note: " .. tostring(M.chat[1]))
    M.items[21177] = 9
    fire(ns, "BAG_UPDATE_DELAYED"); tick(ns, 0.2)
    check(#M.chat == 1 and badge.text.text == "9", "no repeat note while low")
    M.items[21177] = 0
    fire(ns, "BAG_UPDATE_DELAYED"); tick(ns, 1.1)
    check(badge.text.text == "0" and M.chat[2] and M.chat[2]:find("out of Symbol of Kings", 1, true), "out: says so")
    check(not ns.UI.lamp.what.text:find("Greater", 1, true), "Greater Blessings pause at 0")
    M.items[21177] = 40
    fire(ns, "BAG_UPDATE_DELAYED"); tick(ns, 0.2)
    check(not badge.shown, "restocked: badge gone")
    M.settings.HALLOW_REAGENTWARN.set(0)
    M.items[21177] = 2; tick(ns, 0.2)
    check(not badge.shown, "warning level 0: never")
    M.settings.HALLOW_REAGENTWARN.set(10)
    SlashCmdList.HALLOW("greater off"); tick(ns, 0.2)
    check(not badge.shown, "Greater Blessings off: reagents don't matter")

    local ns2 = boot(function(m)
        m.Know(LOW)
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
    end)
    check(not ns2.UI.lamp.reagent.shown, "no Greater Blessings trained: no badge")
end

------------------------------------------------------------------------
print("23. reminders you don't want go away")
do
    local ns = boot(function(m)
        m.Know(LOW); m.Know({ 1328548 })
        m.AddUnit("player", paladin({ auras = { DEVO, MIGHT_ON_ME } }))
        m.AddUnit("party1", { name = "Tanky", class = "WARRIOR", role = "TANK", auras = { { id = 19835, mine = true, left = 3000 } } })
    end)
    -- you cast Righteous Fury once, not as the tank: no nagging, running out or after
    fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "c1", 25780)
    M.units.player.auras[3] = { id = 25780, mine = true, left = 1800, dur = 1800 }
    fire(ns, "UNIT_AURA", "player"); tick(ns)
    check(not has(actions(ns), "self:Righteous Fury>Me"), "RF up, not tanking: quiet")
    M.units.player.auras[3] = { id = 25780, mine = true, left = 100, dur = 1800 }
    fire(ns, "UNIT_AURA", "player"); tick(ns)
    check(not has(actions(ns), "self:Righteous Fury>Me"), "RF running out, not tanking: quiet")
    M.units.player.auras[3] = nil
    fire(ns, "UNIT_AURA", "player"); tick(ns, 60)
    check(not has(actions(ns), "self:Righteous Fury>Me"), "RF gone, not tanking: quiet")
    -- a used Oath you let lapse doesn't come back unless you're the healer
    M.units.party1.auras[2] = { id = 1328548, mine = true, left = 300, dur = 300 }
    fire(ns, "UNIT_AURA", "party1"); tick(ns)
    M.units.party1.auras[2] = nil
    fire(ns, "UNIT_AURA", "party1"); tick(ns, 2)
    check(not has(actions(ns), "missing:Oath of Light>Tanky"), "lapsed Oath, not the healer: quiet")

    -- as the tank, right-click dismisses RF until you cast it again
    M.units.player.role = "TANK"
    tick(ns)
    local lamp = ns.UI.lamp
    check(lamp.attrs.spell1 == "Righteous Fury", "tank without RF: lamp offers it")
    lamp:GetScript("OnEnter")(lamp)
    check(table.concat(GameTooltip.lines, "\n"):find("until I cast it again", 1, true), "tooltip says right-click dismisses")
    lamp:Click("RightButton", false); tick(ns, 0.2)
    check(not has(actions(ns), "self:Righteous Fury>Me"), "dismissed")
    tick(ns, 20 * 60)
    check(not has(actions(ns), "self:Righteous Fury>Me"), "still quiet 20 minutes later (not a 15 min snooze)")
    fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "c2", 25780)
    M.units.player.auras[3] = { id = 25780, mine = true, left = 100, dur = 1800 }
    fire(ns, "UNIT_AURA", "player"); tick(ns)
    check(has(actions(ns), "self:Righteous Fury>Me"), "cast it again: reminders are back")

    -- blessings on people are still a 15 minute snooze
    M.units.party1.auras = {}
    fire(ns, "UNIT_AURA", "party1"); tick(ns)
    check(has(actions(ns), "missing:Blessing of Might>Tanky") or has(actions(ns), "missing:Blessing of Kings>Tanky"), "tank needs a blessing")
    ns.Snooze(M.units.party1.guid)
    check(not ns.dismissed[M.units.party1.guid] and ns.snooze[M.units.party1.guid], "blessing snooze is timed")
end

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
