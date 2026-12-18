-- Felwatch: colour themes, shared textures and sounds.
local _, ns = ...

-- Textures from the game client, plus Felwatch's own, all drawn by
-- tools/make_media.py: white shapes that are tinted here, and painted
-- pieces (the page, the gilded frame, the ring round an icon) whose
-- colours are part of the drawing. The Barlow fonts are under the SIL Open
-- Font License (Media/Fonts/OFL.txt).
local MEDIA = "Interface\\AddOns\\" .. ns.name .. "\\Media\\"

ns.Media = {
    flat = "Interface\\Buttons\\WHITE8x8",
    glow = "Interface\\Buttons\\UI-ActionButton-Border",
    circle = "Interface\\CharacterFrame\\TempPortraitAlphaMask",
    bar = "Interface\\TargetingFrame\\UI-StatusBar",
    question = "Interface\\Icons\\INV_Misc_QuestionMark",
    -- White shapes, tinted.
    round2 = MEDIA .. "Round2.tga",
    round4 = MEDIA .. "Round4.tga",
    disc = MEDIA .. "Circle.tga",
    shadow = MEDIA .. "Shadow.tga",
    check = MEDIA .. "Check.tga",
    gem = MEDIA .. "Gem.tga",
    bevel = MEDIA .. "Bevel.tga",
    edgeFine = MEDIA .. "EdgeFine.tga",
    grain = MEDIA .. "Grain.tga",
    iconEdge = MEDIA .. "IconEdge.tga",
    ringThin = MEDIA .. "RingThin.tga",
    -- Painted pieces.
    parchment = MEDIA .. "Parchment.tga",
    edgeGold = MEDIA .. "EdgeGold.tga",
    ring = MEDIA .. "Ring.tga",
    socket = MEDIA .. "Socket.tga",
    corner = MEDIA .. "Corner.tga",
    fonts = {
        regular = MEDIA .. "Fonts\\Barlow-Medium.ttf",
        bold = MEDIA .. "Fonts\\Barlow-SemiBold.ttf",
        heading = MEDIA .. "Fonts\\BarlowCondensed-ExtraBold.ttf",
    },
    -- The game's own font: the titles in Felwatch's windows, and all of
    -- its text when one of ours cannot be loaded.
    font = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF",
}

-- Nine-slice margins: the corners and edges of these keep their size
-- however large the shape is drawn.
local SLICES = {
    [ns.Media.round2] = 2, [ns.Media.round4] = 4, [ns.Media.shadow] = 30,
    [ns.Media.bevel] = 6, [ns.Media.edgeFine] = 6, [ns.Media.socket] = 6,
    [ns.Media.edgeGold] = 12, [ns.Media.iconEdge] = 4,
}
-- Outlines and shadows: hollow, so a client that cannot nine-slice gets
-- nothing in their place rather than a filled rectangle.
local HOLLOW = {
    [ns.Media.shadow] = true, [ns.Media.edgeFine] = true, [ns.Media.edgeGold] = true, [ns.Media.iconEdge] = true,
}

-- A texture showing one of the shapes above, tinted. A client that cannot
-- nine-slice gets a plain rectangle instead of stretched corners.
function ns.Shape(parent, file, layer, subLevel, r, g, b, a)
    local texture = parent:CreateTexture(nil, layer or "BACKGROUND", nil, subLevel or 0)
    local margin = SLICES[file]
    if margin and not texture.SetTextureSliceMargins then
        file = not HOLLOW[file] and ns.Media.flat or nil
    end
    texture:SetTexture(file)
    if margin and texture.SetTextureSliceMargins then
        texture:SetTextureSliceMargins(margin, margin, margin, margin)
        if texture.SetTextureSliceMode and Enum and Enum.UITextureSliceMode then
            texture:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
        end
    end
    if r then
        texture:SetVertexColor(r, g, b, a or 1)
    end
    return texture
end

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

-- Barlow has Latin, Greek and Vietnamese letters only; these clients get
-- the game's own font instead.
local OTHER_SCRIPTS = { ruRU = true, koKR = true, zhCN = true, zhTW = true }
local useOwnFonts = not OTHER_SCRIPTS[type(GetLocale) == "function" and GetLocale() or "enUS"]

-- role: "regular", "bold" (the default), "heading" (condensed, for large
-- figures) or "title" (the game's own font, as in its own windows).
-- On-screen text is outlined; text in Felwatch's windows passes
-- outline = false. Falls back to the game's font if ours cannot be loaded.
function ns.SetFont(fontString, size, outline, role)
    local flags = outline == false and "" or "OUTLINE"
    local path = ns.Media.font
    if role ~= "title" and useOwnFonts then
        path = ns.Media.fonts[role or "bold"] or ns.Media.fonts.bold
    end
    if fontString:SetFont(path, size, flags) == false or not fontString:GetFont() then
        fontString:SetFont(ns.Media.font, size, flags)
    end
end

-- Load the fonts as the addon loads. A window built before the client
-- has read a new font file can come up with some of its text missing.
do
    local warm = CreateFrame("Frame")
    warm:Hide()
    for _, path in pairs(ns.Media.fonts) do
        local text = warm:CreateFontString(nil, "OVERLAY")
        text:SetFont(path, 12, "")
        text:SetText("Felwatch")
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
