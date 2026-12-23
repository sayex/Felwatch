-- Felwatch: turns the sensed game state into one display state per tracker.
--
-- A state says whether the tracker is on screen and how it looks:
--   show       on screen at all
--   status     "missing"  needs action now
--              "expiring" running out, or running low
--              "active"   up, with time left
--              "ok"       fine, shown for information (Status group)
--              "idle"     nothing to do right now (demon put away on a mount)
--   icon, label, text, count
--   expires, duration   for the timer (expires 0 = no time limit)
--   estimated  the timing comes from the addon's own bookkeeping
--   healthUnit unit whose health the widget draws as a bar
--   engine     the game hides this aura and draws the tracker itself
--              (UI/Engine.lua); the addon only reserves the place
local _, ns = ...

local Sense = ns.Sense
local Spells = ns.Spells
local GetTime = GetTime

local Trackers = { states = {}, byGroup = {} }
ns.Trackers = Trackers

for _, groupId in ipairs(ns.GroupOrder) do
    Trackers.byGroup[groupId] = {}
end
for _, def in ipairs(ns.TrackerDefs) do
    local state = { id = def.id, def = def, show = false }
    Trackers.states[def.id] = state
    table.insert(Trackers.byGroup[def.group], state)
end

local function Reset(state)
    state.show = false
    state.status, state.icon, state.label, state.text = nil, nil, nil, nil
    state.expires, state.duration, state.count = nil, nil, nil
    state.estimated, state.healthUnit, state.engine = nil, nil, nil
end

-- While the game hides an aura it can still draw it. When that is set up
-- for this tracker, hand it over: the addon does not know the answer and
-- does not need to.
local function GameDraws(state, def, spell)
    if not (ns.Engine.Ready(def.id) and Sense.Hidden(spell)) then
        return false
    end
    state.show, state.engine, state.status = true, true, "engine"
    state.icon, state.label = spell.icon, spell.name
    return true
end

-- "active" or "expiring" depending on the time left.
local function TimedStatus(expires, threshold)
    if expires and expires > 0 and expires - GetTime() <= threshold then
        return "expiring"
    end
    return "active"
end

local function FirstKnown(keys)
    for _, key in ipairs(keys) do
        if Sense.IsKnown(key) then
            return Spells[key]
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Reminders
---------------------------------------------------------------------------
local evaluators = {}

-- Demon Armor, or Demon Skin before it is learned.
function evaluators.armor(state, def)
    local preferred = FirstKnown(def.spells)
    if not preferred then
        return
    end
    if GameDraws(state, def, preferred) then
        return
    end
    local sawUnknown, sawEstimate = false, false
    for _, key in ipairs(def.spells) do
        local spell = Spells[key]
        if spell.known then
            local status, expires, duration, estimated, icon = Sense.PlayerBuff(spell)
            if status == "active" then
                status = TimedStatus(expires, ns.cfg.expiringBuff)
                state.show = status == "expiring"
                state.status, state.icon, state.label = status, icon or spell.icon, spell.name
                state.expires, state.duration, state.estimated = expires, duration, estimated
                return
            elseif status == "unknown" then
                sawUnknown = true
            elseif estimated then
                sawEstimate = true
            end
        end
    end
    if sawUnknown then
        -- The game is hiding the buff and nothing is on record: say nothing
        -- rather than guess.
        return
    end
    state.show, state.status, state.estimated = true, "missing", sawEstimate
    state.icon, state.label, state.text = preferred.icon, preferred.name, "Missing"
end

function evaluators.soulLink(state, def)
    local spell = Spells.soulLink
    if not spell.known then
        return
    end
    local pet = Sense.PetState()
    if not pet.exists or pet.dead then
        return
    end
    if GameDraws(state, def, spell) then
        return
    end
    local status = Sense.PlayerBuff(spell)
    if status == "missing" then
        state.show, state.status = true, "missing"
        state.icon, state.label, state.text = spell.icon, spell.name, "Missing"
    end
end

function evaluators.stone(state, def)
    local create = Spells[def.create]
    if not create.known then
        return
    end
    if Sense.ItemCount(def.item) > 0 then
        return
    end
    state.show, state.status = true, "missing"
    state.icon, state.label, state.text = create.icon, def.title, "Create"
end

-- Seconds left at which a running Soulstone asks for the next one. Its own
-- short lead, not cfg.expiringBuff: a new one is only needed as it ends.
local SOULSTONE_LEAD = 5

function evaluators.soulstone(state, def)
    local create = Spells[def.create]
    if not create.known then
        return
    end
    local expires = Sense.SoulstoneExpires()
    if expires then
        if expires - GetTime() <= SOULSTONE_LEAD then
            state.show, state.status = true, "expiring"
            state.icon, state.label = create.icon, def.title
            state.expires, state.duration, state.estimated = expires, Spells.soulstoneBuff.duration, true
        end
        return
    end
    local icon = Sense.ItemIcon(def.item) or create.icon
    if Sense.ItemCount(def.item) == 0 then
        state.show, state.status = true, "missing"
        state.icon, state.label, state.text = icon, def.title, "Create"
        return
    end
    local mode = ns.cfg.soulstoneApply
    if mode == "always" or (mode == "group" and Sense.ctx.grouped) then
        state.show, state.status = true, "missing"
        state.icon, state.label, state.text = icon, def.title, "Use"
    end
end

-- Spellstone or Firestone on the main hand.
function evaluators.weapon(state, def)
    local create = FirstKnown(def.creates)
    if not create then
        return
    end
    local status, left = Sense.WeaponEnchant()
    if status == "absent" then
        local hasStone = Sense.ItemCount("spellstone") + Sense.ItemCount("firestone") > 0
        state.show, state.status = true, "missing"
        state.icon, state.label = Sense.ItemIcon("spellstone") or Sense.ItemIcon("firestone") or create.icon, def.title
        state.text = hasStone and "Apply" or "Create"
    elseif status == "present" and left and left <= ns.cfg.expiringBuff then
        state.show, state.status = true, "expiring"
        state.icon, state.label = create.icon, def.title
        state.expires, state.duration = GetTime() + left, 0
    end
end

---------------------------------------------------------------------------
-- Target
---------------------------------------------------------------------------
-- One spell, or a family of which a target holds one (Banes, Curses).
function evaluators.debuff(state, def)
    local ctx = Sense.ctx
    if not ctx.hasTarget or (ns.cfg.targetCombatOnly and not ctx.combat) then
        return
    end
    local preferred = FirstKnown(def.spells)
    if not preferred then
        return
    end
    if GameDraws(state, def, preferred) then
        return
    end
    state.show = true
    for _, key in ipairs(def.spells) do
        local spell = Spells[key]
        if spell.known then
            local status, expires, duration, estimated, icon = Sense.TargetDebuff(spell)
            if status == "active" then
                state.status = TimedStatus(expires, ns.cfg.expiringDot)
                state.icon, state.label = icon or spell.icon, spell.name
                state.expires, state.duration, state.estimated = expires, duration, estimated
                return
            elseif estimated then
                state.estimated = true
            end
        end
    end
    state.status = "missing"
    state.icon, state.label, state.text = preferred.icon, #def.spells > 1 and def.title or preferred.name, "Missing"
end

---------------------------------------------------------------------------
-- Procs
---------------------------------------------------------------------------
function evaluators.proc(state, def)
    local spell = Spells[def.spells[1]]
    -- A place is kept only for procs this character can actually get: ones
    -- it casts itself, or ones that have been seen before.
    if (spell.known or Sense.Seen(spell.key)) and GameDraws(state, def, spell) then
        return
    end
    local status, expires, duration, estimated, icon = Sense.PlayerBuff(spell)
    if status == "unknown" and def.instantCast and Sense.IsInstantCast(def.instantCast) then
        -- The buff is hidden, but its effect on the spell it empowers is not.
        status, expires, duration, estimated = "active", 0, 0, true
    end
    if status ~= "active" then
        return
    end
    state.show, state.status = true, "active"
    state.icon, state.label = icon or spell.icon, spell.name or def.title
    state.expires, state.duration, state.estimated = expires, duration, estimated
end

---------------------------------------------------------------------------
-- Status
---------------------------------------------------------------------------
function evaluators.shards(state, def)
    if not Sense.IsKnown("drainSoul") then
        return
    end
    local count = Sense.Shards()
    state.show = true
    state.icon, state.label, state.count = Sense.ShardIcon(), def.title, count
    if count == 0 then
        state.status, state.text = "missing", "None"
    elseif count <= ns.cfg.shardWarn then
        state.status, state.text = "expiring", "Low"
    else
        state.status = "ok"
    end
end

-- A reminder: shown only while the demon is missing or dead, gone as
-- soon as one is summoned.
function evaluators.pet(state, def)
    local summon = FirstKnown(ns.SummonSpells)
    if not summon then
        return
    end
    local pet = Sense.PetState()
    if pet.exists and not pet.dead then
        return
    end
    if not pet.exists then
        local ctx = Sense.ctx
        -- Sacrificed on purpose, or put away on a mount or flight path:
        -- not a problem.
        if Sense.PlayerBuff(Spells.sacrificeBuff) == "active" or ctx.mounted or ctx.taxi then
            return
        end
    end
    local last = Sense.lastSummon and Spells[Sense.lastSummon]
    state.show, state.status, state.label = true, "missing", def.title
    state.icon = last and last.icon or summon.icon
    state.text = pet.dead and "Dead" or "No demon"
end

---------------------------------------------------------------------------
-- Preview: a fixed sample that shows every look without needing the game
-- state to cooperate. Used while the frames are unlocked or being styled.
-- Every tracker has one, so whatever is switched on can be seen.
---------------------------------------------------------------------------
local SAMPLE = {
    armor = { status = "missing", text = "Missing" },
    soulLink = { status = "missing", text = "Missing" },
    healthstone = { status = "missing", text = "Create" },
    soulstone = { status = "expiring", span = 90, estimated = true },
    weaponStone = { status = "missing", text = "Apply" },
    corruption = { status = "active", span = 18 },
    immolate = { status = "expiring", span = 15, phase = 5 },
    bane = { status = "missing", text = "Missing" },
    curse = { status = "active", span = 300, estimated = true },
    siphonLife = { status = "active", span = 30, phase = 12 },
    shadowTrance = { status = "active", span = 10 },
    decimation = { status = "active", span = 10, phase = 4 },
    amplifyCurse = { status = "active", span = 30, phase = 9 },
    felDomination = { status = "active", span = 15, phase = 6 },
    shards = { status = "expiring", count = 2, text = "Low" },
    pet = { status = "missing", text = "No demon" },
}

local SAMPLE_ICONS = {
    armor = "demonArmor", soulLink = "soulLink", healthstone = "createHealthstone",
    soulstone = "createSoulstone", weaponStone = "createSpellstone", corruption = "corruption",
    immolate = "immolate", bane = "baneAgony", curse = "curseElements", siphonLife = "siphonLife",
    shadowTrance = "shadowTrance", decimation = "decimation", amplifyCurse = "amplifyCurse",
    felDomination = "felDomination", pet = "summonImp",
}

-- The icon that stands for a tracker in the options.
function Trackers.IconFor(def)
    if def.id == "shards" then
        return Sense.ShardIcon()
    end
    local spell = Spells[SAMPLE_ICONS[def.id] or ""]
    return spell and spell.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function EvaluatePreview(state, def)
    local sample = SAMPLE[def.id]
    if not sample then
        return
    end
    local spell = Spells[SAMPLE_ICONS[def.id] or ""]
    state.show, state.status = true, sample.status
    state.icon = def.id == "shards" and Sense.ShardIcon() or (spell and spell.icon)
    local single = def.spells and #def.spells == 1
    state.label = (single and spell and spell.name) or def.title
    state.text, state.count, state.estimated = sample.text, sample.count, sample.estimated
    state.healthUnit = sample.healthUnit
    if sample.span then
        -- A timer that keeps looping so the bars and swipes stay in motion.
        local now = GetTime()
        local left = sample.span - ((now + (sample.phase or 0)) % sample.span)
        if sample.status == "expiring" then
            left = math.min(left, sample.span * 0.2 + 0.5)
        end
        state.expires, state.duration = now + left, sample.span
    end
end

---------------------------------------------------------------------------
-- Whether the user wants this tracker in the present company and combat
-- state. Only reminders have the setting (ns.cfg.when).
local function WantedNow(id)
    local when = ns.cfg.when[id]
    if not when then
        return true
    end
    local ctx = Sense.ctx
    local company = ctx.raid and "raid" or ctx.grouped and "party" or "solo"
    return when[company] ~= false and when[ctx.combat and "combat" or "nocombat"] ~= false
end

function Trackers.Evaluate()
    local enabled = ns.cfg.trackers
    local preview = ns.preview
    for _, def in ipairs(ns.TrackerDefs) do
        local state = Trackers.states[def.id]
        Reset(state)
        if enabled[def.id] ~= false then
            if preview then
                EvaluatePreview(state, def)
            elseif WantedNow(def.id) then
                evaluators[def.kind](state, def)
            end
        end
    end
end
