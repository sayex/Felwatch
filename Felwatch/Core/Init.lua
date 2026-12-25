-- Felwatch: namespace, secret-value helpers, events and the refresh loop.
local ADDON, ns = ...

ns.name = ADDON
ns.title = "Felwatch"
ns.version = "0.8.0"
ns.ready = false

---------------------------------------------------------------------------
-- Secret values
--
-- WoW: Forever runs on the modern client, so the combat addon restrictions
-- apply: while they are active the game hands addons "secret" values that
-- may be stored and passed around but never compared, tested or indexed.
-- Everything that comes back from the game goes through these helpers first.
---------------------------------------------------------------------------
local issecretvalue = issecretvalue

local function IsSecret(v)
    if issecretvalue then
        return issecretvalue(v)
    end
    return false
end

-- The value when addon code may read it, nil when the game hides it.
local function Plain(v)
    if IsSecret(v) then
        return nil
    end
    return v
end

-- Calls a game function that may be missing on this client, or may raise
-- while addon restrictions are active. Returns nothing on failure.
local function Try(fn, ...)
    if not fn then
        return nil
    end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if not ok then
        return nil
    end
    return a, b, c, d, e
end

-- First return value of a game function, only when it is readable.
local function Read(fn, ...)
    return Plain((Try(fn, ...)))
end

ns.IsSecret = IsSecret
ns.Plain = Plain
ns.Try = Try
ns.Read = Read

---------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------
local PREFIX = "|cff8eff3fFel|r|cffffffffwatch|r: "

function ns.Print(msg, ...)
    if select("#", ...) > 0 then
        msg = msg:format(...)
    end
    local frame = DEFAULT_CHAT_FRAME
    if frame and frame.AddMessage then
        frame:AddMessage(PREFIX .. msg)
    elseif print then
        print(PREFIX .. msg)
    end
end

-- Reports an error once per distinct message, so a fault in the refresh loop
-- cannot flood the error handler every frame.
local reported = {}

function ns.Report(err)
    err = tostring(err)
    if reported[err] then
        return
    end
    reported[err] = true
    local handler = geterrorhandler and geterrorhandler()
    if handler then
        handler(err)
    else
        ns.Print("|cffff5555error|r %s", err)
    end
end

function ns.Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        ns.Report(err)
    end
    return ok
end

---------------------------------------------------------------------------
-- Game events
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local unitFrame = CreateFrame("Frame")
local handlers = {}

local function Dispatch(_, event, ...)
    local list = handlers[event]
    if not list then
        return
    end
    for i = 1, #list do
        ns.Safe(list[i], event, ...)
    end
end

eventFrame:SetScript("OnEvent", Dispatch)
unitFrame:SetScript("OnEvent", Dispatch)

local function AddHandler(event, fn)
    local list = handlers[event]
    local isNew = not list
    if isNew then
        list = {}
        handlers[event] = list
    end
    list[#list + 1] = fn
    return isNew
end

-- Registering an event this client does not have raises, hence the pcall.
function ns:On(event, fn)
    if AddHandler(event, fn) then
        pcall(eventFrame.RegisterEvent, eventFrame, event)
    end
end

-- Unit events, delivered only for the listed units.
function ns:OnUnit(event, unit1, unit2, fn)
    if AddHandler(event, fn) then
        if unitFrame.RegisterUnitEvent then
            if unit2 then
                pcall(unitFrame.RegisterUnitEvent, unitFrame, event, unit1, unit2)
            else
                pcall(unitFrame.RegisterUnitEvent, unitFrame, event, unit1)
            end
        else
            pcall(unitFrame.RegisterEvent, unitFrame, event)
        end
    end
end

---------------------------------------------------------------------------
-- Internal messages
---------------------------------------------------------------------------
local listeners = {}

function ns:Listen(message, fn)
    local list = listeners[message]
    if not list then
        list = {}
        listeners[message] = list
    end
    list[#list + 1] = fn
end

function ns:Fire(message, ...)
    local list = listeners[message]
    if not list then
        return
    end
    for i = 1, #list do
        ns.Safe(list[i], ...)
    end
end

---------------------------------------------------------------------------
-- Refresh loop
--
-- Events only mark the state dirty; the work happens at most once every
-- MIN_INTERVAL seconds. A slow heartbeat catches everything that has no
-- event of its own, such as an estimated timer running out.
---------------------------------------------------------------------------
local MIN_INTERVAL = 0.1
local HEARTBEAT = 0.5

local dirty = true
local sinceRefresh = 0
local sinceBeat = 0

function ns:RequestRefresh()
    dirty = true
end

local loopFrame = CreateFrame("Frame")
loopFrame:SetScript("OnUpdate", function(_, elapsed)
    sinceRefresh = sinceRefresh + elapsed
    sinceBeat = sinceBeat + elapsed
    if sinceBeat >= HEARTBEAT then
        sinceBeat = 0
        dirty = true
    end
    if dirty and sinceRefresh >= MIN_INTERVAL then
        dirty = false
        sinceRefresh = 0
        if ns.ready then
            ns.Safe(ns.Refresh)
        end
    end
end)

-- Runs the whole pipeline: read the game, evaluate the trackers, draw.
function ns.Refresh()
    ns.Sense.Update()
    ns.Trackers.Evaluate()
    ns.Summons.Update()
    ns.UI.Update()
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
local function PlayerIsWarlock()
    local _, class = UnitClass("player")
    return Plain(class) == "WARLOCK"
end

ns:On("PLAYER_LOGIN", function()
    ns.isWarlock = PlayerIsWarlock()
    ns.InitDatabase()
    if not ns.isWarlock then
        return
    end
    ns.Sense.Start()
    ns.Nightfall.Start()
    ns.Channel.Start()
    ns.Shards.Start()
    ns.Summons.Start()
    ns.UI.Start()
    ns.ready = true
    ns.Setup.MaybeStart()
    ns:RequestRefresh()
end)
