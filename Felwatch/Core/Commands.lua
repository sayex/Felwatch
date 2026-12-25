-- Felwatch: slash commands.
local _, ns = ...

local HELP = {
    "|cffffffff/fw|r  open the options; while open, every frame can be dragged",
    "|cffffffff/fw setup|r  choose which features are on, with samples",
    "|cffffffff/fw unlock|r  show the frames with sample content and drag them",
    "|cffffffff/fw lock|r  lock the frames in place",
    "|cffffffff/fw reset|r  put every frame back where it started",
    "|cffffffff/fw minimap|r  show or hide the minimap button",
    "|cffffffff/fw shards|r  delete one Soul Shard over your limit",
    "|cffffffff/fw debug|r  show what the game lets the addon see right now",
}

local STATUS_WORDS = {
    missing = "|cffff5544missing|r",
    expiring = "|cffffcc33running out|r",
    active = "|cff8eff3factive|r",
    ok = "|cff8eff3fok|r",
    idle = "|cff999999idle|r",
    engine = "|cff8eff3fdrawn by the game|r",
}

-- Prints the state behind the display. This is the first thing to look at
-- when a tracker seems wrong: it shows whether the game is hiding auras
-- and which answers are estimates.
local function PrintDebug()
    ns.Refresh()
    for _, line in ipairs(ns.Sense.Diagnostics()) do
        ns.Print(line)
    end
    ns.Print(ns.Engine.Diagnostics())
    ns.Print(ns.Channel.Diagnostics())
    ns.Print(ns.Nightfall.Diagnostics())
    ns.Print(ns.Shards.Diagnostics())
    ns.Print(ns.Summons.Diagnostics())
    local now = GetTime()
    for _, def in ipairs(ns.TrackerDefs) do
        local state = ns.Trackers.states[def.id]
        local detail = STATUS_WORDS[state.status or ""] or "|cff999999not applicable|r"
        if state.expires and state.expires > now then
            detail = detail .. (", %s left"):format(ns.FormatTime(state.expires - now))
        end
        if state.estimated then
            detail = detail .. " |cff999999(estimate)|r"
        end
        if state.status and not state.show then
            detail = detail .. " |cff999999(not shown)|r"
        end
        ns.Print("  %s: %s", def.title, detail)
    end
end

local function Handle(message)
    local command = (message or ""):lower():match("^%s*(%S*)")
    if not ns.isWarlock then
        ns.Print("this character is not a Warlock, so Felwatch stays out of the way.")
        return
    end
    if command == "" or command == "options" or command == "config" then
        ns.Options.Toggle()
    elseif command == "setup" then
        ns.Setup.Open()
    elseif command == "unlock" or command == "move" then
        ns.SetLocked(false)
        ns.Print("frames unlocked. Drag them, then type |cffffffff/fw lock|r.")
    elseif command == "lock" then
        ns.SetLocked(true)
        ns.Print("frames locked.")
    elseif command == "reset" then
        ns.ResetPositions()
        ns.Print("frame positions reset.")
    elseif command == "minimap" then
        local on = not ns.MinimapButton.IsEnabled()
        ns.MinimapButton.SetEnabled(on)
        ns:Fire("SETTINGS_CHANGED")
        ns.Print(on and "minimap button shown." or "minimap button hidden. |cffffffff/fw minimap|r brings it back.")
    elseif command == "shards" or command == "shard" then
        ns.Shards.DeleteByHand()
    elseif command == "debug" or command == "status" then
        PrintDebug()
    else
        for _, line in ipairs(HELP) do
            ns.Print(line)
        end
    end
end

SLASH_FELWATCH1 = "/felwatch"
SLASH_FELWATCH2 = "/fw"
SlashCmdList.FELWATCH = Handle
