-- Felwatch: the parts its windows are built from.
--
-- The windows are a grimoire. Its cover is dark hide in a gilded frame,
-- with the title in the game's own lettering; inside is a parchment page,
-- written in ink. Spell icons sit in gilded rings, cut stones mark what is
-- chosen, and controls that hold a colour (a tick, a slider, a choice) sit
-- in dark wells so the theme's accent reads on the pale page.
--
-- Two palettes follow from that: gold and cream on the cover, ink and
-- bronze on the page. Every part that text is read against says which it
-- is in felwatchSurface ("cover" or "paper"), so a test can catch pale
-- text on the page or dark text on the cover. The artwork is in Media/,
-- drawn by tools/make_media.py.
--
-- Motion is limited to position and transparency. Nothing scales: on the
-- Forever client a Scale animation could blow masked textures up to the
-- size of the screen (see UI/Effects.lua).
local _, ns = ...

local Kit = {}
ns.Kit = Kit

local Media = ns.Media
local Try = ns.Try
local floor, max, min = math.floor, math.max, math.min

---------------------------------------------------------------------------
-- Palette
---------------------------------------------------------------------------
local C = {
    -- The cover.
    hide = { 0.085, 0.068, 0.058 },
    gold = { 0.98, 0.82, 0.45, 1 },
    goldDim = { 0.74, 0.58, 0.30, 1 },
    cream = { 0.94, 0.89, 0.78, 1 },
    creamDim = { 0.94, 0.89, 0.78, 0.64 },
    creamFaint = { 0.94, 0.89, 0.78, 0.42 },
    -- The page.
    ink = { 0.16, 0.095, 0.045, 1 },
    inkDim = { 0.16, 0.095, 0.045, 0.74 },
    inkFaint = { 0.16, 0.095, 0.045, 0.50 },
    bronze = { 0.46, 0.30, 0.12, 1 },
    paper = { 0.89, 0.81, 0.63 },             -- the parchment itself, mid-page
    paperEdge = { 0.80, 0.70, 0.51 },         -- and near its darker edges
    -- Controls.
    plate = { 0.235, 0.170, 0.115, 1 },       -- a button at rest
    plateHover = { 0.340, 0.245, 0.160, 1 },
    plateDanger = { 0.470, 0.110, 0.085, 1 },
    well = { 0.070, 0.050, 0.040, 0.88 },     -- a track cut into the surface
    onAccent = { 0.05, 0.04, 0.03, 1 },       -- text on an accent fill
}
Kit.C = C

local ICON = "Interface\\Icons\\INV_Misc_Gem_Amethyst_02"
Kit.ICON = ICON

-- The theme's accent, for the cover and for anything in a dark well.
function Kit.Accent()
    local accent = ns.Theme().accent
    return accent[1], accent[2], accent[3]
end

-- The same hue dark enough to write with on the page.
function Kit.AccentInk()
    local accent = ns.Theme().accent
    return accent[1] * 0.42, accent[2] * 0.42, accent[3] * 0.42
end

-- The hide of the cover, with a breath of the theme in it.
function Kit.Hide()
    local back = ns.Theme().back
    return C.hide[1] * 0.55 + back[1] * 0.9, C.hide[2] * 0.55 + back[2] * 0.9, C.hide[3] * 0.55 + back[3] * 0.9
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
-- role: "regular", "bold", "heading" (condensed, for large figures) or
-- "title" (the game's font). Cream unless told otherwise, as on the cover;
-- text on the page passes one of the inks.
function Kit.Text(parent, size, role, color, layer)
    local text = parent:CreateFontString(nil, layer or "OVERLAY")
    ns.SetFont(text, size, false, role or "regular")
    Kit.Color(text, color or C.cream)
    text:SetJustifyH("LEFT")
    return text
end

-- Gilded lettering with a shadow under it, for the cover.
function Kit.Title(parent, size, color)
    local text = Kit.Text(parent, size, "title", color or C.gold)
    Try(text.SetShadowOffset, text, 1, -1)
    Try(text.SetShadowColor, text, 0, 0, 0, 0.9)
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

-- A hairline. fade: "LEFT" or "RIGHT" makes it die away towards that end.
function Kit.Rule(parent, color, fade, layer)
    local rule = parent:CreateTexture(nil, layer or "ARTWORK")
    rule:SetTexture(Media.flat)
    rule:SetHeight(1)
    function rule.Paint(r, g, b, a)
        if fade == "LEFT" then
            rule:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, a))
        elseif fade == "RIGHT" then
            rule:SetGradient("HORIZONTAL", CreateColor(r, g, b, a), CreateColor(r, g, b, 0))
        else
            rule:SetVertexColor(r, g, b, a)
        end
    end
    if color then
        rule.Paint(color[1], color[2], color[3], color[4] or 1)
    end
    return rule
end

-- A rule with a cut stone at its middle, fading out to both ends.
function Kit.Divider(parent, size)
    size = size or 10
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(size)
    local stone = Kit.Shape(holder, Media.gem, "ARTWORK", 1)
    stone:SetSize(size, size)
    stone:SetPoint("CENTER", holder, "CENTER", 0, 0)
    local left = Kit.Rule(holder, nil, "LEFT")
    left:SetPoint("LEFT", holder, "LEFT", 0, 0)
    left:SetPoint("RIGHT", stone, "LEFT", -5, 0)
    local right = Kit.Rule(holder, nil, "RIGHT")
    right:SetPoint("LEFT", stone, "RIGHT", 5, 0)
    right:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    -- line: the colour of the rule. stone: the colour of the stone.
    function holder.Paint(line, alpha, r, g, b)
        left.Paint(line[1], line[2], line[3], alpha)
        right.Paint(line[1], line[2], line[3], alpha)
        stone:SetVertexColor(r, g, b, 1)
    end
    return holder
end

-- A spell or item icon in a gilded ring. The icon is cut round where the
-- client can mask a texture; where it cannot, it sits square inside.
function Kit.RingIcon(parent, size)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(size, size)
    local icon = holder:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER", holder, "CENTER", 0, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local round = false
    if holder.CreateMaskTexture then
        round = pcall(function()
            local mask = holder:CreateMaskTexture()
            mask:SetTexture(Media.circle, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(icon)
            icon:AddMaskTexture(mask)
        end)
    end
    local inner = floor(size * (round and 0.80 or 0.55) + 0.5)
    icon:SetSize(inner, inner)
    local ring = holder:CreateTexture(nil, "OVERLAY")
    ring:SetTexture(Media.ring)
    ring:SetAllPoints()
    holder.icon, holder.ring = icon, ring

    function holder.SetIcon(file)
        icon:SetTexture(file or Media.question)
    end
    -- Off: greyed and faded, the ring with it.
    function holder.SetOn(on)
        icon:SetDesaturated(not on)
        icon:SetAlpha(on and 1 or 0.5)
        ring:SetDesaturated(not on)
        ring:SetAlpha(on and 1 or 0.6)
    end
    return holder
end

---------------------------------------------------------------------------
-- Window: the cover. Hide in a gilded frame, a header with the emblem,
-- the title and a line under it; draggable; fades in. Code that needs to
-- know when it opens or closes sets frame.onShow / frame.onHide rather
-- than the scripts, which carry the fade. frame.Paint() takes up the
-- theme again after it changed.
-- options: title, subtitle, icon
---------------------------------------------------------------------------
local HEADER = 62
Kit.HEADER = HEADER

function Kit.Window(name, width, height, options)
    options = options or {}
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
    frame.felwatchSurface = "cover"

    local shadow = Kit.Shape(frame, Media.shadow, "BACKGROUND", -8, { 0, 0, 0, 0.7 })
    shadow:SetPoint("TOPLEFT", -24, 24)
    shadow:SetPoint("BOTTOMRIGHT", 24, -24)
    -- The hide stops short of the frame's rounded corners.
    frame.back = Kit.Shape(frame, Media.grain, "BACKGROUND", -7)
    frame.back:SetPoint("TOPLEFT", 2, -2)
    frame.back:SetPoint("BOTTOMRIGHT", -2, 2)
    -- Light falling on the header from above.
    local sheen = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
    sheen:SetTexture(Media.flat)
    sheen:SetPoint("TOPLEFT", 4, -4)
    sheen:SetPoint("TOPRIGHT", -4, -4)
    sheen:SetHeight(HEADER - 4)
    sheen:SetGradient("VERTICAL", CreateColor(1, 0.9, 0.7, 0), CreateColor(1, 0.9, 0.7, 0.07))
    frame.edge = Kit.Shape(frame, Media.edgeGold, "OVERLAY", 7)
    frame.edge:SetAllPoints()

    frame.emblem = Kit.RingIcon(frame, 42)
    frame.emblem:SetPoint("TOPLEFT", 16, -10)
    frame.emblem.SetIcon(options.icon or ICON)
    frame.title = Kit.Title(frame, 20)
    frame.title:SetPoint("TOPLEFT", frame.emblem, "TOPRIGHT", 12, -3)
    frame.title:SetText(options.title or ns.title)
    frame.subtitle = Kit.Text(frame, 12, "regular", C.creamDim)
    frame.subtitle:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 1, -4)
    frame.subtitle:SetText(options.subtitle or "")

    -- The line under the header, its stone in the theme's colour.
    frame.rule = Kit.Divider(frame, 12)
    frame.rule:SetPoint("TOPLEFT", 14, -(HEADER - 6))
    frame.rule:SetPoint("TOPRIGHT", -14, -(HEADER - 6))

    function frame.Paint()
        frame.back:SetVertexColor(Kit.Hide())
        frame.rule.Paint(C.gold, 0.7, Kit.Accent())
    end
    frame.Paint()

    local fade = frame:CreateAnimationGroup()
    local alpha = fade:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(0.14)
    alpha:SetSmoothing("OUT")
    frame:SetScript("OnShow", function(self)
        fade:Play()
        self.Paint()
        if self.onShow then self.onShow(self) end
    end)
    frame:SetScript("OnHide", function(self)
        if self.onHide then self.onHide(self) end
    end)

    frame.close = Kit.CloseButton(frame)
    frame.close:SetPoint("TOPRIGHT", -16, -18)
    return frame
end

-- A cross drawn from two thin bars on a small plate; the plate reddens
-- under the mouse.
function Kit.CloseButton(window)
    local button = CreateFrame("Button", nil, window)
    button:SetSize(24, 24)
    local plate = Kit.Shape(button, Media.bevel, "BACKGROUND", 0, C.plate)
    plate:SetAllPoints()
    local edge = Kit.Shape(button, Media.edgeFine, "BORDER", 0, C.goldDim)
    edge:SetAllPoints()
    local bars = {}
    for index, angle in ipairs({ 45, -45 }) do
        local bar = button:CreateTexture(nil, "ARTWORK")
        bar:SetTexture(Media.flat)
        bar:SetSize(13, 1.8)
        bar:SetPoint("CENTER")
        bar:SetRotation(math.rad(angle))
        Tint(bar, C.gold)
        bars[index] = bar
    end
    button:SetScript("OnEnter", function()
        Tint(plate, C.plateDanger)
        Tint(edge, C.gold)
        for _, bar in ipairs(bars) do Tint(bar, C.cream) end
    end)
    button:SetScript("OnLeave", function()
        Tint(plate, C.plate)
        Tint(edge, C.goldDim)
        for _, bar in ipairs(bars) do Tint(bar, C.gold) end
    end)
    button:SetScript("OnClick", function() window:Hide() end)
    button.isClose = true
    return button
end

---------------------------------------------------------------------------
-- Page: the parchment inside the cover, with a fine gilded edge and an
-- ornament in each corner.
---------------------------------------------------------------------------
local CORNERS = {
    { "TOPLEFT", 5, -5, 0, 1, 0, 1 },
    { "TOPRIGHT", -5, -5, 1, 0, 0, 1 },
    { "BOTTOMLEFT", 5, 5, 0, 1, 1, 0 },
    { "BOTTOMRIGHT", -5, 5, 1, 0, 1, 0 },
}

function Kit.Page(parent)
    local page = CreateFrame("Frame", nil, parent)
    page.felwatchSurface = "paper"
    local paper = page:CreateTexture(nil, "BACKGROUND", nil, 0)
    paper:SetTexture(Media.parchment)
    paper:SetPoint("TOPLEFT", 1, -1)
    paper:SetPoint("BOTTOMRIGHT", -1, 1)
    local edge = Kit.Shape(page, Media.edgeFine, "BORDER", 0, C.gold)
    edge:SetAllPoints()
    -- The ornaments are gilded; on paper they are toned down to bronze.
    for _, corner in ipairs(CORNERS) do
        local ornament = page:CreateTexture(nil, "BORDER", nil, 1)
        ornament:SetTexture(Media.corner)
        ornament:SetSize(44, 44)
        ornament:SetPoint(corner[1], page, corner[1], corner[2], corner[3])
        ornament:SetTexCoord(corner[4], corner[5], corner[6], corner[7])
        ornament:SetVertexColor(0.66, 0.47, 0.24, 0.9)
    end
    return page
end

---------------------------------------------------------------------------
-- Card: a section of the page. A title in the game's lettering with a
-- rule under it; rows stack below.
---------------------------------------------------------------------------
local CARD_PAD = 8

function Kit.Card(parent, title, width)
    local card = CreateFrame("Frame", nil, parent)
    card:SetWidth(width)
    card.felwatchCard = true
    local heading = Kit.Text(card, 13, "title", C.ink)
    heading:SetPoint("TOPLEFT", CARD_PAD, -1)
    heading:SetText(title)
    local rule = Kit.Rule(card, { C.bronze[1], C.bronze[2], C.bronze[3], 0.75 }, "RIGHT")
    rule:SetPoint("TOPLEFT", CARD_PAD, -20)
    rule:SetPoint("TOPRIGHT", -CARD_PAD, -20)
    card.cursor = -30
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

-- Height of a block of wrapped text at a width: what the client measures,
-- or an estimate from its length when the font has not been measured yet.
local function WrappedHeight(fontString, text, width, size)
    local lineHeight = size + 3
    -- Barlow averages under half its size per character; the client draws
    -- it a tenth wider than its metrics. 0.56 leaves room for both.
    local estimate = math.ceil(#text * size * 0.56 / max(width, 1)) * lineHeight
    local measured = fontString:GetStringHeight() or 0
    return max(measured, estimate, lineHeight)
end
Kit.WrappedHeight = WrappedHeight

-- A line of plain text on the page, wrapped to its width.
function Kit.Note(parent, text)
    local holder = CreateFrame("Frame", nil, parent)
    local label = Kit.Text(holder, 12, "regular", C.inkDim)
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

-- Two columns of text: a short term in bold ink, and what it means.
function Kit.Pair(parent, term, meaning, termWidth)
    termWidth = termWidth or 84
    local holder = CreateFrame("Frame", nil, parent)
    local left = Kit.Text(holder, 12, "bold", C.ink)
    left:SetPoint("TOPLEFT", 0, 0)
    left:SetText(term)
    local right = Kit.Text(holder, 12, "regular", C.inkDim)
    right:SetPoint("TOPLEFT", termWidth, 0)
    right:SetWordWrap(true)
    right:SetText(meaning)
    function holder.Fit(width)
        right:SetWidth(width - termWidth)
        holder:SetHeight(WrappedHeight(right, meaning, width - termWidth, 12) + 6)
    end
    holder.Fit(240)
    return holder
end

---------------------------------------------------------------------------
-- Row hover: a faint wash of ink behind the whole row.
---------------------------------------------------------------------------
local function RowHover(row)
    local wash = Kit.Shape(row, Media.round4, "BACKGROUND", -1, { C.ink[1], C.ink[2], C.ink[3], 0 })
    wash:SetPoint("TOPLEFT", -6, 1)
    wash:SetPoint("BOTTOMRIGHT", 6, -1)
    function wash.Set(on)
        wash:SetVertexColor(C.ink[1], C.ink[2], C.ink[3], on and 0.07 or 0)
    end
    return wash
end
Kit.RowHover = RowHover

---------------------------------------------------------------------------
-- Toggle: label left, tick box right; the whole row is the button. The box
-- is a dark well, and the tick in it takes the theme's colour.
-- options.icon   function returning a texture, shown in a ring
-- options.hint   a second, dimmer line under the label
---------------------------------------------------------------------------
local BOX, RING = 20, 26

function Kit.Toggle(parent, label, get, set, options)
    options = options or {}
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(options.hint and 40 or 30)
    row.label = label
    local wash = RowHover(row)

    local x = 0
    local icon
    if options.icon then
        icon = Kit.RingIcon(row, RING)
        icon:SetPoint("LEFT", row, "LEFT", 0, 0)
        x = RING + 8
    end
    local text = Kit.Text(row, 13, "regular", C.ink)
    text:SetWordWrap(false)
    text:SetText(label)
    local hint
    if options.hint then
        hint = Kit.Text(row, 11, "regular", C.inkDim)
        hint:SetWordWrap(true)
        hint:SetText(options.hint)
    end

    -- Lays the row out for a width: the label on one line, the hint
    -- wrapped under it, the row as tall as they need.
    function row.Fit(width)
        local textWidth = width - x - BOX - 14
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

    local box = Kit.Shape(row, Media.socket, "ARTWORK", 0)
    box:SetSize(BOX, BOX)
    box:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    local boxEdge = Kit.Shape(row, Media.edgeFine, "ARTWORK", 1)
    boxEdge:SetAllPoints(box)
    -- A glow of the accent in the well, and the tick over it.
    local glow = Kit.Shape(row, Media.round2, "ARTWORK", 2)
    glow:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
    glow:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
    local tick = Kit.Shape(row, Media.check, "ARTWORK", 3)
    tick:SetSize(16, 16)
    tick:SetPoint("CENTER", box, "CENTER", 0, 0)

    local position
    local function Place(value)
        position = value
        tick:SetAlpha(value)
        glow:SetAlpha(value)
    end

    function row.Sync(animate)
        local on = get() and true or false
        local r, g, b = Kit.Accent()
        tick:SetVertexColor(r, g, b, 1)
        glow:SetVertexColor(r, g, b, 0.20)
        Tint(boxEdge, on and C.gold or C.goldDim, on and 1 or 0.7)
        if icon then
            icon.SetIcon(options.icon())
            icon.SetOn(on)
        end
        Kit.Color(text, on and C.ink or C.inkDim)
        local target = on and 1 or 0
        if position == nil then
            Place(target)
        elseif animate then
            Kit.Tween(row, position, target, 0.14, Place)
        elseif not Kit.Tweening(row) then
            Place(target)
        end
    end

    row:SetScript("OnEnter", function() wash.Set(true) end)
    row:SetScript("OnLeave", function() wash.Set(false) end)
    row:SetScript("OnClick", function()
        set(not get())
        row.Sync(true)
        Changed()
    end)
    return row
end

---------------------------------------------------------------------------
-- Slider: label and value on top; below, a track cut into the page with
-- an accent fill and a cut stone for a thumb.
---------------------------------------------------------------------------
function Kit.Slider(parent, label, minValue, maxValue, step, get, set, format)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(44)
    local text = Kit.Text(holder, 13, "regular", C.ink)
    text:SetPoint("TOPLEFT", 0, -2)
    text:SetWordWrap(false)
    text:SetText(label)
    local valueText = Kit.Text(holder, 13, "bold")
    valueText:SetPoint("TOPRIGHT", 0, -2)
    valueText:SetJustifyH("RIGHT")
    valueText:SetWidth(60)
    valueText:SetWordWrap(false)
    -- The label stops short of the value.
    function holder.Fit(width)
        text:SetWidth(width - 68)
    end

    local slider = CreateFrame("Slider", nil, holder)
    slider:SetPoint("BOTTOMLEFT", 0, 1)
    slider:SetPoint("BOTTOMRIGHT", 0, 1)
    slider:SetHeight(18)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(minValue, maxValue)
    slider:SetValueStep(step)
    Try(slider.SetObeyStepOnDrag, slider, true)
    -- No mouse wheel: over a slider it would change the value instead of
    -- scrolling the page.
    slider:EnableMouse(true)

    local track = Kit.Shape(slider, Media.round2, "BACKGROUND", 0, C.well)
    track:SetHeight(6)
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    -- The lower lip of the cut catches the light.
    local lip = slider:CreateTexture(nil, "BACKGROUND", nil, -1)
    lip:SetTexture(Media.flat)
    lip:SetHeight(1)
    lip:SetPoint("TOPLEFT", track, "BOTTOMLEFT", 2, 0)
    lip:SetPoint("TOPRIGHT", track, "BOTTOMRIGHT", -2, 0)
    lip:SetVertexColor(1, 0.95, 0.8, 0.45)
    local thumb = Kit.Shape(slider, Media.gem, "ARTWORK", 2, C.gold)
    thumb:SetSize(18, 18)
    slider:SetThumbTexture(thumb)
    -- The fill runs from the left end to the thumb, so it follows a drag.
    local fill = Kit.Shape(slider, Media.round2, "BORDER", 0)
    fill:SetHeight(4)
    fill:SetPoint("LEFT", track, "LEFT", 1, 0)
    fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)

    local function Show(value)
        valueText:SetText(format and format(value) or tostring(value))
    end
    local syncing = false
    function holder.Sync()
        local r, g, b = Kit.Accent()
        fill:SetVertexColor(r, g, b, 0.95)
        valueText:SetTextColor(Kit.AccentInk())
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
-- Segmented: one row of choices in a well; a raised plate in the theme's
-- colour slides to the chosen one.
-- choices: { { value, label }, ... }
---------------------------------------------------------------------------
local SEGMENT_H = 26

function Kit.Segmented(parent, label, choices, get, set)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(label and 50 or SEGMENT_H)
    if label then
        local text = Kit.Text(holder, 13, "regular", C.ink)
        text:SetPoint("TOPLEFT", 0, -2)
        text:SetText(label)
    end
    local bar = CreateFrame("Frame", nil, holder)
    bar:SetPoint("BOTTOMLEFT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", 0, 0)
    bar:SetHeight(SEGMENT_H)
    bar.felwatchSurface = "cover"
    Kit.Shape(bar, Media.socket, "BACKGROUND", 0):SetAllPoints()
    local pill = Kit.Shape(bar, Media.bevel, "ARTWORK", 0)

    local segments, segmentWidth, pillX = {}, 0, nil
    for index, choice in ipairs(choices) do
        local button = CreateFrame("Button", nil, bar)
        button.value = choice[1]
        button.label = label and (label .. ": " .. choice[2]) or choice[2]
        button.text = Kit.Text(button, 12, "bold", C.creamDim)
        button.text:SetPoint("CENTER", 0, 0)
        button.text:SetJustifyH("CENTER")
        button.text:SetText(choice[2])
        button:SetScript("OnClick", function()
            set(choice[1])
            holder.Sync(true)
            Changed()
        end)
        button:SetScript("OnEnter", function(self)
            if get() ~= self.value then Kit.Color(self.text, C.cream) end
        end)
        button:SetScript("OnLeave", function(self)
            if get() ~= self.value then Kit.Color(self.text, C.creamDim) end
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
        pill:SetVertexColor(r, g, b, 1)
        local chosen = 1
        for index, button in ipairs(segments) do
            local selected = button.value == get()
            if selected then
                chosen = index
            end
            Kit.Color(button.text, selected and C.onAccent or C.creamDim)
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
-- Switches: a label, and on the same line sets of small plates that are
-- each on or off by themselves. A plate that is on is raised in the theme's
-- colour.
-- sets: { { { value, label, width }, ... }, ... }, one well per set
---------------------------------------------------------------------------
local SWITCH_H, SET_GAP = 24, 12

function Kit.Switches(parent, label, sets, get, set, options)
    options = options or {}
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(30)
    local x, icon = 0, nil
    if options.icon then
        icon = Kit.RingIcon(holder, RING)
        icon:SetPoint("LEFT", holder, "LEFT", 0, 0)
        x = RING + 8
    end
    local text = Kit.Text(holder, 13, "regular", C.ink)
    text:SetPoint("LEFT", x, 0)
    text:SetWordWrap(false)
    text:SetText(label)

    local plates, taken = {}, 0
    -- From the right edge inwards, so the wells line up between rows.
    for setIndex = #sets, 1, -1 do
        local choices = sets[setIndex]
        local well = CreateFrame("Frame", nil, holder)
        well.felwatchSurface = "cover"
        well:SetPoint("RIGHT", holder, "RIGHT", -taken, 0)
        Kit.Shape(well, Media.socket, "BACKGROUND", 0):SetAllPoints()
        local width = 2
        for _, choice in ipairs(choices) do
            local value = choice[1]
            local button = CreateFrame("Button", nil, well)
            button.value = value
            button.label = label .. ": " .. choice[2]
            button:SetPoint("LEFT", well, "LEFT", width, 0)
            button:SetSize(choice[3], SWITCH_H - 4)
            button.plate = Kit.Shape(button, Media.bevel, "ARTWORK", 0)
            button.plate:SetPoint("TOPLEFT", 1, 0)
            button.plate:SetPoint("BOTTOMRIGHT", -1, 0)
            button.text = Kit.Text(button, 12, "bold", C.creamDim)
            button.text:SetPoint("CENTER", 0, 0)
            button.text:SetWidth(choice[3] - 4)
            button.text:SetJustifyH("CENTER")
            button.text:SetWordWrap(false)
            button.text:SetText(choice[2])
            button:SetScript("OnClick", function()
                set(value, not get(value))
                holder.Sync()
                Changed()
            end)
            button:SetScript("OnEnter", function(self)
                if not get(value) then Kit.Color(self.text, C.cream) end
            end)
            button:SetScript("OnLeave", function(self)
                if not get(value) then Kit.Color(self.text, C.creamDim) end
            end)
            plates[#plates + 1] = button
            width = width + choice[3]
        end
        well:SetSize(width + 2, SWITCH_H)
        taken = taken + width + 2 + SET_GAP
    end

    function holder.Fit(width)
        text:SetWidth(width - x - taken)
    end

    function holder.Sync()
        local r, g, b = Kit.Accent()
        for _, button in ipairs(plates) do
            local on = get(button.value) and true or false
            button.plate:SetVertexColor(r, g, b, 1)
            button.plate:SetShown(on)
            Kit.Color(button.text, on and C.onAccent or C.creamDim)
        end
        if icon then
            icon.SetIcon(options.icon())
        end
    end
    return holder
end

---------------------------------------------------------------------------
-- Swatches: one cut stone per theme, a gilded ring round the chosen one.
-- list: { { value, name, r, g, b }, ... }
---------------------------------------------------------------------------
function Kit.Swatches(parent, label, list, get, set)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(66)
    local text = Kit.Text(holder, 13, "regular", C.ink)
    text:SetPoint("TOPLEFT", 0, -2)
    text:SetText(label)
    local chosenName = Kit.Text(holder, 13, "bold")
    chosenName:SetPoint("TOPRIGHT", 0, -2)
    chosenName:SetJustifyH("RIGHT")

    local swatches = {}
    for index, entry in ipairs(list) do
        local button = CreateFrame("Button", nil, holder)
        button:SetSize(36, 36)
        button:SetPoint("BOTTOMLEFT", (index - 1) * 44, 0)
        button.value = entry[1]
        button.label = label .. ": " .. entry[2]
        button.ring = button:CreateTexture(nil, "BACKGROUND")
        button.ring:SetTexture(Media.ring)
        button.ring:SetAllPoints()
        button.ring:SetAlpha(0)
        local stone = Kit.Shape(button, Media.gem, "ARTWORK", 0, { entry[3], entry[4], entry[5], 1 })
        stone:SetSize(22, 22)
        stone:SetPoint("CENTER", button, "CENTER", 0, 0)
        button:SetScript("OnClick", function()
            set(entry[1])
            Changed()
        end)
        button:SetScript("OnEnter", function(self)
            if get() ~= self.value then self.ring:SetAlpha(0.45) end
        end)
        button:SetScript("OnLeave", function(self)
            if get() ~= self.value then self.ring:SetAlpha(0) end
        end)
        swatches[index] = button
    end

    function holder.Sync()
        for index, button in ipairs(swatches) do
            if button.value == get() then
                button.ring:SetAlpha(1)
                chosenName:SetText(list[index][2])
            else
                button.ring:SetAlpha(0)
            end
        end
        chosenName:SetTextColor(Kit.AccentInk())
    end
    return holder
end

---------------------------------------------------------------------------
-- Buttons: a raised plate with a fine gilded edge. options.primary fills
-- it with the accent; options.danger turns its hover red.
---------------------------------------------------------------------------
function Kit.Button(parent, label, onClick, options)
    options = options or {}
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(options.width or 140, options.height or 28)
    button.label = label
    button.felwatchSurface = "cover"
    local fill = Kit.Shape(button, Media.bevel, "BACKGROUND", 0)
    fill:SetAllPoints()
    local line = Kit.Shape(button, Media.edgeFine, "BORDER", 0)
    line:SetAllPoints()
    local text = Kit.Text(button, 13, "bold")
    text:SetPoint("CENTER", 0, 0)
    text:SetJustifyH("CENTER")
    text:SetText(label)

    local hovered = false
    local function Paint()
        if options.primary then
            local r, g, b = Kit.Accent()
            local level = hovered and 1 or 0.86
            fill:SetVertexColor(r * level, g * level, b * level, 1)
            Tint(line, C.gold)
            Kit.Color(text, C.onAccent)
        elseif hovered then
            Tint(fill, options.danger and C.plateDanger or C.plateHover)
            Tint(line, C.gold)
            Kit.Color(text, C.gold)
        else
            Tint(fill, C.plate)
            Tint(line, C.goldDim)
            Kit.Color(text, C.cream)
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
    holder:SetHeight(28)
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
-- Dropdown: a well showing the choice; a click opens a list below it.
-- choices: function returning { { value, label }, ... }. An entry
-- { header = "Text" } is a caption that starts a set and cannot be picked.
-- A long list shows MENU_ROWS entries at a time and scrolls with the wheel.
-- options.preview: function(value). Puts a speaker button beside the well
-- that plays the current choice, and plays each choice as it is picked.
---------------------------------------------------------------------------
local openMenu
local MENU_ROWS, MENU_ROW = 10, 26

function Kit.Dropdown(parent, label, choices, get, set, options)
    options = options or {}
    local preview = options.preview
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(54)
    local text = Kit.Text(holder, 13, "regular", C.ink)
    text:SetPoint("TOPLEFT", 0, -2)
    text:SetText(label)

    local field = CreateFrame("Button", nil, holder)
    field:SetPoint("BOTTOMLEFT", 0, 0)
    field:SetPoint("BOTTOMRIGHT", preview and -36 or 0, 0)
    field:SetHeight(28)
    field.label = label
    field.felwatchSurface = "cover"
    Kit.Shape(field, Media.socket, "BACKGROUND", 0):SetAllPoints()
    local line = Kit.Shape(field, Media.edgeFine, "BORDER", 0, C.goldDim)
    line:SetAllPoints()
    local current = Kit.Text(field, 13, "bold")
    current:SetPoint("LEFT", 12, 0)
    current:SetPoint("RIGHT", -30, 0)
    current:SetWordWrap(false)
    -- Chevron: two short bars meeting at a point below them. A positive
    -- rotation turns a texture counter-clockwise.
    for index, angle in ipairs({ 40, -40 }) do
        local bar = field:CreateTexture(nil, "ARTWORK")
        bar:SetTexture(Media.flat)
        bar:SetSize(7, 1.6)
        bar:SetPoint("RIGHT", -12 - (index - 1) * 5, 0)
        bar:SetRotation(math.rad(angle))
        Tint(bar, C.gold)
    end

    if preview then
        local play = CreateFrame("Button", nil, holder)
        play:SetSize(28, 28)
        play:SetPoint("BOTTOMRIGHT", 0, 0)
        play.label = "Play " .. label:lower()
        play.felwatchSurface = "cover"
        local fill = Kit.Shape(play, Media.bevel, "BACKGROUND", 0)
        fill:SetAllPoints()
        local edge = Kit.Shape(play, Media.edgeFine, "BORDER", 0)
        edge:SetAllPoints()
        local icon = play:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(Media.speaker)
        icon:SetSize(18, 18)
        icon:SetPoint("CENTER", 0, 0)
        local function Paint(hovered)
            Tint(fill, hovered and C.plateHover or C.plate)
            Tint(edge, hovered and C.gold or C.goldDim)
            Tint(icon, hovered and C.gold or C.cream)
        end
        play:SetScript("OnEnter", function() Paint(true) end)
        play:SetScript("OnLeave", function() Paint(false) end)
        play:SetScript("OnClick", function() preview(get()) end)
        Paint(false)
        holder.play = play
    end

    -- The list belongs to the window rather than the field, so a page that
    -- scrolls cannot cut it off at its edge. It goes when the field does.
    local window = holder
    while window:GetParent() and window:GetParent() ~= UIParent do
        window = window:GetParent()
    end
    local menu = CreateFrame("Frame", nil, window)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:EnableMouseWheel(true)
    menu:Hide()
    Kit.Shape(menu, Media.round4, "BACKGROUND", 0, { 0.085, 0.066, 0.054, 0.98 }):SetAllPoints()
    Kit.Shape(menu, Media.edgeFine, "BORDER", 0, C.gold):SetAllPoints()
    -- How far down a long list is: a slim gold bar along the right.
    local thumb = Kit.Shape(menu, Media.round2, "OVERLAY", 0, { C.gold[1], C.gold[2], C.gold[3], 0.7 })
    thumb:SetWidth(3)
    thumb:Hide()
    local items = {}
    -- What the list holds while it is open, and how many entries of it
    -- are scrolled past.
    local list, first = {}, 0

    local function Close()
        menu:Hide()
        if openMenu == menu then
            openMenu = nil
        end
    end
    field:SetScript("OnHide", Close)

    -- Below the field, or above it when the screen ends first.
    local function Place()
        menu:ClearAllPoints()
        local bottom, top, screen = field:GetBottom(), field:GetTop(), UIParent:GetTop()
        if bottom and top and screen then
            screen = screen * UIParent:GetEffectiveScale() / field:GetEffectiveScale()
            if bottom - 4 - menu:GetHeight() < 0 and screen - top > bottom then
                menu:SetPoint("BOTTOMLEFT", field, "TOPLEFT", 0, 4)
                menu:SetPoint("BOTTOMRIGHT", field, "TOPRIGHT", 0, 4)
                return
            end
        end
        menu:SetPoint("TOPLEFT", field, "BOTTOMLEFT", 0, -4)
        menu:SetPoint("TOPRIGHT", field, "BOTTOMRIGHT", 0, -4)
    end

    local function Row(index)
        local item = items[index]
        if item then
            return item
        end
        item = CreateFrame("Button", nil, menu)
        item:SetHeight(MENU_ROW)
        item:SetPoint("TOPLEFT", 4, -4 - (index - 1) * MENU_ROW)
        item:SetPoint("TOPRIGHT", -8, -4 - (index - 1) * MENU_ROW)
        item.felwatchSurface = "cover"
        item.wash = Kit.Shape(item, Media.round4, "BACKGROUND", 0, { 1, 0.9, 0.7, 0 })
        item.wash:SetAllPoints()
        item.text = Kit.Text(item, 13, "regular")
        item.text:SetPoint("LEFT", 8, 0)
        -- The caption over a set: small gold capitals on a faint rule.
        item.caption = Kit.Text(item, 10, "bold", C.goldDim)
        item.caption:SetPoint("BOTTOMLEFT", 8, 5)
        item.rule = Kit.Rule(item, { C.goldDim[1], C.goldDim[2], C.goldDim[3], 0.45 }, "RIGHT")
        item.rule:SetPoint("BOTTOMLEFT", 8, 2)
        item.rule:SetPoint("BOTTOMRIGHT", -8, 2)
        item:SetScript("OnEnter", function(self)
            if not self.header then
                self.wash:SetVertexColor(1, 0.9, 0.7, 0.09)
            end
        end)
        item:SetScript("OnLeave", function(self) self.wash:SetVertexColor(1, 0.9, 0.7, 0) end)
        item:SetScript("OnClick", function(self)
            if self.header then
                return
            end
            set(self.value)
            Close()
            Changed()
            if preview then
                preview(self.value)
            end
        end)
        items[index] = item
        return item
    end

    local function Fill()
        local shown = min(#list, MENU_ROWS)
        first = max(0, min(first, #list - shown))
        for index = 1, shown do
            local choice = list[first + index]
            local item = Row(index)
            item.wash:SetVertexColor(1, 0.9, 0.7, 0)
            if choice.header then
                item.header, item.value = true, nil
                item.label = label .. ": " .. choice.header
                item.caption:SetText(choice.header:upper())
                item.caption:Show()
                item.rule:Show()
                item.text:Hide()
            else
                item.header, item.value = nil, choice[1]
                item.label = label .. ": " .. choice[2]
                item.text:SetText(choice[2])
                if choice[1] == get() then
                    item.text:SetTextColor(Kit.Accent())
                else
                    Kit.Color(item.text, C.cream)
                end
                item.text:Show()
                item.caption:Hide()
                item.rule:Hide()
            end
            item:Show()
        end
        for index = shown + 1, #items do
            items[index]:Hide()
        end
        menu:SetHeight(8 + shown * MENU_ROW)
        if #list > shown then
            local track = shown * MENU_ROW
            local size = max(20, track * shown / #list)
            thumb:SetHeight(size)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -3, -4 - (track - size) * first / (#list - shown))
            thumb:Show()
        else
            thumb:Hide()
        end
    end

    menu:SetScript("OnMouseWheel", function(_, delta)
        first = first - delta * 3
        Fill()
    end)

    field:SetScript("OnEnter", function() Tint(line, C.gold) end)
    field:SetScript("OnLeave", function() Tint(line, C.goldDim) end)
    field:SetScript("OnClick", function()
        if menu:IsShown() then
            Close()
            return
        end
        if openMenu then
            openMenu:Hide()
        end
        list = choices()
        -- Open with the current choice in view, near the middle.
        first = 0
        for index, choice in ipairs(list) do
            if not choice.header and choice[1] == get() and index > MENU_ROWS then
                first = index - floor(MENU_ROWS / 2)
            end
        end
        Fill()
        Place()
        menu:Show()
        openMenu = menu
    end)

    function holder.Sync()
        for _, choice in ipairs(choices()) do
            if not choice.header and choice[1] == get() then
                current:SetText(choice[2])
            end
        end
        if menu:IsShown() then
            list = choices()
            Fill()
        end
    end
    holder.Close = Close
    holder.menu = menu
    return holder
end

---------------------------------------------------------------------------
-- Input: a name on the left, a well to type in on the right. What is typed
-- is kept on Enter or on leaving the field; Escape puts back what was
-- there. options.placeholder: function returning the faint text shown
-- while the field is empty.
---------------------------------------------------------------------------
function Kit.Input(parent, label, get, set, options)
    options = options or {}
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(30)
    local text = Kit.Text(holder, 13, "regular", C.ink)
    text:SetPoint("LEFT", 0, 0)
    text:SetWordWrap(false)
    text:SetText(label)

    local field = CreateFrame("EditBox", nil, holder)
    field:SetHeight(24)
    field:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    field.label = label
    field.felwatchSurface = "cover"
    field:SetAutoFocus(false)
    field:SetMaxLetters(options.maxLetters or 40)
    ns.SetFont(field, 13, false, "regular")
    field:SetTextColor(C.cream[1], C.cream[2], C.cream[3], 1)
    Try(field.SetTextInsets, field, 8, 8, 0, 0)
    Kit.Shape(field, Media.socket, "BACKGROUND", 0):SetAllPoints()
    local line = Kit.Shape(field, Media.edgeFine, "BORDER", 0, C.goldDim)
    line:SetAllPoints()
    local placeholder = Kit.Text(field, 13, "regular", C.creamFaint)
    placeholder:SetPoint("LEFT", 8, 0)
    placeholder:SetWordWrap(false)

    function holder.Fit(width)
        local fieldWidth = floor(width * 0.5)
        field:SetWidth(fieldWidth)
        text:SetWidth(width - fieldWidth - 10)
        placeholder:SetWidth(fieldWidth - 16)
    end
    holder.Fit(260)

    local function Empty()
        return (field:GetText() or "") == ""
    end
    local function Keep()
        local typed = field:GetText() or ""
        if typed ~= (get() or "") then
            set(typed)
            Changed()
        end
    end
    field:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    field:SetScript("OnEscapePressed", function(self)
        self:SetText(get() or "")
        self:ClearFocus()
    end)
    field:SetScript("OnEditFocusGained", function() Tint(line, C.gold) end)
    field:SetScript("OnEditFocusLost", function()
        Tint(line, C.goldDim)
        Keep()
    end)
    field:SetScript("OnTextChanged", function() placeholder:SetShown(Empty()) end)

    function holder.Sync()
        -- Not while it is being typed in: a change elsewhere must not
        -- wipe a half-written phrase.
        if not field:HasFocus() then
            field:SetText(get() or "")
        end
        placeholder:SetText(options.placeholder and options.placeholder() or "")
        placeholder:SetShown(Empty())
    end
    holder.field = field
    return holder
end

---------------------------------------------------------------------------
-- Scroll area: a fixed viewport over a taller child, with smooth wheel
-- scrolling and a slim bronze bar that shows only when there is more.
---------------------------------------------------------------------------
function Kit.Scroll(parent, width, height)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:SetSize(width, height)
    scroll:EnableMouseWheel(true)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(width, height)
    scroll:SetScrollChild(child)

    local bar = Kit.Shape(scroll, Media.round2, "OVERLAY", 0, { C.ink[1], C.ink[2], C.ink[3], 0.12 })
    bar:SetWidth(4)
    bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 12, 0)
    bar:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 12, 0)
    local thumb = Kit.Shape(scroll, Media.round2, "OVERLAY", 1, { C.bronze[1], C.bronze[2], C.bronze[3], 0.85 })
    thumb:SetWidth(4)

    -- Where the page runs on past the viewport it fades into the paper
    -- rather than being cut off. The veil takes no mouse input.
    local veil = CreateFrame("Frame", nil, scroll)
    veil:SetAllPoints()
    veil:SetFrameLevel(scroll:GetFrameLevel() + 40)
    local function Fade(edge, color, low, high)
        local fade = veil:CreateTexture(nil, "OVERLAY")
        fade:SetTexture(Media.flat)
        fade:SetHeight(28)
        fade:SetPoint(edge .. "LEFT", veil, edge .. "LEFT", -6, 0)
        fade:SetPoint(edge .. "RIGHT", veil, edge .. "RIGHT", 6, 0)
        fade:SetGradient("VERTICAL", CreateColor(color[1], color[2], color[3], low),
            CreateColor(color[1], color[2], color[3], high))
        return fade
    end
    local above = Fade("TOP", C.paper, 0, 0.96)
    local below = Fade("BOTTOM", C.paperEdge, 0.96, 0)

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
        above:SetShown(value > 0.5)
        below:SetShown(value < range - 0.5)
        if range > 0 then
            local size = max(24, height * height / contentHeight)
            thumb:SetHeight(size)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 12, -(height - size) * value / range)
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
-- Sidebar: a heading for a set of pages, and an entry for each page: its
-- icon in a ring and its name. The chosen one is a raised plate in the
-- theme's colour with a gilded edge.
---------------------------------------------------------------------------
function Kit.NavLabel(parent, label, width)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width, 18)
    local text = Kit.Text(holder, 10, "bold", C.goldDim)
    text:SetPoint("TOPLEFT", 18, -1)
    text:SetText(label:upper())
    local rule = Kit.Rule(holder, { C.goldDim[1], C.goldDim[2], C.goldDim[3], 0.55 }, "RIGHT")
    rule:SetPoint("BOTTOMLEFT", 18, 0)
    rule:SetPoint("BOTTOMRIGHT", -12, 0)
    return holder
end

function Kit.NavItem(parent, label, iconFile, width)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 32)
    button.label = label
    local plate = Kit.Shape(button, Media.bevel, "BACKGROUND", 0)
    plate:SetPoint("TOPLEFT", 8, -1)
    plate:SetPoint("BOTTOMRIGHT", -8, 1)
    local edge = Kit.Shape(button, Media.edgeFine, "BORDER", 0)
    edge:SetAllPoints(plate)
    local icon = Kit.RingIcon(button, 24)
    icon:SetPoint("LEFT", button, "LEFT", 16, 0)
    icon.SetIcon(iconFile)
    local text = Kit.Text(button, 13, "bold", C.creamDim)
    text:SetPoint("LEFT", icon, "RIGHT", 9, 0)
    text:SetText(label)

    local selected, hovered = false, false
    local function Paint()
        if selected then
            local r, g, b = Kit.Accent()
            -- The accent, sunk well into the hide: a tinted plate, not a
            -- bright one.
            plate:SetVertexColor(0.10 + r * 0.24, 0.08 + g * 0.24, 0.07 + b * 0.24, 1)
            Tint(edge, C.goldDim)
            Kit.Color(text, C.gold)
            icon:SetAlpha(1)
        else
            plate:SetVertexColor(1, 0.9, 0.7, hovered and 0.07 or 0)
            edge:SetVertexColor(1, 1, 1, 0)
            Kit.Color(text, hovered and C.cream or C.creamDim)
            icon:SetAlpha(hovered and 1 or 0.78)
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

---------------------------------------------------------------------------
-- Tile: one figure at a glance, in a dark well on the page. An icon in a
-- ring, a small label, the figure, and a line under it.
---------------------------------------------------------------------------
function Kit.Tile(parent, width, height)
    local tile = CreateFrame("Frame", nil, parent)
    tile:SetSize(width, height)
    tile.felwatchSurface = "cover"
    Kit.Shape(tile, Media.socket, "BACKGROUND", 0):SetAllPoints()
    Kit.Shape(tile, Media.edgeFine, "BORDER", 0, { C.goldDim[1], C.goldDim[2], C.goldDim[3], 0.85 }):SetAllPoints()
    local icon = Kit.RingIcon(tile, 34)
    icon:SetPoint("LEFT", tile, "LEFT", 10, 0)
    local textWidth = width - 52 - 8
    local label = Kit.Text(tile, 10, "bold", C.creamDim)
    label:SetPoint("TOPLEFT", 52, -10)
    label:SetWidth(textWidth)
    label:SetWordWrap(false)
    local figure = Kit.Text(tile, 20, "heading", C.gold)
    figure:SetPoint("TOPLEFT", 52, -22)
    figure:SetWidth(textWidth)
    figure:SetWordWrap(false)
    local caption = Kit.Text(tile, 11, "regular", C.creamDim)
    caption:SetPoint("BOTTOMLEFT", 52, 9)
    caption:SetWidth(textWidth)
    caption:SetWordWrap(false)

    -- words: the figure is a name rather than a number, set smaller.
    function tile.Set(iconFile, labelText, figureText, captionText, words)
        icon.SetIcon(iconFile)
        label:SetText(labelText:upper())
        ns.SetFont(figure, words and 15 or 20, false, words and "bold" or "heading")
        figure:ClearAllPoints()
        figure:SetPoint("TOPLEFT", 52, words and -25 or -22)
        figure:SetText(figureText)
        caption:SetText(captionText)
    end
    return tile
end
