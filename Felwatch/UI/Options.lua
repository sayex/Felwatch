-- Felwatch: the options window.
--
-- A sidebar on the left (brand, one entry per page, the active profile)
-- and the page on the right: a title, a line about it, and its settings
-- in cards over two columns that scroll when they run long. Built from
-- the parts in UI/Kit.lua.
local _, ns = ...

local Kit = ns.Kit
local C = Kit.C

local Options = {}
ns.Options = Options

local WIDTH, HEIGHT = 880, 580
local SIDEBAR, PAD, COLUMN_GAP, CARD_GAP = 200, 28, 16, 14
local CONTENT_WIDTH = WIDTH - SIDEBAR - PAD * 2
local COLUMN_WIDTH = (CONTENT_WIDTH - COLUMN_GAP) / 2
local SCROLL_TOP, SCROLL_BOTTOM = 92, 20

local frame
local pages, pageOrder, navButtons = {}, {}, {}
local currentPage
local sidebarAccent, profileName

local function SpellIcon(key)
    local spell = ns.Spells[key]
    return spell and spell.icon or ns.Media.question
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local function NewPage(id, title, description, icon)
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", SIDEBAR + PAD, 0)
    page:SetSize(CONTENT_WIDTH, HEIGHT)
    page:Hide()

    local heading = Kit.Text(page, 26, "heading", C.text)
    heading:SetPoint("TOPLEFT", 0, -24)
    heading:SetText(title:upper())
    local about = Kit.Text(page, 12, "regular", C.dim)
    about:SetPoint("TOPLEFT", 0, -60)
    about:SetWidth(CONTENT_WIDTH - 40)
    about:SetWordWrap(false)
    about:SetText(description)

    page.scroll = Kit.Scroll(page, CONTENT_WIDTH, HEIGHT - SCROLL_TOP - SCROLL_BOTTOM)
    page.scroll:SetPoint("TOPLEFT", 0, -SCROLL_TOP)
    page.columns = { {}, {} }
    page.cards = {}

    -- A card in one of the two columns.
    function page:Card(cardTitle, column)
        local card = Kit.Card(self.scroll.child, cardTitle, COLUMN_WIDTH)
        local list = self.columns[column]
        list[#list + 1] = card
        self.cards[#self.cards + 1] = card
        return card
    end

    -- Stacks the cards of each column; the scroll area takes the taller.
    function page:Layout()
        local tallest = 0
        for column, list in ipairs(self.columns) do
            local y = 0
            for _, card in ipairs(list) do
                card:ClearAllPoints()
                card:SetPoint("TOPLEFT", self.scroll.child, "TOPLEFT", (column - 1) * (COLUMN_WIDTH + COLUMN_GAP), -y)
                y = y + card:GetHeight() + CARD_GAP
            end
            tallest = math.max(tallest, y - CARD_GAP)
        end
        self.scroll.SetContentHeight(tallest + 4)
    end

    function page:Sync()
        for _, card in ipairs(self.cards) do
            card:Sync()
        end
    end

    pages[id] = page
    pageOrder[#pageOrder + 1] = { id = id, title = title, icon = icon }
    return page
end

local function Percent(value)
    return ("%d%%"):format(math.floor(value * 100 + 0.5))
end

local function Seconds(value)
    if value >= 60 and value % 60 == 0 then
        return ("%d min"):format(value / 60)
    end
    return ("%s s"):format(tostring(value))
end

local function BuildGeneral()
    local page = NewPage("general", "General", "How Felwatch looks and behaves everywhere.",
        "Interface\\Icons\\INV_Misc_Gear_01")
    local cfg = function() return ns.cfg end

    local frames = page:Card("Frames", 1)
    frames:Add(Kit.Toggle(frames, "Lock frames once closed", function() return cfg().locked end, function(value)
        ns.cfg.locked = value
    end, { hint = "While this window is open you can always drag them." }))
    frames:Add(Kit.Toggle(frames, "Show sample trackers", function() return ns.GetPreview("options") end, function(value)
        ns.SetPreview("options", value)
    end, { hint = "Fill the frames with examples while you style them." }))
    frames:Add(Kit.Toggle(frames, "Minimap button", function() return ns.MinimapButton.IsEnabled() end, function(value)
        ns.MinimapButton.SetEnabled(value)
    end))
    frames:Add(Kit.Slider(frames, "Overall scale", 0.5, 2, 0.05, function() return cfg().scale end, function(value)
        ns.cfg.scale = value
    end, Percent), 10)
    frames:Add(Kit.ButtonRow(frames, {
        { "Reset positions", function() ns.ResetPositions() end },
        { "Quick setup", function() ns.Setup.Open() end },
    }))

    local look = page:Card("Look", 1)
    local themes = {}
    for _, key in ipairs(ns.ThemeOrder) do
        local theme = ns.Themes[key]
        themes[#themes + 1] = { key, theme.name, theme.accent[1], theme.accent[2], theme.accent[3] }
    end
    look:Add(Kit.Swatches(look, "Colour theme", themes, function() return cfg().theme end, function(value)
        ns.cfg.theme = value
    end))

    local behaviour = page:Card("Behaviour", 2)
    behaviour:Add(Kit.Toggle(behaviour, "Sound on proc alerts", function() return cfg().sound end, function(value)
        ns.cfg.sound = value
    end))
    behaviour:Add(Kit.Toggle(behaviour, "Hide reminders while resting", function() return cfg().hideResting end,
        function(value) ns.cfg.hideResting = value end, { hint = "In cities and inns, out of combat." }))
    behaviour:Add(Kit.Toggle(behaviour, "Target trackers only in combat", function() return cfg().targetCombatOnly end,
        function(value) ns.cfg.targetCombatOnly = value end))
    behaviour:Add(Kit.Slider(behaviour, "Buff counts as running out at", 30, 600, 30,
        function() return cfg().expiringBuff end, function(value) ns.cfg.expiringBuff = value end, Seconds), 8)
    behaviour:Add(Kit.Slider(behaviour, "Target effect running out at", 1, 10, 0.5,
        function() return cfg().expiringDot end, function(value) ns.cfg.expiringDot = value end, Seconds), 8)
    behaviour:Add(Kit.Slider(behaviour, "Warn at this many Soul Shards", 0, 10, 1,
        function() return cfg().shardWarn end, function(value) ns.cfg.shardWarn = value end), 8)
    behaviour:Add(Kit.Segmented(behaviour, "Remind me to use a Soulstone", {
        { "never", "Never" }, { "group", "In a group" }, { "always", "Always" },
    }, function() return cfg().soulstoneApply end, function(value) ns.cfg.soulstoneApply = value end))

    page:Layout()
end

local STYLE_CHOICES = { { "icons", "Icons" }, { "orbs", "Orbs" }, { "bars", "Bars" }, { "text", "Text" } }
local SHOW_CHOICES = { { "always", "Always" }, { "combat", "Combat" }, { "nocombat", "No combat" } }
local GROW_CHOICES = {
    { "CENTER", "Centre" }, { "RIGHT", "Right" }, { "LEFT", "Left" }, { "DOWN", "Down" }, { "UP", "Up" },
}
local GROUP_ICONS = { reminders = "demonArmor", target = "corruption", procs = "shadowTrance" }

local function BuildGroup(id)
    local info = ns.GroupInfo[id]
    local icon = id == "status" and ns.Sense.ShardIcon() or SpellIcon(GROUP_ICONS[id])
    local page = NewPage(id, info.title, info.hint, icon)
    local cfg = function() return ns.cfg.groups[id] end

    local display = page:Card("Display", 1)
    display:Add(Kit.Toggle(display, "Enabled", function() return cfg().enabled end, function(value)
        cfg().enabled = value
    end))
    display:Add(Kit.Segmented(display, "Style", STYLE_CHOICES, function() return cfg().style end, function(value)
        cfg().style = value
    end), 8)
    display:Add(Kit.Segmented(display, "Show", SHOW_CHOICES, function() return cfg().show end, function(value)
        cfg().show = value
    end), 8)
    display:Add(Kit.Segmented(display, "Grow", GROW_CHOICES, function() return cfg().grow end, function(value)
        cfg().grow = value
    end), 8)
    display:Add(Kit.Toggle(display, "Captions", function() return cfg().labels end, function(value)
        cfg().labels = value
    end))
    display:Add(Kit.Toggle(display, "Timers", function() return cfg().timers end, function(value)
        cfg().timers = value
    end))
    -- A proc is never missing, so it has nothing to sparkle for.
    if id ~= "procs" then
        display:Add(Kit.Toggle(display, "Sparkle when missing", function() return cfg().sparkle end, function(value)
            cfg().sparkle = value
        end))
    end

    local size = page:Card("Size", 2)
    size:Add(Kit.Slider(size, "Size", 16, 96, 2, function() return cfg().size end, function(value)
        cfg().size = value
    end), 8)
    size:Add(Kit.Slider(size, "Width (bars and text)", 100, 320, 10, function() return cfg().width end, function(value)
        cfg().width = value
    end), 8)
    size:Add(Kit.Slider(size, "Spacing", 0, 30, 1, function() return cfg().spacing end, function(value)
        cfg().spacing = value
    end), 8)
    size:Add(Kit.Slider(size, "Opacity", 0.2, 1, 0.05, function() return cfg().alpha end, function(value)
        cfg().alpha = value
    end, Percent))

    -- One switch per tracker in this group, with its icon.
    local spells = page:Card(id == "status" and "Trackers" or "Spells", 2)
    for _, def in ipairs(ns.TrackerDefs) do
        if def.group == id then
            local trackerId = def.id
            spells:Add(Kit.Toggle(spells, def.title, function() return ns.cfg.trackers[trackerId] ~= false end,
                function(value) ns.cfg.trackers[trackerId] = value end,
                { icon = function() return ns.Trackers.IconFor(def) end }))
        end
    end

    page:Layout()
end

local function BuildProfiles()
    local page = NewPage("profiles", "Profiles",
        "A profile holds every setting and position. Each character remembers its own.",
        "Interface\\Icons\\INV_Misc_Note_01")
    local active = page:Card("Active profile", 1)
    active:Add(Kit.Dropdown(active, "Profile", function()
        local list = {}
        for _, name in ipairs(ns.ProfileNames()) do
            list[#list + 1] = { name, name }
        end
        return list
    end, function() return ns.profileName end, function(value) ns.SelectProfile(value) end), 12)
    active:Add(Kit.Button(active, "New profile (copy of this one)", function() ns.NewProfile() end), 8)
    active:Add(Kit.ButtonRow(active, {
        { "Reset to defaults", function() ns.ResetProfile() end },
        { "Delete", function() ns.DeleteProfile() end, { danger = true } },
    }))

    local about = page:Card("How profiles work", 2)
    about:Add(Kit.Note(about, "Switching a profile applies it at once, positions included."))
    about:Add(Kit.Note(about, "Deleting one moves every character that used it back to Default."))
    about:Add(Kit.Note(about, "Default itself is reset rather than deleted."))
    page:Layout()
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
-- The window opens off to the left, so the frames it is used to arrange
-- are not underneath it. Once dragged, it reopens where it was left; the
-- place is kept for the account, apart from the profiles.
local function PlaceWindow()
    local saved = ns.db.optionsPos
    frame:ClearAllPoints()
    if type(saved) == "table" and type(saved.x) == "number" and type(saved.y) == "number" then
        frame:SetPoint("CENTER", UIParent, "CENTER", saved.x, saved.y)
    else
        frame:SetPoint("LEFT", UIParent, "LEFT", 20, 0)
    end
end

local function SaveWindowPosition()
    local centerX, centerY = frame:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    if not (centerX and parentX) then
        return
    end
    local ratio = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
    ns.db.optionsPos = {
        x = math.floor((centerX - parentX * ratio) + 0.5),
        y = math.floor((centerY - parentY * ratio) + 0.5),
    }
    PlaceWindow()
end

local function SelectPage(id, animate)
    local changed = currentPage ~= id
    currentPage = id
    for pageId, page in pairs(pages) do
        page:SetShown(pageId == id)
    end
    for pageId, button in pairs(navButtons) do
        button.SetSelected(pageId == id)
    end
    local page = pages[id]
    page:Sync()
    if changed and animate then
        Kit.Tween(page, 0, 1, 0.16, function(alpha) page:SetAlpha(alpha) end)
    end
end

local function Restyle()
    if not frame then
        return
    end
    local r, g, b = Kit.Accent()
    sidebarAccent:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0.7), CreateColor(r, g, b, 0))
    profileName:SetText(ns.profileName or "")
    frame.version:SetTextColor(r, g, b, 0.9)
    frame.setup.Sync()
    for _, button in pairs(navButtons) do
        button.Sync()
    end
    if currentPage then
        SelectPage(currentPage)
    end
end

local function BuildSidebar()
    local side = Kit.Shape(frame, ns.Media.roundLeft8, "BACKGROUND", -6, C.sidebar)
    side:SetPoint("TOPLEFT", 0, 0)
    side:SetPoint("BOTTOMLEFT", 0, 0)
    side:SetWidth(SIDEBAR)
    local edge = Kit.Shape(frame, ns.Media.flat, "BORDER", 1, C.divider)
    edge:SetPoint("TOPLEFT", SIDEBAR, -1)
    edge:SetPoint("BOTTOMLEFT", SIDEBAR, 1)
    edge:SetWidth(1)

    -- Brand
    local logo = Kit.Icon(frame, 30)
    logo:SetPoint("TOPLEFT", 20, -22)
    logo:SetTexture("Interface\\Icons\\INV_Misc_Gem_Amethyst_02")
    local name = Kit.Text(frame, 22, "heading", C.text)
    name:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, 1)
    name:SetText("FELWATCH")
    frame.version = Kit.Text(frame, 11, "bold")
    frame.version:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 1, -1)
    frame.version:SetText("v" .. ns.version .. "  ·  Warlock")
    sidebarAccent = Kit.Shape(frame, ns.Media.flat, "ARTWORK", 0)
    sidebarAccent:SetPoint("TOPLEFT", 20, -68)
    sidebarAccent:SetSize(SIDEBAR - 40, 1)

    for index, entry in ipairs(pageOrder) do
        local button = Kit.NavItem(frame, entry.title, entry.icon, SIDEBAR)
        button:SetPoint("TOPLEFT", 0, -84 - (index - 1) * 36)
        button:SetScript("OnClick", function() SelectPage(entry.id, true) end)
        navButtons[entry.id] = button
    end

    -- Footer: the active profile and the quick setup.
    frame.setup = Kit.Button(frame, "Quick setup", function() ns.Setup.Open() end,
        { width = SIDEBAR - 40, height = 28 })
    frame.setup:SetPoint("BOTTOMLEFT", 20, 18)
    local profileLabel = Kit.Text(frame, 10, "bold", C.faint)
    profileLabel:SetPoint("BOTTOMLEFT", frame.setup, "TOPLEFT", 0, 24)
    profileLabel:SetText("PROFILE")
    profileName = Kit.Text(frame, 13, "bold", C.text)
    profileName:SetPoint("TOPLEFT", profileLabel, "BOTTOMLEFT", 0, -3)
    profileName:SetWidth(SIDEBAR - 40)
    profileName:SetWordWrap(false)
end

local function Build()
    frame = Kit.Window("FelwatchOptions", WIDTH, HEIGHT)
    PlaceWindow()
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveWindowPosition()
    end)

    BuildGeneral()
    for _, id in ipairs(ns.GroupOrder) do
        BuildGroup(id)
    end
    BuildProfiles()
    BuildSidebar()

    -- While the window is open every frame carries a sample and an
    -- outline, and can be dragged.
    frame.onShow = function()
        ns.SetPreview("options", true)
        ns.SetArranging("options", true)
        Restyle()
    end
    frame.onHide = function()
        ns.SetPreview("options", false)
        ns.SetArranging("options", false)
    end

    -- Escape closes the window.
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "FelwatchOptions")
    end
    currentPage = "general"
end

local function Ready()
    if not ns.isWarlock then
        ns.Print("this character is not a Warlock, so there is nothing to set up.")
        return false
    end
    if not frame then
        Build()
    end
    return true
end

function Options.Open()
    if Ready() then
        frame:Show()
    end
end

function Options.Toggle()
    if Ready() then
        frame:SetShown(not frame:IsShown())
    end
end

function Options.IsOpen()
    return frame ~= nil and frame:IsShown()
end

ns:Listen("SETTINGS_CHANGED", function()
    if frame and frame:IsShown() then
        Restyle()
    end
end)

---------------------------------------------------------------------------
-- Entry in the game's own AddOns settings list, and the addon compartment.
---------------------------------------------------------------------------
local function RegisterWithGame()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
        return
    end
    local panel = CreateFrame("Frame")
    local text = Kit.Text(panel, 14, "regular", C.text)
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetText("Felwatch has its own options window.")
    local open = Kit.Button(panel, "Open Felwatch options", function() Options.Toggle() end, { width = 220 })
    open:SetPoint("TOPLEFT", 16, -44)
    local category = Settings.RegisterCanvasLayoutCategory(panel, ns.title)
    Settings.RegisterAddOnCategory(category)
end

ns:On("PLAYER_LOGIN", function()
    pcall(RegisterWithGame)
end)

function Felwatch_OnAddonCompartmentClick()
    Options.Toggle()
end
