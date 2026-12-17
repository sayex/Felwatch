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
    soulstoneUse = 20765, drainSoul = 11675,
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
local function boot(options)
    options = options or {}
    Mock.savedVariables = options.saved
    Mock.Reset()
    local world = Mock.world
    world.class = options.class or "WARLOCK"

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
    Mock.Fire("PLAYER_ENTERING_WORLD")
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
    for _, id in ipairs({ "armor", "soulLink", "healthstone", "soulstone", "weaponStone" }) do
        check(not onScreen(ns, id), id .. " should not be shown")
    end
    check(onScreen(ns, "shards"), "shard counter is always shown")
    check(onScreen(ns, "pet"), "demon status is always shown")
    equal(state(ns, "shards").count, 4, "shard count")
    equal(state(ns, "pet").status, "ok", "demon status")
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
    Mock.Advance(1700, 1)
    equal(state(ns, "soulstone").status, "expiring", "running out")
    Mock.Advance(120, 1)
    equal(state(ns, "soulstone").text, "Create", "expired, no stone left")
end)

test("demon: missing, dead, sacrificed, mounted", function()
    local ns, world = boot()
    Mock.SetPet(nil)
    settle()
    equal(state(ns, "pet").status, "missing", "no demon")
    equal(state(ns, "pet").text, "No demon", "text")
    world.mounted = true
    Mock.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
    settle()
    equal(state(ns, "pet").status, "idle", "mounted: not a problem")
    world.mounted = false
    Mock.Cast(IDS.summonVoidwalker)
    Mock.SetPet({ family = 16 })
    settle()
    equal(state(ns, "pet").status, "ok", "voidwalker out")
    equal(ns.char.lastSummon, "summonVoidwalker", "last summon remembered")
    Mock.SetPet({ family = 16, dead = true })
    settle()
    equal(state(ns, "pet").text, "Dead", "dead demon")
    Mock.SetPet({ family = 16 })
    Mock.Cast(IDS.demonicSacrifice)
    Mock.AddAura("player", 18790, { duration = 7200 })
    Mock.SetPet(nil)
    settle()
    equal(state(ns, "pet").text, "Sacrificed", "sacrificed demon")
    equal(state(ns, "pet").status, "ok", "which is fine")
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

test("touches only the globals it is meant to", function()
    Mock.errors = {}
    -- Older API names the addon falls back to when the newer one is absent,
    -- and the saved settings, which do not exist on a first run.
    local optional = {
        GetSpellInfo = true, GetSpellTexture = true, IsPlayerSpell = true, IsSpellKnown = true,
        GetWeaponEnchantInfo = true, FelwatchDB = true,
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
            or name == "FelwatchDB" or name == "FelwatchOptions" or name == "Felwatch_OnAddonCompartmentClick"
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
