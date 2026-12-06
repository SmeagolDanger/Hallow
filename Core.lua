-- Hallow: buff scanning and the blessing planner.
--
-- WoW: Forever runs the Midnight addon rules: while restrictions are active
-- (combat, boss encounters, PvP matches) aura data comes back as "secret"
-- values that addons cannot read, compare or do maths on. Hallow checks
-- isSecret() before touching any value the client hands it, scans only when
-- data is readable, and keeps what it last saw (expiry times keep counting
-- down) in between.
local ADDON, ns = ...
local H = ns

local isSecret = issecretvalue or function() return false end
H.isSecret = isSecret

H.units = {}          -- guid -> unit record
H.tokenToGuid = {}    -- "party2" -> guid
H.self = { stale = true }
H.known = {}          -- blessing key -> { single = name, greater = name }
H.knownAuraNames, H.knownSealNames = {}, {}
H.snooze = {}         -- guid / "self:aura" / "class:MAGE:WISDOM" -> time the snooze ends
H.actions = {}
H.byId, H.byName, H.labelToKey = {}, {}, {}
H.char = {}           -- per-character memory (HallowCharDB once loaded)
H.rezPending = {}     -- guid -> time our resurrect offer runs out (they may still be deciding)
H.rezSent = {}        -- castGUID -> guid, between UNIT_SPELLCAST_SENT and _SUCCEEDED

local SNOOZE_SECONDS = 15 * 60
local OATH_WARN = 60
-- Reminders for your own optional buffs that you dismissed (right-click).
-- They stay quiet until you cast that spell again.
H.dismissed = {}           -- "self:aura" / "self:rf" / "oath" -> true
local CAST_CLEARS = { aura = "self:aura", rf = "self:rf", oath = "oath" }

------------------------------------------------------------------------
-- Small safe wrappers around client API
------------------------------------------------------------------------

local function Call(fn, ...)
    if not fn then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c
end
H.Call = Call

local function Safe(v)               -- nil for secret values
    if isSecret(v) then return nil end
    return v
end
H.Safe = Safe

function H.SpellName(id)
    if not id then return nil end
    local n = Safe(Call(C_Spell and C_Spell.GetSpellName, id))
    if not n and GetSpellInfo then n = Safe(Call(GetSpellInfo, id)) end
    return n
end

function H.SpellIcon(spell)
    if not spell then return nil end
    local t = Safe(Call(C_Spell and C_Spell.GetSpellTexture, spell))
    if not t and GetSpellTexture then t = Safe(Call(GetSpellTexture, spell)) end
    return t
end

function H.Knows(id)
    if Safe(Call(C_SpellBook and C_SpellBook.IsSpellKnown, id)) then return true end
    if Safe(Call(IsSpellKnown, id)) then return true end
    if Safe(Call(IsPlayerSpell, id)) then return true end
    return false
end

local function BestKnown(list)
    for i = #list, 1, -1 do
        if H.Knows(list[i]) then return list[i] end
    end
    return nil
end

function H.Reagents()
    local n = Safe(Call(C_Item and C_Item.GetItemCount, ns.SYMBOL_OF_KINGS))
    if n == nil then n = Safe(Call(GetItemCount, ns.SYMBOL_OF_KINGS)) end
    return tonumber(n) or 0
end

function H.GreaterAllowed()
    return ((HallowDB and HallowDB.greaterMin) or 3) > 0 and H.Reagents() > 0
end

function H.InRange(spell, unit)
    if unit == "player" then return true end
    local r = Call(C_Spell and C_Spell.IsSpellInRange, spell, unit)
    if isSecret(r) or r == nil then
        local u = Call(UnitInRange, unit)
        if isSecret(u) or u == nil then return true end   -- unknown: don't dim
        return u and true or false
    end
    return r and true or false
end

function H.AurasRestricted()
    local r = Call(C_Secrets and C_Secrets.ShouldAurasBeSecret)
    if not isSecret(r) and r ~= nil then return r and true or false end
    return InCombatLockdown() and true or false
end

function H.PlayerDead()
    return Safe(Call(UnitIsDeadOrGhost, "player")) and true or false
end

------------------------------------------------------------------------
-- Spell recognition
------------------------------------------------------------------------

local function Register(id, entry)
    H.byId[id] = entry
    local name = H.SpellName(id)
    if name and not H.byName[name] then H.byName[name] = entry end
end

function H.BuildSpellTables()
    H.byId, H.byName, H.labelToKey = {}, {}, {}
    for key, b in pairs(ns.BLESSINGS) do
        H.labelToKey[b.label] = key
        for _, id in ipairs(b.single) do Register(id, { kind = "blessing", key = key }) end
        for _, id in ipairs(b.greater) do Register(id, { kind = "blessing", key = key, greater = true }) end
    end
    for _, id in ipairs(ns.SHORT_BLESSINGS) do Register(id, { kind = "short" }) end
    for _, id in ipairs(ns.AURAS) do Register(id, { kind = "aura" }) end
    for _, id in ipairs(ns.SEALS) do Register(id, { kind = "seal" }) end
    Register(ns.RIGHTEOUS_FURY, { kind = "rf" })
    Register(ns.OATH_OF_LIGHT, { kind = "oath" })
end

function H.Classify(spellId, name)
    local e = spellId and H.byId[spellId]
    if e then return e end
    if type(name) ~= "string" then return nil end
    e = H.byName[name]
    if e then return e end
    for _, p in ipairs(ns.NAME_PATTERNS) do
        local cap = name:match(p.pattern)
        if cap then
            if p.kind ~= "blessing" then return { kind = p.kind } end
            local key = H.labelToKey[cap]
            if key then return { kind = "blessing", key = key, greater = p.greater } end
            return { kind = "short" }    -- some other "Blessing of X": not one we keep up
        end
    end
    return nil
end

local function KnownNames(list)
    local set = {}
    for _, id in ipairs(list) do
        if H.Knows(id) then
            local n = H.SpellName(id)
            if n then set[n] = true end
        end
    end
    return set
end

function H.RefreshKnown()
    H.known = {}
    for key, b in pairs(ns.BLESSINGS) do
        local s, g = BestKnown(b.single), BestKnown(b.greater)
        if s or g then
            H.known[key] = { single = s and H.SpellName(s), greater = g and H.SpellName(g) }
        end
    end
    H.knownAuraNames = KnownNames(ns.AURAS)
    H.knownSealNames = KnownNames(ns.SEALS)
    H.knowsAnyAura = next(H.knownAuraNames) ~= nil
    H.knowsAnySeal = next(H.knownSealNames) ~= nil
    H.knowsRF = H.Knows(ns.RIGHTEOUS_FURY)
    H.knowsOath = H.Knows(ns.OATH_OF_LIGHT)
    local rez = BestKnown(ns.REDEMPTION)
    H.rezSpell = rez and H.SpellName(rez) or nil
end

-- Do you use Greater Blessings (so Symbol of Kings matters)?
function H.UsesGreater()
    if ((HallowDB and HallowDB.greaterMin) or 3) <= 0 then return false end
    for _, k in pairs(H.known) do
        if k.greater then return true end
    end
    return false
end

-- The aura / seal to cast: the one this character last used, if it still knows it.
function H.AuraSpell()
    local n = H.char.lastAura
    if n and H.knownAuraNames[n] then return n end
    return H.SpellName(ns.DEFAULT_AURA)
end

function H.SealSpell()
    local n = H.char.lastSeal
    if n and H.knownSealNames[n] then return n end
    return H.SpellName(ns.DEFAULT_SEAL)
end

-- Spell to cast for a blessing type: name, isGreater (or nil if we can't).
function H.ChooseSpell(key, wantGreater)
    local k = H.known[key]
    if not k then return nil end
    local greaterOk = k.greater and H.GreaterAllowed()
    if wantGreater and greaterOk then return k.greater, true end
    if k.single then return k.single, false end
    if greaterOk then return k.greater, true end
    return nil
end

------------------------------------------------------------------------
-- Roster and scanning
------------------------------------------------------------------------

function H.RosterTokens()
    local list = {}
    if IsInRaid() then
        for i = 1, (GetNumGroupMembers() or 0) do list[#list + 1] = "raid" .. i end
    else
        list[1] = "player"
        local n = GetNumSubgroupMembers and GetNumSubgroupMembers() or math.max((GetNumGroupMembers() or 1) - 1, 0)
        for i = 1, n do list[#list + 1] = "party" .. i end
    end
    return list
end

function H.RebuildRoster()
    local fresh, map = {}, {}
    H.playerGUID = Safe(UnitGUID("player")) or H.playerGUID
    for _, token in ipairs(H.RosterTokens()) do
        if UnitExists(token) then
            local guid = Safe(UnitGUID(token))
            if guid then
                local u = H.units[guid]
                if not u then u = { guid = guid, dirty = true } end
                u.unit = token
                u.isPlayer = (guid == H.playerGUID)
                u.name = Safe(UnitName(token)) or u.name or "?"
                local _, class = UnitClass(token)
                u.class = Safe(class) or u.class
                u.role = Safe(Call(UnitGroupRolesAssigned, token)) or "NONE"
                fresh[guid] = u
                map[token] = guid
            end
        end
    end
    if H.playerGUID then map.player = H.playerGUID end
    H.units, H.tokenToGuid = fresh, map
    H.changed = true
end

-- Helpful auras on a unit, or nil when they can't be read right now.
-- partialOK: skip individual hidden auras (some spells are always hidden)
-- instead of giving up, as long as something was readable.
function H.ReadBuffs(unit, partialOK)
    local ok, list = pcall(function()
        local raw = {}
        if C_UnitAuras and C_UnitAuras.GetUnitAuras then
            local auras = C_UnitAuras.GetUnitAuras(unit, "HELPFUL")
            if isSecret(auras) or type(auras) ~= "table" or (issecrettable and issecrettable(auras)) then return nil end
            for i = 1, #auras do raw[i] = auras[i] end
        elseif C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            for i = 1, 255 do
                local a = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
                if isSecret(a) then return nil end
                if not a then break end
                raw[i] = a
            end
        else
            return nil
        end
        local out, hidden = {}, 0
        for i = 1, #raw do
            local a = raw[i]
            local bad = isSecret(a) or type(a) ~= "table" or isSecret(a.spellId) or isSecret(a.name)
                or isSecret(a.expirationTime) or isSecret(a.duration)
            if bad then
                if not partialOK then return nil end
                hidden = hidden + 1
            else
                out[#out + 1] = a
            end
        end
        if hidden > 0 and #out == 0 then return nil end
        return out
    end)
    if ok then return list end
    return nil
end

function H.IsMine(a)
    if Safe(a.isFromPlayerOrPlayerPet) then return true end
    local src = Safe(a.sourceUnit)
    if src then return Safe(Call(UnitIsUnit, src, "player")) and true or false end
    return false
end

function H.SourceName(a)
    local src = Safe(a.sourceUnit)
    return src and Safe(Call(UnitName, src)) or nil
end

-- Sort a unit's readable buffs into blessings (by type), our own blessing,
-- our Oath of Light and (withSelf) our aura / seal / Righteous Fury.
function H.ParseBuffs(auras, withSelf)
    local blessings, mine, oath = {}, nil, nil
    local me = withSelf and {} or nil
    for i = 1, #auras do
        local a = auras[i]
        local e = H.Classify(a.spellId, a.name)
        if e then
            local isMine = H.IsMine(a)
            local exp, dur = tonumber(a.expirationTime) or 0, tonumber(a.duration) or 0
            if e.kind == "blessing" then
                local entry = { key = e.key, greater = e.greater, mine = isMine, expires = exp,
                    duration = dur, source = (not isMine) and H.SourceName(a) or nil }
                local list = blessings[e.key]
                if not list then list = {}; blessings[e.key] = list end
                list[#list + 1] = entry
                if isMine then mine = entry end
            elseif e.kind == "oath" and isMine then
                oath = { expires = exp, duration = dur }
            elseif me and isMine then
                if e.kind == "aura" then me.aura = { name = a.name }
                elseif e.kind == "seal" then me.seal = { name = a.name, expires = exp, duration = dur }
                elseif e.kind == "rf" then me.rf = { expires = exp, duration = dur } end
            end
        end
    end
    return blessings, mine, oath, me
end

function H.ScanUnit(u, restricted)
    local token = u.isPlayer and "player" or u.unit
    if not token or not UnitExists(token) then return false end
    local auras = H.ReadBuffs(token, not restricted)
    if not auras then
        if u.isPlayer then H.self.stale = true end
        return false
    end
    local blessings, mine, oath, me = H.ParseBuffs(auras, u.isPlayer)
    u.blessings, u.mine, u.oath = blessings, mine, oath
    u.scanned, u.dirty = true, false
    if oath then
        H.char.lastOath = u.guid
        if not u.hadOath then H.dismissed.oath = nil end      -- you put a new Oath up
    end
    u.hadOath = oath ~= nil
    if me then H.ApplySelf(me) end
    H.changed = true
    return true
end

function H.ApplySelf(me)
    local s = H.self
    -- A buff that has just come back up means you cast it again: listen to its reminder again.
    if me.rf and not s.rf then H.dismissed["self:rf"] = nil end
    if me.aura and not s.aura then H.dismissed["self:aura"] = nil end
    s.aura, s.seal, s.rf, s.stale = me.aura, me.seal, me.rf, false
    if me.aura and H.knownAuraNames[me.aura.name] then H.char.lastAura = me.aura.name end
    if me.seal and H.knownSealNames[me.seal.name] then H.char.lastSeal = me.seal.name end
end

-- Some casts can be seen even when auras are hidden (if the spell ID isn't secret).
function H.OnPlayerCast(spellId)
    if isSecret(spellId) then H.castsVisible = false; return end
    if spellId == nil then return end
    H.castsVisible = true
    local name = H.SpellName(spellId)
    local e = H.Classify(spellId, name)
    if not e then return end
    local now = GetTime()
    if CAST_CLEARS[e.kind] then H.dismissed[CAST_CLEARS[e.kind]] = nil end
    if e.kind == "seal" then
        H.self.seal = { name = name, expires = now + 30, duration = 30, predicted = true }
        if name and H.knownSealNames[name] then H.char.lastSeal = name end
    elseif e.kind == "aura" then
        H.self.aura = { name = name }
        if name and H.knownAuraNames[name] then H.char.lastAura = name end
    elseif e.kind == "rf" then
        H.self.rf = { expires = now + 1800, duration = 1800, predicted = true }
    end
    H.changed = true
end

function H.MarkAllDirty()
    for _, u in pairs(H.units) do u.dirty = true end
end

function H.MarkDirty(token)
    if isSecret(token) or token == nil then
        H.playerDirty = true
        return
    end
    local guid = H.tokenToGuid[token]
    local u = guid and H.units[guid]
    if u then u.dirty = true end
end

-- Scan what we can. While restricted, only the player is tried (for seals).
function H.ProcessDirty()
    local restricted = H.AurasRestricted()
    local me = H.playerGUID and H.units[H.playerGUID]
    if restricted then
        if me and (me.dirty or H.playerDirty) then
            H.playerDirty = false
            if not H.ScanUnit(me, true) then H.self.stale = true end
        end
        return
    end
    H.playerDirty = false
    for _, u in pairs(H.units) do
        if u.dirty then
            local visible = u.isPlayer or Safe(Call(UnitIsVisible, u.unit))
            if visible then H.ScanUnit(u, false) end
        end
    end
end

------------------------------------------------------------------------
-- Planner
------------------------------------------------------------------------

function H.PriorityFor(u)
    local custom = HallowDB and HallowDB.prio and HallowDB.prio[u.class]
    if custom and #custom > 0 then return custom end
    if u.role == "TANK" then return ns.ROLE_PRIORITY.TANK end
    if u.role == "HEALER" then return ns.ROLE_PRIORITY.HEALER end
    if u.role == "DAMAGER" and ns.ROLE_PRIORITY_DAMAGER[u.class] then return ns.ROLE_PRIORITY_DAMAGER[u.class] end
    return ns.CLASS_PRIORITY[u.class] or ns.FALLBACK_PRIORITY
end

local function OthersHave(u, key)
    local list = u.blessings and u.blessings[key]
    if not list then return nil end
    for _, b in ipairs(list) do
        if not b.mine then return b end
    end
    return nil
end
H.OthersHave = OthersHave

function H.Eligible(u)
    if not u.scanned or not u.unit or not UnitExists(u.unit) then return false end
    if Safe(Call(UnitIsDeadOrGhost, u.unit)) then return false end
    if Safe(Call(UnitIsConnected, u.unit)) == false then return false end
    if not u.isPlayer and not Safe(Call(UnitIsVisible, u.unit)) then return false end
    return true
end

function H.IsSnoozed(id, now)
    if id and H.dismissed[id] then return true end
    local t = id and H.snooze[id]
    if t and t > now then return true end
    if id then H.snooze[id] = nil end
    return false
end

-- Right-click: your own buffs (aura, Righteous Fury, Oath) go quiet until you
-- cast them again; everything else is snoozed for 15 minutes.
function H.IsDismissable(id)
    return id == "self:aura" or id == "self:rf" or id == "oath"
end

function H.Snooze(id)
    if not id then return end
    if H.IsDismissable(id) then
        H.dismissed[id] = true
    else
        H.snooze[id] = GetTime() + SNOOZE_SECONDS
    end
    H.changed = true
end

-- How long before expiry a buff counts as "running out". Never more than a
-- quarter of its duration, so short buffs don't light up the moment they land.
local function WarnFor(entry, warn)
    if entry.duration and entry.duration > 0 then return math.min(warn, entry.duration * 0.25) end
    return warn
end
H.WarnFor = WarnFor

local function MakeAction(u, kind, key, spell, greater, expires)
    return { kind = kind, key = key, spell = spell, greater = greater,
        unit = u.isPlayer and "player" or u.unit, isPlayer = u.isPlayer, guid = u.guid,
        name = u.name, class = u.class, expires = expires, snoozeId = u.guid }
end

-- First blessing type this unit should get from us. Greater-only types
-- (which depend on the rest of the class) count only if they are `greaterKey`.
function H.FirstWanted(u, greaterKey)
    if u.mine then return u.mine.key end
    for _, key in ipairs(H.PriorityFor(u)) do
        if ns.BLESSINGS[key] and not OthersHave(u, key) then
            local spell, greater = H.ChooseSpell(key, false)
            if spell and (not greater or key == greaterKey) then return key end
        end
    end
    return nil
end

-- A Greater Blessing lands on every member of the class and replaces whatever
-- we put there. It clashes if another member who would receive it has, or
-- should get, a different blessing from us.
function H.ClassClash(class, key, exceptGuid)
    for guid, v in pairs(H.units) do
        if guid ~= exceptGuid and v.class == class and H.Eligible(v) then
            local want = H.FirstWanted(v, key)
            if want and want ~= key then return true end
        end
    end
    return false
end

function H.RecommendFor(u, now, warn)
    local m = u.mine
    if m then
        if not (m.expires > 0 and (m.expires - now) <= WarnFor(m, warn)) then return nil end
        local spell, greater = H.ChooseSpell(m.key, m.greater)
        if spell and greater and H.ClassClash(u.class, m.key, u.guid) then
            spell, greater = H.ChooseSpell(m.key, false)
            if greater then spell = nil end
        end
        if spell then return MakeAction(u, "refresh", m.key, spell, greater, m.expires) end
        -- Can't renew this one without wiping a classmate's blessing: pick another below.
    end
    for _, key in ipairs(H.PriorityFor(u)) do
        if ns.BLESSINGS[key] and not OthersHave(u, key) and not (m and key == m.key) then
            local spell, greater = H.ChooseSpell(key, false)
            if spell and not (greater and H.ClassClash(u.class, key, u.guid)) then
                return MakeAction(u, m and "refresh" or "missing", key, spell, greater, m and m.expires)
            end
        end
    end
    return nil
end

-- Swap several casts on one class for one Greater Blessing. A Greater cast
-- covers the whole class anyway, so any group already containing one merges.
function H.ConsolidateGreater(list)
    if not H.GreaterAllowed() then return list end
    local minCount = HallowDB and HallowDB.greaterMin or 3
    local groups, order = {}, {}
    for _, a in ipairs(list) do
        if a.key and a.class and H.known[a.key] and H.known[a.key].greater then
            local id = a.class .. "|" .. a.key
            if not groups[id] then groups[id] = {}; order[#order + 1] = id end
            table.insert(groups[id], a)
        end
    end
    local drop = {}
    for _, id in ipairs(order) do
        local g = groups[id]
        local first = g[1]
        local anyGreater = false
        for _, a in ipairs(g) do anyGreater = anyGreater or a.greater end
        if anyGreater or (#g >= minCount and not H.ClassClash(first.class, first.key)) then
            local greaterSpell = H.known[first.key].greater
            local pick = first
            for _, a in ipairs(g) do
                if H.InRange(greaterSpell, a.unit) then pick = a; break end
            end
            local names, kind, expires = {}, "refresh", nil
            for _, a in ipairs(g) do
                names[#names + 1] = a.name
                if a.kind == "missing" then kind = "missing" end
                if a.expires and (not expires or a.expires < expires) then expires = a.expires end
                if a ~= pick then drop[a] = true end
            end
            pick.spell, pick.greater, pick.kind = greaterSpell, true, kind
            pick.expires = (kind == "refresh") and expires or nil
            pick.covers = names
            pick.snoozeId = "class:" .. first.class .. ":" .. first.key
        end
    end
    local out = {}
    for _, a in ipairs(list) do
        if not drop[a] then out[#out + 1] = a end
    end
    return out
end

function H.AuraActive()
    if H.self.aura then return true end
    local form = Safe(Call(GetShapeshiftForm))
    return (tonumber(form) or 0) > 0
end

-- "auto": only when the game has you down as the group's tank.
function H.WantsRF(now)
    local mode = HallowDB and HallowDB.rf or "auto"
    if mode == "on" then return true end
    if mode == "off" then return false end
    return Safe(Call(UnitGroupRolesAssigned, "player")) == "TANK"
end

local function SelfAction(what, spell, expires)
    return { kind = "self", what = what, spell = spell, unit = "player", isPlayer = true,
        guid = H.playerGUID, name = Safe(UnitName("player")), class = "PALADIN",
        expires = expires, snoozeId = "self:" .. what }
end

function H.AddSelfActions(list, now, warn)
    local db = HallowDB or {}
    if db.aura ~= false and H.knowsAnyAura and not H.AuraActive() and not H.IsSnoozed("self:aura", now) then
        local spell = H.AuraSpell()
        if spell then list[#list + 1] = SelfAction("aura", spell) end
    end
    if H.knowsRF and H.WantsRF(now) and not H.IsSnoozed("self:rf", now) then
        local rf = H.self.rf
        if (not rf) or (rf.expires > 0 and rf.expires - now <= WarnFor(rf, warn)) then
            list[#list + 1] = SelfAction("rf", H.SpellName(ns.RIGHTEOUS_FURY), rf and rf.expires)
        end
    end
end

-- Oath of Light (Holy talent): keep it on one ally.
function H.AddOath(list, now)
    if not H.knowsOath or (HallowDB and HallowDB.oath == false) or H.IsSnoozed("oath", now) then return end
    local spell = H.SpellName(ns.OATH_OF_LIGHT)
    if not spell then return end
    local holder
    for _, u in pairs(H.units) do
        if u.oath then holder = u; break end
    end
    -- An expired Oath on someone we can't see any more doesn't count.
    if holder and not H.Eligible(holder) and holder.oath.expires > 0 and holder.oath.expires <= now then
        holder = nil
    end
    if holder then
        if holder.oath.expires > 0 and holder.oath.expires - now <= OATH_WARN and H.Eligible(holder) then
            local a = MakeAction(holder, "refresh", nil, spell, false, holder.oath.expires)
            a.what, a.snoozeId = "oath", "oath"
            list[#list + 1] = a
        end
        return
    end
    -- Starting a new Oath is only suggested when you're the group's healer.
    if Safe(Call(UnitGroupRolesAssigned, "player")) ~= "HEALER" then return end
    local target = H.char.lastOath and H.units[H.char.lastOath]
    if not (target and H.Eligible(target) and not target.isPlayer) then
        target = nil
        for _, u in pairs(H.units) do
            if u.role == "TANK" and not u.isPlayer and H.Eligible(u) then target = u; break end
        end
    end
    if target then
        local a = MakeAction(target, "missing", nil, spell, false)
        a.what, a.snoozeId = "oath", "oath"
        list[#list + 1] = a
    end
end

------------------------------------------------------------------------
-- Resurrect: dead group members, out of combat
------------------------------------------------------------------------

-- Remember who we just resurrected, so they aren't offered again while they
-- decide. SENT tells us the target's name, SUCCEEDED that the cast landed.
function H.OnRezSent(target, castGUID, spellId)
    if isSecret(target) or isSecret(castGUID) or isSecret(spellId) then return end
    if not (target and castGUID and spellId) then return end
    local name = H.SpellName(spellId)
    if not name or name ~= H.rezSpell then return end
    for guid, u in pairs(H.units) do
        if u.name == target or (u.name and target:match("^" .. u.name:gsub("%p", "%%%0") .. "%-")) then
            H.rezSent[castGUID] = guid
            return
        end
    end
end

function H.OnRezSucceeded(castGUID)
    if isSecret(castGUID) or not castGUID then return end
    local guid = H.rezSent[castGUID]
    if guid then
        H.rezSent[castGUID] = nil
        H.rezPending[guid] = GetTime() + ns.REZ_ACCEPT_SECONDS
        H.changed = true
    end
end

function H.AddRezActions(list, now)
    if (HallowDB and HallowDB.rez == false) or not H.rezSpell then return end
    for guid, u in pairs(H.units) do
        local token = u.unit
        if not u.isPlayer and token and UnitExists(token)
            and Safe(Call(UnitIsDeadOrGhost, token))
            and Safe(Call(UnitIsConnected, token)) ~= false
            and not Safe(Call(UnitHasIncomingResurrection, token))
            and not (H.rezPending[guid] and H.rezPending[guid] > now)
            and not H.IsSnoozed("rez:" .. guid, now) then
            list[#list + 1] = { kind = "rez", what = "rez", spell = H.rezSpell, unit = token, guid = guid,
                name = u.name, class = u.class, role = u.role, snoozeId = "rez:" .. guid }
        end
    end
end

local RANK = { rez = 0, self = 1, missing = 2, refresh = 3 }
local REZ_ROLE = { HEALER = 1, TANK = 2 }

function H.CompareActions(a, b)
    if a.kind ~= b.kind then return RANK[a.kind] < RANK[b.kind] end
    if a.kind == "rez" then
        local ra, rb = REZ_ROLE[a.role] or 3, REZ_ROLE[b.role] or 3
        if ra ~= rb then return ra < rb end
    end
    if a.isPlayer ~= b.isPlayer then return a.isPlayer and true or false end
    if (a.expires or 0) ~= (b.expires or 0) then return (a.expires or 0) < (b.expires or 0) end
    return (a.name or "") < (b.name or "")
end

function H.BuildActions(now)
    now = now or GetTime()
    if H.PlayerDead() then return {} end
    local warn = ((HallowDB and HallowDB.warnMinutes) or 5) * 60
    local list = {}
    H.AddSelfActions(list, now, warn)
    for guid, u in pairs(H.units) do
        if H.Eligible(u) and not H.IsSnoozed(guid, now) then
            local act = H.RecommendFor(u, now, warn)
            if act then list[#list + 1] = act end
        end
    end
    list = H.ConsolidateGreater(list)
    for i = #list, 1, -1 do
        local a = list[i]
        if a.snoozeId ~= a.guid and H.IsSnoozed(a.snoozeId, now) then table.remove(list, i) end
    end
    H.AddOath(list, now)
    H.AddRezActions(list, now)
    table.sort(list, H.CompareActions)
    return list
end

-- "active", "missing", "unknown" (can't read right now) or "none" (no seals known)
-- While buffs are hidden, a seal we saw (or saw cast) is assumed to last its
-- 30 seconds (Forever's Judgement doesn't use the seal up). If our own casts
-- are visible, no new seal cast means no seal.
function H.SealState(now)
    if not H.knowsAnySeal then return "none" end
    local s = H.self.seal
    if s and (s.expires == 0 or s.expires > now) then return "active", s.expires end
    if H.self.stale and not H.castsVisible then return "unknown" end
    return "missing"
end

function H.SealWanted(now)
    if HallowDB and HallowDB.seal == false then return false end
    if H.PlayerDead() then return false end
    if Safe(Call(UnitAffectingCombat, "player")) then return true end
    if UnitExists("target") and Safe(Call(UnitCanAttack, "player", "target"))
        and not Safe(Call(UnitIsDead, "target")) then
        return true
    end
    return false
end

function H.Signature(list)
    local parts = {}
    for i, a in ipairs(list) do
        parts[i] = (a.kind or "") .. ":" .. (a.spell or "") .. ":" .. (a.unit or "") .. ":" .. (a.name or "")
            .. ":" .. tostring(a.covers and #a.covers or 0)
    end
    return table.concat(parts, "|")
end

------------------------------------------------------------------------
-- Target button: a blessing for the friendly player you have targeted
-- (outside your group; the lamp already plans for your group)
------------------------------------------------------------------------

-- The targeted player as a unit record, or nil if they aren't someone to bless.
function H.TargetInfo()
    if not UnitExists("target") then return nil end
    if not Safe(Call(UnitIsPlayer, "target")) then return nil end
    if not Safe(Call(UnitCanAssist, "player", "target")) then return nil end
    if Safe(Call(UnitIsDeadOrGhost, "target")) then return nil end
    if Safe(Call(UnitIsConnected, "target")) == false then return nil end
    local guid = Safe(UnitGUID("target"))
    local _, class = UnitClass("target")
    class = Safe(class)
    if not guid or not class then return nil end
    if guid == H.playerGUID or H.units[guid] then return nil end      -- you, or in your group
    local auras = H.ReadBuffs("target", not H.AurasRestricted())
    if not auras then return nil end
    local blessings, mine = H.ParseBuffs(auras, false)
    return { unit = "target", guid = guid, name = Safe(UnitName("target")) or "?", class = class,
        role = "NONE", blessings = blessings, mine = mine, scanned = true }
end

-- What to cast on the target (single blessings only), or nil.
function H.TargetAction(now)
    now = now or GetTime()
    if (HallowDB and HallowDB.targetButton == false) or H.PlayerDead() then return nil end
    local u = H.TargetInfo()
    if not u or H.IsSnoozed(u.guid, now) then return nil end
    local warn = ((HallowDB and HallowDB.warnMinutes) or 5) * 60
    local function act(kind, key, expires)
        local k = H.known[key]
        if not (k and k.single) then return nil end
        return { kind = kind, key = key, spell = k.single, greater = false, unit = "target", guid = u.guid,
            name = u.name, class = u.class, expires = expires, snoozeId = u.guid, target = u }
    end
    -- The first blessing in their class order that no other paladin has given them.
    local best
    for _, key in ipairs(H.PriorityFor(u)) do
        if ns.BLESSINGS[key] and not OthersHave(u, key) and H.known[key] and H.known[key].single then
            best = key
            break
        end
    end
    local m = u.mine
    if m then
        -- You can only have one blessing on someone. If yours is the right one,
        -- just keep it up; if a better one is free (or another paladin has
        -- already given the same as yours), offer to swap.
        if m.key == best or not best then
            local useful = false
            for _, key in ipairs(H.PriorityFor(u)) do
                if key == m.key then useful = true break end
            end
            if useful and m.expires > 0 and (m.expires - now) <= WarnFor(m, warn) then
                return act("refresh", m.key, m.expires)
            end
            return nil
        end
        local a = act("upgrade", best)
        if a then a.replaces = m.key end
        return a
    end
    return best and act("missing", best) or nil
end
