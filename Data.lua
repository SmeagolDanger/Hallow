-- Hallow: static spell data for the WoW: Forever paladin (client 1.60.1).
-- Spell IDs come from the Forever client tables (trainer ranks), plus a few
-- Classic Era IDs kept only so other paladins' buffs are still recognised.
-- Anything missing here is still caught by name at runtime.
local _, ns = ...

-- Long blessings. "single" and "greater" are rank lists, lowest rank first.
ns.BLESSINGS = {
    MIGHT = {
        label = "Might",
        single = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 },
        greater = { 25782, 25916 },
    },
    WISDOM = {
        label = "Wisdom",
        single = { 19742, 19850, 19852, 19853, 19854, 25290 },
        greater = { 25894, 25918 },
    },
    KINGS = {
        label = "Kings",
        single = { 1213408, 20217 }, -- 20217: trained at 20 in Forever (a talent in Classic); 1213408: a Forever variant
        greater = { 25898 },         -- level 60
    },
    LIGHT = {                        -- not trained in Forever; recognised if seen
        label = "Light",
        single = { 19977, 19978, 19979 },
        greater = { 25890 },
    },
    SALVATION = {                    -- not trained in Forever; recognised if seen
        label = "Salvation",
        single = { 1038 },
        greater = { 25895 },
    },
    SANCTUARY = {                    -- not trained in Forever; recognised if seen
        label = "Sanctuary",
        single = { 20911, 20912, 20913, 20914 },
        greater = { 25899 },
    },
}

ns.BLESSING_TYPES = { "MIGHT", "WISDOM", "KINGS", "LIGHT", "SALVATION", "SANCTUARY" }

-- Short blessings share the "one blessing per paladin" slot but are not
-- something to keep up, so they are ignored by the planner.
ns.SHORT_BLESSINGS = { 1022, 5599, 10278, 1044, 6940, 20729 }

-- What to give each class, best first. The first one this paladin can cast
-- that no other paladin has already put on the target wins.
ns.CLASS_PRIORITY = {
    WARRIOR = { "MIGHT", "KINGS", "LIGHT" },
    ROGUE   = { "MIGHT", "KINGS" },
    HUNTER  = { "WISDOM", "KINGS", "MIGHT" },
    PALADIN = { "KINGS", "MIGHT", "WISDOM" },    -- includes you
    SHAMAN  = { "WISDOM", "KINGS", "MIGHT" },
    DRUID   = { "WISDOM", "KINGS", "MIGHT" },
    PRIEST  = { "WISDOM", "KINGS" },
    MAGE    = { "WISDOM", "KINGS" },
    WARLOCK = { "WISDOM", "KINGS" },
}
ns.FALLBACK_PRIORITY = { "KINGS", "WISDOM", "MIGHT" }

-- Group roles (when the game assigns them) override the class list.
ns.ROLE_PRIORITY = {
    TANK   = { "KINGS", "MIGHT", "SANCTUARY", "LIGHT" },
    HEALER = { "WISDOM", "KINGS" },
}
ns.ROLE_PRIORITY_DAMAGER = {         -- only for hybrids where the role changes the pick
    PALADIN = { "KINGS", "MIGHT", "WISDOM" },
    DRUID   = { "MIGHT", "KINGS", "WISDOM" },
    SHAMAN  = { "MIGHT", "KINGS", "WISDOM" },
}

ns.AURAS = {
    465, 10290, 643, 10291, 1032, 10292, 10293,     -- Devotion
    7294, 10298, 10299, 10300, 10301,                -- Retribution
    19746,                                           -- Concentration
    19876, 19895, 19896,                             -- Shadow Resistance
    19888, 19897, 19898,                             -- Frost Resistance
    19891, 19899, 19900,                             -- Fire Resistance
    20218, 32223,                                    -- Sanctity, Crusader (other versions)
}
ns.DEFAULT_AURA = 465                                -- Devotion Aura

ns.SEALS = {
    21084, 20154, 20287, 20288, 20289, 20290, 20291, 20292, 20293,  -- Righteousness
    21082, 20162, 20305, 20306, 20307, 20308,                       -- the Crusader
    1311649, 1311656, 20163, 20419, 20421, 20422, 20423,            -- Fury (Forever)
    20164,                                                          -- Justice
    20165, 20347, 20348, 20349,                                     -- Light
    20166, 20356, 20357,                                            -- Wisdom
    20375, 20915, 20918, 20919, 20920,                              -- Command (talent)
}
ns.DEFAULT_SEAL = 20154                              -- Seal of Righteousness

ns.RIGHTEOUS_FURY = 25780
ns.OATH_OF_LIGHT = 1328548                           -- Holy talent (Forever): 5 min on one ally
ns.SYMBOL_OF_KINGS = 21177                           -- reagent for Greater Blessings
ns.SYMBOL_OF_KINGS_ICON = 134471
ns.REDEMPTION = { 7328, 10322, 10324, 20772, 20773 } -- ranks, lowest first
ns.REZ_ACCEPT_SECONDS = 60                           -- how long a resurrect offer waits for the player

-- English fallbacks for spells whose IDs are not listed above.
ns.NAME_PATTERNS = {
    { pattern = "^Greater Blessing of (%a+)$", kind = "blessing", greater = true },
    { pattern = "^Blessing of (%a+)$",         kind = "blessing" },
    { pattern = "^Seal of ",                   kind = "seal" },
}
