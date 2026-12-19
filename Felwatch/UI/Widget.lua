-- Felwatch: one tracker on screen.
--
-- A single widget can draw itself in every style, so changing the style of
-- a group is a relayout rather than a rebuild:
--   icons  square icon, a glow and a coloured edge when it needs attention
--   orbs   round icon in a thin ring, with a soft glowing halo
--   bars   icon plus a timer bar with name and time
--   text   compact line: small icon, name, time; or the words alone
--
-- On screen a tracker is drawn as plainly as the game's own buttons, in
-- the manner of WeakAuras and EverAuras: the spell icon with a black
-- pixel round it and its time in the game's font, large and outlined.
-- One that is fine carries no colour. Colour is kept for what wants
-- attention, and it goes behind the icon, never over it: a band of the
-- status colour round the icon and a glow behind that, and the time in
-- that colour. The icon itself always keeps its own colours, so it stands
-- out against the colour behind it; only an idle tracker is greyed. A
-- round tracker's ring sits round its icon rather than on it. Rings and
-- bars are always in the status colour, and bars use the game's own bar
-- texture. The game-drawn displays in UI/Engine.lua are built from this
-- same widget, so they look the same.
local _, ns = ...

local FX = ns.FX
local Media = ns.Media
local Try = ns.Try
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local Widget = {}
Widget.__index = Widget
ns.Widget = Widget

local CAPTION_HEIGHT = 13
-- RingThin.tga has a dark line from 26.6/64 of its width from the centre,
-- then its coloured band; inside that only a faint shadow. A ring this many
-- times the icon's width starts its dark line at the icon's edge, so the
-- colour sits round the icon with nothing between them.
local RING_SCALE = 64 / 53.2

-- On-screen text is in the game's font, outlined.
local function Font(text, size)
    ns.SetFont(text, size, true, "title")
end

local function NewText(parent, layer)
    local text = parent:CreateFontString(nil, layer or "OVERLAY")
    Font(text, 10)
    text:SetWordWrap(false)
    return text
end

function Widget.New(parent)
    local self = setmetatable({}, Widget)

    local frame = CreateFrame("Frame", nil, parent)
    frame:Hide()
    self.frame = frame
    local level = frame:GetFrameLevel()

    -- Glow behind the icon
    local halo = CreateFrame("Frame", nil, frame)
    halo:SetFrameLevel(level + 1)
    halo:Hide()
    self.halo = halo
    self.haloGlow = halo:CreateTexture(nil, "BACKGROUND")
    self.haloGlow:SetTexture(Media.glow)
    self.haloGlow:SetBlendMode("ADD")
    self.haloGlow:SetAllPoints()
    self.haloDisc = halo:CreateTexture(nil, "BACKGROUND")
    self.haloDisc:SetTexture(Media.flat)
    -- Blended, not added: a soft ring of colour rather than a light source.
    self.haloDisc:SetBlendMode("BLEND")
    self.haloDisc:SetAllPoints()

    -- Icon on a black plate; the plate showing round it is its edge
    local body = CreateFrame("Frame", nil, frame)
    body:SetFrameLevel(level + 2)
    self.body = body
    -- Behind the plate, reaching past it: the status colour of a square
    -- tracker that wants attention, in a black outline. It frames the icon
    -- without covering any of it.
    self.backLine = body:CreateTexture(nil, "BACKGROUND", nil, -8)
    self.backLine:SetTexture(Media.flat)
    self.backLine:SetVertexColor(0, 0, 0)
    self.backLine:Hide()
    self.back = body:CreateTexture(nil, "BACKGROUND", nil, -7)
    self.back:SetTexture(Media.flat)
    self.back:Hide()
    self.plate = body:CreateTexture(nil, "BACKGROUND")
    self.plate:SetTexture(Media.flat)
    self.plate:SetVertexColor(0, 0, 0)
    self.plate:SetAllPoints()
    self.icon = body:CreateTexture(nil, "ARTWORK")

    -- Round masks for the orb style
    if body.CreateMaskTexture then
        local ok = pcall(function()
            self.iconMask = body:CreateMaskTexture()
            self.iconMask:SetTexture(Media.circle, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            self.iconMask:SetAllPoints(self.icon)
            self.plateMask = body:CreateMaskTexture()
            self.plateMask:SetTexture(Media.circle, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            self.plateMask:SetAllPoints(self.plate)
            self.discMask = halo:CreateMaskTexture()
            self.discMask:SetTexture(Media.circle, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            self.discMask:SetAllPoints(self.haloDisc)
            self.haloDisc:AddMaskTexture(self.discMask)
        end)
        self.canMask = ok
    end

    -- Remaining-time swipe
    local okCooldown, cooldown = pcall(CreateFrame, "Cooldown", nil, body, "CooldownFrameTemplate")
    if not okCooldown then
        cooldown = CreateFrame("Cooldown", nil, body)
    end
    cooldown:SetAllPoints(self.icon)
    cooldown:SetFrameLevel(level + 3)
    Try(cooldown.SetHideCountdownNumbers, cooldown, true)
    Try(cooldown.SetDrawEdge, cooldown, false)
    Try(cooldown.SetDrawBling, cooldown, false)
    Try(cooldown.SetReverse, cooldown, true)
    Try(cooldown.SetSwipeColor, cooldown, 0, 0, 0, 0.72)
    self.cooldown = cooldown

    -- The ring of a round tracker, round the icon and its swipe. Its band
    -- starts where the icon ends, so it frames the icon rather than
    -- covering its edge.
    local trim = CreateFrame("Frame", nil, body)
    trim:SetAllPoints()
    trim:SetFrameLevel(level + 4)
    self.ring = trim:CreateTexture(nil, "ARTWORK")
    self.ring:SetTexture(Media.ringThin)
    self.ring:SetPoint("CENTER", body, "CENTER", 0, 0)

    -- Timer bar: the game's own bar texture over a dark back that reaches
    -- a pixel past it, as an edge.
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetFrameLevel(level + 2)
    bar:SetStatusBarTexture(Media.bar)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    bar:Hide()
    self.bar = bar
    self.barBack = bar:CreateTexture(nil, "BACKGROUND")
    self.barBack:SetTexture(Media.flat)
    self.barBack:SetVertexColor(0, 0, 0, 0.72)
    self.barBack:SetPoint("TOPLEFT", -1, 1)
    self.barBack:SetPoint("BOTTOMRIGHT", 1, -1)

    -- Demon health
    local health = CreateFrame("StatusBar", nil, frame)
    health:SetFrameLevel(level + 5)
    health:SetStatusBarTexture(Media.bar)
    health:Hide()
    self.health = health
    self.healthBack = health:CreateTexture(nil, "BACKGROUND")
    self.healthBack:SetColorTexture(0, 0, 0, 0.75)
    self.healthBack:SetPoint("TOPLEFT", -1, 1)
    self.healthBack:SetPoint("BOTTOMRIGHT", 1, -1)

    -- Text sits above everything else
    local overlay = CreateFrame("Frame", nil, frame)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(level + 6)
    self.overlay = overlay
    self.center = NewText(overlay)
    self.center:SetPoint("CENTER", body, "CENTER", 0, 0)
    self.caption = NewText(overlay)
    self.label = NewText(overlay)
    self.label:SetJustifyH("LEFT")
    self.value = NewText(overlay)
    self.value:SetJustifyH("RIGHT")

    self.pulse = FX.Pulse(halo, 0.2, 1, 0.55)
    self.barPulse = FX.Pulse(bar, 0.45, 1, 0.5)
    self.textPulse = FX.Pulse(overlay, 0.4, 1, 0.5)
    self.pop = FX.Pop(frame)
    -- Stars round the icon while something is missing, above everything.
    self.sparkle = FX.Sparkle(overlay)

    return self
end

function Widget:SetRound(round)
    if self.round == round then
        return
    end
    self.round = round
    local icon, plate, cooldown = self.icon, self.plate, self.cooldown
    if round and self.canMask then
        Try(icon.AddMaskTexture, icon, self.iconMask)
        Try(plate.AddMaskTexture, plate, self.plateMask)
        Try(cooldown.SetSwipeTexture, cooldown, Media.circle)
        Try(cooldown.SetUseCircularEdge, cooldown, true)
        icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    else
        if self.canMask then
            Try(icon.RemoveMaskTexture, icon, self.iconMask)
            Try(plate.RemoveMaskTexture, plate, self.plateMask)
        end
        Try(cooldown.SetSwipeTexture, cooldown, Media.flat)
        Try(cooldown.SetUseCircularEdge, cooldown, false)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

-- Arranges the parts for a group's style and size settings.
function Widget:Layout(cfg)
    local style, size = cfg.style, cfg.size
    local linear = style == "bars" or style == "text"
    local frame, body, icon, halo = self.frame, self.body, self.icon, self.halo
    self.cfg, self.style, self.linear = cfg, style, linear
    self.width = linear and cfg.width or size
    self.height = linear and size or (size + (cfg.labels and CAPTION_HEIGHT or 0))
    frame:SetSize(self.width, self.height)

    -- The Text style can leave its icons out: words and nothing else.
    local bare = style == "text" and cfg.textIcons == false
    self.bare = bare
    body:ClearAllPoints()
    body:SetSize(size, size)
    body:SetPoint(linear and "LEFT" or "TOP", frame, linear and "LEFT" or "TOP", 0, 0)
    body:SetShown(not bare)

    -- A square icon leaves one pixel of its black plate showing. A round
    -- one is a little smaller, and its ring is sized to start where the
    -- icon ends.
    local round = style == "orbs"
    local inset = round and max(2, floor(size * 0.08 + 0.5)) or 1
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", body, "TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -inset, inset)
    self:SetRound(round)
    self.ring:SetShown(round)
    local ringSize = (size - inset * 2) * RING_SCALE
    self.ring:SetSize(ringSize, ringSize)
    FX.FitSparkle(self.sparkle, body, size, style == "orbs")

    -- The colour behind a square icon: a band of it, then a black pixel.
    local band = max(2, floor(size * 0.05 + 0.5))
    self.back:ClearAllPoints()
    self.back:SetPoint("TOPLEFT", body, "TOPLEFT", -band, band)
    self.back:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", band, -band)
    self.backLine:ClearAllPoints()
    self.backLine:SetPoint("TOPLEFT", body, "TOPLEFT", -band - 1, band + 1)
    self.backLine:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", band + 1, -band - 1)

    halo:ClearAllPoints()
    halo:SetPoint("CENTER", body, "CENTER", 0, 0)
    if style == "orbs" then
        -- A soft ring of colour just outside the ring.
        halo:SetSize(ringSize * 1.3, ringSize * 1.3)
        self.haloGlow:Hide()
        self.haloDisc:Show()
    else
        halo:SetSize(size * 1.75, size * 1.75)
        self.haloGlow:Show()
        self.haloDisc:Hide()
    end

    local bar, label, value, caption, health = self.bar, self.label, self.value, self.caption, self.health
    local lineFont = max(9, min(14, floor(size * 0.52)))
    Font(self.center, max(10, floor(size * 0.44)))
    Font(label, lineFont)
    Font(value, lineFont)
    label:ClearAllPoints()
    value:ClearAllPoints()
    caption:ClearAllPoints()
    health:ClearAllPoints()

    if style == "bars" then
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", body, "TOPRIGHT", 3, 0)
        bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        bar:Show()
        label:SetPoint("LEFT", bar, "LEFT", 5, 0)
        value:SetPoint("RIGHT", bar, "RIGHT", -5, 0)
        label:SetWidth(max(20, self.width - size - 60))
        health:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
        health:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
        health:SetHeight(3)
    else
        bar:Hide()
        if style == "text" then
            if bare then
                label:SetPoint("LEFT", frame, "LEFT", 0, 0)
                label:SetWidth(max(20, self.width - 50))
            else
                label:SetPoint("LEFT", body, "RIGHT", 6, 0)
                label:SetWidth(max(20, self.width - size - 56))
            end
            value:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
        else
            -- Clear of the colour behind a square icon.
            caption:SetPoint("TOP", body, "BOTTOM", 0, style == "icons" and -(band + 2) or -2)
            caption:SetWidth(size + (cfg.spacing or 0))
            local healthHeight = max(3, floor(size * 0.1))
            health:SetHeight(healthHeight)
            if style == "orbs" then
                health:SetPoint("TOP", body, "BOTTOM", 0, healthHeight)
                health:SetWidth(size * 0.7)
            else
                health:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 3, 3)
                health:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -3, 3)
            end
        end
    end
    label:SetShown(linear)
    value:SetShown(linear)
    caption:SetShown(not linear and cfg.labels)
    self.center:SetShown(not linear)

    -- Force the next Apply to set the swipe again.
    self.swipeStart, self.swipeDuration = nil, nil
end

function Widget:UpdateHealth()
    local unit = self.healthUnit
    local health = self.health
    if not unit or self.style == "text" then
        health:Hide()
        return
    end
    -- Health may be a secret value. A status bar accepts those as they
    -- are, so the bar stays correct without the addon reading the number.
    local current, maximum = Try(UnitHealth, unit), Try(UnitHealthMax, unit)
    if type(current) ~= "number" or type(maximum) ~= "number" then
        health:Hide()
        return
    end
    local ok = pcall(function()
        health:SetMinMaxValues(0, maximum)
        health:SetValue(current)
    end)
    health:SetShown(ok)
end

-- Draws a tracker state. Called on every refresh while the widget is shown.
function Widget:Apply(state)
    local status = state.status
    local cfg = self.cfg
    local theme = ns.Theme()
    local r, g, b = ns.StatusColor(status)
    local attention = status == "missing" or status == "expiring"
    local alert = attention or state.def.group == "procs"

    local icon = self.icon
    icon:SetTexture(state.icon or Media.question)
    -- The icon keeps its own colours whatever its status, so it stands out
    -- against the colour behind it. Only an idle tracker is greyed.
    icon:SetDesaturated(status == "idle")
    if status == "idle" then
        icon:SetVertexColor(0.5, 0.5, 0.5)
    else
        icon:SetVertexColor(1, 1, 1)
    end
    -- Only a square icon that wants attention gets the colour behind it. A
    -- round one has its ring; on a line or a bar, the bar or the words
    -- carry the colour.
    local backed = alert and not self.round and not self.linear
    self.back:SetShown(backed)
    self.backLine:SetShown(backed)
    self.back:SetVertexColor(r, g, b)
    self.ring:SetVertexColor(r, g, b)
    self.body:SetAlpha(status == "idle" and 0.55 or 1)

    -- Glow
    local glowing = alert and not self.linear
    self.halo:SetShown(glowing)
    if glowing then
        self.haloGlow:SetVertexColor(r, g, b)
        self.haloDisc:SetVertexColor(r, g, b, 0.55)
    end
    FX.Set(self.pulse, glowing)
    FX.Set(self.barPulse, attention and self.style == "bars")
    FX.Set(self.textPulse, attention and self.style == "text")
    -- Sparkle, in a lighter shade of the status colour so it reads on the
    -- coloured frame.
    -- Words alone have no icon for the stars to run round.
    FX.SetSparkle(self.sparkle, status == "missing" and cfg.sparkle and not self.bare,
        (r + 1) / 2, (g + 1) / 2, (b + 1) / 2)

    -- Timing
    self.expires, self.duration, self.estimated = state.expires, state.duration, state.estimated
    self.fallback = state.count and tostring(state.count) or nil
    -- The word that says what to do (Missing, Create, Apply) is a caption:
    -- under an icon, or after the name on a line. Captions off leaves it out.
    self.actionText = cfg.labels and state.text or nil
    self.healthUnit = state.healthUnit

    local timed = state.expires and state.expires > 0 and state.duration and state.duration > 0
    local cooldown = self.cooldown
    if timed and not self.linear and cfg.timers then
        local start = state.expires - state.duration
        if not self.swipeStart or abs(self.swipeStart - start) > 0.05 or self.swipeDuration ~= state.duration then
            self.swipeStart, self.swipeDuration = start, state.duration
            cooldown:SetCooldown(start, state.duration)
        end
    elseif self.swipeStart or not self.swipeCleared then
        self.swipeStart, self.swipeDuration, self.swipeCleared = nil, nil, true
        if cooldown.Clear then
            cooldown:Clear()
        else
            cooldown:SetCooldown(0, 0)
        end
    end

    if self.style == "bars" then
        self.bar:SetStatusBarColor(r, g, b, 1)
        if not timed then
            self.bar:SetMinMaxValues(0, 1)
            self.bar:SetValue(status == "idle" and 0 or 1)
        end
    end

    -- Text
    local text = theme.text
    -- The time is plain while all is well and takes the status colour as
    -- it runs out.
    if status == "expiring" then
        self.center:SetTextColor(r, g, b)
    else
        self.center:SetTextColor(text[1], text[2], text[3])
    end
    self.value:SetTextColor(text[1], text[2], text[3])
    if self.style == "text" then
        self.label:SetTextColor(r, g, b)
    else
        self.label:SetTextColor(text[1], text[2], text[3])
    end
    -- The user's own words for this tracker, if they gave it any.
    self.label:SetText(ns.Phrase(state.def.id) or state.label or "")
    self.caption:SetTextColor(r, g, b)
    self.caption:SetText(attention and state.text or "")
    self.health:SetStatusBarColor(theme.accent[1], theme.accent[2], theme.accent[3])

    self:UpdateHealth()
    self:Tick(GetTime())
end

-- Updates the running parts: timer text and bar fill.
function Widget:Tick(now)
    local left
    if self.expires and self.expires > 0 then
        left = self.expires - now
        if left <= 0 then
            left = nil
        end
    end
    local text
    if left and self.cfg.timers then
        text = ns.FormatTime(left)
        if self.estimated then
            text = "~" .. text
        end
    end
    if self.linear then
        self.value:SetText(text or self.fallback or self.actionText or "")
        if self.style == "bars" and left and self.duration and self.duration > 0 then
            self.bar:SetMinMaxValues(0, self.duration)
            self.bar:SetValue(min(left, self.duration))
        end
    else
        self.center:SetText(text or self.fallback or "")
    end
end

-- Entrance animation. Procs used to add a white flash on top; it read as
-- a flash of the whole screen and was taken out.
function Widget:Appear()
    FX.Fire(self.pop)
end

function Widget:Hide()
    self.frame:Hide()
    self.shown = false
    FX.SetSparkle(self.sparkle, false)
end
