-- Felwatch: Warlock spells, items and the list of trackers (WoW: Forever).
local _, ns = ...

ns.SOUL_SHARD = 6265

---------------------------------------------------------------------------
-- Spells
--
-- ids:      known spell IDs, lowest rank first. An ID this client does not
--           have is skipped, so extra IDs are harmless.
-- en:       English name, used only when none of the IDs resolves.
-- duration: seconds, or a list per rank. Used only for the estimate that
--           stands in while the game hides the real aura.
-- role:     what a successful cast of the spell means to the addon.
-- slot:     a target can hold one Bane and one Curse per Warlock.
--
-- Everything is matched by the localized spell name the client reports, so
-- a rank that is missing from a list still works.
---------------------------------------------------------------------------
ns.Spells = {
    -- Buffs on the Warlock
    demonSkin = { en = "Demon Skin", ids = { 687, 696 }, duration = 1800, role = "selfbuff" },
    demonArmor = { en = "Demon Armor", ids = { 706, 1086, 11733, 11734, 11735 }, duration = 1800, role = "selfbuff" },
    soulLink = { en = "Soul Link", ids = { 19028 }, duration = 0, role = "selfbuff" },
    amplifyCurse = { en = "Amplify Curse", ids = { 18288 }, duration = 30, role = "selfbuff" },
    felDomination = { en = "Fel Domination", ids = { 18708 }, duration = 15, role = "selfbuff" },
    shadowTrance = { en = "Shadow Trance", ids = { 17941 }, duration = 10 },
    decimation = { en = "Decimation", ids = { 440870 }, duration = 10 },
    sacrificeBuff = { en = "Demonic Sacrifice", ids = { 18789, 18790, 18791, 18792 }, duration = 7200 },
    soulstoneBuff = {
        en = "Soulstone Resurrection", ids = { 20707, 20762, 20763, 20764, 20765 },
        duration = 1800, role = "soulstone",
    },

    -- Effects on the target
    corruption = {
        en = "Corruption", ids = { 172, 6222, 6223, 7648, 11671, 11672, 25311 },
        duration = { 12, 15, 18, 18, 18, 18, 18 }, role = "debuff",
    },
    immolate = {
        en = "Immolate", ids = { 348, 707, 1094, 2941, 11665, 11667, 11668, 25309 },
        duration = 15, role = "debuff",
    },
    siphonLife = { en = "Siphon Life", ids = { 18265, 18879, 18880, 18881 }, duration = 30, role = "debuff" },
    baneAgony = {
        en = "Bane of Agony", ids = { 980, 1014, 6217, 11711, 11712, 11713 },
        duration = 24, role = "debuff", slot = "bane",
    },
    baneDoom = { en = "Bane of Doom", ids = { 603 }, duration = 60, role = "debuff", slot = "bane", unique = true },
    baneHavoc = { en = "Bane of Havoc", ids = { 1225228 }, duration = 300, role = "debuff", slot = "bane", unique = true },
    curseElements = {
        en = "Curse of the Elements", ids = { 440892, 1311680, 1490, 11721, 11722 },
        duration = 300, role = "debuff", slot = "curse",
    },
    curseRecklessness = {
        en = "Curse of Recklessness", ids = { 704, 7658, 7659, 11717 },
        duration = 120, role = "debuff", slot = "curse",
    },
    curseWeakness = {
        en = "Curse of Weakness", ids = { 702, 1108, 6205, 7646, 11707, 11708 },
        duration = 120, role = "debuff", slot = "curse",
    },
    curseTongues = { en = "Curse of Tongues", ids = { 1714, 11719 }, duration = 30, role = "debuff", slot = "curse" },
    curseExhaustion = { en = "Curse of Exhaustion", ids = { 18223 }, duration = 12, role = "debuff", slot = "curse" },

    -- Casts the addon reacts to, or needs to know are learned
    demonicSacrifice = { en = "Demonic Sacrifice", ids = { 18788 }, role = "sacrifice" },
    shadowBolt = { en = "Shadow Bolt", ids = { 686, 695, 705, 1088, 1106, 7641, 11659, 11660, 11661, 25307 } },
    drainSoul = { en = "Drain Soul", ids = { 1120, 8288, 8289, 11675 } },

    -- Channels, for the channel bar (ns.ChannelDefs below)
    drainLife = { en = "Drain Life", ids = { 689, 699, 709, 7651, 11699, 11700 } },
    wrack = { en = "Wrack", ids = { 1316697 } },
    healthFunnel = { en = "Health Funnel", ids = { 755, 3698, 3699, 3700, 11693, 11694, 11695 } },
    rainOfFire = { en = "Rain of Fire", ids = { 5740, 6219, 11677, 11678 } },
    hellfire = { en = "Hellfire", ids = { 1949, 11683, 11684 } },
    createHealthstone = { en = "Create Healthstone", ids = { 6201, 6202, 5699, 11729, 11730 }, role = "create", creates = "healthstone" },
    createSoulstone = { en = "Create Soulstone", ids = { 693, 20752, 20755, 20756, 20757 }, role = "create", creates = "soulstone" },
    createFirestone = { en = "Create Firestone", ids = { 6366, 17951, 17952, 17953 }, role = "create", creates = "firestone" },
    createSpellstone = { en = "Create Spellstone", ids = { 2362, 17727, 17728 }, role = "create", creates = "spellstone" },
    summonImp = { en = "Summon Imp", ids = { 688 }, role = "summon" },
    summonVoidwalker = { en = "Summon Voidwalker", ids = { 697 }, role = "summon" },
    summonSuccubus = { en = "Summon Succubus", ids = { 712 }, role = "summon" },
    summonIncubus = { en = "Summon Incubus", ids = { 713 }, role = "summon" },
    summonFelhunter = { en = "Summon Felhunter", ids = { 691 }, role = "summon" },
    ritualOfSummoning = { en = "Ritual of Summoning", ids = { 698 } },
}

for key, def in pairs(ns.Spells) do
    def.key = key
end

-- A cast of the key consumes the buffs listed for it.
ns.Consumes = {
    curseWeakness = { "amplifyCurse" },
    curseExhaustion = { "amplifyCurse" },
    baneAgony = { "amplifyCurse" },
    summonImp = { "felDomination" },
    summonVoidwalker = { "felDomination" },
    summonSuccubus = { "felDomination" },
    summonIncubus = { "felDomination" },
    summonFelhunter = { "felDomination" },
}

ns.SummonSpells = { "summonImp", "summonVoidwalker", "summonSuccubus", "summonIncubus", "summonFelhunter" }

-- Creature family ID of the active demon -> the spell whose icon stands for it.
ns.PetFamilies = {
    [23] = "summonImp",
    [16] = "summonVoidwalker",
    [17] = "summonSuccubus",
    [15] = "summonFelhunter",
}

---------------------------------------------------------------------------
-- Channels the channel bar follows, in the order of its options: how many
-- ticks each has and how long it lasts. The length is used only when the
-- game will not say how long a channel runs; the ticks are spread evenly
-- over whatever it does say. Warcraft Wiki's Forever pages, December 2026:
-- Drain Life a tick a second for 5 seconds, Drain Soul every 3 seconds for
-- 15, Wrack a tick a second for 6, Health Funnel a tick a second for 10,
-- Rain of Fire every 2 seconds for 8, Hellfire a tick a second for 15.
---------------------------------------------------------------------------
ns.ChannelDefs = {
    { key = "drainLife", ticks = 5, seconds = 5 },
    { key = "drainSoul", ticks = 5, seconds = 15 },
    -- quickens: while it is channelled, the DoTs in ns.WrackDots tick again
    -- halfway between their usual ticks.
    { key = "wrack", ticks = 6, seconds = 6, quickens = true },
    { key = "healthFunnel", ticks = 10, seconds = 10 },
    { key = "rainOfFire", ticks = 4, seconds = 8 },
    { key = "hellfire", ticks = 15, seconds = 15 },
}

-- The DoTs Wrack quickens, and the seconds between their usual ticks. While
-- Wrack is channelled on their target each of them ticks once more halfway
-- between two of its usual ticks: a bonus tick. Their usual ticks do not
-- move, recasting a DoT starts its ticks over, and the bonus ticks stop
-- with the channel. (Wrack's tooltip on the Warcraft Wiki: "deal their
-- periodic damage 100% faster"; the halfway timing and the tick intervals
-- as measured in the game by the author of the Warlock Kit addon, November
-- 2026.)
ns.WrackDots = {
    { key = "corruption", every = 3 },
    { key = "baneAgony", every = 2 },
    { key = "siphonLife", every = 3 },
}

---------------------------------------------------------------------------
-- Conjured stones. Item IDs that are not listed are learned from the bags
-- the first time the stone is created (see Sense.lua).
---------------------------------------------------------------------------
ns.Items = {
    healthstone = {
        5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009,
        5510, 19010, 19011, 9421, 19012, 19013,
    },
    soulstone = { 5232, 16892, 16893, 16895, 16896 },
    firestone = { 1254, 13699, 13700, 13701 },
    spellstone = { 5522, 13602, 13603 },
}

---------------------------------------------------------------------------
-- Modules: the features a new user chooses between in the quick setup.
-- Each one is a set of trackers. `starter` marks the short list that is
-- switched on for a first install, before the user has chosen anything.
---------------------------------------------------------------------------
ns.Modules = {
    {
        id = "buffs", title = "Buff reminders", starter = true,
        text = "Demon Armor and Soul Link, when missing or running out.",
        trackers = { "armor", "soulLink" },
    },
    {
        id = "stones", title = "Stone reminders", starter = true,
        text = "Healthstone, Soulstone and the stone on your weapon.",
        trackers = { "healthstone", "soulstone", "weaponStone" },
    },
    {
        id = "shards", title = "Soul Shards", starter = true,
        text = "A shard counter that warns when you are running low.",
        trackers = { "shards" },
    },
    {
        id = "demon", title = "Demon", starter = true,
        text = "A reminder when your demon is missing or dead.",
        trackers = { "pet" },
    },
    {
        id = "dots", title = "Damage over time",
        text = "Corruption, Immolate and Siphon Life on your target.",
        trackers = { "corruption", "immolate", "siphonLife" },
    },
    {
        id = "curses", title = "Curses and Banes",
        text = "The Curse and Bane on your target, with their timers.",
        trackers = { "curse", "bane" },
    },
    {
        id = "procs", title = "Proc alerts",
        text = "A glowing alert and a sound for Shadow Trance and other procs.",
        trackers = { "shadowTrance", "decimation", "amplifyCurse", "felDomination" },
    },
}

---------------------------------------------------------------------------
-- Groups and trackers, in display order.
---------------------------------------------------------------------------
ns.GroupOrder = { "reminders", "target", "procs", "status" }

ns.GroupInfo = {
    reminders = { title = "Reminders", hint = "Shown only while something is missing or running out." },
    target = { title = "Target", hint = "Your curses, banes and damage over time on the current enemy." },
    procs = { title = "Procs", hint = "Short alerts for effects you should act on now." },
    status = { title = "Status", hint = "Your Soul Shards: always in view, and how many to keep." },
}

ns.ChannelInfo = {
    title = "Channel bar",
    hint = "Your channels, with where you can spend a global without losing a tick.",
}

ns.SummonsInfo = {
    title = "Summons",
    hint = "Who typed 123 in party or raid chat. Click a name to summon them.",
}

ns.TrackerDefs = {
    -- Reminders
    { id = "armor", group = "reminders", kind = "armor", title = "Demon Armor", spells = { "demonArmor", "demonSkin" } },
    { id = "soulLink", group = "reminders", kind = "soulLink", title = "Soul Link", spells = { "soulLink" } },
    { id = "pet", group = "reminders", kind = "pet", title = "Demon" },
    { id = "healthstone", group = "reminders", kind = "stone", title = "Healthstone", item = "healthstone", create = "createHealthstone" },
    { id = "soulstone", group = "reminders", kind = "soulstone", title = "Soulstone", item = "soulstone", create = "createSoulstone" },
    { id = "weaponStone", group = "reminders", kind = "weapon", title = "Weapon stone", creates = { "createSpellstone", "createFirestone" } },

    -- Target
    { id = "corruption", group = "target", kind = "debuff", title = "Corruption", spells = { "corruption" } },
    { id = "immolate", group = "target", kind = "debuff", title = "Immolate", spells = { "immolate" } },
    { id = "bane", group = "target", kind = "debuff", title = "Bane", spells = { "baneAgony", "baneDoom", "baneHavoc" } },
    {
        id = "curse", group = "target", kind = "debuff", title = "Curse",
        spells = { "curseElements", "curseRecklessness", "curseWeakness", "curseTongues", "curseExhaustion" },
    },
    { id = "siphonLife", group = "target", kind = "debuff", title = "Siphon Life", spells = { "siphonLife" } },

    -- Procs
    { id = "shadowTrance", group = "procs", kind = "proc", title = "Shadow Trance", spells = { "shadowTrance" }, instantCast = "shadowBolt" },
    { id = "decimation", group = "procs", kind = "proc", title = "Decimation", spells = { "decimation" } },
    { id = "amplifyCurse", group = "procs", kind = "proc", title = "Amplify Curse", spells = { "amplifyCurse" } },
    { id = "felDomination", group = "procs", kind = "proc", title = "Fel Domination", spells = { "felDomination" } },

    -- Status
    { id = "shards", group = "status", kind = "shards", title = "Soul Shards" },
}
