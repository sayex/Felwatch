-- Felwatch: the channel bar.
--
-- Your channel as a plain bar, like the game's own: the spell's icon, the
-- game's bar texture in the theme's colour, the spell's name and the time
-- left. It drains as the channel runs, or fills if you prefer. Each thing
-- it knows is drawn once:
--   lane      a thin blue strip along the bottom where a global can be spent
--             without losing anything (see Core/Channel.lua), bright where
--             each window opens and fading to where it is worth no more. A
--             window goes once it has passed. While you are in one, a blue
--             frame lights up round the bar: now is the time. It sits outside
--             the bar, so it never hides the lane, whatever the theme.
--   ticks     a fine line where each tick lands. On Wrack with your DoTs
--             under it, the ticks that matter are theirs: their bonus ticks,
--             in violet, in place of Wrack's own.
--   advice    Wrack: over where each window opens, the icon of what to cast
--             in it (Core/Channel.lua), Shadow Bolt for Nightfall in a gold
--             edge; Wrack's own icon over the end when it is to be cast again
--             a moment early. The next one is bright, the later ones dimmer.
--             While the frames are arranged, the bar's label sits under it,
--             clear of these icons.
-- The global from starting the channel and the DoTs that run out are not
-- drawn: the first window opens as that global ends, and a DoT running out
-- has its own icon.
local _, ns = ...

local Media = ns.Media
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local Bar = {}
ns.ChannelBar = Bar

local BLUE = { 0.30, 0.64, 1.00 }
local BONUS = { 0.84, 0.62, 1.00 }
local GOLD = { 0.98, 0.80, 0.28 }
local BLACK = { 0, 0, 0 }
local FILL_SHADE = 0.55   -- the fill: the theme's colour, this much of it
local FRAME = 2           -- the frame round the bar while you are in a window
local LANE_ALPHA = 0.75   -- a window still to come; the one you are in is at 1
local SAMPLE_PAUSE = 0.8  -- seconds between the preview's samples
local LATE = 0.25         -- a channel this long past its end is over, stop or no stop

local anchor, handle, body, icon, track, fill, layer, sparkFrame, spark, nameText, timeText, tail
local frameSides = {}  -- the four sides of the frame round the bar
local pools = {}
local lanes = {}       -- window -> its strip, to light the one you are in
local adviceMarks = {} -- { back, mark, window } per icon of what to cast
local shown            -- the channel on the bar: the game's, or a sample
local shownBuild       -- which build of it is drawn; pushback builds it again
local width, height = 1, 1 -- of the bar, without the icon
local sampleIndex = 0

---------------------------------------------------------------------------
-- Pieces drawn per channel, kept and reused
---------------------------------------------------------------------------
local function Pool(name, layerName, subLevel)
    pools[name] = { used = 0, items = {}, layer = layerName, subLevel = subLevel or 0 }
end

local function Take(name)
    local pool = pools[name]
    pool.used = pool.used + 1
    local texture = pool.items[pool.used]
    if not texture then
        texture = layer:CreateTexture(nil, pool.layer, nil, pool.subLevel)
        texture:SetTexture(Media.flat)
        pool.items[pool.used] = texture
    end
    texture:Show()
    return texture
end

local function ReleaseAll()
    for _, pool in pairs(pools) do
        for index = 1, #pool.items do
            pool.items[index]:Hide()
        end
        pool.used = 0
    end
    for window in pairs(lanes) do
        lanes[window] = nil
    end
    adviceMarks = {}
end

---------------------------------------------------------------------------
-- Where things go
---------------------------------------------------------------------------
local function Filling()
    return ns.cfg.channel.direction == "fill"
end

-- Across the bar, where time t of channel c is: the edge of the bar is
-- there at that moment. Draining, the channel's end is at the left.
local function X(c, t)
    local share
    if Filling() then
        share = (t - c.start) / c.length
    else
        share = (c.finish - t) / c.length
    end
    return max(0, min(1, share)) * width
end

-- A texture over the stretch of the bar from time t1 to t2, the bar's full
-- height or, given `tall`, that many pixels along its bottom.
local function Span(texture, c, t1, t2, tall)
    local x1, x2 = X(c, t1), X(c, t2)
    texture:ClearAllPoints()
    texture:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", min(x1, x2), 0)
    texture:SetSize(max(abs(x2 - x1), 1), tall or height)
end

-- A line across the bar at time t, `thick` pixels wide.
local function Line(texture, c, t, thick)
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", layer, "TOPLEFT", X(c, t) - thick / 2, 0)
    texture:SetSize(thick, height)
end

-- Blue from one end of a strip to the other, with these alphas at its left
-- and right. A client without gradients gets it in an even blue.
local function Gradient(texture, leftAlpha, rightAlpha)
    local r, g, b = BLUE[1], BLUE[2], BLUE[3]
    local ok = CreateColor and texture.SetGradient and pcall(texture.SetGradient, texture, "HORIZONTAL",
        CreateColor(r, g, b, leftAlpha), CreateColor(r, g, b, rightAlpha))
    if not ok then
        texture:SetVertexColor(r, g, b, (leftAlpha + rightAlpha) / 2)
    end
end

-- An icon above the bar at time t, in a fine edge of the given colour, kept
-- within the bar's ends.
local function AdviceMark(c, t, texture, edge, size, window)
    local back, mark = Take("adviceEdge"), Take("advice")
    local x = max(size / 2 + 1, min(width - size / 2 - 1, X(c, t)))
    back:ClearAllPoints()
    -- Clear of the frame round the bar and of the outline drawn while
    -- the frames are arranged.
    back:SetPoint("BOTTOM", layer, "TOPLEFT", x, FRAME + 4)
    back:SetSize(size + 2, size + 2)
    back:SetVertexColor(edge[1], edge[2], edge[3], 1)
    mark:ClearAllPoints()
    mark:SetPoint("CENTER", back, "CENTER", 0, 0)
    mark:SetSize(size, size)
    mark:SetTexture(texture or Media.question)
    mark:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    adviceMarks[#adviceMarks + 1] = { back = back, mark = mark, window = window }
end

local function LightFrame(open)
    for _, side in ipairs(frameSides) do
        side:SetShown(open)
    end
end

---------------------------------------------------------------------------
-- Drawing one channel
---------------------------------------------------------------------------
local function Layout(c)
    ReleaseAll()
    local cfg = ns.cfg.channel

    icon:SetTexture(c.icon or Media.question)
    nameText:SetText(cfg.name and c.name or "")
    fill:SetMinMaxValues(0, c.length)

    -- After pushback a filling bar ends short of its right end.
    tail:SetShown(Filling() and c.finish < c.start + c.length - 0.01)
    if tail:IsShown() then
        Span(tail, c, c.finish, c.start + c.length)
    end

    -- The windows, as a lane along the bottom. Its bright end is where each
    -- one opens.
    if cfg.windows then
        local tall = max(2, floor(height * 0.2 + 0.5))
        for _, window in ipairs(c.windows) do
            local lane = Take("lane")
            Span(lane, c, window.from, window.to, tall)
            local opens = window.strength
            local closes = window.flat and opens or 0.15
            if Filling() then
                Gradient(lane, opens, closes)
            else
                Gradient(lane, closes, opens)
            end
            lane:SetAlpha(LANE_ALPHA)
            lanes[window] = lane
        end
    end

    -- One set of ticks: Wrack's DoTs' bonus ticks while they are under it,
    -- the channel's own otherwise.
    if cfg.ticks then
        if c.wrack then
            for _, bonus in ipairs(c.bonus) do
                if not bonus.lost and bonus.t < c.finish then
                    local tick = Take("tick")
                    Line(tick, c, bonus.t, 2)
                    tick:SetVertexColor(BONUS[1], BONUS[2], BONUS[3], 0.95)
                end
            end
        else
            for _, t in ipairs(c.ticks) do
                local tick = Take("tick")
                Line(tick, c, t, 1)
                -- Light, to show on the dark of the bar and on the fill.
                tick:SetVertexColor(1, 1, 1, 0.4)
            end
        end
    end

    -- Wrack: what to cast in each window, and when to cast Wrack again early.
    if cfg.advice and c.advice then
        local size = max(14, floor(height * 0.9 + 0.5))
        for _, item in ipairs(c.advice) do
            local spell = ns.Spells[item.key]
            AdviceMark(c, item.window.from, spell and spell.icon, item.why == "Nightfall" and GOLD or BLACK,
                size, item.window)
        end
        if c.recast then
            AdviceMark(c, c.recast.t, ns.Spells.wrack.icon or c.icon, BLUE, size, nil)
        end
    end
end

-- The running parts: the bar's edge, the spark, the time, the window you
-- are in.
local function Tick(now)
    local c = shown
    if not c then
        return
    end
    if (c.sample and now > c.finish + SAMPLE_PAUSE) or (not c.sample and now > c.finish + LATE) then
        Bar.Update()
        return
    end
    if not c.sample and ns.cfg.channel.advice then
        -- Nightfall can come up mid-channel; this redraws the bar if so.
        ns.Channel.Poll(now)
    end
    if Filling() then
        fill:SetValue(max(0, min(c.length, now - c.start)))
    else
        fill:SetValue(max(0, min(c.length, c.finish - now)))
    end
    sparkFrame:ClearAllPoints()
    sparkFrame:SetPoint("CENTER", layer, "LEFT", X(c, now), 0)

    local open = ns.cfg.channel.windows and ns.Channel.WindowAt(c, now) or nil
    LightFrame(open ~= nil)
    for window, lane in pairs(lanes) do
        lane:SetShown(now <= window.to)
        lane:SetAlpha(window == open and 1 or LANE_ALPHA)
    end
    timeText:SetText(ns.cfg.channel.time and ns.FormatTime(max(0, c.finish - now)) or "")

    -- What to cast: the next one bright, later ones dimmer, past ones gone.
    local first = true
    for _, item in ipairs(adviceMarks) do
        local gone = item.window ~= nil and now > item.window.to
        item.back:SetShown(not gone)
        item.mark:SetShown(not gone)
        if not gone then
            local alpha = first and 1 or 0.5
            first = false
            item.back:SetAlpha(alpha)
            item.mark:SetAlpha(alpha)
        end
    end
end

---------------------------------------------------------------------------
-- Building it
---------------------------------------------------------------------------
function Bar.Create()
    anchor = CreateFrame("Frame", "FelwatchChannelBar", UIParent)
    anchor:SetSize(260, 20)
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    anchor:SetFrameStrata("MEDIUM")
    anchor:Hide()
    local level = anchor:GetFrameLevel()

    -- The icon on a black plate.
    body = CreateFrame("Frame", nil, anchor)
    body:SetFrameLevel(level + 1)
    local plate = body:CreateTexture(nil, "BACKGROUND")
    plate:SetTexture(Media.flat)
    plate:SetVertexColor(0, 0, 0)
    plate:SetAllPoints()
    icon = body:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", body, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    -- The bar over a dark back that reaches a pixel past it, as an edge.
    track = CreateFrame("Frame", nil, anchor)
    track:SetFrameLevel(level + 1)
    local back = track:CreateTexture(nil, "BACKGROUND")
    back:SetTexture(Media.flat)
    back:SetVertexColor(0, 0, 0, 0.72)
    back:SetPoint("TOPLEFT", track, "TOPLEFT", -1, 1)
    back:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT", 1, -1)
    fill = CreateFrame("StatusBar", nil, track)
    fill:SetFrameLevel(level + 2)
    fill:SetAllPoints()
    fill:SetStatusBarTexture(Media.bar)
    fill:SetMinMaxValues(0, 1)
    fill:SetValue(0)

    -- The frame that lights up round the bar, outside its black edge.
    local function Side(point1, x1, y1, point2, x2, y2)
        local side = track:CreateTexture(nil, "BACKGROUND", nil, -1)
        side:SetTexture(Media.flat)
        side:SetVertexColor(BLUE[1], BLUE[2], BLUE[3], 1)
        side:SetPoint(point1, track, point1, x1, y1)
        side:SetPoint(point2, track, point2, x2, y2)
        side:Hide()
        frameSides[#frameSides + 1] = side
    end
    local out = 1 + FRAME
    Side("TOPLEFT", -out, out, "TOPRIGHT", out, 1)
    Side("BOTTOMLEFT", -out, -1, "BOTTOMRIGHT", out, -out)
    Side("TOPLEFT", -out, 1, "BOTTOMLEFT", -1, -1)
    Side("TOPRIGHT", 1, 1, "BOTTOMRIGHT", out, -1)

    -- What is drawn on the bar, above its fill.
    layer = CreateFrame("Frame", nil, track)
    layer:SetFrameLevel(level + 3)
    layer:SetAllPoints()
    tail = layer:CreateTexture(nil, "BACKGROUND")
    tail:SetTexture(Media.flat)
    tail:SetVertexColor(0, 0, 0, 0.55)
    Pool("lane", "BORDER")
    Pool("tick", "ARTWORK")
    Pool("adviceEdge", "OVERLAY", 2)
    Pool("advice", "OVERLAY", 3)

    -- Now: a fine bright line on the bar's edge.
    sparkFrame = CreateFrame("Frame", nil, track)
    sparkFrame:SetFrameLevel(level + 4)
    sparkFrame:SetSize(2, 20)
    spark = sparkFrame:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(Media.flat)
    spark:SetVertexColor(1, 1, 1, 0.85)
    spark:SetAllPoints()

    local text = CreateFrame("Frame", nil, track)
    text:SetFrameLevel(level + 5)
    text:SetAllPoints()
    nameText = text:CreateFontString(nil, "OVERLAY")
    ns.SetFont(nameText, 11, true, "title")
    nameText:SetWordWrap(false)
    nameText:SetJustifyH("LEFT")
    nameText:SetPoint("LEFT", track, "LEFT", 5, 0)
    timeText = text:CreateFontString(nil, "OVERLAY")
    ns.SetFont(timeText, 11, true, "title")
    timeText:SetWordWrap(false)
    timeText:SetJustifyH("RIGHT")
    timeText:SetPoint("RIGHT", track, "RIGHT", -5, 0)

    -- Its label goes under the bar: above it are the icons of what to cast.
    handle = ns.UI.NewHandle(anchor, function() return ns.cfg.channel end, { badgeBelow = true })
    handle:SetAllPoints()

    anchor:SetScript("OnUpdate", function()
        Tick(GetTime())
    end)
    Bar.anchor = anchor
    -- For the tests, and for a look with /fstack.
    Bar.parts = {
        body = body, icon = icon, track = track, fill = fill, tail = tail, frame = frameSides,
        spark = spark, sparkFrame = sparkFrame, nameText = nameText, timeText = timeText, handle = handle,
        pools = pools,
    }
    ns:Listen("CHANNEL_CHANGED", Bar.Update)
end

function Bar.ApplyHandle()
    local cfg = ns.cfg.channel
    ns.UI.PaintHandle(handle, "Channel bar", ns.arranging == true and cfg.enabled)
end

function Bar.ApplySettings()
    local cfg = ns.cfg.channel
    anchor:SetScale(ns.cfg.scale)
    anchor:SetAlpha(cfg.alpha)
    anchor:ClearAllPoints()
    anchor:SetPoint("CENTER", UIParent, "CENTER", cfg.x, cfg.y)
    height = cfg.height
    anchor:SetSize(cfg.width, height)

    body:ClearAllPoints()
    body:SetPoint("LEFT", anchor, "LEFT", 0, 0)
    body:SetSize(height, height)
    body:SetShown(cfg.icon)
    local left = cfg.icon and (height + 3) or 0
    width = max(1, cfg.width - left)
    track:ClearAllPoints()
    track:SetPoint("TOPLEFT", anchor, "TOPLEFT", left, 0)
    track:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
    track:SetSize(width, height)
    sparkFrame:SetSize(2, height)

    local size = max(9, min(14, floor(height * 0.55)))
    ns.SetFont(nameText, size, true, "title")
    ns.SetFont(timeText, size, true, "title")
    nameText:SetWidth(max(20, cfg.width - left - 50))
    local theme = ns.Theme()
    local text, accent = theme.text, theme.accent
    nameText:SetTextColor(text[1], text[2], text[3])
    timeText:SetTextColor(text[1], text[2], text[3])
    fill:SetStatusBarColor(accent[1] * FILL_SHADE, accent[2] * FILL_SHADE, accent[3] * FILL_SHADE, 1)

    Bar.ApplyHandle()
    if shown then
        Layout(shown)
    end
    Bar.Update()
end

---------------------------------------------------------------------------
-- What to show: your channel, or a sample while the frames are arranged
---------------------------------------------------------------------------
-- The channel the bar should show now, if any.
local function Wanted(now)
    local cfg = ns.cfg.channel
    if not cfg.enabled then
        return nil
    end
    local c = ns.Channel.current
    if c and cfg.spells[c.key] ~= false and now <= c.finish + LATE then
        return c
    end
    if ns.preview then
        if shown and shown.sample and now <= shown.finish + SAMPLE_PAUSE then
            return shown
        end
        sampleIndex = sampleIndex + 1
        return ns.Channel.Sample(sampleIndex, now)
    end
    -- The next preview starts again from the first sample.
    sampleIndex = 0
    return nil
end

function Bar.Update()
    if not anchor then
        return
    end
    local now = GetTime()
    local c = Wanted(now)
    if c ~= shown or (c and c.built ~= shownBuild) then
        shown = c
        shownBuild = c and c.built
        if c then
            Layout(c)
        end
    end
    body:SetShown(c ~= nil and ns.cfg.channel.icon)
    track:SetShown(c ~= nil)
    anchor:SetShown(c ~= nil or (ns.arranging == true and ns.cfg.channel.enabled))
    if c then
        Tick(now)
    end
end

-- The channel on the bar right now, for the tests and the options.
function Bar.Shown()
    return shown
end
