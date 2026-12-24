-- Felwatch: saved settings and profiles.
local _, ns = ...

local DEFAULT_PROFILE = "Default"

-- Where one reminder may show: everywhere, until something is switched off.
local function Everywhere()
    return { solo = true, party = true, raid = true, combat = true, nocombat = true }
end

-- Every setting lives in a profile. Missing keys are filled from here on
-- load, so new settings appear in old profiles without a migration.
ns.defaults = {
    locked = true,
    theme = "fel",
    scale = 1,
    sound = true,
    procSound = "mapPing",     -- see UI/Sounds.lua
    hideResting = false,       -- hide reminders in cities and inns
    targetCombatOnly = false,  -- target trackers only while in combat
    expiringBuff = 120,        -- seconds left at which a buff counts as running out
    expiringDot = 3,           -- seconds left at which a target effect counts as running out
    shardWarn = 2,             -- Soul Shards at or below this are flagged
    deleteExtraShards = false, -- delete Soul Shards over keepShards, one per click (Core/Shards.lua)
    keepShards = 20,           -- the most Soul Shards to keep while that is on
    soulstoneApply = "group",  -- remind to use a Soulstone: "never", "group", "always"
    groups = {
        reminders = {
            enabled = true, style = "icons", size = 46, width = 190, spacing = 8, grow = "CENTER",
            alpha = 1, labels = true, timers = true, show = "always", x = 0, y = -150, sparkle = true,
            textIcons = true,
        },
        target = {
            enabled = true, style = "bars", size = 22, width = 190, spacing = 4, grow = "DOWN",
            -- Effects on the target are missing on every new enemy; a
            -- sparkle there would never stop.
            alpha = 1, labels = true, timers = true, show = "always", x = 250, y = -20, sparkle = false,
            textIcons = true,
        },
        procs = {
            enabled = true, style = "orbs", size = 64, width = 190, spacing = 16, grow = "CENTER",
            alpha = 1, labels = true, timers = true, show = "always", x = 0, y = 170, sparkle = false,
            textIcons = true,
        },
        status = {
            enabled = true, style = "icons", size = 36, width = 170, spacing = 6, grow = "RIGHT",
            alpha = 1, labels = false, timers = true, show = "always", x = -250, y = -20, sparkle = true,
            textIcons = true,
        },
    },
    -- The channel bar: your channels, their ticks, and in blue where a
    -- global cooldown can be spent without losing anything.
    channel = {
        enabled = true, width = 260, height = 20, alpha = 1, x = 0, y = -205,
        -- "drain" empties like the game's own channel bar. "fill": time
        -- runs left to right instead.
        direction = "drain",
        -- ticks: the channel's own, or on Wrack your DoTs' bonus ticks
        icon = true, name = true, time = true, ticks = true,
        windows = true,       -- a blue lane where a global fits
        advice = true,        -- Wrack: what to cast in each window
        spells = { drainLife = true, drainSoul = true, wrack = true, healthFunnel = true, rainOfFire = true, hellfire = true },
    },
    -- The summon list: whoever types 123 in party or raid chat. size is the
    -- height of a row.
    summons = { enabled = true, width = 160, size = 20, alpha = 1, x = 250, y = 200 },
    trackers = {
        armor = true, soulLink = true, healthstone = true, soulstone = true, weaponStone = true,
        shards = true, pet = true,
        corruption = true, immolate = true, bane = true, curse = true, siphonLife = true,
        shadowTrance = true, decimation = true, amplifyCurse = true, felDomination = true,
    },
    -- When each reminder may show: with whom (solo, party, raid), and in or
    -- out of combat. It takes both: the company you are in and the combat
    -- state must each be on.
    when = {
        armor = Everywhere(), soulLink = Everywhere(), pet = Everywhere(),
        healthstone = Everywhere(), soulstone = Everywhere(), weaponStone = Everywhere(),
    },
    -- The user's own wording for a tracker, by tracker id, in place of its
    -- name. Only the ones that were reworded are in here.
    phrases = {},
}

-- A tracker's own wording, or nil while it goes by its usual name.
function ns.Phrase(id)
    local phrases = ns.cfg and ns.cfg.phrases
    local phrase = phrases and phrases[id]
    if type(phrase) == "string" and phrase ~= "" then
        return phrase
    end
    return nil
end

-- Rewords a tracker. Empty or blank text gives it its usual name back.
function ns.SetPhrase(id, text)
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    ns.cfg.phrases[id] = text ~= "" and text or nil
end

local function FillDefaults(target, source)
    for key, value in pairs(source) do
        if type(value) == "table" then
            if type(target[key]) ~= "table" then
                target[key] = {}
            end
            FillDefaults(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
    return target
end

local function DeepCopy(source)
    local copy = {}
    for key, value in pairs(source) do
        if type(value) == "table" then
            copy[key] = DeepCopy(value)
        else
            copy[key] = value
        end
    end
    return copy
end

-- Forever has no realms and character names are unique per region, so the
-- character is keyed by its GUID rather than by "Name-Realm".
local function CharacterKey()
    return ns.Read(UnitGUID, "player") or ns.Read(UnitName, "player") or "player"
end

function ns.InitDatabase()
    local firstInstall = type(FelwatchDB) ~= "table"
    if firstInstall then
        FelwatchDB = {}
    end
    local db = FelwatchDB
    db.version = 1
    -- The quick setup runs once per account, on a first install. Settings
    -- saved before the setup existed are someone's choices already: an
    -- existing install is never asked.
    if firstInstall then
        db.setupDone = false
    elseif db.setupDone == nil then
        db.setupDone = true
    end
    db.profiles = type(db.profiles) == "table" and db.profiles or {}
    db.chars = type(db.chars) == "table" and db.chars or {}
    -- Item IDs of conjured stones, learned from the client as they are made.
    db.learned = type(db.learned) == "table" and db.learned or {}
    -- Spell IDs seen on auras, per spell, for the game-drawn displays.
    db.auraIds = type(db.auraIds) == "table" and db.auraIds or {}
    ns.db = db

    local key = CharacterKey()
    local char = db.chars[key]
    if type(char) ~= "table" then
        char = {}
        db.chars[key] = char
    end
    ns.char = char
    ns.SelectProfile(char.profile or DEFAULT_PROFILE)
end

function ns.SelectProfile(name)
    local db = ns.db
    if type(name) ~= "string" or name == "" then
        name = DEFAULT_PROFILE
    end
    if type(db.profiles[name]) ~= "table" then
        db.profiles[name] = {}
    end
    ns.cfg = FillDefaults(db.profiles[name], ns.defaults)
    ns.char.profile = name
    ns.profileName = name
    ns:Fire("SETTINGS_CHANGED")
end

function ns.ProfileNames()
    local names = {}
    for name in pairs(ns.db.profiles) do
        names[#names + 1] = name
    end
    table.sort(names)
    return names
end

-- Creates a new profile as a copy of the current one and switches to it.
function ns.NewProfile()
    local index = 2
    local name = "Profile " .. index
    while ns.db.profiles[name] do
        index = index + 1
        name = "Profile " .. index
    end
    ns.db.profiles[name] = DeepCopy(ns.cfg)
    ns.SelectProfile(name)
    return name
end

function ns.ResetProfile()
    ns.db.profiles[ns.profileName] = {}
    ns.SelectProfile(ns.profileName)
end

-- Deletes the current profile and falls back to the default one.
function ns.DeleteProfile()
    local name = ns.profileName
    if name == DEFAULT_PROFILE then
        ns.ResetProfile()
        return
    end
    ns.db.profiles[name] = nil
    for _, char in pairs(ns.db.chars) do
        if char.profile == name then
            char.profile = DEFAULT_PROFILE
        end
    end
    ns.SelectProfile(DEFAULT_PROFILE)
end

function ns.ResetPositions()
    for id, group in pairs(ns.cfg.groups) do
        local base = ns.defaults.groups[id]
        if base then
            group.x, group.y = base.x, base.y
        end
    end
    for _, key in ipairs({ "channel", "summons" }) do
        ns.cfg[key].x, ns.cfg[key].y = ns.defaults[key].x, ns.defaults[key].y
    end
    ns:Fire("SETTINGS_CHANGED")
end
