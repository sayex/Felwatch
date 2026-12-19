-- Felwatch: the channel you are casting, its ticks, and where in it a global
-- cooldown can be spent without losing anything.
--
-- A channel is read from the game as it starts: which spell, when it began
-- and when it ends. Its ticks are spread evenly over it. The global cooldown
-- that starting it set off is read too, when the game allows it, and is
-- otherwise taken to be as long as when it was last read (1.5 seconds until
-- then).
--
-- Windows are where in the channel you can spend a global and lose nothing
-- that matters. The display shows them in blue.
--
--   plain   Drain Life, Drain Soul and the rest. Stopping a channel loses
--           the time spent towards its next tick, so the moment to stop is
--           just after a tick. A window opens at each tick once the global
--           cooldown is over. It is best at once and worth less as the next
--           tick nears, so it fades out towards it. None opens before the
--           first tick: stopping there throws the whole cast away.
--
--   Wrack   While Wrack is channelled, your Corruption, Bane of Agony and
--           Siphon Life on its target tick once more halfway between their
--           usual ticks (ns.WrackDots). Those bonus ticks are what Wrack is
--           for, more than its own damage. A window is a stretch with no
--           bonus tick due that is at least a global long: a global spent in
--           it (Life Tap, a DoT, an instant Shadow Bolt) leaves time to start
--           Wrack again before the next bonus tick, so all you give up is
--           some of Wrack's own damage. It runs from the start of the
--           stretch to its point of no return, a global before the next
--           bonus tick, and fades out towards it. After the last bonus tick,
--           with none due just after the channel ends, it runs to the end,
--           fainter: there is nothing left to lose. With none of those DoTs
--           of yours up, Wrack is a plain channel.
--
-- What to cast (Wrack only): each window can be given something to spend
-- it on (Channel.Advise). In order: a DoT of yours that is missing from the
-- target, in the first window left; a DoT that runs out before the next
-- Wrack's global is over, in the last window that opens before it does;
-- and with Nightfall up (Core/Nightfall.lua) an instant Shadow Bolt, in the
-- first window left. A window with nothing in it is for staying in Wrack.
-- When a bonus tick is due so soon after the end that Wrack, cast again as
-- it ends, would miss it, Wrack is to be cast again a moment before the end,
-- giving up its own last tick (c.recast).
local _, ns = ...

local IsSecret, Plain, Try = ns.IsSecret, ns.Plain, ns.Try
local Spells = ns.Spells
local floor, max, min = math.floor, math.max, math.min

local Channel = {}
ns.Channel = Channel

-- The game's spell that stands for the global cooldown.
local GCD_SPELL = 61304
local DEFAULT_GCD = 1.5
-- Shorter than this, a window is no use to anyone.
local MIN_WINDOW = 0.05
-- A bonus tick due less than this after Wrack ends is caught only by
-- casting Wrack again a moment early: in time, reaction and latency.
local RECAST_LEAD = 0.5

local defsByKey = {}
for _, def in ipairs(ns.ChannelDefs) do
    defsByKey[def.key] = def
end
Channel.defs = defsByKey

-- How the last channel was read, for /fw debug.
local report
local lastAdvice

---------------------------------------------------------------------------
-- Working it out
---------------------------------------------------------------------------

-- Wrack's bonus ticks from the DoTs in c.dots, up to `reach`: { t, key,
-- lost }, lost when the DoT has run out by then. Also notes, in c.dotEnds,
-- each DoT that runs out while the channel is still going.
local function BonusTicks(c, reach)
    local list, ends = {}, {}
    for _, dot in ipairs(c.dots) do
        local half = dot.every / 2
        -- The first halfway point after the channel starts.
        local k = max(0, floor((c.start - dot.at - half) / dot.every) + 1)
        local t = dot.at + half + k * dot.every
        while t <= reach do
            if t > c.start then
                list[#list + 1] = { t = t, key = dot.key, lost = t >= dot.ends }
            end
            k = k + 1
            t = dot.at + half + k * dot.every
        end
        if dot.ends > c.start and dot.ends < c.finish then
            ends[#ends + 1] = { t = dot.ends, key = dot.key }
        end
    end
    table.sort(list, function(a, b) return a.t < b.t end)
    c.dotEnds = ends
    return list
end

-- After each tick, once the global is over, fading towards the next tick.
local function PlainWindows(c)
    local windows = {}
    local interval = c.interval
    for k = 1, c.def.ticks - 1 do
        local tick = c.start + k * interval
        if tick >= c.finish - 0.01 then
            break
        end
        local from = max(tick, c.gcdEnd)
        local to = min(tick + interval, c.finish)
        if to - from >= MIN_WINDOW then
            windows[#windows + 1] = { from = from, to = to, strength = 1 - (from - tick) / interval }
        end
    end
    return windows
end

-- The gaps between Wrack's bonus ticks that a global fits in.
local function WrackWindows(c)
    local need = c.gcd
    local times = { c.start }
    local after
    for _, tick in ipairs(c.bonus) do
        if not tick.lost then
            if tick.t < c.finish then
                times[#times + 1] = tick.t
            elseif not after then
                -- The first one due after the channel ends: Wrack has to be
                -- going again by then to catch it.
                after = tick.t
            end
        end
    end
    times[#times + 1] = after or c.finish
    c.after = after
    local windows = {}
    for i = 1, #times - 1 do
        -- Nothing fits while the global from starting Wrack runs.
        local from, nextTick = max(times[i], c.gcdEnd), times[i + 1]
        -- After the last bonus tick, with none due soon after the end,
        -- there is nothing left to catch: a global fits whenever it starts.
        local last = i == #times - 1 and not after
        if last or nextTick - from >= need - 0.001 then
            local to = last and nextTick or min(c.finish, max(from, nextTick - need))
            if to - from >= MIN_WINDOW then
                windows[#windows + 1] = { from = from, to = to, strength = last and 0.5 or 1, flat = last, last = last }
            end
        end
    end
    return windows
end

-- Fills in a channel's ticks, bonus ticks and windows from its timing:
-- c.def, c.start, c.finish (now), c.length (as it began), c.gcdEnd, c.gcd
-- and, for Wrack, c.dots ({ key, every, at, ends } per DoT of yours on its
-- target). Called again when pushback moves the end; c.built counts the
-- builds, so the bar knows to draw it again.
function Channel.Build(c)
    c.built = (c.built or 0) + 1
    c.interval = c.length / c.def.ticks
    c.ticks = {}
    for k = 1, c.def.ticks - 1 do
        local tick = c.start + k * c.interval
        if tick < c.finish - 0.01 then
            c.ticks[#c.ticks + 1] = tick
        end
    end
    c.bonus, c.dotEnds, c.after = {}, {}, nil
    c.wrack = c.def.quickens == true and c.dots ~= nil and #c.dots > 0
    if c.wrack then
        c.bonus = BonusTicks(c, c.finish + c.gcd + 0.001)
        c.windows = WrackWindows(c)
    else
        c.windows = PlainWindows(c)
    end
    return Channel.Advise(c, c.sample and c.start or GetTime())
end

-- What to spend Wrack's windows on, from `now` (see the top of this file):
-- c.advice, a list of { window, key, why } in the order of the windows,
-- with key the spell to cast and why one of "missing", "runs out" and
-- "Nightfall"; c.recast, { t, before } when Wrack is to be cast again a
-- moment before it ends at t, for the bonus tick due at `before`.
-- c.nightfall says whether Nightfall was taken to be up.
function Channel.Advise(c, now)
    c.advice, c.recast, c.nightfall = {}, nil, nil
    if not c.def.quickens then
        return c
    end
    local nightfall = c.sample or (ns.Nightfall.Up(now, true) and true or false)
    c.nightfall = nightfall

    local free, taken = {}, {}
    for _, window in ipairs(c.windows) do
        if window.to > now then
            free[#free + 1] = window
        end
    end
    local function First()
        for _, window in ipairs(free) do
            if not taken[window] then
                return window
            end
        end
        return nil
    end
    local function LastBefore(t)
        local best
        for _, window in ipairs(free) do
            if not taken[window] and window.from < t then
                best = window
            end
        end
        return best
    end
    local function Give(window, key, why)
        if window then
            taken[window] = true
            c.advice[#c.advice + 1] = { window = window, key = key, why = why }
        end
    end

    for _, key in ipairs(c.missingDots or {}) do
        Give(First(), key, "missing")
    end
    local running = {}
    for _, dot in ipairs(c.dots or {}) do
        if dot.ends < c.finish + c.gcd then
            running[#running + 1] = dot
        end
    end
    table.sort(running, function(a, b) return a.ends < b.ends end)
    for _, dot in ipairs(running) do
        Give(LastBefore(dot.ends) or First(), dot.key, "runs out")
    end
    if nightfall then
        Give(First(), "shadowBolt", "Nightfall")
    end
    table.sort(c.advice, function(a, b) return a.window.from < b.window.from end)

    -- Using the last window means casting Wrack again before that tick
    -- anyway.
    local last = c.windows[#c.windows]
    if c.after and c.after - c.finish < RECAST_LEAD and not (last and taken[last]) then
        c.recast = { t = c.finish, before = c.after }
    end

    if not c.sample then
        local names = {}
        for _, item in ipairs(c.advice) do
            names[#names + 1] = (Spells[item.key].name or Spells[item.key].en) .. " (" .. item.why .. ")"
        end
        if c.recast then
            names[#names + 1] = "Wrack again a moment early"
        end
        lastAdvice = #names > 0 and table.concat(names, ", then ") or "nothing"
    end
    return c
end

-- The window open at time t, if any.
function Channel.WindowAt(c, t)
    for _, window in ipairs(c.windows) do
        if t >= window.from and t <= window.to then
            return window
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------

-- name, icon, start, finish and spell ID of the player's channel, each nil
-- where the game hides it.
local function ReadChannel()
    if not UnitChannelInfo then
        return nil
    end
    local ok, name, _, icon, startMs, endMs, _, _, spellID = pcall(UnitChannelInfo, "player")
    if not ok then
        return nil
    end
    startMs, endMs = Plain(startMs), Plain(endMs)
    local start, finish
    if type(startMs) == "number" and type(endMs) == "number" and endMs > startMs then
        start, finish = startMs / 1000, endMs / 1000
    end
    return Plain(name), Plain(icon), start, finish, Plain(spellID)
end

-- When the global cooldown that came with the channel ends, and where that
-- came from.
local function ReadGCD(start)
    local info = C_Spell and Try(C_Spell.GetSpellCooldown, GCD_SPELL)
    if type(info) == "table" and not IsSecret(info) then
        local began, length = Plain(info.startTime), Plain(info.duration)
        if type(began) == "number" and type(length) == "number" and length > 0 and length <= 3
            and math.abs(began - start) < 1 then
            Channel.gcdLength = length
            return began + length, length, "read from the game"
        end
    end
    if Channel.gcdLength then
        return start + Channel.gcdLength, Channel.gcdLength, "as last read"
    end
    return start + DEFAULT_GCD, DEFAULT_GCD, "assumed"
end

-- Whether another spell of yours that shares def's slot (a target holds
-- one Bane of yours) is on the target.
local function SlotTaken(def)
    if not def.slot then
        return false
    end
    for _, other in pairs(Spells) do
        if other ~= def and other.slot == def.slot and other.known
            and ns.Sense.TargetDebuff(other) == "active" then
            return true
        end
    end
    return false
end

-- Your Corruption, Bane of Agony and Siphon Life on the target, with when
-- their ticks count from; and the ones you know that are not on it, for
-- the advice (not Bane of Agony while another Bane of yours is). Felwatch's
-- own record serves where the game hides the target's auras.
local function ReadDots()
    local dots, missing = {}, {}
    local enemy = ns.Read(UnitExists, "target") == true and ns.Read(UnitCanAttack, "player", "target") == true
    for _, entry in ipairs(ns.WrackDots) do
        local def = Spells[entry.key]
        local status, expires, duration = ns.Sense.TargetDebuff(def)
        if status == "active" and type(expires) == "number" and expires > 0
            and type(duration) == "number" and duration > 0 then
            dots[#dots + 1] = { key = entry.key, every = entry.every, at = expires - duration, ends = expires }
        elseif status == "missing" and enemy and def.known and not SlotTaken(def) then
            missing[#missing + 1] = entry.key
        end
    end
    return dots, missing
end

local function Changed()
    ns:Fire("CHANNEL_CHANGED")
end

-- Which of the channels you know is being cast, asked spell by spell: the
-- game answers that even while it hides the channel's own details.
local function AskWhich()
    if not (C_Spell and C_Spell.IsCurrentSpell) then
        return nil
    end
    for _, def in ipairs(ns.ChannelDefs) do
        local id = Spells[def.key].knownId
        if id and ns.Read(C_Spell.IsCurrentSpell, id) == true then
            return def.key
        end
    end
    return nil
end

local function OnStart(_, unit, _, spellID)
    if Plain(unit) ~= "player" then
        return
    end
    local name, icon, start, finish, infoId = ReadChannel()
    local id = Plain(spellID) or infoId
    local key = ns.Sense.SpellKey(id, name)
    if not (key and defsByKey[key]) and not id and not name then
        key = AskWhich()
    end
    local def = key and defsByKey[key]
    if not def then
        Channel.current = nil
        report = { name = name or "a hidden spell", tracked = false }
        Changed()
        return
    end
    local timesFrom = "read from the game"
    if not start then
        start = GetTime()
        finish = start + def.seconds
        timesFrom = "estimated"
    end
    local c = { def = def, key = key, start = start, finish = finish, length = finish - start }
    c.name = name or Spells[key].name or Spells[key].en
    c.icon = icon or Spells[key].icon
    local gcdFrom
    c.gcdEnd, c.gcd, gcdFrom = ReadGCD(start)
    if def.quickens then
        c.dots, c.missingDots = ReadDots()
    end
    Channel.Build(c)
    Channel.current = c
    report = {
        name = c.name, tracked = true, timesFrom = timesFrom, gcdFrom = gcdFrom, gcd = c.gcd,
        dots = c.dots and #c.dots or nil, windows = #c.windows, length = c.length,
    }
    Changed()
end

-- Pushback: the game moves the end of the channel closer.
local function OnUpdate(_, unit)
    local c = Channel.current
    if Plain(unit) ~= "player" or not c then
        return
    end
    local _, _, _, finish = ReadChannel()
    if finish and math.abs(finish - c.finish) > 0.001 then
        c.finish = finish
        Channel.Build(c)
        report.pushed = (report.pushed or 0) + 1
        Changed()
    end
end

local function Clear()
    if Channel.current then
        Channel.current = nil
        Changed()
    end
end

local function OnStop(_, unit)
    if Plain(unit) == "player" then
        Clear()
    end
end

-- While Wrack runs: Nightfall can come up part of the way through (from a
-- DoT's tick), and the advice follows it. The bar calls this as it draws.
local polledAt
function Channel.Poll(now)
    local c = Channel.current
    if not (c and c.def.quickens) or (polledAt and now - polledAt < 0.1 and now >= polledAt) then
        return
    end
    polledAt = now
    local up = ns.Nightfall.Up(now) and true or false
    if up ~= c.nightfall then
        Channel.Advise(c, now)
        c.built = c.built + 1
        Changed()
    end
end

function Channel.Start()
    ns:OnUnit("UNIT_SPELLCAST_CHANNEL_START", "player", nil, OnStart)
    ns:OnUnit("UNIT_SPELLCAST_CHANNEL_UPDATE", "player", nil, OnUpdate)
    ns:OnUnit("UNIT_SPELLCAST_CHANNEL_STOP", "player", nil, OnStop)
    -- Death or a loading screen can end a channel without a word.
    ns:On("PLAYER_DEAD", Clear)
    ns:On("PLAYER_ENTERING_WORLD", Clear)
end

---------------------------------------------------------------------------
-- Samples, for the preview while the frames are being arranged: a Wrack
-- with Corruption ticking on the target, a Bane of Agony that runs out
-- part of the way through and Nightfall up, then a Drain Life.
---------------------------------------------------------------------------
local SAMPLES = { "wrack", "drainLife" }
Channel.sampleCount = #SAMPLES

function Channel.Sample(index, start)
    local key = SAMPLES[(index - 1) % #SAMPLES + 1]
    local def = defsByKey[key]
    local spell = Spells[key]
    local c = {
        def = def, key = key, start = start, finish = start + def.seconds, length = def.seconds,
        gcdEnd = start + DEFAULT_GCD, gcd = DEFAULT_GCD, sample = true,
        name = spell.name or spell.en, icon = spell.icon,
    }
    if def.quickens then
        c.dots = {
            { key = "corruption", every = 3, at = start - 1, ends = start + 17 },
            { key = "baneAgony", every = 2, at = start - 22.8, ends = start + 1.2 },
        }
    end
    return Channel.Build(c)
end

---------------------------------------------------------------------------
-- Diagnostics (/fw debug)
---------------------------------------------------------------------------
function Channel.Diagnostics()
    if not report then
        return "channel bar: no channel seen since login"
    end
    if not report.tracked then
        return ("channel bar: last channel (%s) is not one it follows"):format(report.name)
    end
    local text = ("channel bar: last channel %s, %.1f s, times %s, global %.2f s %s, %d window(s)"):format(
        report.name, report.length, report.timesFrom, report.gcd, report.gcdFrom, report.windows)
    if report.dots then
        text = text .. (", %d DoT(s) of yours under it"):format(report.dots)
    end
    if report.pushed then
        text = text .. (", pushed back %d time(s)"):format(report.pushed)
    end
    if lastAdvice and report.dots then
        text = text .. ", what to cast: " .. lastAdvice
    end
    return text
end
