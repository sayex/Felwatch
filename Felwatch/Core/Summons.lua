-- Felwatch: who in your group is asking for a summon.
--
-- Someone types 123 in party or raid chat and goes on a list, in the order
-- they asked. UI/SummonList.lua shows the list; a click on a name targets
-- that person and casts Ritual of Summoning. They leave the list when:
--   - your Ritual of Summoning on them goes off, from the list or from your
--     own action bar. A cast that is interrupted or refused keeps them on it;
--   - a summon by anyone else reaches them, and the game asks them to accept;
--   - they have made it to you by themselves;
--   - you take them off, one at a time or all at once;
--   - they leave the group.
--
-- People are told apart by their GUID. Their place in the group (party2,
-- raid17) is looked up at the moment of the click, because it changes as
-- people come and go. The macro names that place rather than the person:
-- names on Forever can have a surname, so they are not a single word.
--
-- During a boss fight and in PvP the game can hide chat from addons. A
-- message Felwatch cannot read is passed over.
local _, ns = ...

local Plain, Try, Read, IsSecret = ns.Plain, ns.Try, ns.Read, ns.IsSecret

local Summons = { queue = {} }
ns.Summons = Summons

local SPELL = "ritualOfSummoning"
-- 123 at the start of a message, as a number of its own: "123", "123 pls"
-- and "+123!" count; "1234", "123g" and "type 123 for a summon" do not.
local REQUEST = "^[%s%p]*123%f[%W]"

-- Enum.SummonStatus.Pending: the game is asking them to accept a summon.
local PENDING = 1
-- Seconds someone has to be near you to count as arrived, rather than as
-- flying past.
local ARRIVED = 3

local aimed            -- GUID of whoever the summon being cast is for
local castBegun = false -- it has a cast time, and that has started

local function Changed()
    ns:Fire("SUMMONS_CHANGED")
end

-- Whether 123 puts people on the list: it is switched on, and this Warlock
-- has learned the ritual.
function Summons.Active()
    return ns.cfg.summons.enabled and ns.Sense.IsKnown(SPELL)
end

function Summons.IsRequest(text)
    return type(text) == "string" and text:find(REQUEST) ~= nil
end

---------------------------------------------------------------------------
-- The group
---------------------------------------------------------------------------
-- The prefix of its units, and how many there can be. You are one of the
-- raid units, but not one of the party units.
local function GroupUnits()
    if Read(IsInRaid) == true then
        return "raid", 40
    end
    return "party", 4
end

-- The unit a group member is right now, or nil.
function Summons.UnitFor(guid)
    local prefix, count = GroupUnits()
    for index = 1, count do
        local unit = prefix .. index
        if Read(UnitGUID, unit) == guid then
            return unit
        end
    end
    return nil
end

-- A group member's name, surname included, and class.
local function Describe(unit)
    local first, last = Try(UnitName, unit)
    first, last = Plain(first), Plain(last)
    if first and last and last ~= "" then
        first = first .. " " .. last
    end
    local _, class = Try(UnitClass, unit)
    return first, Plain(class)
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
local function Find(guid)
    for index, entry in ipairs(Summons.queue) do
        if entry.guid == guid then
            return index
        end
    end
    return nil
end

local function Add(guid, sender)
    if Find(guid) then
        return
    end
    local unit = Summons.UnitFor(guid)
    local name, class
    if unit then
        name, class = Describe(unit)
    end
    table.insert(Summons.queue, { guid = guid, name = name or sender or "?", class = class })
    Changed()
end

function Summons.Remove(guid)
    local index = Find(guid)
    if index then
        table.remove(Summons.queue, index)
        Changed()
    end
end

function Summons.Clear()
    if #Summons.queue > 0 then
        Summons.queue = {}
        Changed()
    end
end

local function OnChat(_, text, sender, ...)
    if not Summons.Active() or not Summons.IsRequest(Plain(text)) then
        return
    end
    -- The sender's GUID is the event's twelfth value.
    local guid = Plain((select(10, ...)))
    if type(guid) ~= "string" or guid == "" or guid == Read(UnitGUID, "player") then
        return
    end
    Add(guid, Plain(sender))
end

-- Whoever left the group cannot be summoned any more. While part of the
-- group cannot be read, as when it has only just formed, nobody is dropped.
local function OnRoster()
    if #Summons.queue == 0 then
        return
    end
    if Read(IsInGroup) == false then
        Summons.Clear()
        return
    end
    local present, found = {}, 0
    local prefix, count = GroupUnits()
    for index = 1, count do
        local guid = Read(UnitGUID, prefix .. index)
        if guid then
            present[guid] = true
            found = found + 1
        end
    end
    local members = Read(GetNumGroupMembers) or 0
    if found == 0 or found < members - (prefix == "party" and 1 or 0) then
        return
    end
    for index = #Summons.queue, 1, -1 do
        local guid = Summons.queue[index].guid
        if not present[guid] then
            Summons.Remove(guid)
        end
    end
end

-- Whether a group member is near you: within some 40 yards. In instances the
-- game can hide that from addons; there it goes by whether they are in view,
-- which is some 100 yards and never someone outside.
local function IsNear(unit)
    local inRange, checked = Try(UnitInRange, unit)
    if IsSecret(inRange) or IsSecret(checked) then
        return Read(UnitIsVisible, unit) == true
    end
    return checked == true and inRange == true
end

-- Runs with the refresh loop: takes off whoever has come to you.
function Summons.Update()
    if #Summons.queue == 0 then
        return
    end
    local now = GetTime()
    for index = #Summons.queue, 1, -1 do
        local entry = Summons.queue[index]
        local unit = Summons.UnitFor(entry.guid)
        if not (unit and IsNear(unit)) then
            entry.nearSince = nil
        elseif not entry.nearSince then
            entry.nearSince = now
        elseif now - entry.nearSince >= ARRIVED then
            Summons.Remove(entry.guid)
        end
    end
end

---------------------------------------------------------------------------
-- Summoning
---------------------------------------------------------------------------
-- What a click on someone's name runs, or nil when they cannot be found in
-- the group. The game runs it for the click; an addon may not do so itself.
function Summons.Macro(guid)
    local unit = Summons.UnitFor(guid)
    local spell = ns.Spells[SPELL].name
    if not (unit and spell) then
        return nil
    end
    return ("/target [@%s]\n/cast %s"):format(unit, spell)
end

-- A click on the list is about to summon this person.
function Summons.Aim(guid)
    aimed = guid
end

-- By its ID rather than its name: lending a hand at another Warlock's portal
-- may well go by the same name.
local function IsSummon(spellID)
    spellID = Plain(spellID)
    return spellID ~= nil and spellID == ns.Spells[SPELL].knownId
end

-- The summon is for your target as the cast begins; you may well target
-- something else before it is done.
local function AimAtTarget()
    aimed = Read(UnitGUID, "target") or aimed
end

local function OnCastStart(_, _, _, spellID)
    if IsSummon(spellID) then
        AimAtTarget()
        castBegun = true
    end
end

local function OnCastDone(_, _, _, spellID)
    if not IsSummon(spellID) then
        return
    end
    if not castBegun then
        AimAtTarget()
    end
    local guid = aimed
    aimed, castBegun = nil, false
    if guid then
        Summons.Remove(guid)
    end
end

-- A summon has reached someone, whichever Warlock it came from. Only a
-- waiting one counts: the game goes on reporting an answered summon for a
-- while, and whoever declined may well have asked again since.
local function OnIncomingSummon(_, unit)
    unit = Plain(unit)
    if not unit or #Summons.queue == 0 then
        return
    end
    local status = C_IncomingSummon and Read(C_IncomingSummon.IncomingSummonStatus, unit)
    local guid = status == PENDING and Read(UnitGUID, unit)
    if guid then
        Summons.Remove(guid)
    end
end

---------------------------------------------------------------------------
function Summons.Start()
    for _, event in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }) do
        ns:On(event, OnChat)
    end
    ns:On("GROUP_ROSTER_UPDATE", OnRoster)
    ns:On("INCOMING_SUMMON_CHANGED", OnIncomingSummon)
    ns:OnUnit("UNIT_SPELLCAST_START", "player", nil, OnCastStart)
    ns:OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", nil, OnCastDone)
    ns:Listen("SETTINGS_CHANGED", function()
        if not ns.cfg.summons.enabled then
            Summons.Clear()
        end
    end)
end

function Summons.Diagnostics()
    if not ns.cfg.summons.enabled then
        return "Summons: off"
    elseif not ns.Sense.IsKnown(SPELL) then
        return "Summons: waiting until you learn Ritual of Summoning"
    end
    return ("Summons: listening for 123 in party and raid chat, %d waiting"):format(#Summons.queue)
end
