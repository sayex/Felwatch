-- Felwatch: one tracker on screen.
--
-- A single widget can draw itself in every style, so changing the style of
-- a group is a relayout rather than a rebuild:
--   icons  square icon, coloured frame, glow when it needs attention
--   orbs   round icon inside a ring, with a soft glowing halo
--   bars   icon plus a timer bar with name and time
--   text   compact line: small icon, name, time
local _, ns = ...

local FX = ns.FX
local Media = ns.Media
local Try = ns.Try
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local Widget = {}
Widget.__index = Widget
ns.Widget = Widget

local CAPTION_HEIGHT = 13

local function NewText(parent, layer)
    local text = parent:CreateFontString(nil, layer or "OVERLAY")
    ns.SetFont(text, 10)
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

    -- Icon on a coloured plate; the plate showing around it is the frame
    local body = CreateFrame("Frame", nil, frame)
    body:SetFrameLevel(level + 2)
    self.body = body
    self.plate = body:CreateTexture(nil, "BACKGROUND")
    self.plate:SetTexture(Media.flat)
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

    -- Timer bar
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetFrameLevel(level + 2)
    bar:SetStatusBarTexture(Media.flat)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    bar:Hide()
    self.bar = bar
    self.barBack = bar:CreateTexture(nil, "BACKGROUND")
    self.barBack:SetTexture(Media.flat)
    self.barBack:SetAllPoints()

    -- Demon health
    local health = CreateFrame("StatusBar", nil, frame)
    health:SetFrameLevel(level + 5)
    health:SetStatusBarTexture(Media.flat)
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

    body:ClearAllPoints()
    body:SetSize(size, size)
    body:SetPoint(linear and "LEFT" or "TOP", frame, linear and "LEFT" or "TOP", 0, 0)

    local inset = style == "orbs" and max(2, floor(size * 0.06)) or (size >= 30 and 2 or 1)
    icon:ClearAllPoints()
    icon:SetPoint("TOPLEFT", body, "TOPLEFT", inset, -inset)
    icon:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -inset, inset)
    self:SetRound(style == "orbs")
    FX.FitSparkle(self.sparkle, body, size, style == "orbs")

    halo:ClearAllPoints()
    halo:SetPoint("CENTER", body, "CENTER", 0, 0)
    if style == "orbs" then
        halo:SetSize(size * 1.1, size * 1.1)
        self.haloGlow:Hide()
        self.haloDisc:Show()
    else
        halo:SetSize(size * 1.75, size * 1.75)
        self.haloGlow:Show()
        self.haloDisc:Hide()
    end

    local bar, label, value, caption, health = self.bar, self.label, self.value, self.caption, self.health
    local lineFont = max(9, min(14, floor(size * 0.52)))
    ns.SetFont(self.center, max(9, floor(size * 0.38)))
    ns.SetFont(label, lineFont)
    ns.SetFont(value, lineFont)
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
            label:SetPoint("LEFT", body, "RIGHT", 6, 0)
            value:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
            label:SetWidth(max(20, self.width - size - 56))
        else
            caption:SetPoint("TOP", body, "BOTTOM", 0, -2)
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
    -- Something missing keeps its full colour, to stand out; only idle
    -- trackers are greyed.
    icon:SetDesaturated(status == "idle")
    local tint = status == "idle" and 0.5 or 1
    icon:SetVertexColor(tint, tint, tint)
    self.plate:SetVertexColor(r, g, b)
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
    FX.SetSparkle(self.sparkle, status == "missing" and cfg.sparkle, (r + 1) / 2, (g + 1) / 2, (b + 1) / 2)

    -- Timing
    self.expires, self.duration, self.estimated = state.expires, state.duration, state.estimated
    self.fallback = state.count and tostring(state.count) or nil
    self.actionText = state.text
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
        self.bar:SetStatusBarColor(r, g, b, 0.9)
        self.barBack:SetVertexColor(theme.back[1], theme.back[2], theme.back[3], 0.85)
        if not timed then
            self.bar:SetMinMaxValues(0, 1)
            self.bar:SetValue(status == "idle" and 0 or 1)
        end
    end

    -- Text
    local text = theme.text
    self.center:SetTextColor(text[1], text[2], text[3])
    self.value:SetTextColor(text[1], text[2], text[3])
    if self.style == "text" then
        self.label:SetTextColor(r, g, b)
    else
        self.label:SetTextColor(text[1], text[2], text[3])
    end
    self.label:SetText(state.label or "")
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
