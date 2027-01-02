-- Felwatch tests. Run from the repository root:  lua5.1 tests/run.lua
--
-- The addon is loaded into a mock of the game client (tests/wowmock.lua)
-- and walked through real situations: buffs falling off, combat with the
-- aura data hidden, battlegrounds, death, target swaps, bags, the demon.

local Mock = dofile("tests/wowmock.lua")

local ADDON = "Felwatch"
local IDS = {
    demonArmor = 11735, demonSkin = 696, corruption = 25311, immolate = 25309, baneAgony = 11713,
    baneDoom = 603, curseElements = 440892, curseWeakness = 11708, siphonLife = 18881,
    shadowTrance = 17941, shadowBolt = 25307, soulLink = 19028, amplifyCurse = 18288,
    summonImp = 688, summonVoidwalker = 697, demonicSacrifice = 18788, createHealthstone = 11730,
    soulstoneUse = 20765, drainSoul = 11675, drainLife = 11700, wrack = 1316697,
    ritualOfSummoning = 698,
}
local SOUL_SHARD = 6265

---------------------------------------------------------------------------
-- Harness
---------------------------------------------------------------------------
local function tocFiles()
    local files = {}
    for line in io.lines(ADDON .. "/" .. ADDON .. ".toc") do
        line = line:gsub("\r", "")
        if line ~= "" and line:sub(1, 1) ~= "#" then
            files[#files + 1] = ADDON .. "/" .. line:gsub("\\", "/")
        end
    end
    return files
end

-- Loads the addon into a fresh mock client and logs the player in.
-- options.class      player class token (default WARLOCK)
-- options.unlearned  spell keys the character has not learned
-- options.setup      function(world) run before login
-- options.entered    function(world) run as soon as the world is entered
-- options.saved      saved settings from an earlier session
-- options.engine     the client offers Blizzard's aura container, so the
--                    game can draw hidden auras itself (off by default, so
--                    the other tests exercise the addon's own estimates)
-- options.fresh      first install: no saved settings at all. Without it
--                    the quick setup counts as already done, so the other
--                    tests see the addon with everything switched on.
local function boot(options)
    options = options or {}
    if options.fresh then
        Mock.savedVariables = nil
    else
        Mock.savedVariables = options.saved or { setupDone = true }
    end
    Mock.Reset()
    local world = Mock.world
    world.class = options.class or "WARLOCK"
    world.auraContainer = options.engine == true

    local ns = {}
    for _, path in ipairs(tocFiles()) do
        local chunk = assert(loadfile(path))
        chunk(ADDON, ns)
    end

    -- Give the mock client the spell data the addon refers to.
    local unlearned = {}
    for _, key in ipairs(options.unlearned or {}) do
        unlearned[key] = true
    end
    for key, def in pairs(ns.Spells) do
        for _, id in ipairs(def.ids) do
            world.spellNames[id] = def.en
        end
        if not unlearned[key] then
            world.knownSpells[def.ids[#def.ids]] = true
        end
    end
    world.spellNames[18789], world.spellNames[18790] = "Burning Wish", "Fel Stamina"
    world.spellNames[18791], world.spellNames[18792] = "Touch of Shadow", "Fel Energy"
    world.castTimes["Shadow Bolt"] = 2500
    world.bags[0] = { { id = SOUL_SHARD }, { id = SOUL_SHARD }, { id = SOUL_SHARD }, { id = SOUL_SHARD }, { id = 9421 }, { id = 16896 } }
    world.pet = { family = 23, health = 80, maxHealth = 100 }
    world.weaponEnchant = { remainingTimeMs = 3000000 }
    if options.setup then
        options.setup(world)
    end

    Mock.Fire("PLAYER_LOGIN")
    Mock.Fire("PLAYER_ENTERING_WORLD", true, false)
    if options.entered then
        options.entered(world)
    end
    Mock.Advance(0.3)
    return ns, world
end

local failures, passed = {}, 0
local current

local function check(condition, message)
    if not condition then
        error(message or "check failed", 2)
    end
end

local function equal(actual, expected, message)
    if actual ~= expected then
        error(("%s: expected %s, got %s"):format(message or "value", tostring(expected), tostring(actual)), 2)
    end
end

local function test(name, body)
    current = name
    local ok, err = xpcall(body, debug.traceback)
    if ok and #Mock.errors > 0 then
        ok, err = false, "addon raised: " .. Mock.errors[1]
    end
    if ok then
        passed = passed + 1
        print("  ok    " .. name)
    else
        failures[#failures + 1] = name
        print("  FAIL  " .. name)
        print("        " .. tostring(err):gsub("\n", "\n        "))
    end
end

local function state(ns, id)
    return ns.Trackers.states[id]
end

-- Whether the tracker's widget is on screen.
local function onScreen(ns, id)
    local group = ns.UI.groups[state(ns, id).def.group]
    local widget = group.widgets[id]
    return widget ~= nil and widget.shown == true and widget.frame:IsVisible()
end

local function settle()
    Mock.Advance(0.2)
end

-- What the game is drawing for a tracker it has taken over: "found",
-- "missing", "nothing", or nil when its display is not on screen.
local function drawn(ns, id)
    local view = ns.Engine.views[id]
    return view and Mock.Drawn(view.region) or nil
end

local function hostile(guid, plate)
    return { guid = guid or "Creature-0-1", hostile = true, auras = {}, plate = plate }
end

---------------------------------------------------------------------------
print("Felwatch tests")

test("loads and stays quiet when everything is in order", function()
    local ns = boot()
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    Mock.AddAura("player", IDS.soulLink)
    settle()
    for _, id in ipairs({ "armor", "soulLink", "pet", "healthstone", "soulstone", "weaponStone" }) do
        check(not onScreen(ns, id), id .. " should not be shown")
    end
    check(onScreen(ns, "shards"), "shard counter is always shown")
    equal(state(ns, "shards").count, 4, "shard count")
end)

test("does nothing on a character that is not a Warlock", function()
    local ns = boot({ class = "MAGE" })
    check(not ns.ready, "addon must stay dormant")
    equal(next(ns.UI.groups), nil, "no frames are created")
    SlashCmdList.FELWATCH("")
    check(Mock.chat[#Mock.chat]:find("not a Warlock", 1, true), "slash command explains why")
end)

test("reminds about missing armor and clears when it is cast", function()
    local ns = boot()
    settle()
    equal(state(ns, "armor").status, "missing", "armor")
    check(onScreen(ns, "armor"), "armor reminder shown")
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    settle()
    check(not onScreen(ns, "armor"), "armor reminder gone")
end)

test("warns when armor is about to run out", function()
    local ns = boot()
    Mock.AddAura("player", IDS.demonArmor, { duration = 100 })
    settle()
    equal(state(ns, "armor").status, "expiring", "armor")
    check(onScreen(ns, "armor"), "expiring armor shown")
    check(not state(ns, "armor").estimated, "direct reading is not an estimate")
end)

test("falls back to Demon Skin before Demon Armor is learned", function()
    local ns = boot({ unlearned = { "demonArmor" } })
    settle()
    equal(state(ns, "armor").label, "Demon Skin", "label")
    Mock.AddAura("player", IDS.demonSkin, { duration = 1800 })
    settle()
    check(not onScreen(ns, "armor"), "Demon Skin satisfies the reminder")
end)

test("hidden auras in combat do not raise false alarms", function()
    local ns, world = boot()
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    Mock.AddAura("player", IDS.soulLink)
    settle()
    Mock.SetCombat(true, true)
    settle()
    check(ns.Sense.ctx.aurasHidden, "restrictions detected")
    check(not onScreen(ns, "armor"), "armor known from before the fight")
    check(not onScreen(ns, "soulLink"), "soul link known from before the fight")
    -- The buff really does run out while hidden: the estimate catches it.
    world.auras.player = {}
    Mock.Advance(1801, 0.5)
    equal(state(ns, "armor").status, "missing", "armor after its duration")
    check(state(ns, "armor").estimated, "flagged as an estimate")
end)

test("a cast while auras are hidden updates the estimate", function()
    local ns = boot()
    settle()
    check(onScreen(ns, "armor"), "missing before combat")
    Mock.SetCombat(true, true)
    Mock.Cast(IDS.demonArmor)
    settle()
    check(not onScreen(ns, "armor"), "own cast clears the reminder")
    equal(state(ns, "armor").status, "active", "armor")
    check(state(ns, "armor").estimated, "timing is an estimate")
end)

test("dying clears every buff even when auras are hidden", function()
    local ns, world = boot()
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    settle()
    world.instanceType = "pvp"
    Mock.SetCombat(true, true)
    settle()
    check(not onScreen(ns, "armor"), "armor fine in the battleground")
    world.dead = true
    Mock.Fire("PLAYER_DEAD")
    settle()
    check(not onScreen(ns, "armor"), "nothing is shown while dead")
    world.dead, world.auras.player = false, {}
    Mock.Fire("PLAYER_ALIVE")
    settle()
    check(onScreen(ns, "armor"), "armor reminder after resurrecting")
    equal(state(ns, "armor").status, "missing", "armor")
end)

test("logging in where auras are hidden shows nothing it cannot know", function()
    local ns = boot({ setup = function(world)
        world.restricted, world.instanceType = true, "pvp"
    end })
    settle()
    check(not onScreen(ns, "armor"), "no guess without any reading")
    equal(state(ns, "armor").status, nil, "armor has no status")
end)

test("a buff dispelled mid-fight is noticed when the game answers for it", function()
    local ns, world = boot()
    world.instanceLookup = "works"
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    Mock.AddAura("player", IDS.soulLink)
    settle()
    Mock.SetCombat(true, true)
    settle()
    check(not onScreen(ns, "armor") and not onScreen(ns, "soulLink"), "quiet while both are up")
    Mock.RemoveAura("player", "Demon Armor")
    settle()
    check(onScreen(ns, "armor"), "armor reminder after the dispel")
    equal(state(ns, "armor").status, "missing", "armor")
    local status, _, _, estimated = ns.Sense.PlayerBuff(ns.Spells.demonArmor)
    equal(status, "missing", "Demon Armor itself")
    check(not estimated, "seen to be removed, not guessed")
    check(not onScreen(ns, "soulLink"), "the other buff is untouched")
    Mock.RemoveAura("player", "Soul Link")
    settle()
    check(onScreen(ns, "soulLink"), "soul link reminder after it is removed")
    -- Putting the armor back up in combat clears the reminder again.
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    Mock.Cast(IDS.demonArmor)
    settle()
    check(not onScreen(ns, "armor"), "recast clears it")
    Mock.Advance(5)
    check(not onScreen(ns, "armor"), "and the new buff does not trip the check")
    SlashCmdList.FELWATCH("debug")
    check(table.concat(Mock.chat, "\n"):find("removal check for hidden buffs: working", 1, true), "debug reports it")
end)

test("recasting a buff in combat does not look like a removal", function()
    local ns, world = boot()
    world.instanceLookup = "works"
    Mock.AddAura("player", IDS.demonArmor, { duration = 600 })
    settle()
    Mock.SetCombat(true, true)
    settle()
    -- The refreshed buff is a new instance; the old one no longer exists.
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    Mock.Cast(IDS.demonArmor)
    Mock.Advance(3)
    check(not onScreen(ns, "armor"), "no reminder")
    equal(state(ns, "armor").status, "active", "armor")
end)

test("no false alarm when the game answers nothing for a hidden buff", function()
    local ns, world = boot()
    world.instanceLookup = "blind"
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    settle()
    Mock.SetCombat(true, true)
    Mock.Advance(20, 0.5)
    check(not onScreen(ns, "armor"), "armor is up: silence is not taken for a removal")
    Mock.RemoveAura("player", "Demon Armor")
    Mock.Advance(5, 0.5)
    check(not onScreen(ns, "armor"), "a real dispel cannot be seen in this case")
    Mock.SetCombat(false, false)
    settle()
    check(onScreen(ns, "armor"), "caught as soon as auras are readable again")
    SlashCmdList.FELWATCH("debug")
    check(table.concat(Mock.chat, "\n"):find("no answer from the game", 1, true), "debug says why")
end)

test("no false alarm when the game refuses the lookup for a hidden buff", function()
    local ns, world = boot()
    equal(world.instanceLookup, "errors", "the mock's default")
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    settle()
    Mock.SetCombat(true, true)
    Mock.Advance(20, 0.5)
    check(not onScreen(ns, "armor"), "armor is up")
    Mock.RemoveAura("player", "Demon Armor")
    Mock.Advance(5, 0.5)
    check(not onScreen(ns, "armor"), "a real dispel cannot be seen in this case either")
    SlashCmdList.FELWATCH("debug")
    check(table.concat(Mock.chat, "\n"):find("refused by the game", 1, true), "debug says why")
end)

test("game-drawn: a dispel in combat brings up the armor reminder", function()
    local ns = boot({ engine = true })
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    Mock.AddAura("player", IDS.soulLink)
    settle()
    equal(drawn(ns, "armor"), nil, "out of combat the addon draws it itself")
    check(not onScreen(ns, "armor"), "and armor is up, so nothing shows")
    Mock.SetCombat(true, true)
    settle()
    check(state(ns, "armor").engine, "handed to the game")
    check(not onScreen(ns, "armor"), "the addon's own widget stays out of it")
    equal(drawn(ns, "armor"), "nothing", "armor is up: nothing drawn")
    Mock.RemoveAura("player", "Demon Armor")
    settle()
    equal(drawn(ns, "armor"), "missing", "dispelled: the reminder shows")
    Mock.AddAura("player", IDS.demonSkin, { duration = 1800 })
    settle()
    equal(drawn(ns, "armor"), "nothing", "Demon Skin counts too")
    Mock.RemoveAura("player", "Soul Link")
    settle()
    equal(drawn(ns, "soulLink"), "missing", "Soul Link removed: its reminder shows")
    Mock.SetPet(nil)
    settle()
    equal(drawn(ns, "soulLink"), nil, "no demon: no Soul Link reminder")
    Mock.SetCombat(false, false)
    settle()
    equal(drawn(ns, "armor"), nil, "after combat the addon takes over again")
    check(not onScreen(ns, "armor"), "Demon Skin is still up")
end)

test("game-drawn: curses and damage over time on the target in combat", function()
    local ns = boot({ engine = true })
    Mock.SetCombat(true, true)
    Mock.SetTarget(hostile())
    settle()
    for _, id in ipairs({ "corruption", "immolate", "bane", "curse", "siphonLife" }) do
        equal(drawn(ns, id), "missing", id .. " on a fresh target")
        check(state(ns, id).engine and not state(ns, id).estimated, id .. " is not an estimate")
    end
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    Mock.AddAura("target", IDS.baneDoom, { duration = 60, harmful = true })
    settle()
    equal(drawn(ns, "corruption"), "found", "corruption applied")
    equal(drawn(ns, "bane"), "found", "any Bane fills the Bane tracker")
    equal(drawn(ns, "curse"), "missing", "no Curse yet")
    Mock.Advance(19, 0.5)
    equal(drawn(ns, "corruption"), "missing", "corruption ran out")
    equal(drawn(ns, "bane"), "found", "the Bane is still running")
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true, mine = false })
    settle()
    equal(drawn(ns, "corruption"), "missing", "another Warlock's Corruption does not count")
    Mock.SetTarget(nil)
    settle()
    equal(drawn(ns, "corruption"), nil, "no target: off screen")
end)

test("game-drawn: a proc is handed over once it has been seen", function()
    -- Shadow Trance is a buff, not something in the spellbook.
    local ns = boot({ engine = true, unlearned = { "shadowTrance" } })
    Mock.SetCombat(true, true)
    settle()
    check(not state(ns, "shadowTrance").engine, "never seen: no place kept for it")
    check(state(ns, "amplifyCurse").engine, "a buff you cast yourself has its place from the start")
    equal(drawn(ns, "amplifyCurse"), "nothing", "not up")
    Mock.SetCombat(false, false)
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    settle()
    check(onScreen(ns, "shadowTrance"), "seen out of combat")
    Mock.RemoveAura("player", "Shadow Trance")
    Mock.SetCombat(true, true)
    settle()
    check(state(ns, "shadowTrance").engine, "now the game draws it")
    equal(drawn(ns, "shadowTrance"), "nothing", "not up")
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    Mock.AddAura("player", IDS.amplifyCurse, { duration = 30 })
    settle()
    equal(drawn(ns, "shadowTrance"), "found", "proc shown")
    equal(drawn(ns, "amplifyCurse"), "found", "buff shown")
end)

test("game-drawn: a rank that is not listed is learned once seen", function()
    local ns, world = boot({ engine = true })
    world.spellNames[999001] = "Corruption"
    Mock.SetTarget(hostile())
    Mock.AddAura("target", 999001, { duration = 300, harmful = true })
    settle()
    equal(state(ns, "corruption").status, "active", "read by name out of combat")
    check(FelwatchDB.auraIds.corruption[999001], "its spell ID is remembered")
    Mock.SetCombat(true, true)
    settle()
    equal(drawn(ns, "corruption"), "found", "the game's display matches it in combat")
end)

test("game-drawn: every style builds and never writes to regions the game owns", function()
    local ns = boot({ engine = true })
    Mock.AddAura("player", IDS.shadowTrance, { duration = 600 })
    Mock.SetTarget(hostile())
    Mock.AddAura("target", IDS.corruption, { duration = 600, harmful = true })
    settle()
    for _, hidden in ipairs({ false, true, false, true }) do
        Mock.SetCombat(hidden, hidden)
        for _, style in ipairs({ "icons", "orbs", "bars", "text" }) do
            for _, group in pairs(ns.cfg.groups) do
                group.style, group.labels, group.timers = style, style ~= "orbs", style ~= "text"
            end
            ns.cfg.theme = hidden and "shadow" or "ember"
            ns:Fire("SETTINGS_CHANGED")
            Mock.Advance(1)
            if hidden then
                equal(drawn(ns, "corruption"), "found", style .. ": corruption")
                equal(drawn(ns, "immolate"), "missing", style .. ": immolate")
                equal(drawn(ns, "armor"), "missing", style .. ": armor")
                equal(drawn(ns, "shadowTrance"), "found", style .. ": proc")
            else
                equal(drawn(ns, "corruption"), nil, style .. ": the addon draws out of combat")
                check(onScreen(ns, "corruption") and onScreen(ns, "armor"), style .. ": own widgets")
            end
        end
    end
    SlashCmdList.FELWATCH("debug")
    local text = table.concat(Mock.chat, "\n")
    check(text:find("game-drawn displays: available", 1, true), "debug reports the container")
    check(text:find("drawn by the game", 1, true), "debug names the handed-over trackers")
end)

test("without the aura container the addon falls back to its estimates", function()
    local ns = boot()
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    settle()
    Mock.SetCombat(true, true)
    settle()
    check(not state(ns, "armor").engine, "not handed over")
    equal(state(ns, "armor").status, "active", "estimate in use")
    SlashCmdList.FELWATCH("debug")
    check(table.concat(Mock.chat, "\n"):find("game-drawn displays: unavailable", 1, true), "debug says so")
end)

test("a spell flagged never-secret is read directly in combat", function()
    local ns, world = boot()
    world.neverSecret[IDS.demonArmor], world.neverSecret[IDS.demonSkin] = true, true
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    settle()
    Mock.SetCombat(true, true)
    Mock.RemoveAura("player", "Demon Armor")
    settle()
    equal(state(ns, "armor").status, "missing", "armor")
    check(not state(ns, "armor").estimated, "direct reading")
end)

test("target trackers follow the real debuffs out of combat", function()
    local ns = boot()
    check(not onScreen(ns, "corruption"), "no target, no trackers")
    Mock.SetTarget(hostile())
    settle()
    for _, id in ipairs({ "corruption", "immolate", "bane", "curse", "siphonLife" }) do
        check(onScreen(ns, id), id .. " shown")
        equal(state(ns, id).status, "missing", id)
    end
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    Mock.AddAura("target", IDS.curseElements, { duration = 300, harmful = true })
    settle()
    equal(state(ns, "corruption").status, "active", "corruption")
    equal(state(ns, "curse").status, "active", "curse")
    equal(state(ns, "curse").label, "Curse of the Elements", "curse label")
    Mock.Advance(15.5, 0.25)
    equal(state(ns, "corruption").status, "expiring", "corruption near its end")
    Mock.Advance(3, 0.25)
    equal(state(ns, "corruption").status, "missing", "corruption expired")
end)

test("someone else's debuff does not count as yours", function()
    local ns = boot()
    Mock.SetTarget(hostile())
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true, mine = false })
    settle()
    equal(state(ns, "corruption").status, "missing", "corruption")
end)

test("target trackers run on own casts when auras are hidden", function()
    local ns = boot()
    Mock.SetCombat(true, true)
    Mock.SetTarget(hostile("Creature-0-A"))
    settle()
    equal(state(ns, "corruption").status, "missing", "corruption before casting")
    check(state(ns, "corruption").estimated, "an estimate")
    Mock.Cast(IDS.corruption)
    Mock.Cast(IDS.baneAgony)
    settle()
    equal(state(ns, "corruption").status, "active", "corruption after casting")
    equal(state(ns, "bane").label, "Bane of Agony", "bane label")
    local left = state(ns, "corruption").expires - GetTime()
    check(left > 17 and left <= 18, "corruption runs 18 seconds, got " .. left)
    -- A different Bane replaces the first one on the same target.
    Mock.Cast(IDS.baneDoom)
    settle()
    equal(state(ns, "bane").label, "Bane of Doom", "bane replaced")
    -- Another enemy starts clean, the first one is remembered.
    Mock.SetTarget(hostile("Creature-0-B"))
    settle()
    equal(state(ns, "corruption").status, "missing", "second enemy")
    Mock.SetTarget(hostile("Creature-0-A"))
    settle()
    equal(state(ns, "corruption").status, "active", "first enemy remembered")
    Mock.Advance(19, 0.5)
    equal(state(ns, "corruption").status, "missing", "estimate runs out")
end)

test("enemies are told apart by nameplate when their identity is hidden", function()
    local ns, world = boot()
    world.hideIdentity = true
    Mock.SetCombat(true, true)
    Mock.SetTarget(hostile("Creature-0-A", 3))
    Mock.Cast(IDS.immolate)
    settle()
    equal(state(ns, "immolate").status, "active", "immolate on the first enemy")
    Mock.SetTarget(hostile("Creature-0-B", 7))
    settle()
    equal(state(ns, "immolate").status, "missing", "second enemy")
    Mock.SetTarget(hostile("Creature-0-A", 3))
    settle()
    equal(state(ns, "immolate").status, "active", "first enemy remembered by nameplate")
    Mock.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7")
    Mock.Fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
    settle()
    equal(state(ns, "immolate").status, "active", "unrelated nameplates change nothing")
end)

test("target trackers can be limited to combat", function()
    local ns = boot()
    ns.cfg.targetCombatOnly = true
    Mock.SetTarget(hostile())
    settle()
    check(not onScreen(ns, "corruption"), "hidden out of combat")
    Mock.SetCombat(true, false)
    settle()
    check(onScreen(ns, "corruption"), "shown in combat")
end)

test("friendly and dead targets show no trackers", function()
    local ns = boot()
    Mock.SetTarget({ guid = "Player-1-2", hostile = false, auras = {} })
    settle()
    check(not onScreen(ns, "corruption"), "friendly target")
    local corpse = hostile()
    corpse.dead = true
    Mock.SetTarget(corpse)
    settle()
    check(not onScreen(ns, "corruption"), "dead target")
end)

test("only learned spells are tracked", function()
    local ns = boot({ unlearned = { "siphonLife", "baneAgony", "baneDoom", "baneHavoc" } })
    Mock.SetTarget(hostile())
    settle()
    check(onScreen(ns, "corruption"), "corruption tracked")
    check(not onScreen(ns, "siphonLife"), "untalented Siphon Life is left out")
    check(not onScreen(ns, "bane"), "no Bane learned yet")
end)

test("Shadow Trance alerts with a sound, once", function()
    local ns = boot()
    settle()
    check(not onScreen(ns, "shadowTrance"), "no proc yet")
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    settle()
    check(onScreen(ns, "shadowTrance"), "proc shown")
    equal(#Mock.sounds, 1, "sounds played")
    Mock.Advance(3)
    equal(#Mock.sounds, 1, "no repeat while it stays up")
    Mock.RemoveAura("player", "Shadow Trance")
    settle()
    check(not onScreen(ns, "shadowTrance"), "proc gone")
end)

test("the proc sound can be Felwatch's own, the game's, or another addon's", function()
    local ns = boot()
    settle()
    local function proc()
        Mock.sounds = {}
        Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
        settle()
        Mock.RemoveAura("player", "Shadow Trance")
        settle()
        return Mock.sounds[1], #Mock.sounds
    end
    equal(proc(), 3175, "the map ping, as before")
    equal(Mock.soundChannel, "Master", "heard with sound effects turned down")

    -- Felwatch's own sounds are files in the addon.
    for _, sound in ipairs(ns.Sounds.own) do
        local file = "Felwatch/" .. sound.file:match("^Interface\\AddOns\\Felwatch\\(.+)$"):gsub("\\", "/")
        local handle = io.open(file, "rb")
        check(handle, file .. " is missing")
        check(handle:read(4) == "OggS", file .. " is an Ogg file")
        handle:close()
    end
    ns.cfg.procSound = "felChime"
    equal(proc(), "Interface\\AddOns\\Felwatch\\Media\\Sounds\\FelChime.ogg", "Fel chime")
    ns.cfg.procSound = "raidWarning"
    equal(proc(), 8959, "a game sound")

    -- The list has the sets in order, each under a caption.
    local headers, values = {}, {}
    for _, choice in ipairs(ns.Sounds.Choices()) do
        if choice.header then
            headers[#headers + 1] = choice.header
        else
            values[choice[1]] = choice[2]
        end
    end
    equal(table.concat(headers, ", "), "Felwatch, Game", "sets without other addons")
    equal(values.felChime, "Fel chime", "own sound listed")
    equal(values.mapPing, "Map ping", "game sound listed")

    -- Another addon shares its sounds through LibSharedMedia.
    Mock.ShareSounds({ ["Chat Blip"] = "Interface\\AddOns\\WIM\\Sounds\\chat.ogg" })
    headers, values = {}, {}
    for _, choice in ipairs(ns.Sounds.Choices()) do
        if choice.header then
            headers[#headers + 1] = choice.header
        else
            values[choice[1]] = choice[2]
        end
    end
    equal(table.concat(headers, ", "), "Felwatch, Game, From your other addons", "sets")
    equal(values["shared:Chat Blip"], "Chat Blip", "shared sound listed")
    check(values["shared:None"] == nil, "SharedMedia's silent None is left out")
    ns.cfg.procSound = "shared:Chat Blip"
    equal(proc(), "Interface\\AddOns\\WIM\\Sounds\\chat.ogg", "another addon's sound")

    -- That addon switched off: the default plays, and the choice is kept
    -- for when it is back.
    rawset(_G, "LibStub", nil)
    equal(ns.Sounds.Current(), "mapPing", "falls back to the default")
    equal(proc(), 3175, "the default plays")
    equal(ns.cfg.procSound, "shared:Chat Blip", "the choice is kept")
    ns.cfg.procSound = "fromALaterVersion"
    equal(proc(), 3175, "an unknown sound plays the default")

    ns.cfg.sound = false
    local _, count = proc()
    equal(count, 0, "silent when sound is off")
end)

test("options window: the proc sound list plays what is picked and scrolls when long", function()
    local ns = boot()
    Mock.ShareSounds({ ["IM"] = "a.ogg", ["iChat In"] = "b.ogg", ["iChat Out"] = "c.ogg", ["Chat Blip"] = "d.ogg" })
    SlashCmdList.FELWATCH("")
    local function find(label)
        local found
        for index = 1, #Mock.frames do
            local object = Mock.frames[index]
            if rawget(object, "label") == label and object:IsVisible() then
                check(not found, label .. ": one only")
                found = object
            end
        end
        return found
    end
    find("General"):Click()
    local field = find("Proc sound")
    check(field, "the General page has a proc sound list")
    check(field:IsVisible(), "and it is on show")

    -- The play button plays the current choice.
    Mock.sounds = {}
    find("Play proc sound"):Click()
    equal(Mock.sounds[1], 3175, "the map ping plays")

    -- The list opens no taller than ten rows and scrolls for the rest.
    field:Click()
    local menu = field:GetParent().menu
    check(menu:IsShown(), "list open")
    check(menu:GetHeight() <= 8 + 10 * 26, "list height " .. menu:GetHeight())
    check(find("Proc sound: Felwatch"), "the first set's caption is in view")
    check(not find("Proc sound: Chat Blip"), "the last sound is scrolled out of view")
    for _ = 1, 10 do
        menu:GetScript("OnMouseWheel")(menu, -1)
    end
    check(find("Proc sound: Chat Blip"), "scrolled to the end")
    check(not find("Proc sound: Felwatch"), "the top is out of view")
    find("Proc sound: From your other addons"):Click()
    check(menu:IsShown(), "a caption cannot be picked")
    for _ = 1, 10 do
        menu:GetScript("OnMouseWheel")(menu, 1)
    end

    -- Picking a sound keeps it and plays it, whether sound is on or not.
    ns.cfg.sound = false
    Mock.sounds = {}
    find("Proc sound: Soul spark"):Click()
    equal(ns.cfg.procSound, "soulSpark", "picked")
    check(not menu:IsShown(), "list closed")
    equal(Mock.sounds[1], "Interface\\AddOns\\Felwatch\\Media\\Sounds\\SoulSpark.ogg", "played as picked")

    -- A sound far down the list: picked, shown in the well, and in view
    -- when the list is opened again.
    field:Click()
    check(not find("Proc sound: Chat Blip"), "out of view at first")
    for _ = 1, 10 do
        menu:GetScript("OnMouseWheel")(menu, -1)
    end
    find("Proc sound: Chat Blip"):Click()
    equal(ns.cfg.procSound, "shared:Chat Blip", "picked from another addon")
    equal(Mock.sounds[#Mock.sounds], "d.ogg", "played as picked")
    settle()
    field:Click()
    check(find("Proc sound: Chat Blip"), "the choice is in view when the list opens")
    field:Click()
    check(not menu:IsShown(), "a second click closes the list")
end)

test("Shadow Trance is inferred from an instant Shadow Bolt when hidden", function()
    local ns, world = boot({ setup = function(w) w.restricted = true end })
    Mock.SetCombat(true, true)
    settle()
    check(not onScreen(ns, "shadowTrance"), "no proc")
    world.castTimes["Shadow Bolt"] = 0
    Mock.Advance(0.6)
    check(onScreen(ns, "shadowTrance"), "proc inferred")
    check(state(ns, "shadowTrance").estimated, "marked as inferred")
end)

test("Amplify Curse is consumed by the next curse", function()
    local ns = boot({ setup = function(w) w.restricted = true end })
    Mock.SetCombat(true, true)
    Mock.SetTarget(hostile())
    Mock.Cast(IDS.amplifyCurse)
    settle()
    check(onScreen(ns, "amplifyCurse"), "buff shown after the cast")
    Mock.Cast(IDS.curseWeakness)
    settle()
    check(not onScreen(ns, "amplifyCurse"), "consumed")
end)

test("Soul Shards: counted, flagged when low or gone", function()
    local ns = boot()
    equal(state(ns, "shards").status, "ok", "four shards")
    Mock.SetBag({ { id = SOUL_SHARD }, { id = SOUL_SHARD } })
    settle()
    equal(state(ns, "shards").status, "expiring", "two shards")
    Mock.SetBag({})
    settle()
    equal(state(ns, "shards").status, "missing", "no shards")
    equal(state(ns, "shards").count, 0, "count")
end)

---------------------------------------------------------------------------
-- The Soul Shard limit
---------------------------------------------------------------------------
-- `loose` shards in the backpack after `others` (item IDs), and when
-- `inSoulBag` is given, that many in a 28-slot soul bag in bag slot 1.
local function shardBags(world, loose, inSoulBag, others)
    local backpack = {}
    for _, id in ipairs(others or {}) do
        backpack[#backpack + 1] = { id = id }
    end
    for _ = 1, loose do
        backpack[#backpack + 1] = { id = SOUL_SHARD }
    end
    world.bags[0] = backpack
    if inSoulBag then
        local bag = {}
        for _ = 1, inSoulBag do
            bag[#bag + 1] = { id = SOUL_SHARD }
        end
        world.bags[1] = bag
        world.bagSizes[1] = 28
        world.bagFamily[1] = 4
    end
end

-- Soul Shards in one bag, as the player would count them.
local function shardsIn(world, bag)
    local count = 0
    for slot = 1, world.bagSizes[bag] or 16 do
        local item = world.bags[bag] and world.bags[bag][slot]
        if item and item.id == SOUL_SHARD then
            count = count + (item.count or 1)
        end
    end
    return count
end

local function keepShards(ns, keep)
    ns.cfg.deleteExtraShards = true
    ns.cfg.keepShards = keep
    ns:Fire("SETTINGS_CHANGED")
end

-- The frame Felwatch reads key presses with, if it has taken the keyboard.
local function keyListener()
    for index = 1, #Mock.frames do
        local frame = Mock.frames[index]
        if frame:IsKeyboardEnabled() then
            return frame
        end
    end
    return nil
end

-- How many chat lines contain this text.
local function said(text)
    local count = 0
    for _, line in ipairs(Mock.chat) do
        if line:find(text, 1, true) then
            count = count + 1
        end
    end
    return count
end

local function bindingBody(name)
    local file = assert(io.open(ADDON .. "/Bindings.xml", "r"))
    local xml = file:read("*a")
    file:close()
    local header, body = xml:match('<Binding name="' .. name .. '" header="(%w+)"[^>]*>(.-)</Binding>')
    check(body, "Bindings.xml has " .. name)
    return body, header
end

test("Soul Shard limit: off to begin with, and then nothing is deleted", function()
    local ns, world = boot({ setup = function(w) shardBags(w, 10, 20) end })
    equal(ns.cfg.deleteExtraShards, false, "off by default")
    for _ = 1, 5 do
        Mock.Click()
        settle()
    end
    equal(#Mock.deleted, 0, "nothing deleted")
    equal(shardsIn(world, 0) + shardsIn(world, 1), 30, "every shard kept")
end)

test("options window: every Soul Shard setting is on the Status page, beside the count", function()
    local ns = boot()
    SlashCmdList.FELWATCH("")
    local function find(label)
        local found
        for index = 1, #Mock.frames do
            local object = Mock.frames[index]
            if rawget(object, "label") == label and object:IsVisible() then
                check(not found, label .. ": one only")
                found = object
            end
        end
        return found
    end
    -- A control's label, or the words of one, on screen.
    local function onShow(label)
        if find(label) then
            return true
        end
        for _, text in ipairs(Mock.fontStrings) do
            if text.text == label and text:IsVisible() then
                return true
            end
        end
        return false
    end
    local settings = { "Warn at this many Soul Shards", "Delete Soul Shards over a limit", "Most Soul Shards to keep" }
    find("General"):Click()
    check(onShow("Hide reminders while resting"), "the General page is showing")
    for _, label in ipairs(settings) do
        check(not onShow(label), label .. ": not on the General page")
    end
    find("Status"):Click()
    for _, label in ipairs(settings) do
        check(onShow(label), label .. ": on the Status page")
    end
    local tickBox
    for index = 1, #Mock.frames do
        local object = Mock.frames[index]
        if object.kind == "Button" and rawget(object, "label") == "Soul Shards" and object:IsVisible() then
            tickBox = object
        end
    end
    check(tickBox, "beside the Soul Shard tracker's own tick box")

    -- They work as before from there.
    find("Delete Soul Shards over a limit"):Click()
    equal(ns.cfg.deleteExtraShards, true, "switched on from the Status page")

    -- With the limit off, /fw shards points there.
    ns.cfg.deleteExtraShards = false
    local before = #Mock.chat
    SlashCmdList.FELWATCH("shards")
    local text = table.concat(Mock.chat, "\n", before + 1)
    check(text:find("Status, Soul Shards", 1, true), "/fw shards says where to switch it on: " .. text)
end)

test("Soul Shard limit: each click deletes one over the limit, ordinary bags before the soul bag", function()
    -- One shard in the backpack, 20 in a soul bag in bag slot 1, and two
    -- in an ordinary bag after it.
    local ns, world = boot({ setup = function(w)
        shardBags(w, 1, 20, { 9421, 16896 })
        w.bags[2] = { { id = SOUL_SHARD }, { id = SOUL_SHARD } }
    end })
    equal(state(ns, "shards").count, 23, "shards in every bag are counted, the soul bag's too")
    keepShards(ns, 20)

    Mock.Click()
    equal(#Mock.deleted, 1, "one shard per click")
    Mock.Click()
    equal(#Mock.deleted, 1, "the next click waits for the bags to catch up")
    settle()
    Mock.Click()
    settle()
    Mock.Click()
    settle()
    equal(#Mock.deleted, 3, "three over the limit, three deleted")
    equal(shardsIn(world, 0) + shardsIn(world, 2), 0, "the ordinary bags' shards went first")
    equal(shardsIn(world, 1), 20, "the soul bag kept all of its own")
    Mock.Click()
    settle()
    equal(#Mock.deleted, 3, "nothing more once at the limit")
    equal(state(ns, "shards").count, 20, "the counter follows")
    equal(world.bags[0][1].id, 9421, "the other items stay")
    equal(world.bags[0][2].id, 16896, "all of them")

    -- Over the limit with only the soul bag left: its last shards go.
    ns.cfg.keepShards = 18
    Mock.Click()
    settle()
    Mock.Click()
    settle()
    equal(shardsIn(world, 1), 18, "from the soul bag")
    check(world.bags[1][18] ~= nil and world.bags[1][19] == nil, "its last slots first")

    for _, id in ipairs(Mock.deleted) do
        equal(id, SOUL_SHARD, "only Soul Shards deleted")
    end
    equal(#Mock.blocked, 0, "never more than the game allows")
    equal(said("deleted a Soul Shard over your limit of 20"), 1, "said once, not on every click")
    check(world.held == nil, "the cursor is left empty")
end)

test("Soul Shard limit: waits for the end of combat, and leaves the cursor alone", function()
    local ns, world = boot({ setup = function(w) shardBags(w, 6) end })
    keepShards(ns, 5)
    Mock.SetCombat(true, true)
    settle()
    Mock.Click()
    Mock.PressKey("1")
    settle()
    equal(#Mock.deleted, 0, "nothing in combat")
    equal(Mock.keysToGame[1], "1", "the key still casts")
    Mock.SetCombat(false, false)
    settle()

    -- The player is dragging an item of their own.
    C_Container.PickupContainerItem(0, 1)
    Mock.Click()
    settle()
    equal(#Mock.deleted, 0, "a drag is left alone")
    check(world.held and world.held.bag == 0 and world.held.slot == 1, "still on the cursor")
    ClearCursor()

    Mock.Click()
    settle()
    equal(#Mock.deleted, 1, "out of combat with the cursor free")
    equal(shardsIn(world, 0), 5, "down to the limit")
end)

test("Soul Shard limit: a stack gives up one shard, and nothing else is ever deleted", function()
    local ns, world = boot({ setup = function(w) w.bags[0] = { { id = SOUL_SHARD, count = 5 }, { id = 9421 } } end })
    keepShards(ns, 3)
    Mock.Click()
    equal(world.bags[0][1].count, 4, "one split off the stack")
    settle()

    -- Whatever lands on the cursor is checked before anything is deleted.
    world.wrongPickup = 9421
    Mock.Click()
    settle()
    equal(#Mock.deleted, 1, "an item that is not a Soul Shard is not deleted")
    check(world.held == nil and not world.bags[0][1].locked, "it went back")
    equal(world.bags[0][1].count, 4, "the stack is as it was")
end)

test("Soul Shard limit: if the game turns down key presses, the key binding and /fw shards still work", function()
    local saved = { setupDone = true }
    local function setup(w)
        shardBags(w, 9)
        w.inputCounts = false
    end
    local ns, world = boot({ saved = saved, setup = setup })
    keepShards(ns, 5)
    Mock.PressKey("W")
    settle()
    equal(#Mock.deleted, 0, "turned down")
    equal(#Mock.blocked, 1, "asked once")
    check(world.held == nil, "the shard is not left on the cursor")
    equal(shardsIn(world, 0), 9, "it is back in its slot")
    equal(said("would not let Felwatch delete a Soul Shard on a key press or click"), 1,
        "and the player is told what to do")
    Mock.PressKey("W")
    Mock.Click()
    settle()
    equal(#Mock.blocked, 1, "key presses and clicks stop asking")

    -- The key binding, as the game runs it from Bindings.xml.
    local body, header = bindingBody("FELWATCH_DELETE_SHARD")
    equal(rawget(_G, "BINDING_HEADER_" .. header), "Felwatch", "the binding's header is named")
    check(rawget(_G, "BINDING_NAME_FELWATCH_DELETE_SHARD"), "the binding is named")
    Mock.PressBinding(body)
    settle()
    equal(#Mock.deleted, 1, "a key press deletes one")
    Mock.Hardware(SlashCmdList.FELWATCH, "shards")
    settle()
    equal(#Mock.deleted, 2, "so does /fw shards")
    equal(said("deleted a Soul Shard; 2 more over your limit of 5."), 1, "and says how many are left")
    check(ns.Shards.Diagnostics():find("turned one down", 1, true), "/fw debug says why clicks are off")

    -- After a reload on the same client build, they are not tried again...
    ns, world = boot({ saved = saved, setup = setup })
    equal(ns.cfg.deleteExtraShards, true, "the limit is saved")
    Mock.PressKey("W")
    Mock.Click()
    settle()
    equal(#Mock.blocked, 0, "not asked on this build")
    -- ...until the limit is switched on again.
    world.inputCounts = true
    SlashCmdList.FELWATCH("")
    local toggle
    for index = 1, #Mock.frames do
        local object = Mock.frames[index]
        if object.kind == "Button" and rawget(object, "label") == "Delete Soul Shards over a limit" then
            toggle = object
        end
    end
    check(toggle, "the toggle is in the options")
    toggle:Click()
    equal(ns.cfg.deleteExtraShards, false, "switched off")
    toggle:Click()
    equal(ns.cfg.deleteExtraShards, true, "and on")
    Mock.PressKey("W")
    settle()
    equal(#Mock.deleted, 1, "key presses try again")
    equal(#Mock.swallowed, 0, "every key reached the game")
end)

test("Soul Shard limit: every key press deletes one, and every key still reaches the game", function()
    local ns, world = boot({ setup = function(w) shardBags(w, 4, 20) end })
    check(keyListener() == nil, "the keyboard is left alone while the limit is off")
    Mock.PressKey("W")
    equal(#Mock.deleted, 0, "nothing deleted while off")

    keepShards(ns, 20)
    check(keyListener() ~= nil, "key presses are seen once it is on")
    for _, key in ipairs({ "W", "A", "1", "2", "SPACE", "S" }) do
        Mock.PressKey(key)
        settle()
    end
    equal(#Mock.deleted, 4, "one per key press, down to the limit")
    equal(shardsIn(world, 0), 0, "from the backpack")
    equal(shardsIn(world, 1), 20, "the soul bag's are kept")
    equal(table.concat(Mock.keysToGame, " "), "W W A 1 2 SPACE S", "every key went on to the game")
    equal(#Mock.swallowed, 0, "none was kept from it")

    -- More shards over the limit than the backpack holds: the soul bag
    -- gives up its own too.
    ns.cfg.keepShards = 18
    Mock.PressKey("W")
    settle()
    Mock.PressKey("W")
    settle()
    equal(shardsIn(world, 1), 18, "the soul bag down to the limit")

    -- Switched off, the keyboard is let go.
    ns.cfg.deleteExtraShards = false
    ns:Fire("SETTINGS_CHANGED")
    check(keyListener() == nil, "the keyboard is let go")
    Mock.PressKey("W")
    equal(Mock.keysToGame[#Mock.keysToGame], "W", "keys still reach the game")
    check(ns.Shards.Diagnostics():find("off", 1, true), "/fw debug says it is off")
end)

test("Soul Shard limit: the keyboard is only taken out of combat, and only if keys will go on", function()
    local ns, world = boot({ setup = function(w) shardBags(w, 7) end })
    -- Switched on in the middle of a fight.
    Mock.SetCombat(true, true)
    keepShards(ns, 5)
    check(keyListener() == nil, "not in combat")
    equal(#Mock.blocked, 0, "and the game is not asked to")
    check(ns.Shards.Diagnostics():find("from the end of combat", 1, true), "/fw debug says when")
    Mock.PressKey("1")
    equal(#Mock.deleted, 0, "nothing deleted")
    Mock.SetCombat(false, false)
    check(keyListener() ~= nil, "taken once the fight is over")
    Mock.PressKey("W")
    settle()
    equal(#Mock.deleted, 1, "and the next key press deletes")

    -- Logging in with the limit on while in combat waits as well.
    local saved = Mock.savedVariables
    ns, world = boot({ saved = saved, setup = function(w)
        shardBags(w, 7)
        w.combat = true
    end })
    check(keyListener() == nil, "a login in combat waits")
    Mock.SetCombat(false, false)
    check(keyListener() ~= nil, "until the fight is over")

    -- A client that will not let a frame pass keys on: the keyboard is never
    -- taken, the game is asked once, and world clicks still delete.
    ns, world = boot({ saved = saved, setup = function(w)
        shardBags(w, 7)
        w.propagateRefused = true
    end })
    check(keyListener() == nil, "never taken when keys might not go on")
    Mock.PressKey("W")
    equal(Mock.keysToGame[1], "W", "the key reached the game")
    equal(#Mock.deleted, 0, "nothing deleted by it")
    ns:Fire("SETTINGS_CHANGED")
    Mock.SetCombat(true, true)
    Mock.SetCombat(false, false)
    equal(#Mock.blocked, 1, "asked once a session")
    check(ns.Shards.Diagnostics():find("clicks only", 1, true), "/fw debug says why")
    Mock.Click()
    settle()
    equal(#Mock.deleted, 1, "a click on the world still deletes")
    equal(#Mock.swallowed, 0, "no key was ever kept from the game")
end)

test("Soul Shard limit: the options set it, and /fw shards explains itself", function()
    local ns = boot()
    Mock.Hardware(SlashCmdList.FELWATCH, "shards")
    equal(said("Deleting the ones over a limit is off"), 1, "says the limit is off")
    equal(#Mock.deleted, 0, "and deletes nothing")

    SlashCmdList.FELWATCH("")
    local slider
    for _, text in ipairs(Mock.fontStrings) do
        if text.text == "Most Soul Shards to keep" then
            slider = text.parent.slider
        end
    end
    check(slider, "the limit has a slider")
    slider:SetValue(12)
    equal(ns.cfg.keepShards, 12, "the slider sets the limit")
    slider:SetValue(0)
    equal(ns.cfg.keepShards, 1, "a limit of at least one")
    ns.cfg.keepShards = 10
    ns.cfg.deleteExtraShards = true
    Mock.Hardware(SlashCmdList.FELWATCH, "shards")
    equal(said("you have 4 Soul Shards, within your limit of 10."), 1, "under the limit")
    equal(#Mock.deleted, 0, "nothing deleted")
end)

test("Healthstone and Soulstone reminders follow the bags", function()
    local ns = boot()
    settle()
    check(not onScreen(ns, "healthstone"), "healthstone in the bags")
    Mock.SetBag({ { id = SOUL_SHARD } })
    settle()
    check(onScreen(ns, "healthstone"), "healthstone missing")
    check(onScreen(ns, "soulstone"), "soulstone missing")
    equal(state(ns, "soulstone").text, "Create", "soulstone text")
end)

test("an unlisted stone is learned from the bags when it is created", function()
    local ns = boot()
    Mock.SetBag({ { id = SOUL_SHARD }, { id = SOUL_SHARD } })
    settle()
    check(onScreen(ns, "healthstone"), "missing at first")
    Mock.Cast(IDS.createHealthstone)
    Mock.SetBag({ { id = SOUL_SHARD }, { id = 777001 } })
    settle()
    check(not onScreen(ns, "healthstone"), "the new item counts as a Healthstone")
    check(FelwatchDB.learned.healthstone[777001], "and is remembered")
end)

test("Soulstone: asks to be used in a group, tracks its timer", function()
    local ns, world = boot()
    settle()
    check(not onScreen(ns, "soulstone"), "solo: having the stone is enough")
    world.grouped = true
    Mock.Fire("GROUP_ROSTER_UPDATE")
    settle()
    check(onScreen(ns, "soulstone"), "grouped: reminder to use it")
    equal(state(ns, "soulstone").text, "Use", "text")
    Mock.Cast(IDS.soulstoneUse)
    Mock.SetBag({ { id = SOUL_SHARD }, { id = 9421 } })
    settle()
    check(not onScreen(ns, "soulstone"), "used: quiet while it lasts")
    Mock.Advance(1790, 1)
    check(not onScreen(ns, "soulstone"), "still quiet with more than five seconds left")
    Mock.Advance(6, 1)
    check(onScreen(ns, "soulstone"), "back for the last five seconds")
    equal(state(ns, "soulstone").status, "expiring", "running out")
    Mock.Advance(10, 1)
    equal(state(ns, "soulstone").text, "Create", "expired, no stone left")
end)

test("Soulstone: the countdown never goes back up", function()
    -- After a cast the end is known exactly; after a reload only the saved
    -- whole seconds are left. Both must run down evenly.
    for _, reloaded in ipairs({ false, true }) do
        local ns = boot()
        Mock.Advance(0.37)
        if reloaded then
            ns.char.soulstoneUntil = time() + 1800
        else
            Mock.Cast(IDS.soulstoneUse)
        end
        Mock.Advance(1796, 1)
        local first
        for _ = 1, 20 do
            Mock.Advance(0.13)
            local expires = state(ns, "soulstone").expires
            check(expires, "counting down")
            first = first or expires
            check(math.abs(expires - first) < 0.001, "the end moved by " .. (expires - first))
        end
    end
end)

test("each reminder shows only in the company and combat state chosen for it", function()
    local ns, world = boot()
    Mock.SetBag({ { id = SOUL_SHARD } })
    Mock.SetPet(nil)
    settle()
    local function be(company, combat)
        world.grouped, world.raid = company == "party", company == "raid"
        Mock.Fire("GROUP_ROSTER_UPDATE")
        Mock.SetCombat(combat)
        settle()
    end
    for _, company in ipairs({ "solo", "party", "raid" }) do
        for _, combat in ipairs({ false, true }) do
            be(company, combat)
            check(onScreen(ns, "healthstone"), "everywhere to begin with: " .. company)
        end
    end
    for _, only in ipairs({ "solo", "party", "raid" }) do
        for _, value in ipairs({ "solo", "party", "raid" }) do
            ns.cfg.when.healthstone[value] = value == only
        end
        ns.cfg.when.healthstone.combat = false
        for _, company in ipairs({ "solo", "party", "raid" }) do
            for _, combat in ipairs({ false, true }) do
                be(company, combat)
                equal(onScreen(ns, "healthstone"), company == only and not combat,
                    ("only %s out of combat; %s, combat %s"):format(only, company, tostring(combat)))
                check(onScreen(ns, "pet"), "the other reminders are not touched")
            end
        end
    end
end)

test("when to show: old profiles show everywhere, and the switches set it", function()
    local ns = boot({ saved = { setupDone = true, profiles = { Default = { when = { armor = { raid = false } } } } } })
    equal(ns.cfg.when.armor.raid, false, "a choice is kept")
    local reminders = 0
    for _, def in ipairs(ns.TrackerDefs) do
        if def.group == "reminders" then
            reminders = reminders + 1
            for _, value in ipairs({ "solo", "party", "raid", "combat", "nocombat" }) do
                if not (def.id == "armor" and value == "raid") then
                    equal(ns.cfg.when[def.id][value], true, def.id .. " " .. value)
                end
            end
        end
    end
    SlashCmdList.FELWATCH("")
    local clicked = 0
    for index = 1, #Mock.frames do
        local label = rawget(Mock.frames[index], "label")
        if label == "Soulstone: Raid" or label == "Soulstone: In combat" then
            Mock.frames[index]:Click()
            clicked = clicked + 1
        end
    end
    equal(clicked, 2, "switches found")
    equal(ns.cfg.when.soulstone.raid, false, "raid off")
    equal(ns.cfg.when.soulstone.combat, false, "combat off")
    equal(ns.cfg.when.soulstone.solo, true, "solo untouched")
    equal(ns.cfg.when.healthstone.raid, true, "other reminders untouched")
end)

test("demon: a reminder only while it is missing or dead", function()
    local ns, world = boot()
    settle()
    check(not onScreen(ns, "pet"), "nothing shown while the demon is out")
    Mock.SetPet(nil)
    settle()
    check(onScreen(ns, "pet"), "reminder when there is no demon")
    equal(state(ns, "pet").status, "missing", "no demon")
    equal(state(ns, "pet").text, "No demon", "text")
    equal(state(ns, "pet").def.group, "reminders", "shown with the other reminders")
    world.mounted = true
    Mock.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
    settle()
    check(not onScreen(ns, "pet"), "mounted: demons are put away, not a problem")
    world.mounted = false
    Mock.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
    settle()
    check(onScreen(ns, "pet"), "back once dismounted")
    Mock.Cast(IDS.summonVoidwalker)
    Mock.SetPet({ family = 16 })
    settle()
    check(not onScreen(ns, "pet"), "gone as soon as a demon is summoned")
    equal(ns.char.lastSummon, "summonVoidwalker", "last summon remembered")
    Mock.SetPet({ family = 16, dead = true })
    settle()
    check(onScreen(ns, "pet"), "reminder when the demon dies")
    equal(state(ns, "pet").text, "Dead", "dead demon")
    Mock.SetPet({ family = 16 })
    Mock.Cast(IDS.demonicSacrifice)
    Mock.AddAura("player", 18790, { duration = 7200 })
    Mock.SetPet(nil)
    settle()
    check(not onScreen(ns, "pet"), "sacrificed on purpose: no reminder")
end)

test("Soul Link reminder needs a living demon", function()
    local ns = boot()
    settle()
    check(onScreen(ns, "soulLink"), "missing with a demon out")
    Mock.SetPet(nil)
    settle()
    check(not onScreen(ns, "soulLink"), "no demon, no reminder")
end)

test("weapon stone reminder", function()
    local ns, world = boot()
    settle()
    check(not onScreen(ns, "weaponStone"), "enchant present")
    world.weaponEnchant = nil
    Mock.Fire("UNIT_INVENTORY_CHANGED", "player")
    settle()
    check(onScreen(ns, "weaponStone"), "no enchant")
    equal(state(ns, "weaponStone").text, "Create", "no stone in the bags")
    world.mainHand = nil
    Mock.Fire("PLAYER_EQUIPMENT_CHANGED")
    settle()
    check(not onScreen(ns, "weaponStone"), "nothing to enchant")
end)

test("groups hide while dead or on a flight path", function()
    local ns, world = boot()
    settle()
    check(onScreen(ns, "shards"), "shown normally")
    world.taxi = true
    settle()
    Mock.Advance(0.6)
    check(not onScreen(ns, "shards"), "hidden on a flight path")
end)

test("combat visibility setting", function()
    local ns = boot()
    ns.cfg.groups.status.show = "combat"
    settle()
    Mock.Advance(0.6)
    check(not onScreen(ns, "shards"), "hidden out of combat")
    Mock.SetCombat(true, false)
    settle()
    check(onScreen(ns, "shards"), "shown in combat")
end)

test("disabled trackers and groups stay off", function()
    local ns = boot()
    settle()
    check(onScreen(ns, "armor"), "armor reminder on")
    ns.cfg.trackers.armor = false
    ns:Fire("SETTINGS_CHANGED")
    settle()
    check(not onScreen(ns, "armor"), "tracker disabled")
    ns.cfg.groups.status.enabled = false
    ns:Fire("SETTINGS_CHANGED")
    settle()
    check(not onScreen(ns, "shards"), "group disabled")
end)

test("every style draws every state in every group", function()
    local ns = boot()
    Mock.SetTarget(hostile())
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    for _, style in ipairs({ "icons", "orbs", "bars", "text" }) do
        for _, grow in ipairs({ "CENTER", "RIGHT", "LEFT", "DOWN", "UP" }) do
            for _, group in pairs(ns.cfg.groups) do
                group.style, group.grow = style, grow
            end
            ns:Fire("SETTINGS_CHANGED")
            settle()
            check(onScreen(ns, "armor"), style .. "/" .. grow .. ": armor reminder")
            check(onScreen(ns, "corruption"), style .. "/" .. grow .. ": corruption")
            check(onScreen(ns, "shadowTrance"), style .. "/" .. grow .. ": proc")
        end
    end
    for _, labels in ipairs({ true, false }) do
        for _, group in pairs(ns.cfg.groups) do
            group.labels, group.timers = labels, labels
        end
        ns:Fire("SETTINGS_CHANGED")
        settle()
    end
    Mock.SetCombat(true, true)
    Mock.Advance(2)
end)

test("on screen a tracker is plain until it wants attention, and its colour goes behind the icon", function()
    local ns = boot()
    settle()
    local widget = ns.UI.groups.reminders.widgets.armor
    check(onScreen(ns, "armor"), "armor missing")
    local function coloured(color, status, what)
        local r, g, b = ns.StatusColor(status)
        check(color and color[1] == r and color[2] == g and color[3] == b, what)
    end
    local function plainIcon(w, what)
        local c = w.icon.color
        check(c[1] == 1 and c[2] == 1 and c[3] == 1 and not w.icon:IsDesaturated(), what)
    end
    -- The colour band sits behind the black plate and reaches past it on
    -- every side, so none of it is drawn over the icon.
    local function behind(w, what)
        check(w.back:IsShown() and w.backLine:IsShown(), what)
        check(w.back.subLevel < w.plate.subLevel and w.backLine.subLevel < w.back.subLevel,
            what .. ": drawn under the plate")
        local p = w.back.points
        check(p[1].relativeTo == w.body and p[1].x < 0 and p[1].y > 0 and p[2].x > 0 and p[2].y < 0,
            what .. ": reaching past the icon")
    end

    -- Missing: the colour behind the icon, and the icon in its own colours.
    behind(widget, "a missing square tracker has its colour behind it")
    check(not widget.ring:IsShown(), "and no ring")
    coloured(widget.back.color, "missing", "the colour of missing")
    equal(widget.backLine.color[1] + widget.backLine.color[2] + widget.backLine.color[3], 0, "in a black outline")
    plainIcon(widget, "the icon is not washed or greyed")
    equal(widget.plate.color[1] + widget.plate.color[2] + widget.plate.color[3], 0, "the edge of the icon is black")
    equal(widget.center.font, ns.Media.font, "the time is in the game's font")

    -- Running out: the colour behind and the time take that colour.
    Mock.AddAura("player", IDS.demonArmor, { duration = 60 })
    settle()
    equal(state(ns, "armor").status, "expiring", "armor running out")
    behind(widget, "a tracker running out has its colour behind it")
    coloured(widget.back.color, "expiring", "the colour of running out")
    coloured(widget.center.textColor, "expiring", "and so is the time")
    plainIcon(widget, "the icon keeps its own colours")

    -- All is well: no colour at all.
    ns.cfg.groups.target.style = "icons"
    ns:Fire("SETTINGS_CHANGED")
    Mock.SetTarget(hostile())
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    settle()
    local corruption = ns.UI.groups.target.widgets.corruption
    equal(state(ns, "corruption").status, "active", "corruption ticking")
    check(not corruption.back:IsShown() and not corruption.ring:IsShown(), "a tracker that is fine has no colour round it")
    plainIcon(corruption, "nor on its icon")
    equal(corruption.center.textColor[1], ns.Theme().text[1], "and its time is plain")

    -- A proc is an alert in itself, in the theme's colour.
    ns.cfg.groups.procs.style = "icons"
    ns:Fire("SETTINGS_CHANGED")
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    settle()
    local proc = ns.UI.groups.procs.widgets.shadowTrance
    check(onScreen(ns, "shadowTrance"), "proc shown")
    behind(proc, "a proc has its colour behind it")
    coloured(proc.back.color, "active", "in the theme's colour")
    plainIcon(proc, "and its icon in its own colours")

    -- A round tracker has a ring instead, always in the status colour. The
    -- ring is sized so its band starts at the icon's edge.
    ns.cfg.groups.procs.style, ns.cfg.groups.target.style = "orbs", "orbs"
    ns:Fire("SETTINGS_CHANGED")
    settle()
    check(proc.ring:IsShown() and not proc.back:IsShown(), "a round proc has a ring and nothing behind")
    check(corruption.ring:IsShown() and not corruption.back:IsShown(), "so has a round tracker that is fine")
    coloured(corruption.ring.color, "active", "its ring is in the theme's colour")
    local size = ns.cfg.groups.procs.size
    local iconWidth = size + proc.icon.points[2].x - proc.icon.points[1].x
    local ringStarts = proc.ring.width * 26.6 / 64
    check(math.abs(ringStarts - iconWidth / 2) < 0.01,
        ("the ring starts at the icon's edge (%.2f, %.2f)"):format(ringStarts, iconWidth / 2))

    -- On a bar or a line the bar or the words carry the colour.
    ns.cfg.groups.reminders.style = "bars"
    ns:Fire("SETTINGS_CHANGED")
    Mock.RemoveAura("player", "Demon Armor")
    settle()
    equal(state(ns, "armor").status, "missing", "armor gone")
    check(not widget.back:IsShown(), "nothing behind the small icon of a bar")
    plainIcon(widget, "and the icon in its own colours")
    coloured(widget.bar.color, "missing", "the bar takes the colour")
end)

test("text style: the icons can be left out and a tracker given your own words", function()
    local ns = boot()
    local cfg = ns.cfg.groups.reminders
    cfg.style = "text"
    ns:Fire("SETTINGS_CHANGED")
    SlashCmdList.FELWATCH("")
    settle()
    -- The first control of a kind with this label; each frame's page has
    -- its own, and Reminders is built first.
    local function control(kind, label)
        for index = 1, #Mock.frames do
            local object = Mock.frames[index]
            if object.kind == kind and rawget(object, "label") == label then
                return object
            end
        end
        error("no " .. kind .. " labelled " .. label, 2)
    end
    control("Button", "Reminders"):Click()
    local widget = ns.UI.groups.reminders.widgets.armor
    check(onScreen(ns, "armor"), "armor on screen")
    check(widget.body:IsShown(), "the icon is there to begin with")
    local usual = widget.label:GetText()
    check(usual ~= "", "it goes by its name")
    equal(widget.value:GetText(), "Missing", "followed by the usual word")

    -- Words alone.
    control("Button", "Icons beside text"):Click()
    equal(cfg.textIcons, false, "switched off on the frame's page")
    settle()
    check(not widget.body:IsShown(), "the icon is gone")
    equal(widget.label.points[1].relativeTo, widget.frame, "the words start at the frame's edge")
    check(not widget.sparkle.on, "no stars without an icon to run round")
    equal(widget.label:GetText(), usual, "the words are the same")

    -- Your own words, typed on the frame's page.
    local field = control("EditBox", "Demon Armor")
    field:SetFocus()
    field:SetText("  Armor up!  ")
    field.scripts.OnEnterPressed(field)
    check(not field:HasFocus(), "Enter leaves the field")
    equal(ns.cfg.phrases.armor, "Armor up!", "kept, without the spaces round it")
    equal(field:GetText(), "Armor up!", "the field shows what was kept")
    settle()
    equal(widget.label:GetText(), "Armor up!", "the tracker says it")
    equal(widget.value:GetText(), "Missing", "with the usual word after it")

    -- Captions off: your words and nothing else.
    cfg.labels = false
    ns:Fire("SETTINGS_CHANGED")
    settle()
    equal(widget.value:GetText(), "", "captions off leaves the word out")

    -- A bar carries them too.
    cfg.style = "bars"
    ns:Fire("SETTINGS_CHANGED")
    settle()
    equal(widget.label:GetText(), "Armor up!", "a bar says it too")
    check(widget.body:IsShown(), "a bar keeps its icon")

    -- Escape puts back what was there; emptying gives the name back.
    field:SetFocus()
    field:SetText("oops")
    field.scripts.OnEscapePressed(field)
    equal(ns.cfg.phrases.armor, "Armor up!", "Escape keeps the old words")
    equal(field:GetText(), "Armor up!", "and shows them again")
    field:SetFocus()
    field:SetText("")
    field.scripts.OnEnterPressed(field)
    equal(ns.cfg.phrases.armor, nil, "emptied")
    settle()
    equal(widget.label:GetText(), usual, "back to its name")

    -- Both are settings like any other: kept across a reload.
    ns.SetPhrase("pet", "Summon something")
    local reloaded = boot({ saved = FelwatchDB })
    equal(reloaded.Phrase("pet"), "Summon something", "words survive a reload")
    equal(reloaded.cfg.groups.reminders.textIcons, false, "and so does leaving the icons out")
    equal(reloaded.cfg.groups.target.textIcons, true, "other frames keep theirs")
end)

test("a reworded tracker keeps its words while the game draws it", function()
    local ns = boot({ engine = true })
    ns.cfg.groups.target.style = "text"
    ns.SetPhrase("corruption", "Rot")
    ns:Fire("SETTINGS_CHANGED")
    settle()
    local reworded, usual = 0, 0
    for _, text in ipairs(Mock.fontStrings) do
        if text.text == "Rot" then
            reworded = reworded + 1
            check(not rawget(text, "engineOwned"), "the game is not handed a reworded name to write over")
        elseif text.text == "Immolate" and rawget(text, "engineOwned") then
            usual = usual + 1
        end
    end
    check(reworded >= 2, "the views drawn by the game carry the words: " .. reworded)
    check(usual >= 1, "a tracker with its usual name still has it written by the game")
    -- In a fight, with the auras hidden, it is the game that shows it.
    Mock.SetTarget(hostile())
    Mock.SetCombat(true, true)
    settle()
    equal(drawn(ns, "corruption"), "missing", "the game draws the reworded tracker")
end)

test("timers count down on screen and estimates are marked", function()
    local ns = boot()
    ns.cfg.groups.target.style = "bars"
    ns:Fire("SETTINGS_CHANGED")
    Mock.SetTarget(hostile())
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    settle()
    local widget = ns.UI.groups.target.widgets.corruption
    equal(widget.value:GetText(), "17", "bar text")
    equal(widget.label:GetText(), "Corruption", "bar label")
    Mock.Advance(10)
    -- The text is redrawn every tenth of a second, so allow that much lag.
    local shownLeft = tonumber(widget.value:GetText())
    local realLeft = state(ns, "corruption").expires - GetTime()
    check(shownLeft and math.abs(shownLeft - realLeft) <= 0.15, "bar text later: " .. tostring(widget.value:GetText()))
    check(widget.bar:GetValue() <= realLeft + 0.15, "bar drains with the timer")
    Mock.SetCombat(true, true)
    Mock.Cast(IDS.immolate)
    settle()
    local immolate = ns.UI.groups.target.widgets.immolate
    check(immolate.value:GetText():sub(1, 1) == "~", "estimated timer carries a tilde")
end)

test("unlocking shows sample content and dragging saves the position", function()
    local ns = boot()
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    Mock.AddAura("player", IDS.soulLink)
    settle()
    local group = ns.UI.groups.reminders
    check(not group.anchor:IsShown(), "nothing to show while locked")
    SlashCmdList.FELWATCH("unlock")
    settle()
    check(group.anchor:IsShown() and group.handle:IsShown(), "handle visible")
    check(onScreen(ns, "armor"), "sample content visible")
    equal(#Mock.sounds, 0, "samples make no sound")
    group.handle.scripts.OnDragStart(group.handle)
    group.anchor.dragged = { 683 + 120, 384 - 200 }
    group.handle.scripts.OnDragStop(group.handle)
    equal(ns.cfg.groups.reminders.x, 120, "saved x")
    equal(ns.cfg.groups.reminders.y, -200, "saved y")
    SlashCmdList.FELWATCH("lock")
    settle()
    check(not group.handle:IsShown(), "handle hidden again")
    check(not onScreen(ns, "armor"), "sample content gone")
    SlashCmdList.FELWATCH("reset")
    equal(ns.cfg.groups.reminders.y, ns.defaults.groups.reminders.y, "position reset")
end)

test("positions account for the overall scale", function()
    local ns = boot()
    ns.cfg.scale = 2
    ns:Fire("SETTINGS_CHANGED")
    SlashCmdList.FELWATCH("unlock")
    local group = ns.UI.groups.status
    group.handle.scripts.OnDragStart(group.handle)
    group.anchor.dragged = { 683 + 100, 384 + 50 }
    group.handle.scripts.OnDragStop(group.handle)
    equal(ns.cfg.groups.status.x, 50, "x in the anchor's own scale")
    equal(ns.cfg.groups.status.y, 25, "y in the anchor's own scale")
end)

test("options window: every page builds and every control works", function()
    local ns = boot()
    SlashCmdList.FELWATCH("")
    check(ns.Options.IsOpen(), "window open")
    check(ns.preview, "samples shown while the window is open")
    -- Move every slider to both ends, then click every button.
    local sliders = 0
    for index = 1, #Mock.frames do
        local object = Mock.frames[index]
        if object.kind == "Slider" and object.minValue then
            object:SetValue(object.minValue)
            object:SetValue(object.maxValue)
            sliders = sliders + 1
        end
    end
    check(sliders >= 20, "sliders exercised: " .. sliders)
    local clicked = 0
    for index = 1, #Mock.frames do
        local object = Mock.frames[index]
        if object.kind == "Button" and object.scripts.OnClick and object ~= FelwatchOptions then
            local label = rawget(object, "text")
            local skip = type(label) == "table" and label:GetText() == "x"
            if not skip then
                object:Click()
                clicked = clicked + 1
                if not ns.Options.IsOpen() then
                    SlashCmdList.FELWATCH("")
                end
            end
        end
    end
    check(clicked > 60, "buttons exercised: " .. clicked)
    settle()
    SlashCmdList.FELWATCH("")
    check(not ns.Options.IsOpen(), "window closed")
end)

test("options window: every frame is outlined and can be dragged while it is open", function()
    local ns = boot()
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    Mock.AddAura("player", IDS.soulLink)
    settle()
    local group = ns.UI.groups.reminders
    check(not group.handle:IsShown(), "no outline while locked")
    SlashCmdList.FELWATCH("")
    settle()
    for _, id in ipairs(ns.GroupOrder) do
        local each = ns.UI.groups[id]
        check(each.anchor:IsShown() and each.handle:IsShown(), id .. ": outlined")
    end
    check(onScreen(ns, "armor"), "sample content visible")
    group.handle.scripts.OnDragStart(group.handle)
    group.anchor.dragged = { 683 - 300, 384 + 100 }
    group.handle.scripts.OnDragStop(group.handle)
    equal(ns.cfg.groups.reminders.x, -300, "saved x")
    equal(ns.cfg.groups.reminders.y, 100, "saved y")
    SlashCmdList.FELWATCH("")
    settle()
    check(not ns.Options.IsOpen(), "window closed")
    equal(ns.cfg.locked, true, "still locked")
    check(not group.handle:IsShown(), "outline gone with the window")
    check(not onScreen(ns, "armor"), "sample content gone")
    -- Unlocked by command, the outline outlasts the window.
    SlashCmdList.FELWATCH("unlock")
    SlashCmdList.FELWATCH("")
    SlashCmdList.FELWATCH("")
    settle()
    check(group.handle:IsShown(), "still unlocked after the window closes")
end)

test("options window: switched-off trackers and groups stay out of sight", function()
    local ns = boot()
    ns.cfg.trackers.corruption = false
    ns.cfg.groups.procs.enabled = false
    for _, id in ipairs({ "shards" }) do
        ns.cfg.trackers[id] = false
    end
    ns:Fire("SETTINGS_CHANGED")
    settle()
    SlashCmdList.FELWATCH("")
    settle()
    check(onScreen(ns, "immolate") and onScreen(ns, "armor"), "what is switched on shows its sample")
    check(not onScreen(ns, "corruption"), "a switched-off tracker shows nothing")
    check(not onScreen(ns, "shadowTrance") and not ns.UI.groups.procs.anchor:IsShown(),
        "a switched-off group shows nothing, not even its outline")
    check(not ns.UI.groups.status.anchor:IsShown(), "nor does a group with every tracker switched off")
    check(ns.UI.groups.target.handle:IsShown(), "the rest are outlined")
    equal(#Mock.sounds, 0, "samples make no sound")
    -- Switching one on while the window is open brings it straight in.
    ns.cfg.trackers.corruption = true
    ns:Fire("SETTINGS_CHANGED")
    settle()
    check(onScreen(ns, "corruption"), "switched on: its sample appears")
    SlashCmdList.FELWATCH("")
    settle()
    check(not ns.UI.groups.target.handle:IsShown(), "outlines gone with the window")
end)

test("options window opens to one side and remembers where it was moved", function()
    local ns = boot()
    SlashCmdList.FELWATCH("")
    local window = FelwatchOptions
    equal(window.points[1].point, "LEFT", "opens at the left edge, clear of the frames")
    window.scripts.OnDragStart(window)
    window.dragged = { 683 + 200, 384 - 50 }
    window.scripts.OnDragStop(window)
    equal(ns.db.optionsPos.x, 200, "saved x")
    equal(ns.db.optionsPos.y, -50, "saved y")
    SlashCmdList.FELWATCH("")
    boot({ saved = FelwatchDB })
    SlashCmdList.FELWATCH("")
    local point = FelwatchOptions.points[1]
    equal(point.point, "CENTER", "after a reload")
    equal(point.x, 200, "x after a reload")
    equal(point.y, -50, "y after a reload")
end)

test("a missing reminder sparkles in full colour until it is dealt with", function()
    local ns = boot()
    Mock.AddAura("player", IDS.soulLink)
    settle()
    local widget = ns.UI.groups.reminders.widgets.armor
    check(onScreen(ns, "armor"), "armor missing")
    check(widget.sparkle.on and widget.sparkle.holder:IsShown(), "sparkles")
    for _, star in ipairs(widget.sparkle.stars) do
        check(star.run:IsPlaying() and star.twinkle:IsPlaying(), "every star runs and twinkles")
    end
    check(not widget.icon:IsDesaturated(), "missing icon keeps its colour")
    Mock.AddAura("player", IDS.demonArmor, { duration = 1800 })
    settle()
    check(not onScreen(ns, "armor"), "armor cast")
    check(not widget.sparkle.on and not widget.sparkle.holder:IsShown(), "sparkle stops with it")

    -- Effects on the target are missing on every new enemy: no sparkle
    -- there unless asked for.
    Mock.SetTarget(hostile())
    settle()
    local corruption = ns.UI.groups.target.widgets.corruption
    equal(state(ns, "corruption").status, "missing", "corruption missing on the target")
    check(not corruption.sparkle.on, "target trackers do not sparkle by default")
    ns.cfg.groups.target.sparkle = true
    ns:Fire("SETTINGS_CHANGED")
    settle()
    check(corruption.sparkle.on, "unless switched on")

    Mock.RemoveAura("player", "Demon Armor")
    ns.cfg.groups.reminders.sparkle = false
    ns:Fire("SETTINGS_CHANGED")
    settle()
    check(onScreen(ns, "armor") and not widget.sparkle.on, "and it can be switched off")
end)

test("sparkles run round the icon, square or round, at any size", function()
    local ns = boot()
    Mock.AddAura("player", IDS.soulLink)
    for _, style in ipairs({ "icons", "orbs", "bars", "text" }) do
        for _, size in ipairs({ 16, 46, 96 }) do
            ns.cfg.groups.reminders.style, ns.cfg.groups.reminders.size = style, size
            ns:Fire("SETTINGS_CHANGED")
            settle()
            local sparkle = ns.UI.groups.reminders.widgets.armor.sparkle
            check(sparkle.on, style .. " " .. size .. ": sparkling")
            local starts = {}
            for _, star in ipairs(sparkle.stars) do
                local point = star.texture.points[1]
                local key = ("%.1f,%.1f"):format(point.x, point.y)
                check(not starts[key], style .. " " .. size .. ": stars spread out")
                starts[key] = true
                check(math.abs(point.x) <= size / 2 + 0.01 and math.abs(point.y) <= size / 2 + 0.01,
                    style .. " " .. size .. ": starts on the edge of the icon")
                local x, y = 0, 0
                for _, step in ipairs(star.steps) do
                    x, y = x + step.offset[1], y + step.offset[2]
                    check(step.offset[1] ~= 0 or step.offset[2] ~= 0, "every step moves")
                end
                check(math.abs(x) < 0.01 and math.abs(y) < 0.01, style .. " " .. size .. ": a lap ends where it began")
            end
        end
    end
end)

test("each frame's page switches its own spells on and off", function()
    local ns = boot()
    SlashCmdList.FELWATCH("")
    local function switch(title)
        local found
        for index = 1, #Mock.frames do
            local object = Mock.frames[index]
            if object.kind == "Button" and rawget(object, "label") == title then
                check(not found, title .. ": one switch only")
                found = object
            end
        end
        check(found, title .. ": has a switch")
        return found
    end
    for _, def in ipairs(ns.TrackerDefs) do
        switch(def.title):Click()
        equal(ns.cfg.trackers[def.id], false, def.title .. " switched off")
        switch(def.title):Click()
        equal(ns.cfg.trackers[def.id], true, def.title .. " back on")
    end
    switch("Corruption"):Click()
    settle()
    SlashCmdList.FELWATCH("")
    Mock.SetTarget(hostile())
    settle()
    check(not onScreen(ns, "corruption"), "a spell switched off stays off")
    check(onScreen(ns, "immolate"), "the others carry on")
end)

test("options pages fit inside the window and scroll when they run long", function()
    boot()
    SlashCmdList.FELWATCH("")
    local window = FelwatchOptions
    local scrolls, cards, scrolling = 0, 0, 0
    for index = 1, #Mock.frames do
        local scroll = Mock.frames[index]
        if scroll.kind == "ScrollFrame" then
            scrolls = scrolls + 1
            local child = scroll.scrollChild
            check(child, "every scroll area has content")
            check(child.width <= scroll.width + 0.01, "content no wider than its scroll area")
            local page = scroll.parent
            local top = -(page.points[1].y + scroll.points[1].y)
            local left = page.points[1].x + scroll.points[1].x
            check(left + scroll.width <= window.width + 0.01, "scroll area inside the window's width")
            check(top + scroll.height <= window.height + 0.01, "scroll area inside the window's height")
            if child.height > scroll.height then
                scrolling = scrolling + 1
            end
            for other = 1, #Mock.frames do
                local card = Mock.frames[other]
                if rawget(card, "felwatchCard") and card.parent == child then
                    cards = cards + 1
                    local point = card.points[1]
                    check(point.x + card.width <= child.width + 0.01,
                        ("a card ends at %d, content is %d wide"):format(point.x + card.width, child.width))
                    check(-point.y + card.height <= child.height + 0.01, "a card lies inside the scrollable height")
                end
            end
        end
    end
    check(scrolls >= 6, "one scroll area per page: " .. scrolls)
    check(cards >= 15, "cards found: " .. cards)
    check(scrolling >= 1, "the longest pages scroll")
end)

test("options window opens on an overview of the frames", function()
    local ns = boot()
    SlashCmdList.FELWATCH("")
    -- A text that is on screen right now, by what it says.
    local function showing(value)
        for _, text in ipairs(Mock.fontStrings) do
            if text.text == value and text:IsVisible() then
                return true
            end
        end
        return false
    end
    local function button(label)
        for index = 1, #Mock.frames do
            local object = Mock.frames[index]
            if object.kind == "Button" and rawget(object, "label") == label then
                return object
            end
        end
        error("no button labelled " .. label, 2)
    end
    check(showing("Overview"), "opens on the overview")
    check(showing("4"), "Soul Shards counted")
    check(showing("16 / 16"), "every tracker counted as on")
    check(showing("6 / 6"), "every frame counted as on")
    check(showing("Default"), "active profile named")
    check(showing("Icons, always shown, 6 of 6 on"), "reminders summed up")
    check(showing("Bars, always shown, 5 of 5 on"), "target summed up")

    -- The figures follow the settings.
    ns.cfg.trackers.armor = false
    ns.cfg.groups.target.enabled = false
    ns.cfg.groups.procs.show = "combat"
    ns:Fire("SETTINGS_CHANGED")
    check(showing("15 / 16") and showing("5 / 6"), "figures follow the settings")
    check(showing("Icons, always shown, 5 of 6 on"), "a tracker switched off is counted out")
    check(showing("Switched off"), "a frame switched off says so")
    check(showing("Orbs, in combat, 4 of 4 on"), "when a frame shows is named")

    -- Soul Shards come and go while the window is open.
    Mock.SetBag({ { id = SOUL_SHARD } })
    Mock.Advance(1.5)
    check(showing("1") and not showing("4"), "the shard count keeps up with the bags")

    -- A frame's row opens its page, and the sidebar leads back.
    button("Open Target"):Click()
    check(showing(ns.GroupInfo.target.hint), "the row opens the frame's page")
    check(not showing("15 / 16"), "the overview is put away")
    button("Overview"):Click()
    check(showing("15 / 16"), "and comes back from the sidebar")
    -- Quick setup is one click away.
    button("Quick setup"):Click()
    check(ns.Setup.IsOpen(), "quick setup opens from the overview")
end)

test("the cover is written in gold and cream, the page in ink", function()
    local ns = boot({ fresh = true })
    SlashCmdList.FELWATCH("")
    check(ns.Options.IsOpen() and ns.Setup.IsOpen(), "both windows are open")
    -- What a text is read against: the nearest part that says so.
    local function surface(object)
        object = rawget(object, "parent")
        while object do
            local tag = rawget(object, "felwatchSurface")
            if tag then
                return tag
            end
            object = rawget(object, "parent")
        end
        return nil
    end
    local onAccent = ns.Kit.C.onAccent
    for _, theme in ipairs(ns.ThemeOrder) do
        ns.cfg.theme = theme
        ns:Fire("SETTINGS_CHANGED")
        local counted = { cover = 0, paper = 0 }
        for _, text in ipairs(Mock.fontStrings) do
            local tag, color = surface(text), text.textColor
            if tag and (text.text or "") ~= "" then
                check(color, ("%q has no colour"):format(text.text))
                local light = 0.30 * color[1] + 0.59 * color[2] + 0.11 * color[3]
                if tag == "paper" then
                    check(light < 0.4, ("%s: %q is too pale for the page"):format(theme, text.text))
                elseif not (color[1] == onAccent[1] and color[2] == onAccent[2] and color[3] == onAccent[3]) then
                    -- Dark text is right only on an accent fill.
                    check(light > 0.5, ("%s: %q is too dark for the cover"):format(theme, text.text))
                end
                counted[tag] = counted[tag] + 1
            end
        end
        check(counted.cover >= 40, theme .. ": texts on the cover: " .. counted.cover)
        check(counted.paper >= 100, theme .. ": texts on the page: " .. counted.paper)
    end
end)

test("every texture and font Felwatch draws with is in the addon", function()
    local ns = boot({ fresh = true })
    SlashCmdList.FELWATCH("")
    local prefix = "Interface\\AddOns\\Felwatch\\"
    local seen, count = {}, 0
    local function there(path)
        if type(path) == "string" and path:sub(1, #prefix) == prefix and not seen[path] then
            seen[path] = true
            local file = "Felwatch/" .. path:sub(#prefix + 1):gsub("\\", "/")
            local handle = io.open(file, "rb")
            check(handle, file .. " is missing")
            handle:close()
            count = count + 1
        end
    end
    for _, texture in ipairs(Mock.textures) do
        there(texture.texture)
    end
    for _, text in ipairs(Mock.fontStrings) do
        there(text.font)
    end
    for _, path in pairs(ns.Media) do
        there(path)
    end
    for _, path in pairs(ns.Media.fonts) do
        there(path)
    end
    check(count >= 17, "files checked: " .. count)
end)

test("no text in Felwatch's windows is cut off", function()
    local metrics = dofile("tests/fontmetrics.lua")
    -- Measured in game: the client draws Barlow 1.10 times wider than its
    -- metrics. 1.15 leaves a margin.
    local CLIENT = 1.15
    local function inside(object, ancestor)
        while object do
            if object == ancestor then return true end
            object = rawget(object, "parent")
        end
        return false
    end
    local ns = boot({ fresh = true })
    SlashCmdList.FELWATCH("")
    local windows = { FelwatchOptions, FelwatchSetup }
    local checked = 0
    for _, text in ipairs(Mock.fontStrings) do
        local inWindow = inside(text, windows[1]) or inside(text, windows[2])
        local file = text.font and text.font:match("([^\\]+)$")
        local widths = file and metrics[file]
        if inWindow and widths and text.wordWrap == false and text.width > 0 and (text.text or "") ~= "" then
            local width = 0
            for index = 1, #text.text do
                width = width + (widths[text.text:byte(index)] or 0.6)
            end
            width = width * text.fontSize * CLIENT
            check(width <= text.width, ("%q needs %d, has %d"):format(text.text, width, text.width))
            checked = checked + 1
        end
    end
    check(checked >= 40, "single-line texts checked: " .. checked)
    check(ns.Setup.IsOpen(), "the quick setup was measured too")
end)

test("a proc fades in with a soft glow and nothing flashes or grows", function()
    local ns = boot({ engine = true })
    settle()
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    settle()
    check(onScreen(ns, "shadowTrance"), "proc shown")
    local widget = ns.UI.groups.procs.widgets.shadowTrance
    check(widget.flash == nil and widget.ping == nil, "no flash and no ping")
    check(widget.pulse:IsPlaying(), "soft glow running")
    -- Open everything that draws: samples, every style, game-drawn views.
    SlashCmdList.FELWATCH("")
    for _, style in ipairs({ "icons", "orbs", "bars", "text" }) do
        for _, group in pairs(ns.cfg.groups) do
            group.style = style
        end
        ns:Fire("SETTINGS_CHANGED")
        settle()
    end
    -- A Scale animation on the Forever client blew the glow up to fill the
    -- screen. None may be created.
    equal(Mock.animationKinds.Scale, nil, "scale animations")
end)

test("minimap button: opens the options, locks the frames, drags round the edge", function()
    local ns, world = boot()
    local button = FelwatchMinimapButton
    check(button and button:IsShown(), "shown by default")
    local point = button.points[1]
    equal(point.relativeTo, Minimap, "sits on the minimap")
    local distance = math.sqrt(point.x ^ 2 + point.y ^ 2)
    check(math.abs(distance - 75) < 0.01, "on the edge: " .. distance)

    button.scripts.OnEnter(button)
    check(Mock.tooltip.shown and Mock.tooltip.lines[2]:find("options", 1, true), "tooltip explains it")
    button.scripts.OnLeave(button)
    check(not Mock.tooltip.shown, "tooltip hides")

    button.scripts.OnClick(button, "LeftButton")
    check(ns.Options.IsOpen(), "click opens the options")
    button.scripts.OnClick(button, "LeftButton")
    check(not ns.Options.IsOpen(), "and closes them")
    button.scripts.OnClick(button, "RightButton")
    equal(ns.cfg.locked, false, "right-click unlocks the frames")
    button.scripts.OnClick(button, "RightButton")
    equal(ns.cfg.locked, true, "and locks them again")

    -- Drag to straight above the minimap: the centre of the screen is
    -- 683,384 and the minimap sits there.
    button.scripts.OnDragStart(button)
    world.cursor = { 683, 384 + 300 }
    Mock.Advance(0.1)
    button.scripts.OnDragStop(button)
    check(math.abs(ns.db.minimap.angle - 90) < 0.01, "angle saved: " .. ns.db.minimap.angle)
    point = button.points[1]
    check(math.abs(point.x) < 0.01 and math.abs(point.y - 75) < 0.01, "moved to the top")
    check(button.scripts.OnUpdate == nil, "stops following the mouse")

    -- A square minimap keeps it on the square's edge.
    rawset(_G, "GetMinimapShape", function() return "SQUARE" end)
    button.scripts.OnDragStart(button)
    world.cursor = { 683 + 100, 384 + 100 }
    Mock.Advance(0.1)
    button.scripts.OnDragStop(button)
    point = button.points[1]
    check(math.abs(point.x - 75) < 0.01 and math.abs(point.y - 75) < 0.01, "square: in the corner")
    rawset(_G, "GetMinimapShape", nil)

    -- A UI suite that gathers minimap buttons into a drawer takes it over.
    -- Locking the frames with a right-click, or any other setting, must not
    -- pull it back to the minimap or show it while the drawer is shut.
    local drawer = CreateFrame("Frame", nil, UIParent)
    button:SetParent(drawer)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", drawer, "TOPLEFT", 4, -4)
    button:Hide()
    button.scripts.OnClick(button, "RightButton")
    ns.cfg.theme = "shadow"
    ns:Fire("SETTINGS_CHANGED")
    equal(button:GetParent(), drawer, "still in the drawer")
    equal(button.points[1].relativeTo, drawer, "still where the drawer put it")
    check(not button:IsShown(), "not shown while the drawer is shut")
    button:SetParent(Minimap)
    button:Show()
    ns.cfg.locked = true

    -- Off by command and by the option, and it stays off after a reload.
    SlashCmdList.FELWATCH("minimap")
    check(not button:IsShown(), "hidden by command")
    SlashCmdList.FELWATCH("minimap")
    check(button:IsShown(), "back by command")
    SlashCmdList.FELWATCH("")
    for index = 1, #Mock.frames do
        local object = Mock.frames[index]
        if object.kind == "Button" and rawget(object, "label") == "Minimap button" then
            object:Click()
        end
    end
    check(not button:IsShown(), "hidden by the option")
    boot({ saved = FelwatchDB })
    local reloaded = rawget(_G, "FelwatchMinimapButton")
    check(not (reloaded and reloaded:IsShown()), "still hidden after a reload")
end)

test("profiles: new, switch, reset, delete", function()
    local ns = boot()
    ns.cfg.theme = "ember"
    local name = ns.NewProfile()
    equal(ns.profileName, name, "switched to the copy")
    equal(ns.cfg.theme, "ember", "copy keeps the settings")
    ns.cfg.theme = "soul"
    ns.SelectProfile("Default")
    equal(ns.cfg.theme, "ember", "default profile untouched")
    ns.ResetProfile()
    equal(ns.cfg.theme, "fel", "reset restores defaults")
    ns.SelectProfile(name)
    ns.DeleteProfile()
    equal(ns.profileName, "Default", "back on the default profile")
    equal(#ns.ProfileNames(), 1, "copy deleted")
    settle()
end)

test("settings survive a reload and old profiles gain new keys", function()
    local saved = { profiles = { Default = { theme = "shadow", groups = { target = { style = "orbs" } } } } }
    local ns = boot({ saved = saved })
    equal(ns.cfg.theme, "shadow", "saved theme")
    equal(ns.cfg.groups.target.style, "orbs", "saved style")
    equal(ns.cfg.groups.target.size, ns.defaults.groups.target.size, "missing key filled in")
    equal(ns.cfg.trackers.armor, true, "missing table filled in")
end)

---------------------------------------------------------------------------
-- The channel bar
---------------------------------------------------------------------------
local function near(actual, expected, message)
    if type(actual) ~= "number" or math.abs(actual - expected) > 0.001 then
        error(("%s: expected %s, got %s"):format(message or "value", tostring(expected), tostring(actual)), 2)
    end
end

-- The pieces of one kind the bar is drawing now.
local function drawnOnBar(ns, kind)
    local list = {}
    for _, texture in ipairs(ns.ChannelBar.parts.pools[kind].items) do
        if texture:IsShown() then
            list[#list + 1] = texture
        end
    end
    return list
end

test("channel bar: Drain Life drains, with its ticks and a blue lane right after each tick", function()
    local ns = boot()
    local bar, parts = ns.ChannelBar, ns.ChannelBar.parts
    check(not bar.anchor:IsVisible(), "nothing while you are not channelling")

    local start = Mock.time
    Mock.Channel(IDS.drainLife, 5)
    local c = ns.Channel.current
    check(c and c.key == "drainLife", "Drain Life is followed")
    check(bar.anchor:IsVisible() and bar.Shown() == c, "the bar shows it")
    equal(parts.nameText.text, "Drain Life", "named")
    equal(parts.icon.texture, 136000 + IDS.drainLife % 1000, "with its icon")

    -- A tick a second; the fifth lands as it ends.
    equal(#c.ticks, 4, "four ticks inside the channel")
    for k = 1, 4 do
        near(c.ticks[k], start + k, "tick " .. k)
    end
    equal(#drawnOnBar(ns, "tick"), 4, "each drawn")
    near(c.gcdEnd, start + 1.5, "the global from starting it, read from the game")

    -- Blue opens at each tick once the global is over, and fades out
    -- towards the next. The one already under way when the global ends
    -- starts at half strength.
    equal(#c.windows, 4, "four windows")
    near(c.windows[1].from, start + 1.5, "the first opens as the global ends")
    near(c.windows[1].to, start + 2, "and closes on the next tick")
    near(c.windows[1].strength, 0.5, "half way to that tick already")
    for k = 2, 4 do
        near(c.windows[k].from, start + k, "window " .. k .. " opens on a tick")
        near(c.windows[k].to, start + k + 1, "and runs to the next")
        equal(c.windows[k].strength, 1, "at full strength")
    end
    local lanes = drawnOnBar(ns, "lane")
    equal(#lanes, 4, "each drawn in blue")
    check(lanes[2].gradient ~= nil, "fading")
    local barHeight = ns.cfg.channel.height
    check(lanes[2].points[1].point == "BOTTOMLEFT" and lanes[2].points[1].y == 0, "along the bottom of the bar")
    check(lanes[2].height < barHeight / 2, "as a thin lane, not over the whole bar")

    -- Draining like the game's own bar: the end is at the left, so the
    -- first tick is four fifths along.
    equal(ns.cfg.channel.direction, "drain", "drains to begin with")
    local trackWidth = ns.cfg.channel.width - ns.cfg.channel.height - 3
    local tick1 = drawnOnBar(ns, "tick")[1]
    near(tick1.points[1].x + 0.5, trackWidth * 4 / 5, "the first tick four fifths along")
    equal(parts.fill.value, 5, "full as it starts")

    -- While the global runs nothing is open; after a tick a window is, and
    -- a blue frame lights up round the bar. The fill keeps the theme's
    -- colour, so the lane still shows on it.
    local fillColor = parts.fill.color
    Mock.Advance(1.2)
    check(ns.Channel.WindowAt(c, Mock.time) == nil, "nothing open during the global")
    equal(#parts.frame, 4, "a frame of four sides")
    check(not parts.frame[1]:IsShown(), "no frame yet")
    Mock.Advance(0.9)
    check(ns.Channel.WindowAt(c, Mock.time) == c.windows[2], "open just after the second tick")
    for _, side in ipairs(parts.frame) do
        check(side:IsShown() and side.color[3] == 1 and side.color[1] < 0.5, "the frame lights up in blue")
    end
    check(parts.fill.color == fillColor, "the fill keeps its colour")
    check(not lanes[1]:IsShown(), "a window that has passed is gone")
    equal(lanes[2].alpha, 1, "the one you are in is bright")
    equal(parts.timeText.text, "2.9", "time left")
    near(parts.fill.value, 2.9, "drained as far")

    Mock.StopChannel()
    settle()
    check(ns.Channel.current == nil and not bar.anchor:IsVisible(), "gone when the channel stops")
end)

test("channel bar: Wrack marks the gaps between your DoTs' bonus ticks", function()
    local ns = boot()
    Mock.SetTarget(hostile())
    local applied = Mock.time
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    settle()
    Mock.Advance(0.6)
    local start = Mock.time
    local offset = start - applied
    Mock.Channel(IDS.wrack, 6)
    local c = ns.Channel.current
    check(c and c.key == "wrack" and c.wrack, "Wrack, with a DoT of yours under it")
    equal(#c.dots, 1, "your Corruption")
    near(c.dots[1].at, applied, "its ticks count from when it went on")

    -- Corruption ticks every 3 seconds from when it went on; under Wrack
    -- once more halfway between: 1.5 s after it went on, then every 3.
    local bonus = {}
    for _, tick in ipairs(c.bonus) do
        bonus[#bonus + 1] = tick.t - start
    end
    equal(#bonus, 3, "two inside the channel and one just after")
    near(bonus[1], 1.5 - offset, "the first")
    near(bonus[2], 4.5 - offset, "the second")
    near(bonus[3], 7.5 - offset, "the one after the end")
    local ticks = drawnOnBar(ns, "tick")
    equal(#ticks, 2, "the two inside are the ticks drawn, in place of Wrack's own five")
    check(ticks[1].color[1] > 0.8 and ticks[1].color[3] == 1, "in violet")

    -- Blue: from the end of the global to a global before the next bonus
    -- tick, then from the second bonus tick to a global before the one
    -- after the end (Wrack has to be going again by then).
    equal(#c.windows, 2, "two gaps a global fits in")
    near(c.windows[1].from, start + 1.5, "the first opens as the global ends")
    near(c.windows[1].to, start + 4.5 - offset - 1.5, "and closes a global before the second bonus tick")
    near(c.windows[2].from, start + 4.5 - offset, "the second opens on the second bonus tick")
    near(c.windows[2].to, start + 7.5 - offset - 1.5, "and closes a global before the one after the end")
    check(not c.windows[2].last, "it is not the open end of the channel")
    equal(#drawnOnBar(ns, "lane"), 2, "both in blue")
    Mock.StopChannel()

    -- With none of those DoTs up, Wrack is a plain channel.
    Mock.SetTarget(hostile("Creature-0-2"))
    settle()
    Mock.Channel(IDS.wrack, 6)
    c = ns.Channel.current
    check(not c.wrack and #c.bonus == 0, "no bonus ticks")
    equal(#c.windows, 5, "blue after each of Wrack's own ticks")
    equal(#drawnOnBar(ns, "tick"), 5, "which are the ticks drawn")
    Mock.StopChannel()
end)

test("channel bar: Wrack's gaps with your DoTs close together, running out, and pushed back", function()
    local ns = boot()
    local def = ns.Channel.defs.wrack
    local function build(dots, finish)
        return ns.Channel.Build({ def = def, start = 0, finish = finish or 6, length = 6, gcdEnd = 1.5, gcd = 1.5,
            dots = dots })
    end
    local corruption = { key = "corruption", every = 3, at = -1, ends = 17 }

    -- Corruption's bonus ticks at 0.5, 3.5 and 6.5; Agony's at 0.6, 2.6, 4.6
    -- and 6.6. Only one stretch is long enough for a global.
    local c = build({ corruption, { key = "baneAgony", every = 2, at = -0.4, ends = 23.6 } })
    equal(#c.windows, 1, "one gap left")
    near(c.windows[1].from, 4.6, "after Agony's last bonus tick in the channel")
    near(c.windows[1].to, 5, "until a global before Corruption's next")

    -- A DoT that runs out mid-channel is marked, and its bonus ticks after
    -- that do not count: after the last one blue runs to the end, fainter.
    c = build({ { key = "corruption", every = 3, at = -1, ends = 4 } })
    equal(#c.dotEnds, 1, "marked where it runs out")
    near(c.dotEnds[1].t, 4, "at 4 s")
    equal(#c.windows, 2, "two gaps")
    near(c.windows[2].from, 3.5, "the last opens on its last bonus tick")
    near(c.windows[2].to, 6, "and runs to the end")
    check(c.windows[2].last and c.windows[2].flat and c.windows[2].strength < 1, "fainter, without fading")

    -- Pushback: the channel ends at 4.5, too soon for the bonus tick at 6.5
    -- to matter.
    c = build({ corruption }, 4.5)
    equal(#c.ticks, 4, "Wrack's own ticks after the new end are gone")
    equal(#c.windows, 2, "two gaps")
    near(c.windows[2].to, 4.5, "the last runs to the new end")
    check(c.windows[2].last, "as the open end")

    -- A shorter global opens more room.
    c = ns.Channel.Build({ def = def, start = 0, finish = 6, length = 6, gcdEnd = 1, gcd = 1,
        dots = { corruption, { key = "baneAgony", every = 2, at = -0.4, ends = 23.6 } } })
    equal(#c.windows, 3, "three gaps with a one-second global")
end)

test("channel bar: pushback moves the end, filling or draining", function()
    local ns = boot()
    local parts = ns.ChannelBar.parts
    ns.cfg.channel.direction = "fill"
    ns:Fire("SETTINGS_CHANGED")
    local start = Mock.time
    Mock.Channel(IDS.drainSoul, 15)
    local c = ns.Channel.current
    equal(#c.ticks, 4, "every 3 seconds")
    near(c.ticks[1], start + 3, "the first after 3 seconds")
    equal(#c.windows, 4, "blue after each tick, none before the first")
    near(c.windows[1].from, start + 3, "the first on the first tick")

    Mock.Advance(1)
    Mock.PushChannel(4)
    near(c.finish, start + 11, "the end came 4 seconds closer")
    equal(#c.ticks, 3, "a tick fewer")
    equal(#c.windows, 3, "and a window fewer")
    local trackWidth = ns.cfg.channel.width - ns.cfg.channel.height - 3
    check(parts.tail:IsShown(), "filling, the lost end is shaded")
    near(parts.tail.points[1].x, trackWidth * 11 / 15, "from where it ends now")

    -- Draining, as it does to begin with: the end is at the left, and
    -- pushback just makes it end sooner.
    ns.cfg.channel.direction = "drain"
    ns:Fire("SETTINGS_CHANGED")
    check(not parts.tail:IsShown(), "draining, nothing is shaded")
    near(drawnOnBar(ns, "tick")[1].points[1].x + 0.5, trackWidth * 8 / 15, "the first tick 8 s from the new end")
    Mock.StopChannel()
end)

test("channel bar: works while the game hides the channel and the global", function()
    local ns, world = boot()
    -- Read once while it can be: the global is a little short here.
    Mock.Channel(IDS.drainLife, 5, 1.3)
    near(ns.Channel.current.gcd, 1.3, "the global read")
    Mock.StopChannel()

    world.castsHidden = true
    Mock.SetCombat(true, true)
    local start = Mock.time
    Mock.Channel(IDS.drainLife, 5)
    local c = ns.Channel.current
    check(c and c.key == "drainLife", "the channel is still recognised")
    near(c.start, start, "timed from when it started")
    near(c.finish, start + 5, "for as long as Drain Life lasts")
    near(c.gcdEnd, start + 1.3, "the global as last read")
    check(ns.ChannelBar.anchor:IsVisible(), "shown")
    local before = #Mock.chat
    SlashCmdList.FELWATCH("debug")
    local text = table.concat(Mock.chat, "\n", before + 1)
    check(text:find("times estimated", 1, true) and text:find("as last read", 1, true), "debug says how it was read")
    Mock.StopChannel()
end)

test("channel bar: settings, samples while arranging, and spells left out", function()
    local ns = boot()
    local bar = ns.ChannelBar

    -- Opening the options shows a sample: a Wrack with its gaps, then a
    -- Drain Life, round and round.
    SlashCmdList.FELWATCH("")
    settle()
    local sample = bar.Shown()
    check(sample and sample.sample and sample.key == "wrack", "a Wrack sample")
    check(bar.anchor:IsVisible() and bar.parts.handle:IsShown(), "outlined, to be dragged")
    check(#sample.windows > 0 and #sample.dotEnds == 1, "with blue and a DoT running out")
    equal(#sample.advice, 2, "and what to cast in its windows")
    local icons = drawnOnBar(ns, "adviceEdge")
    equal(#drawnOnBar(ns, "advice"), 2, "drawn over them")
    -- The bar's label goes under it, where it cannot cover them.
    local badge = bar.parts.handle.badge.points[1]
    check(badge.point == "TOP" and badge.relativePoint == "BOTTOM" and badge.y < 0, "the label under the bar")
    for _, edge in ipairs(icons) do
        check(edge.points[1].point == "BOTTOM" and edge.points[1].y > 0, "the icons over it")
    end
    Mock.Advance(6 + 1)
    check(bar.Shown().key == "drainLife", "then Drain Life")
    SlashCmdList.FELWATCH("")
    settle()
    check(not bar.anchor:IsVisible(), "gone when the options close")

    -- A channel switched off is left alone.
    ns.cfg.channel.spells.drainLife = false
    ns:Fire("SETTINGS_CHANGED")
    Mock.Channel(IDS.drainLife, 5)
    check(ns.Channel.current ~= nil and not bar.anchor:IsVisible(), "Drain Life switched off")
    Mock.StopChannel()
    ns.cfg.channel.spells.drainLife = true

    -- No blue and no ticks, if that is what you want.
    ns.cfg.channel.windows, ns.cfg.channel.ticks = false, false
    ns:Fire("SETTINGS_CHANGED")
    Mock.Channel(IDS.drainLife, 5)
    check(bar.anchor:IsVisible(), "shown")
    equal(#drawnOnBar(ns, "lane") + #drawnOnBar(ns, "tick"), 0, "plain")
    Mock.StopChannel()

    -- The whole bar switched off.
    ns.cfg.channel.enabled = false
    ns:Fire("SETTINGS_CHANGED")
    Mock.Channel(IDS.drainLife, 5)
    check(not bar.anchor:IsVisible(), "switched off")
    Mock.StopChannel()

    -- Dragged and put back.
    ns.cfg.channel.enabled = true
    ns.cfg.channel.x, ns.cfg.channel.y = 40, 40
    ns.ResetPositions()
    equal(ns.cfg.channel.y, ns.defaults.channel.y, "reset puts it back")
end)

test("nightfall: the buff, or four other signs while the game hides it", function()
    local ns, world = boot({ engine = true })
    local N = ns.Nightfall
    check(not N.Up(Mock.time, true), "not up to begin with")
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    settle()
    local up, how, ends = N.Up(Mock.time, true)
    check(up and how == "the buff", "the buff, while the game shows it")
    check(ends and ends > Mock.time + 9, "until the buff ends")
    Mock.RemoveAura("player", "Shadow Trance")
    settle()
    check(not N.Up(Mock.time, true), "gone with the buff")

    -- In a fight the game hides your buffs.
    Mock.SetCombat(true, true)
    settle()
    check(not N.Up(Mock.time, true), "nothing says it is up")

    -- 1. Shadow Bolt turns instant.
    world.castTimes["Shadow Bolt"] = 0
    up, how = N.Up(Mock.time, true)
    check(up and how == "instant", "Shadow Bolt instant")
    world.castTimes["Shadow Bolt"] = 2500
    check(not N.Up(Mock.time, true), "not once it has its cast time back")

    -- 2. The game's own Shadow Trance timer, which it draws itself.
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    settle()
    equal(ns.Engine.Showing("shadowTrance"), true, "the game shows its timer")
    up, how = N.Up(Mock.time, true)
    check(up and how == "timer", "the game's timer")
    Mock.RemoveAura("player", "Shadow Trance")
    settle()
    check(not N.Up(Mock.time, true), "hidden again")

    -- 3. The game's proc art, for up to the buff's 10 seconds.
    Mock.Fire("SPELL_ACTIVATION_OVERLAY_SHOW", IDS.shadowTrance)
    up, how = N.Up(Mock.time, true)
    check(up and how == "art", "the proc art")
    Mock.Advance(10.2)
    check(not N.Up(Mock.time, true), "for 10 seconds at most")
    Mock.Fire("SPELL_ACTIVATION_OVERLAY_SHOW", IDS.shadowTrance)
    Mock.Fire("SPELL_ACTIVATION_OVERLAY_HIDE", IDS.shadowTrance)
    check(not N.Up(Mock.time, true), "or until the art goes")

    -- 4. The glow on Shadow Bolt's button, gone when you cast it.
    Mock.Fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", IDS.shadowBolt)
    up, how = N.Up(Mock.time, true)
    check(up and how == "glow", "Shadow Bolt's glow")
    Mock.Cast(IDS.shadowBolt)
    check(not N.Up(Mock.time, true), "used up by casting Shadow Bolt")

    local line = N.Diagnostics()
    check(line:find("not up", 1, true) and line:find("instant", 1, true) and line:find("glow", 1, true),
        "/fw debug says which signs have been seen: " .. line)
end)

test("nightfall: an instant Shadow Bolt counts only once it has been seen with a cast time", function()
    local ns, world = boot({ setup = function(w) w.castTimes["Shadow Bolt"] = 0 end })
    local N = ns.Nightfall
    Mock.SetCombat(true, true)
    settle()
    check(not N.Up(Mock.time, true), "0 from the start is not trusted")
    world.castTimes["Shadow Bolt"] = 2500
    N.Up(Mock.time, true)
    world.castTimes["Shadow Bolt"] = 0
    check(N.Up(Mock.time, true), "trusted once it has read above 0")
    world.castTimesHidden = true
    check(not N.Up(Mock.time, true), "nothing to go on when the game hides cast times")
    check(N.Diagnostics():find("hidden by the game", 1, true), "and /fw debug says so")
end)

test("channel bar: Wrack says what to cast in each window", function()
    -- Corruption is the only one of Wrack's DoTs this Warlock knows, to
    -- begin with.
    local ns, world = boot({ unlearned = { "siphonLife", "baneAgony" } })
    local n = 0
    -- A Wrack on a new enemy, 1 second after `setup` puts DoTs on it.
    local function wrack(setup, lead)
        n = n + 1
        Mock.SetTarget(hostile("Creature-0-" .. n))
        setup()
        Mock.Advance(lead or 1)
        Mock.Channel(IDS.wrack, 6)
        return ns.Channel.current, Mock.time
    end
    local function corruption(duration)
        return function()
            Mock.AddAura("target", IDS.corruption, { duration = duration or 18, harmful = true })
        end
    end
    local function icons()
        local list = {}
        for _, texture in ipairs(drawnOnBar(ns, "advice")) do
            list[#list + 1] = texture:GetTexture()
        end
        return list
    end

    -- Corruption ticks 1 s after it went on and every 3 s; under Wrack once
    -- more halfway between. Blue from 1.5 to 2 s and from 3.5 to 5 s.
    local c, start = wrack(corruption())
    equal(#c.windows, 2, "two windows")
    equal(#c.advice, 0, "nothing to cast: stay in Wrack")
    equal(#icons(), 0, "no icons")
    Mock.StopChannel()

    -- Nightfall up, and Corruption running out at 4.5 s: Shadow Bolt in the
    -- first window, Corruption in the last that opens before it runs out.
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    c, start = wrack(corruption(5.5))
    equal(#c.advice, 2, "two things to cast")
    check(c.advice[1].key == "shadowBolt" and c.advice[1].why == "Nightfall"
        and c.advice[1].window == c.windows[1], "Shadow Bolt first")
    check(c.advice[2].key == "corruption" and c.advice[2].why == "runs out"
        and c.advice[2].window == c.windows[2], "then Corruption, before it runs out")
    local drawn = icons()
    equal(#drawn, 2, "two icons")
    equal(drawn[1], ns.Spells.shadowBolt.icon, "Shadow Bolt's")
    equal(drawn[2], ns.Spells.corruption.icon, "Corruption's")
    local edges = drawnOnBar(ns, "adviceEdge")
    check(edges[1].color[1] > 0.9 and edges[1].color[3] < 0.5, "Nightfall's in gold")
    local trackWidth = ns.cfg.channel.width - ns.cfg.channel.height - 3
    near(edges[1].points[1].x, trackWidth * 4.5 / 6, "over where the first window opens, draining")
    check(edges[1].points[1].y > 0, "above the bar")
    equal(edges[1].alpha, 1, "the next one bright")
    check(edges[2].alpha < 1, "the later one dimmer")
    Mock.Advance(2.2)
    equal(#icons(), 1, "gone once its window has passed")
    Mock.StopChannel()
    Mock.RemoveAura("player", "Shadow Trance")

    -- A bonus tick due 0.3 s after the end: cast Wrack again a moment early.
    c, start = wrack(corruption(), 1.2)
    check(c.recast and math.abs(c.recast.before - (start + 6.3)) < 0.001, "Wrack again before the end")
    equal(icons()[1], ns.Spells.wrack.icon, "Wrack's icon over the end")
    Mock.StopChannel()

    -- Nightfall coming up part of the way through, while the game hides
    -- your buffs: Shadow Bolt turns instant.
    Mock.SetTarget(hostile("Creature-0-99"))
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    Mock.Advance(1)
    Mock.SetCombat(true, true)
    Mock.Channel(IDS.wrack, 6)
    c = ns.Channel.current
    equal(#c.advice, 0, "nothing at first")
    world.castTimes["Shadow Bolt"] = 0
    Mock.Advance(0.3)
    check(#c.advice == 1 and c.advice[1].key == "shadowBolt", "Shadow Bolt once it turns instant")
    equal(icons()[1], ns.Spells.shadowBolt.icon, "and drawn")
    check(ns.Channel.Diagnostics():find("what to cast: Shadow Bolt", 1, true), "/fw debug says it")
    Mock.StopChannel()
    world.castTimes["Shadow Bolt"] = 2500
    Mock.SetCombat(false, false)

    -- Switched off.
    ns.cfg.channel.advice = false
    ns:Fire("SETTINGS_CHANGED")
    Mock.AddAura("player", IDS.shadowTrance, { duration = 10 })
    wrack(corruption())
    equal(#icons(), 0, "no icons with it off")
    Mock.StopChannel()
end)

test("channel bar: Wrack says which of your DoTs is missing, leaving Agony out under another Bane", function()
    local ns = boot()
    Mock.SetTarget(hostile())
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    Mock.Advance(1)
    Mock.Channel(IDS.wrack, 6)
    local c = ns.Channel.current
    equal(#c.advice, 2, "both windows used")
    check(c.advice[1].key == "baneAgony" and c.advice[1].why == "missing", "Bane of Agony first")
    check(c.advice[2].key == "siphonLife" and c.advice[2].why == "missing", "then Siphon Life")
    Mock.StopChannel()

    Mock.SetTarget(hostile("Creature-0-2"))
    Mock.AddAura("target", IDS.corruption, { duration = 18, harmful = true })
    Mock.AddAura("target", IDS.baneDoom, { duration = 60, harmful = true })
    Mock.Advance(1)
    Mock.Channel(IDS.wrack, 6)
    c = ns.Channel.current
    equal(#c.advice, 1, "one thing to cast")
    equal(c.advice[1].key, "siphonLife", "Siphon Life: your Bane of Doom stays")
    Mock.StopChannel()

    -- Nothing to suggest without an enemy targeted.
    Mock.SetTarget(nil)
    Mock.Advance(0.2)
    Mock.Channel(IDS.wrack, 6)
    equal(#ns.Channel.current.advice, 0, "no target, no advice")
    Mock.StopChannel()
end)

---------------------------------------------------------------------------
-- Summons
---------------------------------------------------------------------------
local JAINA = { guid = "Player-1-0000000A", name = "Jaina", surname = "Proudmoore", class = "MAGE" }
local ANDUIN = { guid = "Player-1-0000000B", name = "Anduin", class = "PRIEST" }
local VARIAN = { guid = "Player-1-0000000C", name = "Varian", class = "WARRIOR" }
local TESTER = { guid = "Player-1-00000001", name = "Tester", class = "WARLOCK" }

-- The names on the summon list, as they are on screen, top to bottom.
local function summonList(ns)
    local names = {}
    for _, row in ipairs(ns.SummonList.parts.rows) do
        if row:IsVisible() then
            names[#names + 1] = row.name:GetText()
        end
    end
    return table.concat(names, ", ")
end

local function lastCast()
    return Mock.casts[#Mock.casts] or {}
end

test("summons: 123 in party or raid chat puts someone on the list, once", function()
    local ns = boot()
    check(not ns.SummonList.anchor:IsShown(), "nobody waiting: nothing on screen")
    Mock.SetGroup("party", { JAINA, ANDUIN })
    Mock.Say("PARTY", JAINA, "123")
    equal(summonList(ns), "Jaina Proudmoore", "on the list at once, surname included")
    equal(ns.SummonList.parts.title:GetText(), "Summons (1)", "counted")
    equal(ns.SummonList.parts.rows[1].name.textColor[1], RAID_CLASS_COLORS.MAGE.r, "in their class colour")
    Mock.Say("PARTY_LEADER", ANDUIN, " 123 pls")
    Mock.Say("PARTY", JAINA, "123!!")
    equal(summonList(ns), "Jaina Proudmoore, Anduin", "in the order they asked, nobody twice")

    Mock.SetGroup("raid", { ANDUIN, VARIAN, JAINA })
    Mock.Say("RAID", VARIAN, "123")
    equal(summonList(ns), "Jaina Proudmoore, Anduin, Varian", "raid chat too; the list outlives the change to a raid")
    Mock.Say("RAID_LEADER", TESTER, "123")
    equal(#ns.Summons.queue, 3, "you cannot summon yourself")
end)

test("summons: only a message that starts with 123 counts", function()
    local ns = boot()
    for _, text in ipairs({ "123", " 123 ", "123 pls", "+123", "123!", "123, thanks", "123\n" }) do
        check(ns.Summons.IsRequest(text), ("%q asks for a summon"):format(text))
    end
    for _, text in ipairs({ "1234", "0123", "123g", "12 3", "type 123 for a summon", "", "hello",
        "|cffffffff|Hitem:123|h[Thing]|h|r" }) do
        check(not ns.Summons.IsRequest(text), ("%q does not"):format(text))
    end
    check(not ns.Summons.IsRequest(nil), "nor does nothing")
end)

test("summons: a click targets the person and casts, and they leave the list once it goes off", function()
    local ns = boot()
    Mock.SetGroup("raid", { ANDUIN, VARIAN, JAINA })
    Mock.Say("RAID", JAINA, "123")
    Mock.Say("RAID", VARIAN, "123")
    local rows = ns.SummonList.parts.rows
    -- The raid is shuffled after they asked: the click still finds them.
    Mock.SetGroup("raid", { JAINA, ANDUIN, VARIAN })
    rows[1]:Click()
    equal(lastCast().spell, "Ritual of Summoning", "the ritual is cast")
    equal(lastCast().target, JAINA.guid, "on the person clicked")
    equal(summonList(ns), "Jaina Proudmoore, Varian", "still listed while it is being cast")

    -- Interrupted: nothing went off, so they are still waiting.
    Mock.StartCast(IDS.ritualOfSummoning)
    Mock.Advance(1)
    equal(#ns.Summons.queue, 2, "an interrupted cast keeps them on the list")

    -- This time it goes off, while something else has been targeted.
    rows[1]:Click()
    Mock.StartCast(IDS.ritualOfSummoning)
    Mock.SetTarget({ guid = VARIAN.guid, hostile = false, auras = {} })
    Mock.Cast(IDS.ritualOfSummoning)
    equal(summonList(ns), "Varian", "the one it was cast on is off the list")

    -- Without a cast time there is no start to the cast.
    rows[1]:Click()
    equal(lastCast().target, VARIAN.guid, "the next one moved up")
    Mock.Cast(IDS.ritualOfSummoning)
    equal(#ns.Summons.queue, 0, "everyone was summoned")
    check(not ns.SummonList.anchor:IsShown(), "and the list is gone")

    -- They can ask again.
    Mock.Say("RAID", VARIAN, "123")
    equal(summonList(ns), "Varian", "asked again, listed again")
end)

test("summons: a summon from your own action bar counts, other spells do not", function()
    local ns = boot()
    Mock.SetGroup("party", { JAINA, ANDUIN })
    Mock.Say("PARTY", JAINA, "123")
    Mock.Say("PARTY", ANDUIN, "123")
    Mock.SetTarget({ guid = ANDUIN.guid, hostile = false, auras = {} })
    Mock.Cast(IDS.demonArmor)
    equal(#ns.Summons.queue, 2, "another spell changes nothing")
    Mock.world.spellNames[7720] = "Ritual of Summoning"
    Mock.Cast(7720)
    equal(#ns.Summons.queue, 2, "nor does helping at someone else's portal, even under the same name")
    Mock.Cast(IDS.ritualOfSummoning)
    equal(summonList(ns), "Jaina Proudmoore", "the target of the summon is off the list")
end)

test("summons: someone summoned by another Warlock is off the list", function()
    local ns = boot()
    Mock.SetGroup("raid", { ANDUIN, VARIAN, JAINA })
    for _, member in ipairs({ ANDUIN, VARIAN, JAINA }) do
        Mock.Say("RAID", member, "123")
    end
    Mock.SetSummon("raid3", 1)
    equal(summonList(ns), "Anduin, Jaina Proudmoore", "off once the summon reaches them, the others stay")
    equal(#Mock.casts, 0, "without a cast of yours")

    Mock.SetSummon("raid3", 3)
    Mock.Say("RAID", VARIAN, "123")
    equal(#ns.Summons.queue, 3, "declined and asked again: listed again")
    Mock.Fire("INCOMING_SUMMON_CHANGED", "raid3")
    Mock.SetSummon("raid3", 0)
    equal(#ns.Summons.queue, 3, "an old summon does not take them off")
    Mock.SetSummon("raid3", 1)
    equal(#ns.Summons.queue, 2, "a new one does")

    C_IncomingSummon = false
    Mock.Fire("INCOMING_SUMMON_CHANGED", "raid2")
    equal(#ns.Summons.queue, 2, "a client that cannot tell drops nobody")
end)

test("summons: someone who makes it to you is off the list", function()
    local ns = boot()
    Mock.SetGroup("raid", { ANDUIN, VARIAN, JAINA })
    for _, member in ipairs({ ANDUIN, VARIAN, JAINA }) do
        Mock.Say("RAID", member, "123")
    end
    Mock.Advance(10)
    equal(#ns.Summons.queue, 3, "far away: everyone stays")

    Mock.world.distance = { [VARIAN.guid] = "near", [ANDUIN.guid] = "view" }
    Mock.Advance(2)
    Mock.world.distance[VARIAN.guid] = nil
    Mock.Advance(2)
    Mock.world.distance[VARIAN.guid] = "near"
    Mock.Advance(2)
    equal(#ns.Summons.queue, 3, "flying past, even twice, is not arriving")
    Mock.Advance(2)
    equal(summonList(ns), "Anduin, Jaina Proudmoore", "near you for a while: off; in view is not near")

    Mock.world.rangeHidden = true
    Mock.Advance(4)
    equal(summonList(ns), "Jaina Proudmoore", "range hidden, as in an instance: in view will do")
    equal(#Mock.errors, 0, "without an error")
end)

test("summons: people can be taken off one at a time or all at once, or by leaving", function()
    local ns = boot()
    Mock.SetGroup("raid", { ANDUIN, VARIAN, JAINA })
    for _, member in ipairs({ ANDUIN, VARIAN, JAINA }) do
        Mock.Say("RAID", member, "123")
    end
    local parts = ns.SummonList.parts
    parts.rows[2].cross:Click()
    equal(summonList(ns), "Anduin, Jaina Proudmoore", "the cross takes one off")
    equal(#Mock.casts, 0, "and summons nobody")
    parts.clear:Click()
    equal(#ns.Summons.queue, 0, "Clear all empties the list")
    check(not ns.SummonList.anchor:IsShown(), "and puts it away")

    for _, member in ipairs({ ANDUIN, VARIAN, JAINA }) do
        Mock.Say("RAID", member, "123")
    end
    Mock.SetGroup("raid", { ANDUIN, JAINA })
    equal(summonList(ns), "Anduin, Jaina Proudmoore", "someone who leaves the group is off the list")
    -- The game has not loaded the whole group yet: nobody is dropped for it.
    Mock.world.memberCount = 3
    Mock.SetGroup("raid", { ANDUIN })
    equal(#ns.Summons.queue, 2, "nobody is dropped while the group is incomplete")
    Mock.SetGroup(nil)
    equal(#ns.Summons.queue, 0, "leaving the group yourself empties it")
end)

test("summons: put away for a fight, and back after it with whoever asked meanwhile", function()
    local ns, world = boot()
    Mock.SetGroup("party", { JAINA, ANDUIN, VARIAN })
    Mock.Say("PARTY", JAINA, "123")
    local row = ns.SummonList.parts.rows[1]
    Mock.SetCombat(true)
    settle()
    check(not ns.SummonList.anchor:IsShown(), "put away in combat")
    Mock.Say("PARTY", ANDUIN, "123")
    check(not ns.SummonList.anchor:IsShown(), "a request does not bring it back")
    row:Click()
    equal(#Mock.casts, 0, "nothing is cast in combat")
    -- A boss fight can hide chat from addons.
    world.chatHidden = true
    Mock.Say("PARTY", VARIAN, "123")
    world.chatHidden = false
    Mock.SetCombat(false)
    settle()
    equal(summonList(ns), "Jaina Proudmoore, Anduin", "back after the fight, with whoever could be heard")
end)

test("summons: a long list shows ten and counts the rest", function()
    local ns = boot()
    local members = {}
    for index = 1, 13 do
        members[index] = { guid = "Player-1-1" .. index, name = "Raider" .. index, class = "MAGE" }
    end
    Mock.SetGroup("raid", members)
    for _, member in ipairs(members) do
        Mock.Say("RAID", member, "123")
    end
    local parts = ns.SummonList.parts
    equal(#parts.rows, 10, "ten rows")
    equal(parts.title:GetText(), "Summons (13)", "all counted")
    check(parts.more:IsVisible() and parts.more:GetText() == "and 3 more", "the rest named under it")
    parts.rows[1].cross:Click()
    equal(parts.rows[10].name:GetText(), "Raider11", "the next one moves up")
end)

test("summons: off, or not learned yet, nobody is listed", function()
    local ns = boot({ unlearned = { "ritualOfSummoning" } })
    Mock.SetGroup("party", { JAINA })
    Mock.Say("PARTY", JAINA, "123")
    equal(#ns.Summons.queue, 0, "a Warlock who cannot summon has no list")

    ns = boot()
    Mock.SetGroup("party", { JAINA })
    Mock.Say("PARTY", JAINA, "123")
    ns.cfg.summons.enabled = false
    ns:Fire("SETTINGS_CHANGED")
    equal(#ns.Summons.queue, 0, "switching it off empties the list")
    Mock.Say("PARTY", JAINA, "123")
    equal(#ns.Summons.queue, 0, "and nobody goes on it")
    SlashCmdList.FELWATCH("")
    settle()
    check(not ns.SummonList.anchor:IsShown(), "switched off, it has no outline either")
end)

test("summons: samples while the frames are arranged, and its place is kept", function()
    local ns = boot()
    SlashCmdList.FELWATCH("unlock")
    settle()
    local list = ns.SummonList
    equal(#ns.Summons.queue, 0, "nobody is waiting")
    check(summonList(ns) ~= "" and list.parts.handle:IsShown(), "samples and an outline")
    list.parts.rows[1]:Click()
    list.parts.rows[1].cross:Click()
    list.parts.clear:Click()
    equal(#Mock.casts, 0, "a sample summons nobody")
    list.parts.handle.scripts.OnDragStart(list.parts.handle)
    list.anchor.dragged = { 683 - 100, 384 + 40 }
    list.parts.handle.scripts.OnDragStop(list.parts.handle)
    equal(ns.cfg.summons.x, -100, "saved x")
    equal(ns.cfg.summons.y, 40, "saved y")
    SlashCmdList.FELWATCH("lock")
    settle()
    check(not list.anchor:IsShown(), "gone once locked")
    SlashCmdList.FELWATCH("reset")
    equal(ns.cfg.summons.x, ns.defaults.summons.x, "position reset")
end)

test("summons: moved by its header and sized by its grip whenever it is on screen", function()
    local ns, world = boot()
    equal(ns.cfg.locked, true, "the frames are locked")
    Mock.SetGroup("party", { JAINA, ANDUIN, VARIAN })
    Mock.Say("PARTY", JAINA, "123")
    Mock.Say("PARTY", ANDUIN, "123")
    local list, cfg = ns.SummonList, ns.cfg.summons
    local body, grip = list.parts.body, list.parts.grip
    check(not list.parts.handle:IsShown() and grip:IsVisible(), "no outline, but a grip")

    body.scripts.OnDragStart(body)
    check(list.anchor.moving, "the header drags it")
    list.anchor.dragged = { 683 - 200, 384 + 60 }
    body.scripts.OnDragStop(body)
    equal(cfg.x, -200, "saved x")
    equal(cfg.y, 60, "saved y")

    -- From here on the cursor moves the grip: 40 to the right, 30 down over
    -- three lines, the header and two rows.
    local function drag(x, y)
        world.cursor = { 700, 300 }
        grip.scripts.OnMouseDown(grip)
        world.cursor = { 700 + x, 300 - y }
        Mock.Advance(0.1)
    end
    drag(40, 30)
    equal(cfg.width, 200, "wider")
    equal(cfg.size, 30, "higher rows")
    equal(list.parts.rows[1].width, 200, "the rows follow at once")
    equal(list.parts.rows[2].height, 30, "in height too")
    grip.scripts.OnMouseUp(grip)
    equal(cfg.x - cfg.width / 2, -200 - 160 / 2, "the left edge stays put")
    equal(cfg.y + cfg.size / 2, 60 + 20 / 2, "and so does the top")
    world.cursor = { 900, 100 }
    Mock.Advance(0.1)
    equal(cfg.width, 200, "let go, it no longer follows the mouse")

    drag(2000, 2000)
    grip.scripts.OnMouseUp(grip)
    equal(cfg.width, 320, "no wider than this")
    equal(cfg.size, 40, "nor higher")
    drag(-2000, -2000)
    grip.scripts.OnMouseUp(grip)
    equal(cfg.width, 120, "no narrower than this")
    equal(cfg.size, 14, "nor lower")

    -- A fight puts the list away with the grip still held.
    drag(20, 0)
    local setups = 0
    ns:Listen("SETTINGS_CHANGED", function() setups = setups + 1 end)
    Mock.SetCombat(true)
    settle()
    equal(setups, 0, "the other frames are not set up again in a fight")
    world.cursor = { 1200, 300 }
    Mock.SetCombat(false)
    settle()
    check(list.anchor:IsShown(), "back after the fight")
    equal(cfg.width, 140, "at the size it had reached")
    -- And with the header held.
    body.scripts.OnDragStart(body)
    list.anchor.dragged = { 683 + 10, 384 + 20 }
    list.parts.clear:Click()
    check(not list.anchor.moving, "emptied in the middle of a drag, it is let go")
    equal(cfg.x, 10, "where it had got to")

    -- Kept for the next session.
    ns = boot({ saved = FelwatchDB })
    equal(ns.cfg.summons.width, 140, "size kept")
    equal(ns.cfg.summons.x, 10, "place kept")
end)

test("summons: sized under the overall scale, and with the options window open", function()
    local ns, world = boot()
    ns.cfg.scale = 2
    ns:Fire("SETTINGS_CHANGED")
    SlashCmdList.FELWATCH("")
    for index = 1, #Mock.frames do
        if rawget(Mock.frames[index], "label") == "Open Summons" then
            Mock.frames[index]:Click()
        end
    end
    settle()
    local list = ns.SummonList
    local grip = list.parts.grip
    check(grip:GetFrameLevel() > list.parts.handle:GetFrameLevel(), "the grip is above the outline")
    world.cursor = { 700, 300 }
    grip.scripts.OnMouseDown(grip)
    world.cursor = { 740, 300 }
    Mock.Advance(0.1)
    grip.scripts.OnMouseUp(grip)
    equal(ns.cfg.summons.width, 180, "40 pixels are 20 at twice the size")
    local shown = false
    for index = 1, #Mock.frames do
        local slider = Mock.frames[index]
        shown = shown or (slider.kind == "Slider" and slider.value == 180 and slider.maxValue == 320)
    end
    check(shown, "the options follow")
end)

test("debug command reports the state", function()
    local ns = boot()
    Mock.SetCombat(true, true)
    settle()
    local before = #Mock.chat
    SlashCmdList.FELWATCH("debug")
    check(#Mock.chat - before >= #ns.TrackerDefs + 3, "one line per tracker plus the summary")
    local text = table.concat(Mock.chat, "\n", before + 1)
    check(text:find("auras hidden right now: true", 1, true), "reports hidden auras")
    SlashCmdList.FELWATCH("help")
end)

test("a long session in restricted combat raises no errors", function()
    local ns, world = boot()
    world.hideIdentity = true
    Mock.SetCombat(true, true)
    for round = 1, 30 do
        Mock.SetTarget(hostile("Creature-0-" .. round, (round % 5) + 1))
        Mock.Cast(IDS.corruption)
        Mock.Cast(round % 2 == 0 and IDS.baneAgony or IDS.curseElements)
        Mock.Fire("UNIT_AURA", "target", Mock.Secret({}))
        Mock.Fire("UNIT_HEALTH", "pet")
        Mock.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate" .. ((round % 5) + 1))
        Mock.Advance(4, 0.1)
    end
    Mock.SetTarget(nil)
    Mock.SetCombat(false, false)
    Mock.Advance(30, 0.5)
    check(ns.ready, "still running")
end)

test("first install: quick setup opens with a short starter list", function()
    local ns = boot({ fresh = true })
    check(ns.Setup.IsOpen(), "setup window shown")
    check(ns.preview, "samples shown while choosing")
    equal(FelwatchDB.setupDone, false, "not finished yet")
    for _, id in ipairs({ "armor", "soulLink", "healthstone", "soulstone", "weaponStone", "shards", "pet" }) do
        equal(ns.cfg.trackers[id], true, id .. " starts on")
    end
    for _, id in ipairs({ "corruption", "immolate", "siphonLife", "curse", "bane", "shadowTrance", "decimation" }) do
        equal(ns.cfg.trackers[id], false, id .. " starts off")
    end
    check(onScreen(ns, "armor") and onScreen(ns, "shards"), "starter samples on screen")
    check(not onScreen(ns, "corruption") and not onScreen(ns, "shadowTrance"), "other samples hidden")
    equal(#Mock.sounds, 0, "samples make no sound")
end)

test("quick setup: ticking a feature shows it at once, Done saves", function()
    local ns = boot({ fresh = true })
    ns.Setup.rows.dots:Click()
    settle()
    equal(ns.cfg.trackers.corruption, true, "damage over time switched on")
    equal(ns.cfg.trackers.siphonLife, true, "all of the module's trackers follow")
    check(onScreen(ns, "corruption"), "its sample appears")
    ns.Setup.rows.buffs:Click()
    settle()
    equal(ns.cfg.trackers.armor, false, "buff reminders switched off")
    check(not onScreen(ns, "armor"), "its sample disappears")
    ns.Setup.rows.buffs:Click()
    ns.Setup.rows.procs:Click()
    settle()
    check(onScreen(ns, "armor") and onScreen(ns, "shadowTrance"), "back on, with procs")

    ns.Setup.done:Click()
    settle()
    check(not ns.Setup.IsOpen(), "window closed")
    check(not ns.preview, "samples gone")
    equal(FelwatchDB.setupDone, true, "finished")
    check(Mock.chat[#Mock.chat]:find("/fw setup", 1, true), "says how to get back")
    check(onScreen(ns, "armor"), "real state now: armor is missing")
    check(not onScreen(ns, "shadowTrance"), "real state now: no proc")
end)

test("quick setup does not come back once finished", function()
    local ns = boot({ fresh = true })
    ns.Setup.rows.curses:Click()
    ns.Setup.done:Click()
    local saved = FelwatchDB
    ns = boot({ saved = saved })
    check(not ns.Setup.IsOpen(), "not shown again")
    equal(ns.cfg.trackers.curse, true, "choices kept")
    equal(ns.cfg.trackers.corruption, false, "choices kept")
    Mock.SetTarget(hostile())
    settle()
    check(onScreen(ns, "curse"), "chosen tracker works")
    check(not onScreen(ns, "corruption"), "unchosen tracker stays off")
end)

test("an install from before the quick setup is left alone", function()
    local ns = boot({ saved = { profiles = { Default = { theme = "ember" } } } })
    check(not ns.Setup.IsOpen(), "no setup window")
    equal(FelwatchDB.setupDone, true, "counted as done")
    equal(ns.cfg.trackers.corruption, true, "everything still on")
    equal(ns.cfg.theme, "ember", "settings untouched")
end)

test("Escape postpones the quick setup instead of finishing it", function()
    local ns = boot({ fresh = true })
    ns.Setup.rows.dots:Click()
    Mock.Escape()
    settle()
    check(not ns.Setup.IsOpen(), "window put away")
    check(not ns.preview, "samples gone")
    equal(FelwatchDB.setupDone, false, "still pending")
    -- Later loading screens and cinematics do not bring it back.
    Mock.Fire("PLAYER_ENTERING_WORLD", false, false)
    settle()
    Mock.Cinematic(true)
    settle()
    Mock.Cinematic(false)
    settle()
    check(not ns.Setup.IsOpen(), "stays away for the rest of the session")
    local saved = FelwatchDB
    ns = boot({ saved = saved })
    check(ns.Setup.IsOpen(), "back at the next login")
    equal(ns.cfg.trackers.corruption, true, "earlier ticks kept, not reset to the starter list")
end)

test("quick setup waits for combat to end", function()
    local ns = boot({ fresh = true, setup = function(world) world.combat = true end })
    check(not ns.Setup.IsOpen(), "not during a fight")
    equal(ns.cfg.trackers.corruption, false, "starter list already applied")
    Mock.SetCombat(false)
    settle()
    check(ns.Setup.IsOpen(), "shown once the fight is over")
end)

-- The game closes every window that Escape closes at these moments. That
-- is not the player's doing, so the setup has to come back.
test("quick setup survives the game closing windows", function()
    local ns = boot({ fresh = true })
    check(ns.Setup.IsOpen(), "still up after entering the world")
    ns.Setup.rows.dots:Click()
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_CONTROL_LOST" }) do
        Mock.Fire(event)
        settle()
        check(ns.Setup.IsOpen() and ns.preview, "back after " .. event)
    end
    -- The intro of a new character, then Alt-Z twice.
    Mock.Cinematic(true)
    settle()
    check(not ns.Setup.IsOpen(), "not put up behind a cinematic")
    Mock.Cinematic(false)
    settle()
    check(ns.Setup.IsOpen() and ns.preview, "back after the cinematic")
    Mock.ShowInterface(false)
    settle()
    Mock.ShowInterface(true)
    settle()
    check(ns.Setup.IsOpen() and ns.preview, "back with the interface")
    equal(ns.cfg.trackers.corruption, true, "ticks kept throughout")
    equal(#Mock.chat, 0, "without a word in the chat")

    ns.Setup.done:Click()
    Mock.Fire("PLAYER_ENTERING_WORLD")
    settle()
    check(not ns.Setup.IsOpen(), "gone for good once finished")
end)

test("a cinematic right at the first login only delays the quick setup", function()
    local ns = boot({ fresh = true, entered = function() Mock.Cinematic(true) end })
    check(not ns.Setup.IsOpen(), "not during the cinematic")
    Mock.Cinematic(false)
    settle()
    check(ns.Setup.IsOpen(), "shown once it is over")
end)

test("quick setup can be reopened and leaves current choices alone", function()
    local ns = boot()
    SlashCmdList.FELWATCH("setup")
    check(ns.Setup.IsOpen(), "opened by command")
    equal(ns.cfg.trackers.corruption, true, "nothing reset")
    local before = #Mock.chat
    ns.Setup.more:Click()
    check(not ns.Setup.IsOpen() and ns.Options.IsOpen(), "All options moves on to the options window")
    equal(#Mock.chat, before, "no first-run message on a rerun")
    SlashCmdList.FELWATCH("")
    check(not ns.Options.IsOpen(), "options closed")
end)

test("a first login on another class leaves the setup for the Warlock", function()
    local ns = boot({ fresh = true, class = "MAGE" })
    check(not ns.Setup.IsOpen(), "nothing shown on a Mage")
    SlashCmdList.FELWATCH("setup")
    check(not ns.Setup.IsOpen(), "not even on request")
    local saved = FelwatchDB
    ns = boot({ saved = saved })
    check(ns.Setup.IsOpen(), "shown on the first Warlock login")
end)

test("every module covers real trackers and every tracker is in a module", function()
    local ns = boot()
    local covered = {}
    for _, module in ipairs(ns.Modules) do
        for _, id in ipairs(module.trackers) do
            check(ns.Trackers.states[id], "unknown tracker " .. id .. " in module " .. module.id)
            check(not covered[id], id .. " is in two modules")
            covered[id] = true
        end
    end
    for _, def in ipairs(ns.TrackerDefs) do
        check(covered[def.id], def.id .. " is in no module")
    end
end)

test("touches only the globals it is meant to", function()
    Mock.errors = {}
    -- Older API names the addon falls back to when the newer one is absent,
    -- and the saved settings, which do not exist on a first run.
    local optional = {
        GetSpellInfo = true, GetSpellTexture = true, IsPlayerSpell = true, IsSpellKnown = true,
        GetWeaponEnchantInfo = true, FelwatchDB = true,
        -- Defined only by UI addons that change the minimap's shape.
        GetMinimapShape = true,
        -- Only there when another addon brings LibSharedMedia.
        LibStub = true,
    }
    local unknown = {}
    for name in pairs(Mock.undefinedReads) do
        if not optional[name] then
            unknown[#unknown + 1] = name
        end
    end
    table.sort(unknown)
    equal(table.concat(unknown, ", "), "", "globals read but never defined")

    local leaked = {}
    for name in pairs(Mock.globalWrites) do
        local expected = name == "SLASH_FELWATCH1" or name == "SLASH_FELWATCH2" or name == "SlashCmdList"
            or name == "FelwatchDB" or name == "FelwatchOptions" or name == "FelwatchSetup"
            or name == "Felwatch_OnAddonCompartmentClick" or name == "FelwatchMinimapButton"
            or name == "FelwatchChannelBar" or name == "FelwatchSummons"
            or name == "Felwatch_DeleteExtraShard" or name == "BINDING_HEADER_FELWATCH"
            or name == "BINDING_NAME_FELWATCH_DELETE_SHARD"
            or name:find("^FelwatchGroup_") ~= nil
        if not expected then
            leaked[#leaked + 1] = name
        end
    end
    table.sort(leaked)
    equal(table.concat(leaked, ", "), "", "globals created")
end)

---------------------------------------------------------------------------
print(("%d passed, %d failed"):format(passed, #failures))
if #failures > 0 then
    os.exit(1)
end
