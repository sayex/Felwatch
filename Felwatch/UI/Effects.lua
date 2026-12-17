-- Felwatch: the animations that make the trackers hard to miss.
local _, ns = ...

local FX = {}
ns.FX = FX

-- The scale setters were renamed between client generations.
local function SetScaleRange(animation, from, to)
    if animation.SetScaleFrom then
        animation:SetScaleFrom(from, from)
        animation:SetScaleTo(to, to)
    elseif animation.SetFromScale then
        animation:SetFromScale(from, from)
        animation:SetToScale(to, to)
    end
end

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

-- Radar ping: grows outward while fading, then starts over.
function FX.Ping(region, toScale, period)
    local group = region:CreateAnimationGroup()
    group:SetLooping("REPEAT")
    local scale = group:CreateAnimation("Scale")
    SetScaleRange(scale, 1, toScale)
    scale:SetDuration(period)
    scale:SetSmoothing("OUT")
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0.85)
    alpha:SetToAlpha(0)
    alpha:SetDuration(period)
    return group
end

-- Entrance: the widget lands slightly oversized and settles.
function FX.Pop(region)
    local group = region:CreateAnimationGroup()
    local scale = group:CreateAnimation("Scale")
    SetScaleRange(scale, 1.45, 1)
    scale:SetDuration(0.22)
    scale:SetSmoothing("OUT")
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(0.14)
    return group
end

-- A single bright flash that fades out.
function FX.Flash(region)
    local group = region:CreateAnimationGroup()
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0.9)
    alpha:SetToAlpha(0)
    alpha:SetDuration(0.5)
    alpha:SetSmoothing("OUT")
    return group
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
