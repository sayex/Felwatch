-- Felwatch: keeps your Soul Shards at or under a number you choose.
--
-- The game lets an addon delete an item only while it handles a click or a
-- key press of yours, and only one item per click or press (DeleteCursorItem,
-- patches 9.0.2 and 9.1.5; Forever runs on that client). So a shard over the
-- limit is not deleted the moment it arrives, but on your next input:
--   - every key press you make out of combat (moving, casting, anything)
--     and every click on the game world deletes one shard over the limit;
--   - so does the key binding (Key Bindings, AddOns, Felwatch);
--   - and so does /fw shards.
-- Shards in ordinary bags go first, then the soul bag's own while you are
-- still over. Only an item the game confirms is a Soul Shard is ever deleted.
--
-- Key presses are seen by a frame that passes every key on to the game. It
-- takes the keyboard only once the game confirms the keys will go on, and
-- it is set up out of combat, the only time the game allows that.
--
-- Should the game turn down a deletion on a key press or click, the shard
-- goes back in its slot and Felwatch stops trying on them with this client
-- build, so it is not turned down every time; the key binding and the
-- command still work. Switching the limit off and on again lets them try
-- once more.
local _, ns = ...

local IsSecret, Plain, Try, Read = ns.IsSecret, ns.Plain, ns.Try, ns.Read

local Shards = {}
ns.Shards = Shards

-- Bag family flag of a bag that only holds Soul Shards.
local SOUL_BAG = 4
-- After a deletion, nothing more is deleted until the bags have caught up,
-- or this many seconds have passed without them saying so.
local SETTLE = 3

local deletedAt
local toldDeleted, toldRefused

-- Sees your key presses and passes every one of them on to the game.
local keys = CreateFrame("Frame", nil, UIParent)
local listening = false     -- key presses (if allowed) and world clicks are watched
local keysOn = false        -- the frame has the keyboard
local keysRefused = false   -- the game would not let it pass keys on; not asked again this session
local worldHooked = false

local function Build()
    local _, build = Try(GetBuildInfo)
    return Plain(build) or "unknown"
end

local function IsSoulBag(bag)
    local container = C_Container
    local _, family = Try(container and container.GetContainerNumFreeSlots, bag)
    family = Plain(family)
    return type(family) == "number" and math.floor(family / SOUL_BAG) % 2 == 1
end

-- The number of shards to keep, or nil while the limit is off.
function Shards.Limit()
    local cfg = ns.cfg
    if not (cfg and cfg.deleteExtraShards) then
        return nil
    end
    return math.max(1, math.floor(tonumber(cfg.keepShards) or ns.defaults.keepShards))
end

-- Every bag slot with a Soul Shard in it, in the order they are given up:
-- ordinary bags first, then soul bags, the last slots of each first. Also
-- returns how many shards there are in all.
function Shards.Scan()
    local container = C_Container
    if not (container and container.GetContainerNumSlots and container.GetContainerItemInfo) then
        return {}, 0
    end
    local loose, kept = {}, {}
    local total = 0
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5
    for bag = 0, lastBag do
        local slots = Read(container.GetContainerNumSlots, bag) or 0
        if slots > 0 then
            local list = IsSoulBag(bag) and kept or loose
            for slot = slots, 1, -1 do
                local info = Try(container.GetContainerItemInfo, bag, slot)
                if type(info) == "table" and not IsSecret(info) and Plain(info.itemID) == ns.SOUL_SHARD then
                    local count = Plain(info.stackCount) or 1
                    total = total + count
                    list[#list + 1] = { bag = bag, slot = slot, count = count, locked = Plain(info.isLocked) == true }
                end
            end
        end
    end
    for _, spot in ipairs(kept) do
        loose[#loose + 1] = spot
    end
    return loose, total
end

-- Shards over the limit right now; 0 while the limit is off.
function Shards.Extra()
    local limit = Shards.Limit()
    if not limit then
        return 0
    end
    local _, total = Shards.Scan()
    return math.max(0, total - limit)
end

local function Settling()
    if deletedAt and GetTime() - deletedAt < SETTLE then
        return true
    end
    deletedAt = nil
    return false
end

local function CursorEmpty()
    return Try(GetCursorInfo) == nil
end

-- Deletes one Soul Shard over the limit. Works only while the game handles
-- a click or a key press. Returns what happened, and how many shards there
-- were before (when the bags were read):
--   "deleted"  one shard is gone
--   "off"      the limit is switched off
--   "under"    no shard is over the limit
--   "busy"     not now: the cursor holds something, or the bags have not
--              caught up with the last deletion yet
--   "refused"  the game would not delete it; it is back in its slot
function Shards.DeleteOne()
    local limit = Shards.Limit()
    if not limit then
        return "off"
    end
    if Settling() or not CursorEmpty() then
        return "busy"
    end
    local spots, total = Shards.Scan()
    if total <= limit then
        return "under", total
    end
    local spot
    for _, candidate in ipairs(spots) do
        if not candidate.locked then
            spot = candidate
            break
        end
    end
    if not spot then
        return "busy", total
    end

    local container = C_Container
    if spot.count > 1 then
        Try(container.SplitContainerItem, spot.bag, spot.slot, 1)
    else
        Try(container.PickupContainerItem, spot.bag, spot.slot)
    end
    -- Only ever delete what the game says is a Soul Shard.
    local kind, itemID = Try(GetCursorInfo)
    if Plain(kind) ~= "item" or Plain(itemID) ~= ns.SOUL_SHARD then
        if kind ~= nil then
            Try(ClearCursor)
        end
        return "busy", total
    end
    Try(DeleteCursorItem)
    if not CursorEmpty() then
        -- Turned down: the shard is still on the cursor. Put it back.
        Try(ClearCursor)
        return "refused", total
    end
    deletedAt = GetTime()
    return "deleted", total
end

-- Whether your key presses and clicks may delete shards: the limit is on
-- and this client build has not turned one down.
function Shards.InputAllowed()
    return Shards.Limit() ~= nil and ns.db.shardInputRefused ~= Build()
end

-- Lets key presses and clicks try again, after the game turned one down.
function Shards.AllowInput()
    ns.db.shardInputRefused = nil
    toldRefused = nil
end

local function TellDeleted(limit)
    if toldDeleted then
        return
    end
    toldDeleted = true
    ns.Print("deleted a Soul Shard over your limit of %d. Each key press or click out of combat deletes "
        .. "one more until you are down to it; |cffffffff/fw|r to change it.", limit)
end

local function TellRefused()
    if toldRefused then
        return
    end
    toldRefused = true
    ns.Print("the game would not let Felwatch delete a Soul Shard on a key press or click, so it is back "
        .. "in your bags. Bind a key to |cffffffffDelete an extra Soul Shard|r (Key Bindings, AddOns) or "
        .. "type |cffffffff/fw shards|r: each press deletes one.")
end

-- A key press, or a click on the game world. Runs on every one of them, so
-- it has to be cheap when there is nothing to do.
local function OnInput()
    if not Shards.InputAllowed() or Read(InCombatLockdown) == true then
        return
    end
    -- The count from the last bag update rules out most presses cheaply; the
    -- bags are read in full only when it says there may be shards to delete.
    local limit = Shards.Limit()
    if ns.Sense.Shards() <= limit then
        return
    end
    local result = Shards.DeleteOne()
    if result == "deleted" then
        TellDeleted(limit)
    elseif result == "refused" then
        ns.db.shardInputRefused = Build()
        TellRefused()
    end
end

local function SafeInput()
    ns.Safe(OnInput)
end

-- Starts seeing key presses and world clicks while the limit is on. Out of
-- combat only: that is when the game lets a frame pass keys on.
local function Listen()
    if listening or not Shards.Limit() or Read(InCombatLockdown) == true then
        return
    end
    listening = true
    if not worldHooked and WorldFrame and WorldFrame.HookScript then
        WorldFrame:HookScript("OnMouseDown", SafeInput)
        worldHooked = true
    end
    if keysRefused then
        return
    end
    -- Keys must always reach the game. Only once the game confirms that they
    -- will does the frame get anything to do with the keyboard.
    if Try(keys.GetPropagateKeyboardInput, keys) ~= true then
        Try(keys.SetPropagateKeyboardInput, keys, true)
        if Try(keys.GetPropagateKeyboardInput, keys) ~= true then
            keysRefused = true
            return
        end
    end
    if not keys:GetScript("OnKeyDown") then
        keys:SetScript("OnKeyDown", SafeInput)
    end
    Try(keys.EnableKeyboard, keys, true)
    keysOn = true
end

-- With the limit off, Felwatch keeps away from the keyboard. The hook on
-- world clicks cannot be taken back; it does nothing while the limit is off.
local function StopListening()
    if keysOn then
        Try(keys.EnableKeyboard, keys, false)
        keysOn = false
    end
    listening = false
end

local function FollowSettings()
    if Shards.Limit() then
        Listen()
    else
        StopListening()
    end
end

-- The key binding and /fw shards: one shard, and a word on what happened.
function Shards.DeleteByHand()
    local result, total = Shards.DeleteOne()
    local limit = Shards.Limit()
    if result == "deleted" then
        local extra = total - 1 - limit
        if extra > 0 then
            ns.Print("deleted a Soul Shard; %d more over your limit of %d.", extra, limit)
        else
            ns.Print("deleted a Soul Shard; you are down to your limit of %d.", limit)
        end
    elseif result == "off" then
        local _, count = Shards.Scan()
        ns.Print("you have %d Soul Shards. Deleting the ones over a limit is off: switch it on in "
            .. "|cffffffff/fw|r, General, Soul Shards.", count)
    elseif result == "under" then
        ns.Print("you have %d Soul Shards, within your limit of %d.", total, limit)
    elseif result == "busy" then
        ns.Print("not just now: empty the cursor, or give your bags a moment, then try again.")
    else
        ns.Print("the game would not let Felwatch delete the Soul Shard; it is back in your bags.")
    end
    return result
end

function Shards.Start()
    ns:On("BAG_UPDATE_DELAYED", function()
        deletedAt = nil
    end)
    ns:On("PLAYER_REGEN_ENABLED", FollowSettings)
    ns:Listen("SETTINGS_CHANGED", FollowSettings)
    FollowSettings()
end

-- Whether key presses are being watched right now.
function Shards.Listening()
    return keysOn
end

function Shards.Diagnostics()
    local limit = Shards.Limit()
    if not limit then
        return "Soul Shard limit: off"
    end
    local input
    if not Shards.InputAllowed() then
        input = "no, the game turned one down on this build"
    elseif keysOn then
        input = "yes"
    elseif keysRefused then
        input = "clicks only, the game would not let a frame pass keys on"
    else
        input = "from the end of combat"
    end
    return ("Soul Shard limit: %d (%d over), deleting on key presses and clicks: %s"):format(limit,
        Shards.Extra(), input)
end

-- The key binding (Bindings.xml).
BINDING_HEADER_FELWATCH = "Felwatch"
BINDING_NAME_FELWATCH_DELETE_SHARD = "Delete an extra Soul Shard"

function Felwatch_DeleteExtraShard()
    if ns.ready then
        Shards.DeleteByHand()
    end
end
