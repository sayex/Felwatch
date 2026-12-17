-- Felwatch: the animations that make the trackers hard to miss.
local _, ns = ...

local FX = {}
ns.FX = FX

-- No effect here scales anything. On the Forever client a Scale animation
-- on a frame that holds masked textures (the round orbs) blew a proc's
-- glow up to the size of the screen, as a flash of green over everything.
-- Every effect works with alpha and movement only.

-- Breathing glow: the alpha swings between low and high, forever.
function FX.Pulse(region, low, high, period)
    local group = region:CreateAnimationGroup()
    group:SetLooping("BOUNCE")
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(low)
    alpha:SetToAlpha(high)
    alpha:SetDuration(period)
    alpha:SetSmoothing("IN_OUT")
    return group
end

-- Entrance: a quick fade in.
function FX.Pop(region)
    local group = region:CreateAnimationGroup()
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(0.18)
    alpha:SetSmoothing("OUT")
    return group
end

---------------------------------------------------------------------------
-- Sparkle: small stars that run round the edge of an icon and twinkle, for
-- something missing that needs doing now. Made only of animations, with no
-- scripts, so it also runs inside the displays the game draws itself.
---------------------------------------------------------------------------
local STAR = "Interface\\Cooldown\\star4"
local SPARKLES = 6
local POINTS = 12   -- stops on the way round; a multiple of SPARKLES
local LAP = 2.6     -- seconds for one star to go all the way round

-- POINTS stops round an icon of the given size, clockwise from the top
-- left, as offsets from its centre: along the edges of a square, or on a
-- circle for round icons.
local function Path(side, round)
    local half, points = side / 2, {}
    if round then
        for index = 0, POINTS - 1 do
            local angle = math.pi * 3 / 4 - index * 2 * math.pi / POINTS
            points[#points + 1] = { half * math.cos(angle), half * math.sin(angle) }
        end
        return points
    end
    local perSide = POINTS / 4
    local corners = { { -half, half }, { half, half }, { half, -half }, { -half, -half } }
    for corner = 1, 4 do
        local from, to = corners[corner], corners[corner % 4 + 1]
        for step = 0, perSide - 1 do
            local t = step / perSide
            points[#points + 1] = { from[1] + (to[1] - from[1]) * t, from[2] + (to[2] - from[2]) * t }
        end
    end
    return points
end

function FX.Sparkle(parent)
    local holder = CreateFrame("Frame", nil, parent)
    holder:Hide()
    local sparkle = { holder = holder, stars = {}, on = false }
    for index = 1, SPARKLES do
        local texture = holder:CreateTexture(nil, "OVERLAY")
        texture:SetTexture(STAR)
        texture:SetBlendMode("ADD")
        -- Round the edge: one step to each stop, the steps run in turn.
        local run = texture:CreateAnimationGroup()
        run:SetLooping("REPEAT")
        local steps = {}
        for step = 1, POINTS do
            local move = run:CreateAnimation("Translation")
            move:SetDuration(LAP / POINTS)
            move:SetOrder(step)
            steps[step] = move
        end
        -- Twinkle: each star at its own pace, so they never pulse together.
        local twinkle = texture:CreateAnimationGroup()
        twinkle:SetLooping("BOUNCE")
        local fade = twinkle:CreateAnimation("Alpha")
        fade:SetFromAlpha(0.15)
        fade:SetToAlpha(1)
        fade:SetDuration(0.22 + (index % 3) * 0.11)
        sparkle.stars[index] = { texture = texture, run = run, steps = steps, twinkle = twinkle }
    end
    return sparkle
end

-- Fits the sparkle to an icon: its size, and square or round.
function FX.FitSparkle(sparkle, around, side, round)
    local holder = sparkle.holder
    holder:ClearAllPoints()
    holder:SetPoint("CENTER", around, "CENTER", 0, 0)
    holder:SetSize(side, side)
    local points = Path(side, round)
    local starSize = math.max(8, math.floor(side * 0.45))
    for index, star in ipairs(sparkle.stars) do
        -- Spread evenly round the edge.
        local start = (index - 1) * POINTS / SPARKLES
        local origin = points[start + 1]
        star.texture:SetSize(starSize, starSize)
        star.texture:ClearAllPoints()
        star.texture:SetPoint("CENTER", holder, "CENTER", origin[1], origin[2])
        for step = 1, POINTS do
            local from = points[(start + step - 1) % POINTS + 1]
            local to = points[(start + step) % POINTS + 1]
            star.steps[step]:SetOffset(to[1] - from[1], to[2] - from[2])
        end
    end
    -- A running path keeps its old shape until it starts over.
    if sparkle.on then
        FX.SetSparkle(sparkle, false)
        FX.SetSparkle(sparkle, true)
    end
end

function FX.SetSparkle(sparkle, on, r, g, b)
    if r then
        for _, star in ipairs(sparkle.stars) do
            star.texture:SetVertexColor(r, g, b)
        end
    end
    on = on and true or false
    if sparkle.on == on then
        return
    end
    sparkle.on = on
    sparkle.holder:SetShown(on)
    for _, star in ipairs(sparkle.stars) do
        FX.Set(star.run, on)
        FX.Set(star.twinkle, on)
    end
end

-- Starts or stops a looping animation without restarting one that runs.
function FX.Set(group, on)
    if not group then
        return
    end
    if on then
        if not group:IsPlaying() then
            group:Play()
        end
    elseif group:IsPlaying() then
        group:Stop()
    end
end

-- Plays a one-shot animation from the start.
function FX.Fire(group)
    if not group then
        return
    end
    if group:IsPlaying() then
        group:Stop()
    end
    group:Play()
end
