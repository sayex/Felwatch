-- Felwatch: reads the game state the trackers are built on.
--
-- Two sources feed every answer:
--   direct    what the client reports right now. Exact, but in combat, in
--             battlegrounds and in instances the game may hide aura data.
--   estimate  what the addon worked out itself: the last direct reading,
--             moved forward by the player's own casts and known durations.
-- A direct reading always wins. The estimate is used only while the game
-- hides the real thing, and is flagged so the display can mark it.
local _, ns = ...

local IsSecret, Plain, Try, Read = ns.IsSecret, ns.Plain, ns.Try, ns.Read
local GetTime = GetTime
local Spells = ns.Spells

local Sense = {
    ctx = {},
    pet = { exists = false, dead = false },
    bagCounts = {},
}
ns.Sense = Sense

local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local MAIN_HAND = 16
local EMPTY = {}

-- known[key]         last known state of one of the player's own buffs
-- targets[tk][key]   the player's effects on an enemy, per target key
local known = {}
local targets = {}
local idIndex = {}
local nameIndex = {}
local hiddenCache = {}
local needResolve = true
local targetSession = 0
local pendingLearn
-- The running Soulstone: its saved end, and the same moment in GetTime() terms.
local soulstone = {}

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        return Read(C_Spell.GetSpellName, id)
    end
    return Read(GetSpellInfo, id)
end

local function SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        return Read(C_Spell.GetSpellTexture, id)
    end
    return Read(GetSpellTexture, id)
end

local function SpellInfo(identifier)
    if not (C_Spell and C_Spell.GetSpellInfo) then
        return nil
    end
    local info = Try(C_Spell.GetSpellInfo, identifier)
    if type(info) ~= "table" or IsSecret(info) then
        return nil
    end
    return info
end

local function IdKnown(id)
    if C_SpellBook and C_SpellBook.IsSpellKnownOrInSpellBook then
        local answer = Read(C_SpellBook.IsSpellKnownOrInSpellBook, id)
        if answer ~= nil then
            return answer == true
        end
    end
    if Read(IsPlayerSpell, id) then
        return true
    end
    return Read(IsSpellKnown, id) == true
end

-- Works out the localized names, the icon and whether the player has
-- learned each spell. Runs again whenever the spellbook changes.
local function ResolveSpells()
    needResolve = false
    idIndex, nameIndex = {}, {}
    for key, def in pairs(Spells) do
        local names, nameSet = {}, {}
        def.known, def.knownId, def.rank, def.validId = false, nil, nil, nil
        for rank, id in ipairs(def.ids) do
            local name = SpellName(id)
            if name and name ~= "" then
                idIndex[id] = key
                def.validId = def.validId or id
                if not nameSet[name] then
                    nameSet[name] = true
                    names[#names + 1] = name
                end
                if IdKnown(id) then
                    def.known, def.knownId, def.rank = true, id, rank
                end
            end
        end
        if #names == 0 and def.en then
            names[1], nameSet[def.en] = def.en, true
        end
        def.names, def.nameSet, def.name = names, nameSet, names[1]
        -- A lookup by name only resolves for spells in the spellbook, which
        -- catches ranks whose ID is not in the list.
        if not def.known and def.name then
            local info = SpellInfo(def.name)
            if info then
                def.known = true
                def.knownId = Plain(info.spellID)
            end
        end
        def.icon = (def.knownId and SpellIcon(def.knownId))
            or (def.validId and SpellIcon(def.validId))
            or QUESTION_ICON
        for _, name in ipairs(names) do
            local list = nameIndex[name]
            if not list then
                list = {}
                nameIndex[name] = list
            end
            list[#list + 1] = key
        end
    end
end

function Sense.IsKnown(key)
    local def = Spells[key]
    return def ~= nil and def.known == true
end

-- The key of one of Felwatch's spells by spell ID or, failing that, by its
-- localized name. Either may be nil.
function Sense.SpellKey(id, name)
    local key = id and idIndex[id]
    if key then
        return key
    end
    if not name and id then
        name = SpellName(id)
    end
    local list = name and nameIndex[name]
    return list and list[1] or nil
end

local function DurationFor(def, id)
    if def.learnedDuration then
        return def.learnedDuration
    end
    local duration = def.duration
    if type(duration) == "table" then
        local rank = def.rank or #duration
        for index, rankId in ipairs(def.ids) do
            if rankId == id then
                rank = index
                break
            end
        end
        return duration[rank] or duration[#duration]
    end
    return duration or 0
end

---------------------------------------------------------------------------
-- Aura access
---------------------------------------------------------------------------
local function AurasGenerallyHidden()
    if not (C_Secrets and C_Secrets.ShouldAurasBeSecret) then
        return false
    end
    return Read(C_Secrets.ShouldAurasBeSecret) == true
end

-- True when a missing answer for this spell means "hidden", not "absent".
local function SpellAuraHidden(def)
    local cached = hiddenCache[def.key]
    if cached ~= nil then
        return cached
    end
    local hidden
    local id = def.knownId or def.validId
    if id and C_Secrets and C_Secrets.ShouldSpellAuraBeSecret then
        hidden = Read(C_Secrets.ShouldSpellAuraBeSecret, id)
    end
    if hidden == nil then
        hidden = AurasGenerallyHidden()
    end
    hiddenCache[def.key] = hidden
    return hidden
end

local function ReadFields(aura)
    return {
        expires = Plain(aura.expirationTime),
        duration = Plain(aura.duration),
        count = Plain(aura.applications),
        icon = Plain(aura.icon),
        name = Plain(aura.name),
        instance = Plain(aura.auraInstanceID),
        spellId = Plain(aura.spellId),
    }
end

-- The readable fields of an aura, or EMPTY when it exists but is opaque.
local function Extract(aura)
    if IsSecret(aura) then
        return EMPTY
    end
    local ok, info = pcall(ReadFields, aura)
    if ok then
        return info
    end
    return EMPTY
end

local function ReadAuraByIndex(unit, def, filter)
    local byIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not byIndex then
        return "hidden"
    end
    local sawOpaque = false
    for index = 1, 40 do
        local ok, aura = pcall(byIndex, unit, index, filter)
        if not ok then
            return "hidden"
        end
        if type(aura) ~= "table" then
            break
        end
        local info = Extract(aura)
        if info.name == nil then
            sawOpaque = true
        elseif def.nameSet[info.name] then
            return "present", info
        end
    end
    if sawOpaque or SpellAuraHidden(def) then
        return "hidden"
    end
    return "absent"
end

-- Direct reading of one aura: "present" (with its fields), "absent", or
-- "hidden" when the game will not say.
local function ReadAura(unit, def, filter)
    if not def.names or #def.names == 0 then
        return "hidden"
    end
    local byName = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    if not byName then
        return ReadAuraByIndex(unit, def, filter)
    end
    for _, name in ipairs(def.names) do
        local ok, aura = pcall(byName, unit, name, filter)
        if ok and type(aura) == "table" then
            return "present", Extract(aura)
        end
    end
    if SpellAuraHidden(def) then
        return "hidden"
    end
    return "absent"
end

---------------------------------------------------------------------------
-- Spell IDs for the game-drawn displays (UI/Engine.lua)
--
-- The game's aura container picks auras by spell ID, not by name. The IDs
-- come from three places: the ranks listed in Data.lua that this client
-- knows, the rank found in the spellbook, and every ID actually seen on an
-- aura while it could be read. The last one covers buffs whose ID differs
-- from the spell that causes them, and ranks missing from the lists.
---------------------------------------------------------------------------
local function NoteAuraId(def, id)
    if not id then
        return
    end
    local seen = ns.db.auraIds
    local list = seen[def.key]
    if not list then
        list = {}
        seen[def.key] = list
    end
    if not list[id] then
        list[id] = true
        ns:Fire("AURA_IDS_CHANGED")
    end
end

-- True once the aura has been read directly at least once.
function Sense.Seen(key)
    return ns.db.auraIds[key] ~= nil
end

-- Set of spell IDs for a list of spell keys, plus a string that changes
-- whenever the set does.
function Sense.AuraIds(keys)
    local ids, ordered = {}, {}
    local function add(id)
        if id and not ids[id] then
            ids[id] = true
            ordered[#ordered + 1] = id
        end
    end
    for _, key in ipairs(keys) do
        local def = Spells[key]
        for _, id in ipairs(def.ids) do
            if idIndex[id] == key then
                add(id)
            end
        end
        add(def.knownId)
        for id in pairs(ns.db.auraIds[key] or EMPTY) do
            add(id)
        end
    end
    table.sort(ordered)
    return ids, table.concat(ordered, ",")
end

-- True while the game hides this spell's aura from addons.
function Sense.Hidden(def)
    return SpellAuraHidden(def) == true
end

---------------------------------------------------------------------------
-- The player's own buffs
---------------------------------------------------------------------------
-- instance is the aura instance ID from a direct reading, when there was
-- one. A cast made while auras are hidden creates a buff whose instance is
-- not known, so every caller that does not pass one clears it.
local function SetKnown(key, present, expires, duration, instance)
    local entry = known[key]
    if not entry then
        entry = {}
        known[key] = entry
    end
    entry.present, entry.expires, entry.duration = present, expires or 0, duration or 0
    entry.seenGone = nil
    if entry.instance ~= instance then
        entry.instance, entry.confirmed = instance, nil
    end
end

---------------------------------------------------------------------------
-- Removal check
--
-- While the game hides a buff its contents are off limits, but whether it
-- still exists may not be: the instance noted at the last direct reading
-- can be asked after. That is how a dispel in the middle of a fight gets
-- noticed.
--
-- The answer "gone" is believed only after the same question has come back
-- "still there" under the same conditions. If the game answers nothing at
-- all while auras are hidden, that looks like "gone" too, and trusting it
-- would raise a false alarm at the start of every fight.
---------------------------------------------------------------------------
local removalCheck = "not used yet"

-- true: gone. false: still there. nil: the game will not say.
local function InstanceGone(unit, instance)
    local auras = C_UnitAuras
    local byInstance = auras and auras.GetAuraDataByAuraInstanceID
    if not byInstance then
        removalCheck = "not available in this client"
        return nil
    end
    local ok, aura = pcall(byInstance, unit, instance)
    if not ok then
        removalCheck = "refused by the game while auras are hidden"
        return nil
    end
    if type(aura) == "table" then
        return false
    end
    -- A second opinion: a duration can only be had for a live instance.
    if auras.GetAuraDuration then
        local okDuration, duration = pcall(auras.GetAuraDuration, unit, instance)
        if okDuration and type(duration) ~= "nil" then
            return false
        end
    end
    return true
end

-- Returns status, expires, duration, estimated, icon.
-- status: "active", "missing" or "unknown". expires 0 means no time limit.
function Sense.PlayerBuff(def)
    local state, info = ReadAura("player", def, "HELPFUL")
    local now = GetTime()
    if state == "present" then
        local entry = known[def.key]
        local expires, duration = info.expires, info.duration
        NoteAuraId(def, info.spellId)
        if expires then
            SetKnown(def.key, true, expires, duration, info.instance)
            if duration and duration > 0 then
                def.learnedDuration = duration
            end
        elseif entry and entry.present then
            expires, duration = entry.expires, entry.duration
        else
            SetKnown(def.key, true, 0, 0)
        end
        return "active", expires or 0, duration or 0, false, info.icon
    elseif state == "absent" then
        SetKnown(def.key, false)
        return "missing", nil, nil, false
    end
    local entry = known[def.key]
    if not entry then
        return "unknown"
    end
    if entry.present and entry.instance then
        local gone = InstanceGone("player", entry.instance)
        if gone == false then
            entry.confirmed = true
            removalCheck = "working"
        elseif gone and entry.confirmed then
            entry.present, entry.seenGone = false, true
        elseif gone then
            removalCheck = "no answer from the game while auras are hidden"
        end
    end
    if entry.present and entry.expires > 0 and entry.expires <= now then
        entry.present = false
    end
    if entry.present then
        return "active", entry.expires, entry.duration, true
    end
    -- Seen to be removed is an observation; a timer running out is a guess.
    return "missing", nil, nil, not entry.seenGone
end

---------------------------------------------------------------------------
-- The player's effects on the current target
---------------------------------------------------------------------------
local plateUnits = {}
for index = 1, 40 do
    plateUnits[index] = "nameplate" .. index
end

-- Enemies are told apart by GUID. Where the game hides it, the nameplate
-- token serves instead, and failing that the record lasts only as long as
-- the enemy stays targeted.
local function TargetKey()
    local guid = Read(UnitGUID, "target")
    if guid then
        return guid
    end
    return Sense.targetPlate or ("session" .. targetSession)
end

local function FindTargetPlate()
    Sense.targetPlate = nil
    if not Read(UnitExists, "target") or Read(UnitGUID, "target") then
        return
    end
    for index = 1, #plateUnits do
        if Read(UnitIsUnit, "target", plateUnits[index]) then
            Sense.targetPlate = plateUnits[index]
            return
        end
    end
end

local function Bucket(create)
    local key = TargetKey()
    local bucket = targets[key]
    if not bucket and create then
        bucket = {}
        targets[key] = bucket
    end
    return bucket
end

local function RecordDebuff(def, expires, duration)
    local bucket = Bucket(true)
    if def.slot then
        for otherKey in pairs(bucket) do
            local other = Spells[otherKey]
            if other and other.slot == def.slot and otherKey ~= def.key then
                bucket[otherKey] = nil
            end
        end
    end
    if def.unique then
        for _, otherBucket in pairs(targets) do
            if otherBucket ~= bucket then
                otherBucket[def.key] = nil
            end
        end
    end
    local entry = bucket[def.key]
    if not entry then
        entry = {}
        bucket[def.key] = entry
    end
    entry.expires, entry.duration = expires, duration
end

-- Returns status, expires, duration, estimated, icon.
function Sense.TargetDebuff(def)
    local state, info = ReadAura("target", def, "HARMFUL|PLAYER")
    local now = GetTime()
    if state == "present" then
        local expires, duration = info.expires, info.duration
        NoteAuraId(def, info.spellId)
        if expires and expires > 0 then
            RecordDebuff(def, expires, duration or 0)
            if duration and duration > 0 then
                def.learnedDuration = duration
            end
            return "active", expires, duration or 0, false, info.icon
        end
        local bucket = Bucket(false)
        local entry = bucket and bucket[def.key]
        if entry and entry.expires > now then
            return "active", entry.expires, entry.duration, true, info.icon
        end
        return "active", 0, 0, false, info.icon
    end
    local bucket = Bucket(false)
    if state == "absent" then
        if bucket then
            bucket[def.key] = nil
        end
        return "missing", nil, nil, false
    end
    local entry = bucket and bucket[def.key]
    if entry then
        if entry.expires > now then
            return "active", entry.expires, entry.duration, true
        end
        bucket[def.key] = nil
    end
    -- Nothing on record for this enemy: most likely it is not up.
    return "missing", nil, nil, true
end

local function PruneTargets()
    local now = GetTime()
    local current = TargetKey()
    for key, bucket in pairs(targets) do
        for spellKey, entry in pairs(bucket) do
            if entry.expires <= now then
                bucket[spellKey] = nil
            end
        end
        if key ~= current and next(bucket) == nil then
            targets[key] = nil
        end
    end
end

---------------------------------------------------------------------------
-- Casts
---------------------------------------------------------------------------
local function HandleCast(key, id)
    local def = Spells[key]
    local now = GetTime()
    local role = def.role

    local consumed = ns.Consumes[key]
    if consumed then
        for _, buffKey in ipairs(consumed) do
            if known[buffKey] then
                known[buffKey].present = false
            end
        end
    end

    if role == "selfbuff" then
        local duration = DurationFor(def, id)
        SetKnown(key, true, duration > 0 and (now + duration) or 0, duration)
    elseif role == "debuff" then
        if Read(UnitExists, "target") then
            local duration = DurationFor(def, id)
            RecordDebuff(def, now + duration, duration)
        end
    elseif role == "summon" then
        Sense.lastSummon = key
        ns.char.lastSummon = key
        if known.sacrificeBuff then
            known.sacrificeBuff.present = false
        end
    elseif role == "sacrifice" then
        local duration = Spells.sacrificeBuff.duration
        SetKnown("sacrificeBuff", true, now + duration, duration)
        known.soulLink = nil
    elseif role == "soulstone" then
        local duration = DurationFor(def, id)
        ns.char.soulstoneUntil = time() + duration
        soulstone.saved, soulstone.expires = ns.char.soulstoneUntil, now + duration
    elseif role == "create" then
        pendingLearn = { kind = def.creates, at = now }
    end
end

local function OnSpellcastSucceeded(_, unit, _, spellID)
    if Plain(unit) ~= "player" then
        return
    end
    local id = Plain(spellID)
    if not id then
        return
    end
    local key = idIndex[id]
    if key then
        HandleCast(key, id)
    else
        local name = SpellName(id)
        local list = name and nameIndex[name]
        if list then
            for _, matched in ipairs(list) do
                HandleCast(matched, id)
            end
        end
    end
    ns:RequestRefresh()
end

---------------------------------------------------------------------------
-- Bags
---------------------------------------------------------------------------
local function ScanBags()
    local container = C_Container
    if not (container and container.GetContainerNumSlots and container.GetContainerItemInfo) then
        return
    end
    local counts = {}
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5
    for bag = 0, lastBag do
        local slots = Read(container.GetContainerNumSlots, bag) or 0
        for slot = 1, slots do
            local info = Try(container.GetContainerItemInfo, bag, slot)
            if type(info) == "table" and not IsSecret(info) then
                local id = Plain(info.itemID)
                if id then
                    counts[id] = (counts[id] or 0) + (Plain(info.stackCount) or 1)
                end
            end
        end
    end

    -- A stone was just conjured: the one item that appeared is that stone.
    if pendingLearn then
        if GetTime() - pendingLearn.at <= 4 then
            local previous = Sense.bagCounts
            local found, several
            for id, count in pairs(counts) do
                if id ~= ns.SOUL_SHARD and count > (previous[id] or 0) then
                    if found then
                        several = true
                    end
                    found = id
                end
            end
            if found and not several then
                local learned = ns.db.learned
                learned[pendingLearn.kind] = learned[pendingLearn.kind] or {}
                learned[pendingLearn.kind][found] = true
                pendingLearn = nil
            end
        else
            pendingLearn = nil
        end
    end
    Sense.bagCounts = counts
end

function Sense.ItemCount(kind)
    local counts = Sense.bagCounts
    local total = 0
    local listed = {}
    for _, id in ipairs(ns.Items[kind] or EMPTY) do
        listed[id] = true
        total = total + (counts[id] or 0)
    end
    local learned = ns.db.learned[kind]
    if learned then
        for id in pairs(learned) do
            if not listed[id] then
                total = total + (counts[id] or 0)
            end
        end
    end
    return total
end

-- Icon of a stone of this kind that is in the bags, if any.
function Sense.ItemIcon(kind)
    local counts = Sense.bagCounts
    local getIcon = C_Item and C_Item.GetItemIconByID
    if not getIcon then
        return nil
    end
    for _, id in ipairs(ns.Items[kind] or EMPTY) do
        if counts[id] then
            return Read(getIcon, id)
        end
    end
    local learned = ns.db.learned[kind]
    if learned then
        for id in pairs(learned) do
            if counts[id] then
                return Read(getIcon, id)
            end
        end
    end
    return nil
end

function Sense.Shards()
    return Sense.bagCounts[ns.SOUL_SHARD] or 0
end

function Sense.ShardIcon()
    local icon = C_Item and C_Item.GetItemIconByID and Read(C_Item.GetItemIconByID, ns.SOUL_SHARD)
    return icon or "Interface\\Icons\\INV_Misc_Gem_Amethyst_02"
end

---------------------------------------------------------------------------
-- Demon, weapon, Soulstone
---------------------------------------------------------------------------
function Sense.PetState()
    local pet = Sense.pet
    local exists = Read(UnitExists, "pet")
    if exists ~= nil then
        pet.exists = exists == true
    end
    if pet.exists then
        local dead = Read(UnitIsDead, "pet")
        if dead ~= nil then
            pet.dead = dead == true
        end
        local _, family = Try(UnitCreatureFamily, "pet")
        family = Plain(family)
        pet.spell = (family and ns.PetFamilies[family]) or Sense.lastSummon or pet.spell
    else
        pet.dead = false
    end
    return pet
end

-- Temporary enchant on the main hand: "present" (with seconds left when
-- readable), "absent", "hidden", or "none" without a main-hand weapon.
function Sense.WeaponEnchant()
    if not Read(GetInventoryItemID, "player", MAIN_HAND) then
        return "none"
    end
    local paperDoll = C_PaperDollInfo
    if paperDoll and paperDoll.GetTemporaryEnchantmentInfo then
        local ok, info = pcall(paperDoll.GetTemporaryEnchantmentInfo, MAIN_HAND)
        if not ok then
            return "hidden"
        end
        if type(info) == "nil" then
            return "absent"
        end
        if type(info) ~= "table" or IsSecret(info) then
            return "hidden"
        end
        local okRead, ms = pcall(function()
            return Plain(info.remainingTimeMs)
        end)
        return "present", (okRead and ms) and ms / 1000 or nil
    end
    if not GetWeaponEnchantInfo then
        return "hidden"
    end
    local ok, has, ms = pcall(GetWeaponEnchantInfo)
    if not ok or IsSecret(has) then
        return "hidden"
    end
    if has then
        ms = Plain(ms)
        return "present", ms and ms / 1000 or nil
    end
    return "absent"
end

-- When the Soulstone the player last used runs out, in GetTime() terms, or
-- nil. The saved time is in whole seconds (time() has no fractions), so it is
-- turned into GetTime() terms once and kept. Doing it anew on every update
-- made the countdown jump back and forth by up to a second.
function Sense.SoulstoneExpires()
    local saved = ns.char.soulstoneUntil
    if not saved then
        return nil
    end
    local now = GetTime()
    local expires = now + saved - time()
    -- Over two seconds apart is no rounding: the computer's clock was changed.
    if soulstone.saved ~= saved or math.abs(soulstone.expires - expires) > 2 then
        soulstone.saved, soulstone.expires = saved, expires
    end
    if soulstone.expires <= now then
        ns.char.soulstoneUntil = nil
        return nil
    end
    return soulstone.expires
end

-- True when the spell would be cast instantly right now. Stands in for
-- the Shadow Trance buff while the game hides it.
function Sense.IsInstantCast(key)
    local def = Spells[key]
    if not (def and def.known) then
        return false
    end
    local info = SpellInfo(def.knownId or def.name)
    if not info then
        return false
    end
    return Plain(info.castTime) == 0
end

---------------------------------------------------------------------------
-- Context
---------------------------------------------------------------------------
local function UpdateContext()
    local ctx = Sense.ctx
    ctx.combat = Read(InCombatLockdown) == true or Read(UnitAffectingCombat, "player") == true
    local _, instanceType = Try(IsInInstance)
    ctx.instanceType = Plain(instanceType) or "none"
    ctx.pvp = ctx.instanceType == "pvp" or ctx.instanceType == "arena"
    ctx.dead = Read(UnitIsDeadOrGhost, "player") == true
    ctx.mounted = Read(IsMounted) == true
    ctx.taxi = Read(UnitOnTaxi, "player") == true
    ctx.resting = Read(IsResting) == true
    ctx.grouped = Read(IsInGroup) == true
    ctx.raid = Read(IsInRaid) == true
    ctx.aurasHidden = AurasGenerallyHidden()
    ctx.hasTarget = Read(UnitExists, "target") == true
        and Read(UnitCanAttack, "player", "target") == true
        and Read(UnitIsDead, "target") ~= true
end

local lastPrune = 0

function Sense.Update()
    if needResolve then
        ResolveSpells()
        ns:Fire("AURA_IDS_CHANGED")
    end
    for key in pairs(hiddenCache) do
        hiddenCache[key] = nil
    end
    UpdateContext()
    local now = GetTime()
    if now - lastPrune > 10 then
        lastPrune = now
        PruneTargets()
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function Refresh()
    ns:RequestRefresh()
end

local function OnDeath()
    -- Dying strips every buff, whether or not the game lets us see that.
    for _, entry in pairs(known) do
        entry.present = false
    end
    targets = {}
    ns:RequestRefresh()
end

local function OnTargetChanged()
    targetSession = targetSession + 1
    for key in pairs(targets) do
        if type(key) == "string" and key:sub(1, 7) == "session" then
            targets[key] = nil
        end
    end
    FindTargetPlate()
    ns:RequestRefresh()
end

local function OnPlateAdded(_, unit)
    unit = Plain(unit)
    if not unit then
        return
    end
    targets[unit] = nil
    if not Sense.targetPlate and Read(UnitExists, "target") and not Read(UnitGUID, "target")
        and Read(UnitIsUnit, "target", unit) then
        -- The current target just got a nameplate: carry its record over.
        targets[unit] = targets["session" .. targetSession]
        targets["session" .. targetSession] = nil
        Sense.targetPlate = unit
    end
end

local function OnPlateRemoved(_, unit)
    unit = Plain(unit)
    if not unit then
        return
    end
    if Sense.targetPlate == unit then
        -- Still targeted, only out of sight: keep the record for now.
        targets["session" .. targetSession] = targets[unit]
        Sense.targetPlate = nil
    end
    targets[unit] = nil
end

local function OnPetChanged()
    if Read(UnitExists, "pet") ~= true then
        known.soulLink = nil
    end
    ns:RequestRefresh()
end

function Sense.Start()
    Sense.lastSummon = ns.char.lastSummon
    ResolveSpells()
    ScanBags()
    UpdateContext()

    ns:OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", nil, OnSpellcastSucceeded)
    ns:OnUnit("UNIT_AURA", "player", "target", Refresh)
    ns:OnUnit("UNIT_PET", "player", nil, OnPetChanged)
    ns:OnUnit("UNIT_INVENTORY_CHANGED", "player", nil, Refresh)
    ns:OnUnit("UNIT_HEALTH", "pet", nil, function() ns:Fire("PET_HEALTH") end)
    ns:OnUnit("UNIT_MAXHEALTH", "pet", nil, function() ns:Fire("PET_HEALTH") end)

    ns:On("PLAYER_TARGET_CHANGED", OnTargetChanged)
    ns:On("NAME_PLATE_UNIT_ADDED", OnPlateAdded)
    ns:On("NAME_PLATE_UNIT_REMOVED", OnPlateRemoved)
    ns:On("PLAYER_DEAD", OnDeath)
    ns:On("PLAYER_ALIVE", Refresh)
    ns:On("PLAYER_UNGHOST", Refresh)
    ns:On("PLAYER_REGEN_DISABLED", Refresh)
    ns:On("PLAYER_REGEN_ENABLED", Refresh)
    ns:On("PLAYER_ENTERING_WORLD", function()
        needResolve = true
        ScanBags()
        ns:RequestRefresh()
    end)
    ns:On("ZONE_CHANGED_NEW_AREA", Refresh)
    ns:On("PLAYER_UPDATE_RESTING", Refresh)
    ns:On("PLAYER_MOUNT_DISPLAY_CHANGED", Refresh)
    ns:On("PLAYER_EQUIPMENT_CHANGED", Refresh)
    ns:On("GROUP_ROSTER_UPDATE", Refresh)
    ns:On("ADDON_RESTRICTION_STATE_CHANGED", Refresh)
    ns:On("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", Refresh)
    ns:On("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", Refresh)
    ns:On("SPELLS_CHANGED", function()
        needResolve = true
        ns:RequestRefresh()
    end)
    ns:On("BAG_UPDATE_DELAYED", function()
        ScanBags()
        ns:RequestRefresh()
    end)
end

---------------------------------------------------------------------------
-- Diagnostics (/fw debug)
---------------------------------------------------------------------------
local function Describe(value)
    if value == nil then
        return "n/a"
    end
    return tostring(value)
end

function Sense.Diagnostics()
    local lines = {}
    local function add(text, ...)
        lines[#lines + 1] = text:format(...)
    end
    local _, build, _, interface = Try(GetBuildInfo)
    add("client build %s, interface %s", Describe(Plain(build)), Describe(Plain(interface)))
    local secrets = C_Secrets
    add("secret restrictions in this client: %s", Describe(secrets and Read(secrets.HasSecretRestrictions)))
    add("auras hidden right now: %s", Describe(secrets and Read(secrets.ShouldAurasBeSecret)))
    add("removal check for hidden buffs: %s", removalCheck)
    local logRestricted = C_CombatLog and Read(C_CombatLog.IsCombatLogRestricted)
    add("combat log open to addons right now: %s", logRestricted == nil and "n/a" or tostring(not logRestricted))
    local ctx = Sense.ctx
    add("combat %s, instance %s, grouped %s, target %s (%s)", tostring(ctx.combat), tostring(ctx.instanceType),
        tostring(ctx.grouped), tostring(ctx.hasTarget),
        Read(UnitGUID, "target") and "by GUID" or (Sense.targetPlate and "by nameplate" or "while targeted"))
    add("Soul Shards %d, Healthstones %d, Soulstones %d", Sense.Shards(), Sense.ItemCount("healthstone"),
        Sense.ItemCount("soulstone"))
    return lines
end
