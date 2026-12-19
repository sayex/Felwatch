-- Felwatch: displays drawn by the game itself, for when auras are hidden.
--
-- In combat, in battlegrounds and in instances the game hides aura data
-- from addons, so Felwatch cannot tell whether Demon Armor is up or
-- Corruption has run out. The game can still show it: the client ships an
-- aura container (Blizzard_AuraContainer, CustomAuraContainerTemplate)
-- that an addon sets up with a unit, a filter and a list of spell IDs.
-- The game then fills it in and shows or hides it on its own, without the
-- addon ever learning the answer.
--
-- Two building blocks are used here:
--   found    an aura slot. Its button is visible exactly while the aura
--            is present, and the game writes the icon, the swipe, the bar
--            and the time into regions the addon hands over.
--   missing  an aura group of at most one invisible button. The game
--            sizes the container to 1 pixel while the aura is absent and
--            to the button's width while it is present. A clipping frame
--            hung between the container's right edge and the far side is
--            therefore full size while the aura is absent and has no
--            width while it is present. Whatever is drawn inside it shows
--            only while the aura is missing.
--
-- The approach, including the layout trick for "missing", is taken from
-- EverAuras by Hackblarvest (https://github.com/Hackblarvest/EverAuras,
-- GPL-2.0), which proved it in game. The code below is Felwatch's own.
local _, ns = ...

local Sense = ns.Sense
local Spells = ns.Spells
local Widget = ns.Widget

local Engine = { views = {} }
ns.Engine = Engine

local CONTAINER = "CustomAuraContainerTemplate"
local NO_LAYOUT_SCRIPTS = "DisableUntrustedLayoutScriptsTemplate"

-- Which trackers the game can draw, and how.
local SPECS = {
    armor = { unit = "player", filter = "HELPFUL", missing = true },
    soulLink = { unit = "player", filter = "HELPFUL", missing = true },
    debuff = { unit = "target", filter = "HARMFUL|PLAYER", found = true, missing = true },
    proc = { unit = "player", filter = "HELPFUL", found = true },
}

function Engine.Spec(def)
    return SPECS[def.kind]
end

---------------------------------------------------------------------------
-- Availability
---------------------------------------------------------------------------
local available
local unavailableReason = "not checked yet"

-- True when this client has the aura container and lets addons use it.
function Engine.Available()
    if available == nil then
        local ok, container = pcall(CreateFrame, "AuraContainer", nil, UIParent, CONTAINER)
        if not ok then
            available, unavailableReason = false, "this client has no aura container"
        elseif type(container.AddAuraSlot) ~= "function" or type(container.AddAuraGroup) ~= "function" then
            available, unavailableReason = false, "the aura container lacks slots or groups"
        else
            available = true
            container:Hide()
        end
    end
    return available
end

---------------------------------------------------------------------------
-- Building one view
---------------------------------------------------------------------------
local function FirstKnown(keys)
    for _, key in ipairs(keys) do
        if Spells[key].known then
            return Spells[key]
        end
    end
    return Spells[keys[1]]
end

local function Quiet(button)
    -- Click-through, like every other Felwatch frame.
    pcall(button.SetMouseClickEnabled, button, false)
    pcall(button.EnableMouseMotion, button, false)
end

-- Hands the widget's regions to the game. From here on the game owns
-- their contents; the addon must not write to them again.
local function Bind(button, widget, cfg, def)
    button:SetIcon(widget.icon)
    if widget.linear then
        if widget.style == "bars" then
            button:SetDurationBar(widget.bar, {})
        end
        -- A tracker the user has reworded keeps their words: the name is
        -- not handed over, so the game does not write the spell's over it.
        if not ns.Phrase(def.id) then
            button:SetSpellName(widget.label)
        end
        if cfg.timers then
            button:SetDurationText(widget.value, nil)
        end
    elseif cfg.timers then
        button:SetDurationCooldown(widget.cooldown)
        button:SetDurationText(widget.center, nil)
    end
    -- The entrance animation is played by the game when the aura arrives.
    pcall(button.AddAuraShownAnimation, button, widget.pop)
end

local function NewWidget(parent, anchorTo, cfg, state)
    local widget = Widget.New(parent)
    widget:Layout(cfg)
    widget.frame:ClearAllPoints()
    widget.frame:SetPoint("TOPLEFT", anchorTo, "TOPLEFT", 0, 0)
    widget.frame:Show()
    widget:Apply(state)
    return widget
end

local function Build(view, anchor, slot, def, cfg, ids)
    local spec = SPECS[def.kind]
    local preferred = FirstKnown(def.spells)
    local single = #def.spells == 1
    local linear = cfg.style == "bars" or cfg.style == "text"
    local width = linear and cfg.width or cfg.size
    local height = linear and cfg.size or (cfg.size + (cfg.labels and 13 or 0))
    -- Room around the icon for the glow, which the clip would cut off.
    local margin = linear and 0 or math.ceil(cfg.size * 0.4)

    local region = CreateFrame("Frame", nil, anchor)
    region:SetAllPoints(slot)
    region:Hide()
    view.region = region

    -- Everything that hangs on the container must refuse layout scripts,
    -- and has to be created that way: it cannot be changed afterwards.
    local host = CreateFrame("Frame", nil, region, NO_LAYOUT_SCRIPTS)
    host:SetAllPoints(region)
    local container = CreateFrame("AuraContainer", nil, host, CONTAINER)
    -- One corner only: the game sets the size, and nothing here reads it.
    container:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    container:SetUnit(spec.unit)
    local filters = { includeSpellIDs = ids }

    if spec.found then
        container:AddAuraSlot("found", spec.filter, {
            candidateFilters = filters,
            initializeFrame = function(button)
                view.found = button
                button:ClearAllPoints()
                button:SetAllPoints(host)
                Quiet(button)
                local widget = NewWidget(button, host, cfg, {
                    def = def, status = "active", icon = preferred.icon,
                    label = single and preferred.name or def.title,
                })
                Bind(button, widget, cfg, def)
            end,
        })
    end

    if spec.missing then
        local elementWidth = width + 1 + 2 * margin
        container:AddAuraGroup("missing", spec.filter, {
            candidateFilters = filters,
            maxFrameCount = 1,
            layout = { elementWidth = elementWidth, elementHeight = height },
            initializeFrame = function(button)
                button:SetSize(elementWidth, height)
                Quiet(button)
            end,
        })
        local clip = CreateFrame("Frame", nil, host, NO_LAYOUT_SCRIPTS)
        clip:SetClipsChildren(true)
        clip:SetPoint("TOPLEFT", container, "TOPRIGHT", -1 - margin, margin)
        clip:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", margin, -margin)
        NewWidget(clip, host, cfg, {
            def = def, status = "missing", icon = preferred.icon,
            label = single and preferred.name or def.title, text = "Missing",
        })
    end
end

local function Signature(def, cfg, idKey)
    return table.concat({
        cfg.style, cfg.size, cfg.width, tostring(cfg.labels), tostring(cfg.timers), ns.cfg.theme,
        tostring(cfg.textIcons), ns.Phrase(def.id) or "", FirstKnown(def.spells).key, idKey,
    }, ";")
end

-- Makes sure the view for one tracker exists and matches the current
-- settings. Built ahead of time, out of combat, and kept hidden until the
-- game starts hiding auras. A view that no longer matches is set aside and
-- built again; frames cannot be destroyed, and this happens rarely.
function Engine.Prepare(anchor, slot, def, cfg)
    if not SPECS[def.kind] or not Engine.Available() then
        return
    end
    local ids, idKey = Sense.AuraIds(def.spells)
    local signature = Signature(def, cfg, idKey)
    local view = Engine.views[def.id]
    if view and view.signature == signature then
        return
    end
    local wasShown = view and view.shown
    if view and view.region then
        view.region:Hide()
    end
    view = { signature = signature, shown = false }
    Engine.views[def.id] = view
    if next(ids) == nil then
        view.broken, view.reason = true, "no spell IDs known for it yet"
        return
    end
    local ok, err = pcall(Build, view, anchor, slot, def, cfg, ids)
    if not ok then
        view.broken, view.reason = true, tostring(err)
        if view.region then
            view.region:Hide()
        end
    elseif wasShown then
        Engine.Show(def.id)
    end
end

-- True when the game can draw this tracker right now.
function Engine.Ready(id)
    local view = Engine.views[id]
    return view ~= nil and not view.broken
end

-- Whether the game is showing this tracker's aura as present: true or
-- false, or nil where there is no such display or the game will not say.
-- (For Nightfall, Core/Nightfall.lua.)
function Engine.Showing(id)
    local view = Engine.views[id]
    local button = view and not view.broken and view.found
    if not button then
        return nil
    end
    local ok, shown = pcall(button.IsShown, button)
    if ok and not ns.IsSecret(shown) and type(shown) == "boolean" then
        return shown
    end
    return nil
end

function Engine.Show(id)
    local view = Engine.views[id]
    if view and not view.broken and not view.shown then
        view.shown = true
        view.region:Show()
    end
end

function Engine.Hide(id)
    local view = Engine.views[id]
    if view and view.shown then
        view.shown = false
        view.region:Hide()
    end
end

---------------------------------------------------------------------------
-- Diagnostics (/fw debug)
---------------------------------------------------------------------------
function Engine.Diagnostics()
    if not Engine.Available() then
        return "game-drawn displays: unavailable (" .. unavailableReason .. ")"
    end
    local ready, broken = 0, {}
    for id, view in pairs(Engine.views) do
        if view.broken then
            broken[#broken + 1] = id .. ": " .. tostring(view.reason)
        else
            ready = ready + 1
        end
    end
    table.sort(broken)
    local text = ("game-drawn displays: available, %d ready"):format(ready)
    if #broken > 0 then
        text = text .. "; not ready - " .. table.concat(broken, "; ")
    end
    return text
end
