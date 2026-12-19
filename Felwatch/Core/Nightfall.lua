-- Felwatch: is Nightfall up? (Shadow Trance: your next Shadow Bolt is
-- instant.)
--
-- Whenever the game shows your buffs, the buff itself is the answer. In a
-- fight the game can hide them, so four other signs are watched, any one of
-- which will do:
--
--   instant  Shadow Bolt's cast time reads 0. Trusted only once it has been
--            read above 0, so a client that always says 0 cannot fool it.
--   timer    the game is showing Felwatch's Shadow Trance display, which it
--            draws itself while auras are hidden and shows exactly while
--            the buff is up (UI/Engine.lua). Trusted only once it has been
--            seen hidden, and there only while the Shadow Trance tracker is
--            on and the game will say whether it is showing.
--   art      the game's proc art for Shadow Trance, and
--   glow     the glow on Shadow Bolt's button: each counts for up to the
--            buff's 10 seconds, and is gone when you cast Shadow Bolt.
--
-- Which of these Forever gives, and when, is not settled: /fw debug lists
-- the ones seen since login. The four signs follow Warlock Kit's; the code
-- is Felwatch's own.
local _, ns = ...

local IsSecret, Plain, Try = ns.IsSecret, ns.Plain, ns.Try
local Spells = ns.Spells

local Nightfall = {}
ns.Nightfall = Nightfall

local LASTS = 10   -- seconds Shadow Trance lasts
local POLL = 0.1   -- seconds between looks at Shadow Bolt and the timer

local signs = {
    instant = false, boltSeen = false, boltWhy = "not read yet",
    timer = false, timerSeenOff = false, timerWhy = "not read yet",
    art = false, glow = false, untilT = 0,
}
local seen = {}       -- which signs have said "up" since login
local polledAt
local upSince         -- when it was first seen up this time

-- Shadow Bolt's cast time in milliseconds, or nil and why not.
local function BoltCastTime()
    local def = Spells.shadowBolt
    if not (def and def.known and def.knownId) then
        return nil, "no Shadow Bolt known"
    end
    local info = C_Spell and C_Spell.GetSpellInfo and Try(C_Spell.GetSpellInfo, def.knownId)
    if type(info) ~= "table" or IsSecret(info) then
        return nil, "cannot be read"
    end
    local ms = Plain(info.castTime)
    if type(ms) ~= "number" then
        return nil, "hidden by the game"
    end
    return ms
end

local function Poll(now, force)
    if not force and polledAt and now - polledAt < POLL then
        return
    end
    polledAt = now

    local ms, why = BoltCastTime()
    if ms then
        if ms > 0 then
            signs.boltSeen = true
        end
        signs.instant = signs.boltSeen and ms == 0
        if signs.instant then
            signs.boltWhy = "0 ms"
        elseif ms == 0 then
            signs.boltWhy = "0 ms, not trusted until it has read above 0"
        else
            signs.boltWhy = ("%d ms"):format(ms)
        end
    else
        signs.instant, signs.boltWhy = false, why
    end

    local shown = ns.Engine and ns.Engine.Showing and ns.Engine.Showing("shadowTrance")
    if shown == false then
        signs.timerSeenOff = true
    end
    signs.timer = shown == true and signs.timerSeenOff
    if shown == nil then
        signs.timerWhy = "not there (the Shadow Trance tracker is off, or the game will not say)"
    elseif shown and not signs.timerSeenOff then
        signs.timerWhy = "showing, not trusted until it has been seen hidden"
    else
        signs.timerWhy = shown and "showing" or "hidden"
    end
end

-- The buff, when the game shows it: true or false, with when it ends;
-- nil while it is hidden. Felwatch's guesses about a hidden buff do not
-- count here.
local function FromBuff()
    local def = Spells.shadowTrance
    if ns.Sense.Hidden(def) then
        return nil
    end
    local status, expires, _, estimated = ns.Sense.PlayerBuff(def)
    if estimated then
        return nil
    end
    if status == "active" then
        return true, expires and expires > 0 and expires or nil
    elseif status == "missing" then
        return false
    end
    return nil
end

-- Whether Nightfall is up now, what says so, and when it ends (the buff's
-- own end where the game shows it, else 10 seconds from when it was first
-- seen up).
function Nightfall.Up(now, force)
    now = now or GetTime()
    Poll(now, force)
    local up, how, ends
    local buff, buffEnds = FromBuff()
    if buff ~= nil then
        up, how, ends = buff, "the buff", buffEnds
    elseif signs.instant then
        up, how = true, "instant"
    elseif signs.timer then
        up, how = true, "timer"
    elseif signs.art and now < signs.untilT then
        up, how, ends = true, "art", signs.untilT
    elseif signs.glow and now < signs.untilT then
        up, how, ends = true, "glow", signs.untilT
    else
        up = false
    end
    if up then
        upSince = upSince or now
        seen[how] = true
        return true, how, ends or upSince + LASTS
    end
    upSince = nil
    return false
end

-- The words for what said so, for the options and /fw debug.
Nightfall.WORDS = {
    ["the buff"] = "the buff",
    instant = "Shadow Bolt is instant",
    timer = "the game's Shadow Trance timer",
    art = "the game's proc art",
    glow = "Shadow Bolt's glow",
}

---------------------------------------------------------------------------
-- The proc art and the glow come as events
---------------------------------------------------------------------------
local function KeyOf(spellID)
    local id = Plain(spellID)
    return type(id) == "number" and ns.Sense.SpellKey(id) or nil
end

local function OnArt(event, spellID)
    local id = Plain(spellID)
    local show = event == "SPELL_ACTIVATION_OVERLAY_SHOW"
    if KeyOf(spellID) == "shadowTrance" then
        signs.art = show
    elseif not show and id == nil then
        -- A hide that names no spell takes all the proc art away.
        signs.art = false
    else
        return
    end
    if show then
        signs.untilT = GetTime() + LASTS
    end
end

local function OnGlow(event, spellID)
    if KeyOf(spellID) ~= "shadowBolt" then
        return
    end
    local show = event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW"
    signs.glow = show
    if show then
        signs.untilT = GetTime() + LASTS
    end
end

-- Casting Shadow Bolt uses Nightfall up.
local function OnCast(_, unit, _, spellID)
    if Plain(unit) == "player" and KeyOf(spellID) == "shadowBolt" then
        signs.art, signs.glow = false, false
    end
end

function Nightfall.Start()
    ns:On("SPELL_ACTIVATION_OVERLAY_SHOW", OnArt)
    ns:On("SPELL_ACTIVATION_OVERLAY_HIDE", OnArt)
    ns:On("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", OnGlow)
    ns:On("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", OnGlow)
    ns:OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", nil, OnCast)
end

---------------------------------------------------------------------------
-- Diagnostics (/fw debug)
---------------------------------------------------------------------------
function Nightfall.Diagnostics()
    local up, how = Nightfall.Up(GetTime(), true)
    local said = {}
    for _, key in ipairs({ "the buff", "instant", "timer", "art", "glow" }) do
        if seen[key] then
            said[#said + 1] = Nightfall.WORDS[key]
        end
    end
    return ("nightfall: %s; Shadow Bolt's cast time %s; the game's timer %s; seen up by %s since login"):format(
        up and ("up, by " .. Nightfall.WORDS[how]) or "not up",
        signs.boltWhy, signs.timerWhy, #said > 0 and table.concat(said, ", ") or "nothing")
end
