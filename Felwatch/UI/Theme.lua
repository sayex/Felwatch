-- Felwatch: colour themes, shared textures and sounds.
local _, ns = ...

-- Only files that ship with the game client are used, so the addon needs
-- no media of its own.
ns.Media = {
    flat = "Interface\\Buttons\\WHITE8x8",
    glow = "Interface\\Buttons\\UI-ActionButton-Border",
    circle = "Interface\\CharacterFrame\\TempPortraitAlphaMask",
    bar = "Interface\\TargetingFrame\\UI-StatusBar",
    question = "Interface\\Icons\\INV_Misc_QuestionMark",
    font = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF",
}

-- accent: healthy and active.  missing / expiring: needs attention.
ns.Themes = {
    fel = {
        name = "Fel",
        accent = { 0.50, 1.00, 0.25 }, missing = { 1.00, 0.27, 0.22 }, expiring = { 1.00, 0.80, 0.20 },
        back = { 0.03, 0.07, 0.02 }, text = { 0.93, 1.00, 0.88 },
    },
    shadow = {
        name = "Shadow",
        accent = { 0.72, 0.48, 1.00 }, missing = { 1.00, 0.30, 0.45 }, expiring = { 1.00, 0.78, 0.32 },
        back = { 0.05, 0.03, 0.09 }, text = { 0.95, 0.90, 1.00 },
    },
    ember = {
        name = "Ember",
        accent = { 1.00, 0.56, 0.16 }, missing = { 1.00, 0.22, 0.18 }, expiring = { 1.00, 0.90, 0.36 },
        back = { 0.09, 0.04, 0.02 }, text = { 1.00, 0.95, 0.86 },
    },
    soul = {
        name = "Soul",
        accent = { 0.36, 0.86, 1.00 }, missing = { 1.00, 0.34, 0.40 }, expiring = { 1.00, 0.82, 0.30 },
        back = { 0.02, 0.05, 0.08 }, text = { 0.88, 0.97, 1.00 },
    },
    mono = {
        name = "Mono",
        accent = { 0.90, 0.90, 0.90 }, missing = { 1.00, 0.36, 0.36 }, expiring = { 1.00, 0.82, 0.30 },
        back = { 0.05, 0.05, 0.05 }, text = { 1.00, 1.00, 1.00 },
    },
}
ns.ThemeOrder = { "fel", "shadow", "ember", "soul", "mono" }

function ns.Theme()
    return ns.Themes[ns.cfg and ns.cfg.theme] or ns.Themes.fel
end

-- Colour that stands for a tracker status in the current theme.
function ns.StatusColor(status)
    local theme = ns.Theme()
    local color
    if status == "missing" then
        color = theme.missing
    elseif status == "expiring" then
        color = theme.expiring
    elseif status == "idle" then
        return 0.55, 0.55, 0.55
    else
        color = theme.accent
    end
    return color[1], color[2], color[3]
end

function ns.SetFont(fontString, size, outline)
    fontString:SetFont(ns.Media.font, size, outline == false and "" or "OUTLINE")
end

-- A one pixel frame around a region, drawn with four edge textures.
function ns.AddBorder(frame, r, g, b, a)
    local edges = {}
    for index = 1, 4 do
        local edge = frame:CreateTexture(nil, "BORDER")
        edge:SetColorTexture(r, g, b, a or 1)
        edges[index] = edge
    end
    edges[1]:SetPoint("TOPLEFT")
    edges[1]:SetPoint("TOPRIGHT")
    edges[1]:SetHeight(1)
    edges[2]:SetPoint("BOTTOMLEFT")
    edges[2]:SetPoint("BOTTOMRIGHT")
    edges[2]:SetHeight(1)
    edges[3]:SetPoint("TOPLEFT")
    edges[3]:SetPoint("BOTTOMLEFT")
    edges[3]:SetWidth(1)
    edges[4]:SetPoint("TOPRIGHT")
    edges[4]:SetPoint("BOTTOMRIGHT")
    edges[4]:SetWidth(1)
    return edges
end

function ns.ColorBorder(edges, r, g, b, a)
    for index = 1, #edges do
        edges[index]:SetColorTexture(r, g, b, a or 1)
    end
end

-- Sound kit IDs that exist in every client generation.
local SOUNDS = {
    proc = 3175,   -- map ping
}

function ns.PlaySound(kind)
    if not (ns.cfg and ns.cfg.sound) then
        return
    end
    local id = SOUNDS[kind]
    if id and PlaySound then
        pcall(PlaySound, id, "Master")
    end
end

-- 95 -> "1m", 42 -> "42", 4.2 -> "4.2"
function ns.FormatTime(seconds)
    if seconds >= 3600 then
        return ("%dh"):format(math.floor(seconds / 3600 + 0.5))
    elseif seconds >= 60 then
        return ("%dm"):format(math.floor(seconds / 60 + 0.5))
    elseif seconds >= 10 then
        return ("%d"):format(math.floor(seconds))
    end
    return ("%.1f"):format(seconds)
end
