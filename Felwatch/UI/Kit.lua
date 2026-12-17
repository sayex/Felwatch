-- Felwatch: the parts its windows are built from.
--
-- Flat, dark and quiet, in the manner of the other WoW: Forever addons:
-- a warm near-black window with soft rounded corners and a shadow, cards
-- for each section, switches instead of tick boxes, pill sliders, and
-- segmented choices. The theme's accent colour marks what is on and what
-- is chosen; everything else is white at a few fixed strengths.
--
-- Motion is limited to position and transparency. Nothing scales: on the
-- Forever client a Scale animation could blow masked textures up to the
-- size of the screen (see UI/Effects.lua).
local _, ns = ...

local Kit = {}
ns.Kit = Kit

local Media = ns.Media
local floor, max, min = math.floor, math.max, math.min

---------------------------------------------------------------------------
-- Palette
---------------------------------------------------------------------------
local C = {
    window = { 0.071, 0.066, 0.062, 0.97 },
    sidebar = { 0.050, 0.047, 0.045, 1 },
    card = { 1, 1, 1, 0.028 },
    cardLine = { 1, 1, 1, 0.07 },
    line = { 1, 1, 1, 0.08 },
    divider = { 1, 1, 1, 0.05 },
    text = { 1, 1, 1, 0.92 },
    dim = { 1, 1, 1, 0.56 },
    faint = { 1, 1, 1, 0.38 },
    control = { 1, 1, 1, 0.06 },
    controlHover = { 1, 1, 1, 0.10 },
    controlLine = { 1, 1, 1, 0.10 },
    ink = { 0.05, 0.05, 0.05, 1 },   -- text on an accent fill
    danger = { 1, 0.36, 0.32 },
}
Kit.C = C

function Kit.Accent()
    local accent = ns.Theme().accent
    return accent[1], accent[2], accent[3]
end

local function Tint(region, color, alpha)
    region:SetVertexColor(color[1], color[2], color[3], alpha or color[4] or 1)
end

local function Changed()
    ns:Fire("SETTINGS_CHANGED")
end
Kit.Changed = Changed

---------------------------------------------------------------------------
-- Tweens: one driver moves every running animation, ease-out cubic.
---------------------------------------------------------------------------
local tweens = {}
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(_, elapsed)
    local running = false
    for owner, tween in pairs(tweens) do
        tween.time = tween.time + elapsed
        local progress = min(tween.time / tween.duration, 1)
        local eased = 1 - (1 - progress) ^ 3
        tween.apply(tween.from + (tween.to - tween.from) * eased)
        if progress >= 1 then
            tweens[owner] = nil
        else
            running = true
        end
    end
    if not running then
        driver:Hide()
    end
end)

function Kit.Tween(owner, from, to, duration, apply)
    if from == to or duration <= 0 then
        tweens[owner] = nil
        apply(to)
        return
    end
    tweens[owner] = { from = from, to = to, time = 0, duration = duration, apply = apply }
    driver:Show()
end

function Kit.Tweening(owner)
    return tweens[owner] ~= nil
end

---------------------------------------------------------------------------
-- Text and shapes
---------------------------------------------------------------------------
-- role: "regular", "bold" or "heading".
function Kit.Text(parent, size, role, color, layer)
    local text = parent:CreateFontString(nil, layer or "OVERLAY")
    ns.SetFont(text, size, false, role or "regular")
    Kit.Color(text, color or C.text)
    text:SetJustifyH("LEFT")
    return text
end

function Kit.Color(text, color, alpha)
    text:SetTextColor(color[1], color[2], color[3], alpha or color[4] or 1)
end

function Kit.Shape(parent, file, layer, subLevel, color)
    local texture = ns.Shape(parent, file, layer, subLevel)
    if color then
        Tint(texture, color)
    end
    return texture
end

-- A spell or item icon with its baked-in border trimmed off.
function Kit.Icon(parent, size, layer)
    local icon = parent:CreateTexture(nil, layer or "ARTWORK")
    icon:SetSize(size, size)
    icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    return icon
end

---------------------------------------------------------------------------
-- Window: rounded, shadowed, draggable, fades in. Code that needs to know
-- when it opens or closes sets frame.onShow / frame.onHide rather than the
-- scripts, which carry the fade.
---------------------------------------------------------------------------
function Kit.Window(name, width, height)
    local frame = CreateFrame("Frame", name, UIParent)
    frame:SetSize(width, height)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    frame:Hide()

    local shadow = Kit.Shape(frame, Media.shadow, "BACKGROUND", -8, { 0, 0, 0, 0.6 })
    shadow:SetPoint("TOPLEFT", -24, 24)
    shadow:SetPoint("BOTTOMRIGHT", 24, -24)
    frame.back = Kit.Shape(frame, Media.round8, "BACKGROUND", -7, C.window)
    frame.back:SetAllPoints()
    frame.line = Kit.Shape(frame, Media.line8, "BORDER", 0, C.line)
    frame.line:SetAllPoints()

    local fade = frame:CreateAnimationGroup()
    local alpha = fade:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(0.14)
    alpha:SetSmoothing("OUT")
    frame:SetScript("OnShow", function(self)
        fade:Play()
        if self.onShow then self.onShow(self) end
    end)
    frame:SetScript("OnHide", function(self)
        if self.onHide then self.onHide(self) end
    end)

    frame.close = Kit.CloseButton(frame)
    frame.close:SetPoint("TOPRIGHT", -12, -12)
    return frame
end

-- A cross drawn from two thin bars, on a rounded square that lights up.
function Kit.CloseButton(window)
    local button = CreateFrame("Button", nil, window)
    button:SetSize(28, 28)
    local back = Kit.Shape(button, Media.round4, "BACKGROUND", 0, { 1, 1, 1, 0 })
    back:SetAllPoints()
    local bars = {}
    for index, angle in ipairs({ 45, -45 }) do
        local bar = button:CreateTexture(nil, "ARTWORK")
        bar:SetTexture(Media.flat)
        bar:SetSize(14, 1.6)
        bar:SetPoint("CENTER")
        bar:SetRotation(math.rad(angle))
        Tint(bar, C.dim)
        bars[index] = bar
    end
    button:SetScript("OnEnter", function()
        Tint(back, C.controlHover)
        for _, bar in ipairs(bars) do Tint(bar, C.text) end
    end)
    button:SetScript("OnLeave", function()
        back:SetVertexColor(1, 1, 1, 0)
        for _, bar in ipairs(bars) do Tint(bar, C.dim) end
    end)
    button:SetScript("OnClick", function() window:Hide() end)
    button.isClose = true
    return button
end

---------------------------------------------------------------------------
-- Card: a section with a small capitalised title; rows stack inside it.
---------------------------------------------------------------------------
local CARD_PAD = 16

function Kit.Card(parent, title, width)
    local card = CreateFrame("Frame", nil, parent)
    card:SetWidth(width)
    card.felwatchCard = true
    local fill = Kit.Shape(card, Media.round8, "BACKGROUND", 0, C.card)
    fill:SetAllPoints()
    local line = Kit.Shape(card, Media.line8, "BORDER", 0, C.cardLine)
    line:SetAllPoints()
    local heading = Kit.Text(card, 11, "bold", C.faint)
    heading:SetPoint("TOPLEFT", CARD_PAD, -14)
    heading:SetText(title:upper())
    card.cursor = -36
    card.controls = {}
    card:SetHeight(-card.cursor + CARD_PAD)

    function card:Add(control, gap)
        local inner = width - CARD_PAD * 2
        control:SetPoint("TOPLEFT", self, "TOPLEFT", CARD_PAD, self.cursor)
        control:SetWidth(inner)
        if control.Fit then
            control.Fit(inner)
        end
        self.cursor = self.cursor - control:GetHeight() - (gap or 4)
        self:SetHeight(-self.cursor + CARD_PAD - 4)
        if control.Sync then
            self.controls[#self.controls + 1] = control
        end
        return control
    end

    function card:Sync()
        for _, control in ipairs(self.controls) do
            control.Sync()
        end
    end
    return card
end

local WrappedHeight

-- A line of plain text inside a card, wrapped to its width.
function Kit.Note(parent, text)
    local holder = CreateFrame("Frame", nil, parent)
    local label = Kit.Text(holder, 12, "regular", C.dim)
    label:SetPoint("TOPLEFT", 0, 0)
    label:SetWordWrap(true)
    label:SetText(text)
    function holder.Fit(width)
        label:SetWidth(width)
        holder:SetHeight(WrappedHeight(label, text, width, 12) + 8)
    end
    holder.Fit(240)
    return holder
end

---------------------------------------------------------------------------
-- Row hover: a faint rounded wash behind the whole row.
---------------------------------------------------------------------------
local function RowHover(row)
    local wash = Kit.Shape(row, Media.round4, "BACKGROUND", -1, { 1, 1, 1, 0 })
    wash:SetPoint("TOPLEFT", -8, 1)
    wash:SetPoint("BOTTOMRIGHT", 8, -1)
    return wash
end

---------------------------------------------------------------------------
-- Toggle: label left, switch right; the whole row is the button.
-- options.icon   function returning a texture for a small icon
-- options.hint   a second, dimmer line under the label
---------------------------------------------------------------------------
local TRACK_W, TRACK_H, KNOB = 36, 18, 14

-- Height of a block of wrapped text at a width: what the client measures,
-- or an estimate from its length when the font has not been measured yet.
function WrappedHeight(fontString, text, width, size)
    local lineHeight = size + 3
    -- Barlow averages under half its size per character; the client draws
    -- it a tenth wider than its metrics. 0.56 leaves room for both.
    local estimate = math.ceil(#text * size * 0.56 / math.max(width, 1)) * lineHeight
    local measured = fontString:GetStringHeight() or 0
    return max(measured, estimate, lineHeight)
end

function Kit.Toggle(parent, label, get, set, options)
    options = options or {}
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(options.hint and 40 or 30)
    row.label = label
    local wash = RowHover(row)

    local x = 0
    local icon
    if options.icon then
        icon = Kit.Icon(row, 20)
        icon:SetPoint("LEFT", 0, 0)
        x = 30
    end
    local text = Kit.Text(row, 13, "regular", C.text)
    text:SetWordWrap(false)
    text:SetText(label)
    local hint
    if options.hint then
        hint = Kit.Text(row, 11, "regular", C.dim)
        hint:SetWordWrap(true)
        hint:SetText(options.hint)
    end

    -- Lays the row out for a width: the label on one line, the hint
    -- wrapped under it, the row as tall as they need.
    function row.Fit(width)
        local textWidth = width - x - TRACK_W - 14
        text:SetWidth(textWidth)
        text:ClearAllPoints()
        if hint then
            hint:SetWidth(textWidth)
            hint:ClearAllPoints()
            text:SetPoint("TOPLEFT", x, -7)
            hint:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -2)
            row:SetHeight(7 + 16 + 2 + WrappedHeight(hint, options.hint, textWidth, 11) + 7)
        else
            text:SetPoint("LEFT", x, 0)
            row:SetHeight(30)
        end
    end
    row.Fit(260)

    local track = Kit.Shape(row, Media.pill, "ARTWORK", 0)
    track:SetSize(TRACK_W, TRACK_H)
    track:SetPoint("RIGHT", 0, 0)
    local knob = Kit.Shape(row, Media.disc, "ARTWORK", 2)
    knob:SetSize(KNOB, KNOB)

    local position
    local function Place(value)
        position = value
        knob:ClearAllPoints()
        knob:SetPoint("CENTER", track, "LEFT", TRACK_H / 2 + value * (TRACK_W - TRACK_H), 0)
    end

    function row.Sync(animate)
        local on = get() and true or false
        local r, g, b = Kit.Accent()
        if on then
            track:SetVertexColor(r, g, b, 0.9)
            knob:SetVertexColor(1, 1, 1, 1)
        else
            track:SetVertexColor(1, 1, 1, 0.14)
            knob:SetVertexColor(1, 1, 1, 0.62)
        end
        if icon then
            icon:SetTexture(options.icon())
            icon:SetDesaturated(not on)
            icon:SetAlpha(on and 1 or 0.55)
        end
        Kit.Color(text, on and C.text or C.dim)
        local target = on and 1 or 0
        if position == nil then
            Place(target)
        elseif animate then
            Kit.Tween(row, position, target, 0.16, Place)
        elseif not Kit.Tweening(row) then
            Place(target)
        end
    end

    row:SetScript("OnEnter", function() Tint(wash, C.control, 0.045) end)
    row:SetScript("OnLeave", function() wash:SetVertexColor(1, 1, 1, 0) end)
    row:SetScript("OnClick", function()
        set(not get())
        row.Sync(true)
        Changed()
    end)
    return row
end

---------------------------------------------------------------------------
-- Slider: label and value badge on top, a pill track with an accent fill
-- and a round thumb below. The mouse wheel steps it.
---------------------------------------------------------------------------
function Kit.Slider(parent, label, minValue, maxValue, step, get, set, format)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(48)
    local text = Kit.Text(holder, 13, "regular", C.text)
    text:SetPoint("TOPLEFT", 0, -3)
    text:SetWordWrap(false)
    text:SetText(label)
    -- The label stops short of the value badge.
    function holder.Fit(width)
        text:SetWidth(width - 64)
    end

    local badge = Kit.Shape(holder, Media.round4, "BACKGROUND", 0, C.control)
    badge:SetSize(52, 20)
    badge:SetPoint("TOPRIGHT", 0, 0)
    local valueText = Kit.Text(holder, 12, "bold")
    valueText:SetPoint("CENTER", badge, "CENTER", 0, 0)
    valueText:SetJustifyH("CENTER")

    local slider = CreateFrame("Slider", nil, holder)
    slider:SetPoint("BOTTOMLEFT", 0, 2)
    slider:SetPoint("BOTTOMRIGHT", 0, 2)
    slider:SetHeight(18)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(minValue, maxValue)
    slider:SetValueStep(step)
    ns.Try(slider.SetObeyStepOnDrag, slider, true)
    -- No mouse wheel: over a slider it would change the value instead of
    -- scrolling the page.
    slider:EnableMouse(true)

    local track = Kit.Shape(slider, Media.round2, "BACKGROUND", 0, { 1, 1, 1, 0.10 })
    track:SetHeight(4)
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    local thumb = Kit.Shape(slider, Media.disc, "ARTWORK", 2, { 1, 1, 1, 1 })
    thumb:SetSize(12, 12)
    slider:SetThumbTexture(thumb)
    local ring = Kit.Shape(slider, Media.disc, "ARTWORK", 1)
    ring:SetSize(18, 18)
    ring:SetPoint("CENTER", thumb, "CENTER", 0, 0)
    -- The fill runs from the left end to the thumb, so it follows a drag.
    local fill = Kit.Shape(slider, Media.round2, "BORDER", 0)
    fill:SetHeight(4)
    fill:SetPoint("LEFT", track, "LEFT", 0, 0)
    fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)

    local function Show(value)
        valueText:SetText(format and format(value) or tostring(value))
    end
    local syncing = false
    function holder.Sync()
        local r, g, b = Kit.Accent()
        fill:SetVertexColor(r, g, b, 0.9)
        ring:SetVertexColor(r, g, b, 0.9)
        valueText:SetTextColor(r, g, b, 1)
        syncing = true
        slider:SetValue(get())
        syncing = false
        Show(get())
    end
    local function Apply(value)
        value = floor(value / step + 0.5) * step
        value = max(minValue, min(maxValue, value))
        Show(value)
        if math.abs(value - get()) > step / 1000 then
            set(value)
            Changed()
        end
    end
    slider:SetScript("OnValueChanged", function(_, value)
        if not syncing then
            Apply(value)
        end
    end)
    holder.slider = slider
    return holder
end

---------------------------------------------------------------------------
-- Segmented: one row of choices; an accent pill slides to the chosen one.
-- choices: { { value, label }, ... }
---------------------------------------------------------------------------
local SEGMENT_H = 26

function Kit.Segmented(parent, label, choices, get, set)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(label and 52 or SEGMENT_H)
    if label then
        local text = Kit.Text(holder, 13, "regular", C.text)
        text:SetPoint("TOPLEFT", 0, -3)
        text:SetText(label)
    end
    local bar = CreateFrame("Frame", nil, holder)
    bar:SetPoint("BOTTOMLEFT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", 0, 0)
    bar:SetHeight(SEGMENT_H)
    Kit.Shape(bar, Media.round4, "BACKGROUND", 0, C.control):SetAllPoints()
    Kit.Shape(bar, Media.line4, "BORDER", 0, { 1, 1, 1, 0.06 }):SetAllPoints()
    local pill = Kit.Shape(bar, Media.round4, "ARTWORK", 0)

    local segments, segmentWidth, pillX = {}, 0, nil
    for index, choice in ipairs(choices) do
        local button = CreateFrame("Button", nil, bar)
        button.value = choice[1]
        button.label = label and (label .. ": " .. choice[2]) or choice[2]
        button.text = Kit.Text(button, 12, "bold", C.dim)
        button.text:SetPoint("CENTER", 0, 0)
        button.text:SetJustifyH("CENTER")
        button.text:SetText(choice[2])
        button:SetScript("OnClick", function()
            set(choice[1])
            holder.Sync(true)
            Changed()
        end)
        button:SetScript("OnEnter", function(self)
            if get() ~= self.value then Kit.Color(self.text, C.text) end
        end)
        button:SetScript("OnLeave", function(self)
            if get() ~= self.value then Kit.Color(self.text, C.dim) end
        end)
        segments[index] = button
    end

    local function PlacePill(x)
        pillX = x
        pill:ClearAllPoints()
        pill:SetPoint("TOPLEFT", bar, "TOPLEFT", x, -2)
        pill:SetSize(max(segmentWidth, 1), SEGMENT_H - 4)
    end

    function holder.Fit(width)
        segmentWidth = (width - 4) / #segments
        for index, button in ipairs(segments) do
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", bar, "TOPLEFT", 2 + (index - 1) * segmentWidth, -2)
            button:SetSize(segmentWidth, SEGMENT_H - 4)
        end
    end

    function holder.Sync(animate)
        local r, g, b = Kit.Accent()
        pill:SetVertexColor(r, g, b, 0.92)
        local chosen = 1
        for index, button in ipairs(segments) do
            local selected = button.value == get()
            if selected then
                chosen = index
            end
            Kit.Color(button.text, selected and C.ink or C.dim)
        end
        local target = 2 + (chosen - 1) * segmentWidth
        if pillX == nil or not animate then
            if not Kit.Tweening(holder) then
                PlacePill(target)
            end
        else
            Kit.Tween(holder, pillX, target, 0.18, PlacePill)
        end
    end
    holder.segments = segments
    return holder
end

---------------------------------------------------------------------------
-- Swatches: one round sample per theme, a ring round the chosen one.
-- list: { { value, name, r, g, b }, ... }
---------------------------------------------------------------------------
function Kit.Swatches(parent, label, list, get, set)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(62)
    local text = Kit.Text(holder, 13, "regular", C.text)
    text:SetPoint("TOPLEFT", 0, -3)
    text:SetText(label)
    local chosenName = Kit.Text(holder, 12, "bold")
    chosenName:SetPoint("TOPRIGHT", 0, -3)
    chosenName:SetJustifyH("RIGHT")

    local swatches = {}
    for index, entry in ipairs(list) do
        local button = CreateFrame("Button", nil, holder)
        button:SetSize(30, 30)
        button:SetPoint("BOTTOMLEFT", (index - 1) * 40, 0)
        button.value = entry[1]
        button.label = label .. ": " .. entry[2]
        button.ring = Kit.Shape(button, Media.disc, "BACKGROUND", 0, { 1, 1, 1, 0 })
        button.ring:SetSize(30, 30)
        button.ring:SetPoint("CENTER")
        button.gap = Kit.Shape(button, Media.disc, "BACKGROUND", 1, C.window)
        button.gap:SetSize(25, 25)
        button.gap:SetPoint("CENTER")
        local dot = Kit.Shape(button, Media.disc, "ARTWORK", 0, { entry[3], entry[4], entry[5], 1 })
        dot:SetSize(20, 20)
        dot:SetPoint("CENTER")
        button:SetScript("OnClick", function()
            set(entry[1])
            Changed()
        end)
        button:SetScript("OnEnter", function(self)
            if get() ~= self.value then self.ring:SetVertexColor(1, 1, 1, 0.25) end
        end)
        button:SetScript("OnLeave", function(self)
            if get() ~= self.value then self.ring:SetVertexColor(1, 1, 1, 0) end
        end)
        swatches[index] = button
    end

    function holder.Sync()
        local r, g, b = Kit.Accent()
        for index, button in ipairs(swatches) do
            if button.value == get() then
                button.ring:SetVertexColor(r, g, b, 1)
                chosenName:SetText(list[index][2])
            else
                button.ring:SetVertexColor(1, 1, 1, 0)
            end
        end
        chosenName:SetTextColor(r, g, b, 1)
    end
    return holder
end

---------------------------------------------------------------------------
-- Buttons. options.primary fills it with the accent; options.danger turns
-- its hover red.
---------------------------------------------------------------------------
function Kit.Button(parent, label, onClick, options)
    options = options or {}
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(options.width or 140, options.height or 30)
    button.label = label
    local fill = Kit.Shape(button, Media.round4, "BACKGROUND", 0)
    fill:SetAllPoints()
    local line = Kit.Shape(button, Media.line4, "BORDER", 0)
    line:SetAllPoints()
    local text = Kit.Text(button, 13, "bold")
    text:SetPoint("CENTER", 0, 0)
    text:SetJustifyH("CENTER")
    text:SetText(label)

    local hovered = false
    local function Paint()
        local r, g, b = Kit.Accent()
        if options.primary then
            fill:SetVertexColor(r, g, b, hovered and 1 or 0.88)
            line:SetVertexColor(1, 1, 1, hovered and 0.25 or 0)
            Kit.Color(text, C.ink)
        elseif hovered then
            local hr, hg, hb = r, g, b
            if options.danger then
                hr, hg, hb = C.danger[1], C.danger[2], C.danger[3]
            end
            fill:SetVertexColor(hr, hg, hb, 0.16)
            line:SetVertexColor(hr, hg, hb, 0.7)
            Kit.Color(text, C.text)
        else
            Tint(fill, C.control)
            Tint(line, C.controlLine)
            Kit.Color(text, C.text, 0.85)
        end
    end
    button:SetScript("OnEnter", function() hovered = true; Paint() end)
    button:SetScript("OnLeave", function() hovered = false; Paint() end)
    button:SetScript("OnClick", function() onClick() end)
    button.Sync = Paint
    Paint()
    return button
end

-- Buttons side by side, sharing the width.
function Kit.ButtonRow(parent, entries)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(30)
    local buttons = {}
    for index, entry in ipairs(entries) do
        buttons[index] = Kit.Button(holder, entry[1], entry[2], entry[3])
    end
    function holder.Fit(width)
        local each = (width - (#buttons - 1) * 8) / #buttons
        for index, button in ipairs(buttons) do
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", (index - 1) * (each + 8), 0)
            button:SetWidth(each)
        end
    end
    function holder.Sync()
        for _, button in ipairs(buttons) do
            button.Sync()
        end
    end
    return holder
end

---------------------------------------------------------------------------
-- Dropdown: a field showing the choice; a click opens a list below it.
-- choices: function returning { { value, label }, ... }
---------------------------------------------------------------------------
local openMenu

function Kit.Dropdown(parent, label, choices, get, set)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(56)
    local text = Kit.Text(holder, 13, "regular", C.text)
    text:SetPoint("TOPLEFT", 0, -3)
    text:SetText(label)

    local field = CreateFrame("Button", nil, holder)
    field:SetPoint("BOTTOMLEFT", 0, 0)
    field:SetPoint("BOTTOMRIGHT", 0, 0)
    field:SetHeight(30)
    field.label = label
    local fill = Kit.Shape(field, Media.round4, "BACKGROUND", 0, C.control)
    fill:SetAllPoints()
    local line = Kit.Shape(field, Media.line4, "BORDER", 0, C.controlLine)
    line:SetAllPoints()
    local current = Kit.Text(field, 13, "bold")
    current:SetPoint("LEFT", 12, 0)
    -- Chevron: two short bars meeting at a point.
    local chevron = {}
    for index, angle in ipairs({ -40, 40 }) do
        local bar = field:CreateTexture(nil, "ARTWORK")
        bar:SetTexture(Media.flat)
        bar:SetSize(7, 1.6)
        bar:SetPoint("RIGHT", -12 - (index - 1) * 5, 0)
        bar:SetRotation(math.rad(angle))
        Tint(bar, C.dim)
        chevron[index] = bar
    end

    local menu = CreateFrame("Frame", nil, field)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetPoint("TOPLEFT", field, "BOTTOMLEFT", 0, -4)
    menu:SetPoint("TOPRIGHT", field, "BOTTOMRIGHT", 0, -4)
    menu:EnableMouse(true)
    menu:Hide()
    Kit.Shape(menu, Media.round4, "BACKGROUND", 0, { 0.10, 0.095, 0.09, 0.98 }):SetAllPoints()
    Kit.Shape(menu, Media.line4, "BORDER", 0, C.line):SetAllPoints()
    local items = {}

    local function Close()
        menu:Hide()
        if openMenu == menu then
            openMenu = nil
        end
    end

    local function Fill()
        local list = choices()
        for index, choice in ipairs(list) do
            local item = items[index]
            if not item then
                item = CreateFrame("Button", nil, menu)
                item:SetHeight(26)
                item:SetPoint("TOPLEFT", 4, -4 - (index - 1) * 26)
                item:SetPoint("TOPRIGHT", -4, -4 - (index - 1) * 26)
                item.wash = Kit.Shape(item, Media.round4, "BACKGROUND", 0, { 1, 1, 1, 0 })
                item.wash:SetAllPoints()
                item.text = Kit.Text(item, 13, "regular")
                item.text:SetPoint("LEFT", 8, 0)
                item:SetScript("OnEnter", function(self) self.wash:SetVertexColor(1, 1, 1, 0.07) end)
                item:SetScript("OnLeave", function(self) self.wash:SetVertexColor(1, 1, 1, 0) end)
                item:SetScript("OnClick", function(self)
                    set(self.value)
                    Close()
                    Changed()
                end)
                items[index] = item
            end
            item.value = choice[1]
            item.label = label .. ": " .. choice[2]
            item.text:SetText(choice[2])
            if choice[1] == get() then
                item.text:SetTextColor(Kit.Accent())
            else
                Kit.Color(item.text, C.text)
            end
            item:Show()
        end
        for index = #list + 1, #items do
            items[index]:Hide()
        end
        menu:SetHeight(8 + #list * 26)
    end

    field:SetScript("OnEnter", function() Tint(line, C.text, 0.25) end)
    field:SetScript("OnLeave", function() Tint(line, C.controlLine) end)
    field:SetScript("OnClick", function()
        if menu:IsShown() then
            Close()
            return
        end
        if openMenu then
            openMenu:Hide()
        end
        Fill()
        menu:Show()
        openMenu = menu
    end)

    function holder.Sync()
        for _, choice in ipairs(choices()) do
            if choice[1] == get() then
                current:SetText(choice[2])
            end
        end
        if menu:IsShown() then
            Fill()
        end
    end
    holder.Close = Close
    return holder
end

---------------------------------------------------------------------------
-- Scroll area: a fixed viewport over a taller child, with smooth wheel
-- scrolling and a slim bar that shows only when there is more to see.
---------------------------------------------------------------------------
function Kit.Scroll(parent, width, height)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:SetSize(width, height)
    scroll:EnableMouseWheel(true)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(width, height)
    scroll:SetScrollChild(child)

    local bar = Kit.Shape(scroll, Media.round2, "OVERLAY", 0, { 1, 1, 1, 0.04 })
    bar:SetWidth(4)
    bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 10, 0)
    bar:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 10, 0)
    local thumb = Kit.Shape(scroll, Media.round2, "OVERLAY", 1, { 1, 1, 1, 0.26 })
    thumb:SetWidth(4)

    local offset, contentHeight = 0, height
    local function Range()
        return max(0, contentHeight - height)
    end
    local function Place(value)
        offset = value
        scroll:SetVerticalScroll(value)
        local range = Range()
        bar:SetShown(range > 0)
        thumb:SetShown(range > 0)
        if range > 0 then
            local size = max(24, height * height / contentHeight)
            thumb:SetHeight(size)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 10, -(height - size) * value / range)
        end
    end

    function scroll.SetContentHeight(total)
        contentHeight = max(total, height)
        child:SetHeight(contentHeight)
        Place(min(offset, Range()))
    end

    function scroll.ScrollTo(value)
        Kit.Tween(scroll, offset, max(0, min(Range(), value)), 0.2, Place)
    end

    scroll:SetScript("OnMouseWheel", function(_, delta)
        scroll.ScrollTo(offset - delta * 70)
    end)
    scroll.child = child
    Place(0)
    return scroll
end

---------------------------------------------------------------------------
-- Navigation entry for the sidebar: icon and name, an accent bar and a
-- fading wash when chosen.
---------------------------------------------------------------------------
function Kit.NavItem(parent, label, iconFile, width)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 34)
    button.label = label
    local wash = Kit.Shape(button, Media.flat, "BACKGROUND", 0)
    wash:SetAllPoints()
    local barMark = Kit.Shape(button, Media.round2, "ARTWORK", 0)
    barMark:SetSize(3, 18)
    barMark:SetPoint("LEFT", 0, 0)
    local icon = Kit.Icon(button, 18)
    icon:SetPoint("LEFT", 18, 0)
    icon:SetTexture(iconFile)
    local text = Kit.Text(button, 14, "bold", C.dim)
    text:SetPoint("LEFT", icon, "RIGHT", 12, 0)
    text:SetText(label)

    local selected, hovered = false, false
    local function Paint()
        local r, g, b = Kit.Accent()
        barMark:SetShown(selected)
        barMark:SetVertexColor(r, g, b, 1)
        if selected then
            wash:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0.16), CreateColor(r, g, b, 0))
            Kit.Color(text, C.text)
            icon:SetDesaturated(false)
            icon:SetAlpha(1)
        else
            local a = hovered and 0.05 or 0
            wash:SetGradient("HORIZONTAL", CreateColor(1, 1, 1, a), CreateColor(1, 1, 1, a))
            Kit.Color(text, hovered and C.text or C.dim)
            icon:SetDesaturated(not hovered)
            icon:SetAlpha(hovered and 0.9 or 0.6)
        end
    end
    function button.SetSelected(on)
        selected = on
        Paint()
    end
    button:SetScript("OnEnter", function() hovered = true; Paint() end)
    button:SetScript("OnLeave", function() hovered = false; Paint() end)
    button.Sync = Paint
    Paint()
    return button
end
