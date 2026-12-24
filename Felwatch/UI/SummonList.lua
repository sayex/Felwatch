-- Felwatch: the summon list on screen.
--
-- One row per person who asked for a summon (Core/Summons.lua), in the
-- order they asked, under a header with the count and "Clear all". A click
-- on a name targets that person and casts Ritual of Summoning; the cross
-- beside it takes them off the list. With nobody waiting, there is nothing
-- on screen.
--
-- Unlike the other frames it is never locked. Whenever it is on screen its
-- header drags it, and the grip under its bottom right corner sizes it:
-- across for the width, down for the height of the rows and their text.
--
-- Nobody can be summoned in combat, so the list is put away for the fight.
-- Whoever asks meanwhile is on it when it comes back.
--
-- Targeting and casting are the game's to do, for a click of the player's.
-- Each row is built on the game's InsecureActionButtonTemplate, which does
-- both, out of combat only. Its sibling, the secure template, also works in
-- combat, but a list made of those could not be shown, hidden or moved
-- while a fight is on, and could get stuck on screen when one starts.
local _, ns = ...

local Media = ns.Media
local floor, max, min = math.floor, math.max, math.min

local List = {}
ns.SummonList = List

local MAX_ROWS = 10       -- the rest are counted under the list, and move up
local GAP = 1             -- pixels between rows
local GRIP = 14           -- the grip's size
local BACK_ALPHA = 0.72
local GREY = { 0.62, 0.62, 0.62 }

local SAMPLES = {
    { name = "Aldren", class = "WARRIOR", sample = true },
    { name = "Mirelle", class = "PRIEST", sample = true },
    { name = "Tovik", class = "MAGE", sample = true },
}

-- How wide the list, and how high a row, can be made.
List.WIDTH = { 120, 320 }
List.SIZE = { 14, 40 }

local anchor, handle, body, titleText, clearButton, moreText, grip
local rows = {}
local moving = false      -- the header is being dragged
local resizing            -- how things stood when the grip was taken, while it is held

local function Flat(parent, layer, alpha)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetTexture(Media.flat)
    texture:SetVertexColor(0, 0, 0, alpha)
    return texture
end

local function Label(parent, justify)
    local text = parent:CreateFontString(nil, "OVERLAY")
    ns.SetFont(text, 12, true, "title")
    text:SetWordWrap(false)
    text:SetJustifyH(justify)
    return text
end

local function ClassColor(class)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color then
        return color.r, color.g, color.b
    end
    return unpack(ns.Theme().text)
end

---------------------------------------------------------------------------
-- A row
---------------------------------------------------------------------------
-- Points the row's click at whoever it shows, just before the game acts on
-- it. A sample, or someone who cannot be found in the group, gets nothing.
local function BeforeClick(row)
    local entry = row.entry
    local guid = entry and entry.guid
    local macro = guid and ns.Summons.Macro(guid) or nil
    row:SetAttribute("macrotext", macro)
    if macro and ns.Read(InCombatLockdown) ~= true then
        ns.Summons.Aim(guid)
    end
end

local function ShowTooltip(row)
    if not (GameTooltip and row.entry) then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(row.entry.name)
    GameTooltip:AddLine("Click to target and summon.", 1, 1, 1)
    GameTooltip:Show()
end

local function HideTooltip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end

-- The cross that takes one person off the list.
local function NewCross(row)
    local cross = CreateFrame("Button", nil, row)
    cross:SetFrameLevel(row:GetFrameLevel() + 2)
    local bars = {}
    for index, angle in ipairs({ 45, -45 }) do
        local bar = cross:CreateTexture(nil, "ARTWORK")
        bar:SetTexture(Media.flat)
        bar:SetPoint("CENTER")
        bar:SetRotation(math.rad(angle))
        bars[index] = bar
    end
    function cross.Paint(hovered)
        local color = hovered and ns.Theme().missing or GREY
        for _, bar in ipairs(bars) do
            bar:SetVertexColor(color[1], color[2], color[3], 1)
        end
    end
    function cross.Fit(size)
        cross:SetSize(size, size)
        for _, bar in ipairs(bars) do
            bar:SetSize(max(7, floor(size * 0.5)), 1.6)
        end
    end
    cross:SetScript("OnEnter", function() cross.Paint(true) end)
    cross:SetScript("OnLeave", function() cross.Paint(false) end)
    cross:SetScript("OnClick", function()
        local guid = row.entry and row.entry.guid
        if guid then
            ns.Summons.Remove(guid)
        end
    end)
    cross.Paint(false)
    return cross
end

local function LayoutRow(row, index)
    local cfg = ns.cfg.summons
    local size = cfg.size
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -index * (size + GAP))
    row:SetSize(cfg.width, size)
    row.cross.Fit(size)
    ns.SetFont(row.name, max(9, floor(size * 0.6)), true, "title")
    row.name:SetWidth(max(20, cfg.width - size - 8))
    local accent = ns.Theme().accent
    row.wash:SetVertexColor(accent[1], accent[2], accent[3], 0.22)
end

local function GetRow(index)
    local row = rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, body, "InsecureActionButtonTemplate")
    row:SetFrameLevel(body:GetFrameLevel() + 1)
    row:RegisterForClicks("LeftButtonUp")
    row:SetAttribute("type", "macro")
    -- Act as the mouse button comes up, whatever the player has chosen for
    -- the keys of their action bars.
    row:SetAttribute("useOnKeyDown", false)
    local back = Flat(row, "BACKGROUND", BACK_ALPHA)
    back:SetAllPoints()
    row.wash = Flat(row, "BORDER", 1)
    row.wash:SetAllPoints()
    row.wash:Hide()
    row.name = Label(row, "LEFT")
    row.name:SetPoint("LEFT", row, "LEFT", 5, 0)
    row.cross = NewCross(row)
    row.cross:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row:SetScript("PreClick", BeforeClick)
    row:SetScript("OnEnter", function()
        row.wash:Show()
        ShowTooltip(row)
    end)
    row:SetScript("OnLeave", function()
        row.wash:Hide()
        HideTooltip()
    end)
    rows[index] = row
    LayoutRow(row, index)
    return row
end

---------------------------------------------------------------------------
-- Moving and sizing it, at any time
---------------------------------------------------------------------------
local function StartMoving()
    moving = true
    anchor:StartMoving()
end

local function StopMoving()
    if moving then
        moving = false
        anchor:StopMovingOrSizing()
        ns.UI.SavePosition(anchor, ns.cfg.summons)
    end
end

local function Within(range, value)
    return max(range[1], min(range[2], floor(value + 0.5)))
end

-- Follows the mouse while the grip is held. The top left corner stays where
-- it is; the place that is stored is the header's centre, so that shifts.
local function Resize()
    local cfg, from = ns.cfg.summons, resizing
    if not from then
        return
    end
    local scale = anchor:GetEffectiveScale()
    local cursorX, cursorY = GetCursorPosition()
    local width = Within(List.WIDTH, from.width + (cursorX - from.cursorX) / scale)
    local size = Within(List.SIZE, from.size + (from.cursorY - cursorY) / scale / from.lines)
    if width == cfg.width and size == cfg.size then
        return
    end
    cfg.width, cfg.size = width, size
    cfg.x = from.x + (width - from.width) / 2
    cfg.y = from.y - (size - from.size) / 2
    List.ApplySettings()
end

local function StartResizing()
    local cfg = ns.cfg.summons
    -- Where it really is: at the edge of the screen the game holds it back.
    ns.UI.SavePosition(anchor, cfg)
    local cursorX, cursorY = GetCursorPosition()
    local lines = 1
    for _, row in ipairs(rows) do
        if row:IsShown() then
            lines = lines + 1
        end
    end
    resizing = {
        cursorX = cursorX, cursorY = cursorY, lines = lines,
        width = cfg.width, size = cfg.size, x = cfg.x, y = cfg.y,
    }
    grip.Paint()
end

local function StopResizing()
    if resizing then
        resizing = nil
        ns.UI.SavePosition(anchor, ns.cfg.summons)
        grip.Paint()
        -- For the options window, if it is open. Not SETTINGS_CHANGED: that
        -- sets up every frame again, and a fight may be what ended this.
        ns:Fire("SUMMONS_RESIZED")
    end
end

local function NewGrip()
    grip = CreateFrame("Button", nil, body)
    -- Above the outline drawn while the frames are arranged.
    grip:SetFrameLevel(anchor:GetFrameLevel() + 24)
    grip:SetSize(GRIP, GRIP)
    local icon = grip:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    local hovered = false
    function grip.Paint()
        icon:SetTexture(resizing and Media.gripDown or hovered and Media.gripHover or Media.gripUp)
    end
    grip:SetScript("OnEnter", function() hovered = true; grip.Paint() end)
    grip:SetScript("OnLeave", function() hovered = false; grip.Paint() end)
    grip:SetScript("OnMouseDown", StartResizing)
    grip:SetScript("OnMouseUp", StopResizing)
    grip:SetScript("OnHide", StopResizing)
    grip:SetScript("OnUpdate", Resize)
    grip.Paint()
end

---------------------------------------------------------------------------
-- Building it
---------------------------------------------------------------------------
function List.Create()
    rows, moving, resizing = {}, false, nil
    -- The anchor is the header. The rows hang under it, so the list grows
    -- down and its place does not depend on how many are waiting.
    anchor = CreateFrame("Frame", "FelwatchSummons", UIParent)
    anchor:SetSize(160, 20)
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    anchor:SetFrameStrata("MEDIUM")
    anchor:Hide()

    body = CreateFrame("Frame", nil, anchor)
    body:SetFrameLevel(anchor:GetFrameLevel() + 1)
    body:SetAllPoints()
    body:EnableMouse(true)
    body:RegisterForDrag("LeftButton")
    body:SetScript("OnDragStart", StartMoving)
    body:SetScript("OnDragStop", StopMoving)
    local back = Flat(body, "BACKGROUND", BACK_ALPHA)
    back:SetAllPoints()
    titleText = Label(body, "LEFT")
    titleText:SetPoint("LEFT", body, "LEFT", 5, 0)
    moreText = Label(body, "LEFT")

    clearButton = CreateFrame("Button", nil, body)
    clearButton:SetFrameLevel(body:GetFrameLevel() + 2)
    clearButton:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    clearButton.label = "Clear all summons"
    local clearText = Label(clearButton, "RIGHT")
    clearText:SetPoint("RIGHT", clearButton, "RIGHT", -5, 0)
    clearText:SetText("Clear all")
    clearButton.text = clearText
    function clearButton.Paint(hovered)
        local color = hovered and ns.Theme().missing or GREY
        clearText:SetTextColor(color[1], color[2], color[3], 1)
    end
    clearButton:SetScript("OnEnter", function() clearButton.Paint(true) end)
    clearButton:SetScript("OnLeave", function() clearButton.Paint(false) end)
    clearButton:SetScript("OnClick", function() ns.Summons.Clear() end)

    NewGrip()

    handle = ns.UI.NewHandle(anchor, function() return ns.cfg.summons end)
    handle:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)

    List.anchor = anchor
    -- For the tests, and for a look with /fstack.
    List.parts = {
        body = body, rows = rows, title = titleText, clear = clearButton, more = moreText, handle = handle,
        grip = grip,
    }
    ns:Listen("SUMMONS_CHANGED", List.Update)
end

function List.ApplyHandle()
    ns.UI.PaintHandle(handle, ns.SummonsInfo.title, ns.arranging == true and ns.cfg.summons.enabled)
end

function List.ApplySettings()
    local cfg = ns.cfg.summons
    anchor:SetScale(ns.cfg.scale)
    anchor:SetAlpha(cfg.alpha)
    anchor:ClearAllPoints()
    anchor:SetPoint("CENTER", UIParent, "CENTER", cfg.x, cfg.y)
    anchor:SetSize(cfg.width, cfg.size)

    local size = max(9, floor(cfg.size * 0.55))
    for _, text in ipairs({ titleText, clearButton.text, moreText }) do
        ns.SetFont(text, size, true, "title")
    end
    local clearWidth = (clearButton.text:GetStringWidth() or 50) + 10
    clearButton:SetSize(clearWidth, cfg.size)
    clearButton.Paint(false)
    titleText:SetWidth(max(20, cfg.width - clearWidth - 8))
    local text = ns.Theme().text
    titleText:SetTextColor(text[1], text[2], text[3], 1)
    moreText:SetTextColor(GREY[1], GREY[2], GREY[3], 1)
    for index, row in ipairs(rows) do
        LayoutRow(row, index)
    end
    List.ApplyHandle()
    List.Update()
end

---------------------------------------------------------------------------
-- Who to show: the people waiting, or samples while the frames are arranged
---------------------------------------------------------------------------
local function Wanted()
    if not ns.cfg.summons.enabled or (ns.Sense.ctx.combat and not ns.preview) then
        return {}
    end
    if #ns.Summons.queue > 0 then
        return ns.Summons.queue
    end
    return ns.preview and SAMPLES or {}
end

function List.Update()
    if not anchor then
        return
    end
    local cfg = ns.cfg.summons
    local list = Wanted()
    local count = min(#list, MAX_ROWS)
    for index = 1, count do
        local entry, row = list[index], GetRow(index)
        row.entry = entry
        row.name:SetText(entry.name)
        row.name:SetTextColor(ClassColor(entry.class))
        row:Show()
    end
    for index = count + 1, #rows do
        rows[index].entry = nil
        rows[index]:Hide()
    end
    titleText:SetText(("%s (%d)"):format(ns.SummonsInfo.title, #list))
    if count == 0 then
        -- Going off screen in the middle of a drag: it stays where it got to.
        StopMoving()
        StopResizing()
    end

    -- The grip goes under the last row, with the line about the rest.
    local height = (count + 1) * (cfg.size + GAP)
    grip:ClearAllPoints()
    grip:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, -height)
    local more = #list - count
    moreText:SetShown(more > 0)
    if more > 0 then
        moreText:SetText(("and %d more"):format(more))
        moreText:ClearAllPoints()
        moreText:SetPoint("TOPLEFT", anchor, "TOPLEFT", 5, -height - 2)
    end
    height = height + (more > 0 and max(GRIP, cfg.size) or GRIP)
    -- The whole list stays on screen, not only its header.
    anchor:SetClampRectInsets(0, 0, 0, cfg.size - height)
    handle:SetSize(cfg.width, height)
    body:SetShown(count > 0)
    anchor:SetShown(count > 0 or (ns.arranging == true and cfg.enabled))
end
