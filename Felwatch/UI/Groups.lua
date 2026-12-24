-- Felwatch: the four movable groups and their layout, and what every movable
-- frame shares: the outline and handle it is dragged by while arranging.
local _, ns = ...

local Widget = ns.Widget
local Trackers = ns.Trackers

local UI = { groups = {} }
ns.UI = UI

local TICK = 0.1
local MIN_HANDLE = 24

---------------------------------------------------------------------------
-- Preview: sample content shown while the frames are unlocked or while
-- the options window is open, so there is always something to move and
-- style. Each reason is tracked on its own.
---------------------------------------------------------------------------
local previewReasons = {}

function ns.SetPreview(reason, on)
    previewReasons[reason] = on and true or nil
    ns.preview = next(previewReasons) ~= nil
    ns:RequestRefresh()
end

function ns.GetPreview(reason)
    return previewReasons[reason] == true
end

function ns.SetLocked(locked)
    ns.cfg.locked = locked and true or false
    ns:Fire("SETTINGS_CHANGED")
end

---------------------------------------------------------------------------
-- Arranging: every group shows a labelled outline and can be dragged.
-- On while the frames are unlocked and while the options window is open,
-- each reason tracked on its own like the preview.
---------------------------------------------------------------------------
local arrangeReasons = {}

function ns.SetArranging(reason, on)
    arrangeReasons[reason] = on and true or nil
    ns.arranging = next(arrangeReasons) ~= nil
    if UI.started then
        for _, id in ipairs(ns.GroupOrder) do
            UI.groups[id]:ApplyHandle()
        end
        ns.ChannelBar.ApplyHandle()
        ns.SummonList.ApplyHandle()
    end
    ns:RequestRefresh()
end

---------------------------------------------------------------------------
-- Group
---------------------------------------------------------------------------
local Group = {}
Group.__index = Group

-- Stores where a frame was dragged to in its settings (cfg.x, cfg.y).
function UI.SavePosition(anchor, cfg)
    local centerX, centerY = anchor:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    if not (centerX and parentX) then
        return
    end
    -- Offsets are stored in the anchor's own scale, relative to the centre
    -- of the screen, so they survive resolution and UI scale changes.
    local ratio = UIParent:GetEffectiveScale() / anchor:GetEffectiveScale()
    cfg.x = math.floor((centerX - parentX * ratio) + 0.5)
    cfg.y = math.floor((centerY - parentY * ratio) + 0.5)
    anchor:ClearAllPoints()
    anchor:SetPoint("CENTER", UIParent, "CENTER", cfg.x, cfg.y)
end

-- The outline and title that mark a frame while arranging, and the handle
-- it is dragged by. getCfg returns where the frame's position is kept.
-- options.badgeBelow puts the name under the frame instead of over it, for
-- a frame that draws above itself (the channel bar's icons of what to cast).
function UI.NewHandle(anchor, getCfg, options)
    local handle = CreateFrame("Button", nil, anchor)
    handle:SetFrameLevel(anchor:GetFrameLevel() + 20)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:Hide()
    -- A soft accent wash inside a fine outline, and the group's name on a
    -- small gilded plate above it, readable over nameplates and the world.
    handle.fill = ns.Shape(handle, ns.Media.round4, "BACKGROUND")
    handle.fill:SetPoint("TOPLEFT", -4, 4)
    handle.fill:SetPoint("BOTTOMRIGHT", 4, -4)
    handle.line = ns.Shape(handle, ns.Media.edgeFine, "BORDER")
    handle.line:SetAllPoints(handle.fill)
    handle.badge = ns.Shape(handle, ns.Media.bevel, "ARTWORK")
    handle.badge:SetHeight(18)
    if options and options.badgeBelow then
        handle.badge:SetPoint("TOP", handle.fill, "BOTTOM", 0, -3)
    else
        handle.badge:SetPoint("BOTTOM", handle.fill, "TOP", 0, 3)
    end
    handle.badgeLine = ns.Shape(handle, ns.Media.edgeFine, "ARTWORK", 1)
    handle.badgeLine:SetAllPoints(handle.badge)
    handle.title = handle:CreateFontString(nil, "OVERLAY")
    ns.SetFont(handle.title, 11, false, "bold")
    handle.title:SetPoint("CENTER", handle.badge, "CENTER", 0, 0)
    handle:SetScript("OnDragStart", function()
        anchor:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        anchor:StopMovingOrSizing()
        UI.SavePosition(anchor, getCfg())
    end)
    return handle
end

-- Colours a handle in the theme, names it, and shows it while arranging.
function UI.PaintHandle(handle, title, shown)
    local r, g, b = unpack(ns.Theme().accent)
    local plate, gold = ns.Kit.C.plate, ns.Kit.C.gold
    handle.fill:SetVertexColor(r, g, b, 0.10)
    handle.line:SetVertexColor(r, g, b, 0.95)
    handle.badge:SetVertexColor(plate[1], plate[2], plate[3], 0.96)
    handle.badgeLine:SetVertexColor(gold[1], gold[2], gold[3], 1)
    handle.title:SetText(title:upper())
    handle.title:SetTextColor(gold[1], gold[2], gold[3], 1)
    handle.badge:SetWidth((handle.title:GetStringWidth() or 60) + 18)
    handle:SetShown(shown)
end

local function NewGroup(id)
    local self = setmetatable({ id = id, widgets = {}, states = Trackers.byGroup[id] }, Group)

    local anchor = CreateFrame("Frame", "FelwatchGroup_" .. id, UIParent)
    anchor:SetSize(40, 40)
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    anchor:SetFrameStrata("MEDIUM")
    self.anchor = anchor

    -- Drag handle and outline, visible only while arranging
    self.handle = UI.NewHandle(anchor, function() return self.cfg end)

    return self
end

function Group:GetWidget(id)
    local widget = self.widgets[id]
    if not widget then
        widget = Widget.New(self.anchor)
        widget:Layout(self.cfg)
        self.widgets[id] = widget
    end
    return widget
end

-- Sets up, ahead of time, the displays the game draws while it hides
-- auras. Each one sits exactly where the tracker's own widget would be.
function Group:PrepareEngine()
    for _, state in ipairs(self.states) do
        local widget = self:GetWidget(state.id)
        ns.Engine.Prepare(self.anchor, widget.frame, state.def, self.cfg)
    end
end

function Group:ApplySettings()
    local cfg = ns.cfg.groups[self.id]
    self.cfg = cfg
    local anchor = self.anchor
    anchor:SetScale(ns.cfg.scale)
    anchor:SetAlpha(cfg.alpha)
    anchor:ClearAllPoints()
    anchor:SetPoint("CENTER", UIParent, "CENTER", cfg.x, cfg.y)
    for _, widget in pairs(self.widgets) do
        widget:Layout(cfg)
    end
    self:PrepareEngine()
    self:ApplyHandle()
end

-- The outline and title that mark the group while arranging.
function Group:ApplyHandle()
    UI.PaintHandle(self.handle, ns.GroupInfo[self.id].title, ns.arranging == true)
end

-- True while the group is switched on and so is at least one of its
-- trackers. Anything else stays out of sight, samples and outline included.
function Group:AnythingOn()
    if not self.cfg.enabled then
        return false
    end
    for _, state in ipairs(self.states) do
        if ns.cfg.trackers[state.id] ~= false then
            return true
        end
    end
    return false
end

local function Allowed(group)
    local cfg, ctx = group.cfg, ns.Sense.ctx
    if not cfg.enabled then
        return false
    end
    if ns.preview then
        return true
    end
    if ctx.dead or ctx.taxi then
        return false
    end
    if cfg.show == "combat" and not ctx.combat then
        return false
    elseif cfg.show == "nocombat" and ctx.combat then
        return false
    end
    if group.id == "reminders" and ns.cfg.hideResting and ctx.resting and not ctx.combat then
        return false
    end
    return true
end

-- Places widget number `index` of `count`; all share one size.
local function Place(group, widget, index, count, width, height)
    local cfg, anchor, frame = group.cfg, group.anchor, widget.frame
    local grow = cfg.grow
    if widget.linear and grow ~= "UP" then
        grow = "DOWN"
    end
    local stepX, stepY = width + cfg.spacing, height + cfg.spacing
    local offset = index - 1
    frame:ClearAllPoints()
    if grow == "RIGHT" then
        frame:SetPoint("LEFT", anchor, "LEFT", offset * stepX, 0)
    elseif grow == "LEFT" then
        frame:SetPoint("RIGHT", anchor, "RIGHT", -offset * stepX, 0)
    elseif grow == "UP" then
        frame:SetPoint("BOTTOM", anchor, "BOTTOM", 0, offset * stepY)
    elseif grow == "DOWN" then
        frame:SetPoint("TOP", anchor, "TOP", 0, -offset * stepY)
    else
        local total = count * width + (count - 1) * cfg.spacing
        frame:SetPoint("LEFT", anchor, "CENTER", -total / 2 + offset * stepX, 0)
    end
    return grow
end

-- Stretches the drag handle over everything the group currently shows.
local function FitHandle(group, grow, count, width, height)
    local handle, anchor, cfg = group.handle, group.anchor, group.cfg
    count = math.max(count, 1)
    local spanX = count * width + (count - 1) * cfg.spacing
    local spanY = count * height + (count - 1) * cfg.spacing
    handle:ClearAllPoints()
    if grow == "RIGHT" then
        handle:SetPoint("LEFT", anchor, "LEFT", 0, 0)
        handle:SetSize(math.max(spanX, MIN_HANDLE), math.max(height, MIN_HANDLE))
    elseif grow == "LEFT" then
        handle:SetPoint("RIGHT", anchor, "RIGHT", 0, 0)
        handle:SetSize(math.max(spanX, MIN_HANDLE), math.max(height, MIN_HANDLE))
    elseif grow == "UP" then
        handle:SetPoint("BOTTOM", anchor, "BOTTOM", 0, 0)
        handle:SetSize(math.max(width, MIN_HANDLE), math.max(spanY, MIN_HANDLE))
    elseif grow == "DOWN" then
        handle:SetPoint("TOP", anchor, "TOP", 0, 0)
        handle:SetSize(math.max(width, MIN_HANDLE), math.max(spanY, MIN_HANDLE))
    else
        handle:SetPoint("CENTER", anchor, "CENTER", 0, 0)
        handle:SetSize(math.max(spanX, MIN_HANDLE), math.max(height, MIN_HANDLE))
    end
end

function Group:Update()
    local anchor = self.anchor
    local visible = {}
    if Allowed(self) then
        for _, state in ipairs(self.states) do
            if state.show then
                visible[#visible + 1] = state
            end
        end
    end

    local count = #visible
    local sample = self:GetWidget(self.states[1].id)
    local width, height = sample.width, sample.height
    anchor:SetSize(width, height)

    local used = {}
    local grow = self.cfg.grow
    for index, state in ipairs(visible) do
        local widget = self:GetWidget(state.id)
        used[state.id] = true
        grow = Place(self, widget, index, count, width, height)
        if state.engine then
            -- The game draws this one. The widget stays hidden and only
            -- marks the place.
            if widget.shown then
                widget:Hide()
            end
            ns.Engine.Show(state.id)
        else
            widget:Apply(state)
            if not widget.shown then
                widget.shown = true
                widget.frame:Show()
                widget:Appear()
                if self.id == "procs" and not ns.preview then
                    ns.PlaySound("proc")
                end
            end
        end
    end
    for id, widget in pairs(self.widgets) do
        if not used[id] and widget.shown then
            widget:Hide()
        end
    end
    for _, state in ipairs(self.states) do
        if not (state.engine and used[state.id]) then
            ns.Engine.Hide(state.id)
        end
    end

    if count == 0 and sample.linear and grow ~= "UP" then
        grow = "DOWN"
    end
    FitHandle(self, grow, count, width, height)
    anchor:SetShown(count > 0 or (ns.arranging == true and self:AnythingOn()))
end

---------------------------------------------------------------------------
-- UI root
---------------------------------------------------------------------------
function UI.ApplySettings()
    for _, id in ipairs(ns.GroupOrder) do
        UI.groups[id]:ApplySettings()
    end
    ns.ChannelBar.ApplySettings()
    ns.SummonList.ApplySettings()
    -- Unlocked frames always carry sample content and an outline, so they
    -- can be seen and moved.
    ns.SetPreview("unlock", not ns.cfg.locked)
    ns.SetArranging("unlock", not ns.cfg.locked)
end

function UI.Update()
    for _, id in ipairs(ns.GroupOrder) do
        UI.groups[id]:Update()
    end
    ns.ChannelBar.Update()
    ns.SummonList.Update()
end

local function TickAll()
    local now = GetTime()
    for _, id in ipairs(ns.GroupOrder) do
        for _, widget in pairs(UI.groups[id].widgets) do
            if widget.shown then
                widget:Tick(now)
            end
        end
    end
end

local function UpdateHealthBars()
    for _, id in ipairs(ns.GroupOrder) do
        for _, widget in pairs(UI.groups[id].widgets) do
            if widget.shown and widget.healthUnit then
                widget:UpdateHealth()
            end
        end
    end
end

function UI.Start()
    for _, id in ipairs(ns.GroupOrder) do
        UI.groups[id] = NewGroup(id)
    end
    ns.ChannelBar.Create()
    ns.SummonList.Create()
    UI.started = true
    UI.ApplySettings()

    local ticker = CreateFrame("Frame")
    local elapsedTotal = 0
    ticker:SetScript("OnUpdate", function(_, elapsed)
        elapsedTotal = elapsedTotal + elapsed
        if elapsedTotal >= TICK then
            elapsedTotal = 0
            ns.Safe(TickAll)
        end
    end)

    ns:Listen("PET_HEALTH", UpdateHealthBars)
end

ns:Listen("SETTINGS_CHANGED", function()
    if UI.started then
        UI.ApplySettings()
    end
end)

-- The spellbook changed, or an aura showed a spell ID not seen before.
ns:Listen("AURA_IDS_CHANGED", function()
    if UI.started then
        for _, id in ipairs(ns.GroupOrder) do
            UI.groups[id]:PrepareEngine()
        end
    end
end)
