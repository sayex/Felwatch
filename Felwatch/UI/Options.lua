-- Felwatch: the options window. Built from plain frames so it does not
-- depend on any Blizzard template or library.
local _, ns = ...

local Options = {}
ns.Options = Options

local WIDTH, HEIGHT, NAV_WIDTH = 680, 520, 150
local COLUMN_WIDTH, COLUMN_GAP = 232, 22
local frame
local pages, pageOrder, navButtons = {}, {}, {}
local currentPage

local function Accent()
    local accent = ns.Theme().accent
    return accent[1], accent[2], accent[3]
end

local function Changed()
    ns:Fire("SETTINGS_CHANGED")
end

local function NewText(parent, size, r, g, b)
    local text = parent:CreateFontString(nil, "OVERLAY")
    ns.SetFont(text, size or 12, false)
    text:SetTextColor(r or 0.92, g or 0.92, b or 0.92)
    text:SetJustifyH("LEFT")
    return text
end

---------------------------------------------------------------------------
-- Controls. Each has a Sync function that shows the current setting.
---------------------------------------------------------------------------
local function Check(parent, label, get, set)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(COLUMN_WIDTH, 22)
    local box = CreateFrame("Frame", nil, button)
    box:SetSize(16, 16)
    box:SetPoint("LEFT", 0, 0)
    local fill = box:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.11, 0.11, 0.13, 1)
    local edges = ns.AddBorder(box, 0.35, 0.35, 0.38, 1)
    local mark = box:CreateTexture(nil, "ARTWORK")
    mark:SetPoint("TOPLEFT", 3, -3)
    mark:SetPoint("BOTTOMRIGHT", -3, 3)
    local text = NewText(button, 12)
    text:SetPoint("LEFT", box, "RIGHT", 8, 0)
    text:SetText(label)

    function button.Sync()
        local r, g, b = Accent()
        local on = get() and true or false
        mark:SetColorTexture(r, g, b, 1)
        mark:SetShown(on)
        if on then
            ns.ColorBorder(edges, r, g, b, 1)
        else
            ns.ColorBorder(edges, 0.35, 0.35, 0.38, 1)
        end
    end
    button:SetScript("OnClick", function()
        set(not get())
        Changed()
    end)
    return button
end

local function Slider(parent, label, minValue, maxValue, step, get, set, format)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(COLUMN_WIDTH, 38)
    local text = NewText(holder, 12)
    text:SetPoint("TOPLEFT", 0, 0)
    text:SetText(label)
    local valueText = NewText(holder, 12)
    valueText:SetPoint("TOPRIGHT", 0, 0)
    valueText:SetJustifyH("RIGHT")

    local slider = CreateFrame("Slider", nil, holder)
    slider:SetPoint("BOTTOMLEFT", 0, 2)
    slider:SetPoint("BOTTOMRIGHT", 0, 2)
    slider:SetHeight(16)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(minValue, maxValue)
    slider:SetValueStep(step)
    ns.Try(slider.SetObeyStepOnDrag, slider, true)
    slider:EnableMouse(true)
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    track:SetHeight(4)
    track:SetColorTexture(0.18, 0.18, 0.2, 1)
    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(8, 16)
    slider:SetThumbTexture(thumb)

    local function Show(value)
        valueText:SetText(format and format(value) or tostring(value))
    end
    local syncing = false
    function holder.Sync()
        local r, g, b = Accent()
        thumb:SetColorTexture(r, g, b, 1)
        valueText:SetTextColor(r, g, b)
        syncing = true
        slider:SetValue(get())
        syncing = false
        Show(get())
    end
    slider:SetScript("OnValueChanged", function(_, value)
        if syncing then
            return
        end
        value = math.floor(value / step + 0.5) * step
        Show(value)
        if math.abs(value - get()) > step / 1000 then
            set(value)
            Changed()
        end
    end)
    return holder
end

local function ArrowButton(parent, glyph)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(22, 22)
    local fill = button:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.14, 0.14, 0.16, 1)
    local text = NewText(button, 13)
    text:SetPoint("CENTER", 0, 0)
    text:SetText(glyph)
    button.text = text
    return button
end

-- A setting with a handful of named values: arrows step through them.
-- choices is a list of { value, label }, or a function returning one.
local function Choice(parent, label, choices, get, set)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(COLUMN_WIDTH, 44)
    local text = NewText(holder, 12)
    text:SetPoint("TOPLEFT", 0, 0)
    text:SetText(label)

    local previous = ArrowButton(holder, "<")
    previous:SetPoint("BOTTOMLEFT", 0, 0)
    local following = ArrowButton(holder, ">")
    following:SetPoint("BOTTOMRIGHT", 0, 0)
    local middle = CreateFrame("Button", nil, holder)
    middle:SetPoint("BOTTOMLEFT", previous, "BOTTOMRIGHT", 2, 0)
    middle:SetPoint("BOTTOMRIGHT", following, "BOTTOMLEFT", -2, 0)
    middle:SetHeight(22)
    local fill = middle:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.11, 0.11, 0.13, 1)
    local current = NewText(middle, 12)
    current:SetPoint("CENTER", 0, 0)

    local function List()
        if type(choices) == "function" then
            return choices()
        end
        return choices
    end
    local function IndexOf(list)
        local value = get()
        for index, choice in ipairs(list) do
            if choice[1] == value then
                return index
            end
        end
        return 1
    end
    local function Step(delta)
        local list = List()
        if #list == 0 then
            return
        end
        local index = (IndexOf(list) - 1 + delta) % #list + 1
        set(list[index][1])
        Changed()
    end
    previous:SetScript("OnClick", function() Step(-1) end)
    following:SetScript("OnClick", function() Step(1) end)
    middle:SetScript("OnClick", function() Step(1) end)

    function holder.Sync()
        local r, g, b = Accent()
        local list = List()
        local choice = list[IndexOf(list)]
        current:SetText(choice and choice[2] or "")
        current:SetTextColor(r, g, b)
        previous.text:SetTextColor(r, g, b)
        following.text:SetTextColor(r, g, b)
    end
    return holder
end

local function Push(parent, label, onClick, width)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width or 150, 24)
    local fill = button:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.14, 0.14, 0.16, 1)
    local edges = ns.AddBorder(button, 0.35, 0.35, 0.38, 1)
    local text = NewText(button, 12)
    text:SetPoint("CENTER", 0, 0)
    text:SetText(label)
    button:SetScript("OnEnter", function()
        local r, g, b = Accent()
        ns.ColorBorder(edges, r, g, b, 1)
    end)
    button:SetScript("OnLeave", function()
        ns.ColorBorder(edges, 0.35, 0.35, 0.38, 1)
    end)
    button:SetScript("OnClick", onClick)
    return button
end

local function Heading(parent, label)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(COLUMN_WIDTH, 18)
    local text = NewText(holder, 11)
    text:SetPoint("BOTTOMLEFT", 0, 2)
    text:SetText(label:upper())
    function holder.Sync()
        text:SetTextColor(Accent())
    end
    return holder
end

-- The quick setup window is built from the same parts.
ns.Controls = { Text = NewText, Check = Check, Push = Push, Arrow = ArrowButton, Accent = Accent }

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local function NewPage(id, title, hint)
    local page = CreateFrame("Frame", nil, frame.content)
    page:SetAllPoints()
    page:Hide()
    page.controls = {}
    page.cursor = { -54, -54 }

    local heading = NewText(page, 18)
    heading:SetPoint("TOPLEFT", 0, 0)
    heading:SetText(title)
    page.heading = heading
    if hint then
        local hintText = NewText(page, 11, 0.62, 0.62, 0.65)
        hintText:SetPoint("TOPLEFT", 0, -24)
        hintText:SetWidth(COLUMN_WIDTH * 2 + COLUMN_GAP)
        hintText:SetText(hint)
    end

    function page:Add(control, column)
        column = column or 1
        control:SetPoint("TOPLEFT", self, "TOPLEFT", (column - 1) * (COLUMN_WIDTH + COLUMN_GAP), self.cursor[column])
        self.cursor[column] = self.cursor[column] - control:GetHeight() - 10
        if control.Sync then
            self.controls[#self.controls + 1] = control
        end
        return control
    end

    function page:Sync()
        self.heading:SetTextColor(Accent())
        for _, control in ipairs(self.controls) do
            control.Sync()
        end
    end

    pages[id] = page
    pageOrder[#pageOrder + 1] = { id = id, title = title }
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
    local page = NewPage("general", "General", "Type /fw unlock to move the frames, /fw lock when you are done.")
    local cfg = function() return ns.cfg end

    page:Add(Heading(page, "Frames"))
    page:Add(Check(page, "Lock frames in place", function() return cfg().locked end, function(value)
        ns.cfg.locked = value
    end))
    page:Add(Check(page, "Show sample trackers", function() return ns.GetPreview("options") end, function(value)
        ns.SetPreview("options", value)
    end))
    local themes = {}
    for _, key in ipairs(ns.ThemeOrder) do
        themes[#themes + 1] = { key, ns.Themes[key].name }
    end
    page:Add(Choice(page, "Colour theme", themes, function() return cfg().theme end, function(value)
        ns.cfg.theme = value
    end))
    page:Add(Slider(page, "Overall scale", 0.5, 2, 0.05, function() return cfg().scale end, function(value)
        ns.cfg.scale = value
    end, Percent))
    page:Add(Push(page, "Reset positions", function() ns.ResetPositions() end))
    page:Add(Push(page, "Quick setup", function() ns.Setup.Open() end))

    page:Add(Heading(page, "Behaviour"), 2)
    page:Add(Check(page, "Sound on proc alerts", function() return cfg().sound end, function(value)
        ns.cfg.sound = value
    end), 2)
    page:Add(Check(page, "Hide reminders while resting", function() return cfg().hideResting end, function(value)
        ns.cfg.hideResting = value
    end), 2)
    page:Add(Check(page, "Target trackers only in combat", function() return cfg().targetCombatOnly end, function(value)
        ns.cfg.targetCombatOnly = value
    end), 2)
    page:Add(Slider(page, "Buff counts as running out at", 30, 600, 30, function() return cfg().expiringBuff end,
        function(value) ns.cfg.expiringBuff = value end, Seconds), 2)
    page:Add(Slider(page, "Target effect running out at", 1, 10, 0.5, function() return cfg().expiringDot end,
        function(value) ns.cfg.expiringDot = value end, Seconds), 2)
    page:Add(Slider(page, "Warn at this many Soul Shards", 0, 10, 1, function() return cfg().shardWarn end,
        function(value) ns.cfg.shardWarn = value end), 2)
    page:Add(Choice(page, "Remind me to use a Soulstone", {
        { "never", "Never" }, { "group", "In a group" }, { "always", "Always" },
    }, function() return cfg().soulstoneApply end, function(value) ns.cfg.soulstoneApply = value end), 2)
end

local STYLE_CHOICES = { { "icons", "Icons" }, { "orbs", "Orbs" }, { "bars", "Bars" }, { "text", "Text" } }
local SHOW_CHOICES = { { "always", "Always" }, { "combat", "In combat" }, { "nocombat", "Out of combat" } }
local GROW_CHOICES = {
    { "CENTER", "Centred row" }, { "RIGHT", "To the right" }, { "LEFT", "To the left" },
    { "DOWN", "Downward" }, { "UP", "Upward" },
}

local function BuildGroup(id)
    local info = ns.GroupInfo[id]
    local page = NewPage(id, info.title, info.hint)
    local cfg = function() return ns.cfg.groups[id] end

    page:Add(Heading(page, "Display"))
    page:Add(Check(page, "Enabled", function() return cfg().enabled end, function(value) cfg().enabled = value end))
    page:Add(Choice(page, "Style", STYLE_CHOICES, function() return cfg().style end, function(value)
        cfg().style = value
    end))
    page:Add(Choice(page, "Show", SHOW_CHOICES, function() return cfg().show end, function(value)
        cfg().show = value
    end))
    page:Add(Choice(page, "Grow direction", GROW_CHOICES, function() return cfg().grow end, function(value)
        cfg().grow = value
    end))
    page:Add(Check(page, "Captions", function() return cfg().labels end, function(value) cfg().labels = value end))
    page:Add(Check(page, "Timers", function() return cfg().timers end, function(value) cfg().timers = value end))

    page:Add(Heading(page, "Size"), 2)
    page:Add(Slider(page, "Size", 16, 96, 2, function() return cfg().size end, function(value)
        cfg().size = value
    end), 2)
    page:Add(Slider(page, "Width (bars and text)", 100, 320, 10, function() return cfg().width end, function(value)
        cfg().width = value
    end), 2)
    page:Add(Slider(page, "Spacing", 0, 30, 1, function() return cfg().spacing end, function(value)
        cfg().spacing = value
    end), 2)
    page:Add(Slider(page, "Opacity", 0.2, 1, 0.05, function() return cfg().alpha end, function(value)
        cfg().alpha = value
    end, Percent), 2)
end

local function BuildTrackers()
    local page = NewPage("trackers", "Trackers", "Turn off anything you do not want to hear about.")
    local columns = { reminders = 1, status = 1, target = 2, procs = 2 }
    for _, groupId in ipairs({ "reminders", "status", "target", "procs" }) do
        local column = columns[groupId]
        page:Add(Heading(page, ns.GroupInfo[groupId].title), column)
        for _, def in ipairs(ns.TrackerDefs) do
            if def.group == groupId then
                local id = def.id
                page:Add(Check(page, def.title, function() return ns.cfg.trackers[id] ~= false end, function(value)
                    ns.cfg.trackers[id] = value
                end), column)
            end
        end
    end
end

local function BuildProfiles()
    local page = NewPage("profiles", "Profiles",
        "A profile holds every setting and position. Each character remembers which one it uses.")
    page:Add(Heading(page, "Active profile"))
    page:Add(Choice(page, "Profile", function()
        local list = {}
        for _, name in ipairs(ns.ProfileNames()) do
            list[#list + 1] = { name, name }
        end
        return list
    end, function() return ns.profileName end, function(value) ns.SelectProfile(value) end))
    page:Add(Push(page, "New (copy of current)", function() ns.NewProfile() end, COLUMN_WIDTH))
    page:Add(Push(page, "Reset to defaults", function() ns.ResetProfile() end, COLUMN_WIDTH))
    page:Add(Push(page, "Delete", function() ns.DeleteProfile() end, COLUMN_WIDTH))
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function SelectPage(id)
    currentPage = id
    for pageId, page in pairs(pages) do
        page:SetShown(pageId == id)
    end
    local r, g, b = Accent()
    for pageId, button in pairs(navButtons) do
        local selected = pageId == id
        button.bar:SetShown(selected)
        button.bar:SetColorTexture(r, g, b, 1)
        if selected then
            button.text:SetTextColor(r, g, b)
        else
            button.text:SetTextColor(0.78, 0.78, 0.8)
        end
    end
    pages[id]:Sync()
end

local function Restyle()
    if not frame then
        return
    end
    local r, g, b = Accent()
    ns.ColorBorder(frame.edges, r, g, b, 0.7)
    frame.title:SetTextColor(r, g, b)
    frame.divider:SetColorTexture(r, g, b, 0.25)
    if currentPage then
        SelectPage(currentPage)
    end
end

local function Build()
    frame = CreateFrame("Frame", "FelwatchOptions", UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER", 0, 40)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    frame:Hide()

    local back = frame:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.045, 0.045, 0.055, 0.97)
    frame.edges = ns.AddBorder(frame, 1, 1, 1, 0.7)

    frame.title = NewText(frame, 20)
    frame.title:SetPoint("TOPLEFT", 18, -14)
    frame.title:SetText(ns.title)
    local version = NewText(frame, 11, 0.55, 0.55, 0.58)
    version:SetPoint("BOTTOMLEFT", frame.title, "BOTTOMRIGHT", 8, 2)
    version:SetText("v" .. ns.version)

    local close = ArrowButton(frame, "x")
    close:SetPoint("TOPRIGHT", -10, -10)
    close:SetScript("OnClick", function() frame:Hide() end)

    frame.divider = frame:CreateTexture(nil, "ARTWORK")
    frame.divider:SetPoint("TOPLEFT", NAV_WIDTH, -48)
    frame.divider:SetPoint("BOTTOMLEFT", NAV_WIDTH, 14)
    frame.divider:SetWidth(1)

    frame.content = CreateFrame("Frame", nil, frame)
    frame.content:SetPoint("TOPLEFT", NAV_WIDTH + 22, -54)
    frame.content:SetPoint("BOTTOMRIGHT", -18, 16)

    BuildGeneral()
    for _, id in ipairs(ns.GroupOrder) do
        BuildGroup(id)
    end
    BuildTrackers()
    BuildProfiles()

    for index, entry in ipairs(pageOrder) do
        local button = CreateFrame("Button", nil, frame)
        button:SetSize(NAV_WIDTH - 12, 26)
        button:SetPoint("TOPLEFT", 6, -56 - (index - 1) * 28)
        button.bar = button:CreateTexture(nil, "ARTWORK")
        button.bar:SetPoint("TOPLEFT", 0, -3)
        button.bar:SetPoint("BOTTOMLEFT", 0, 3)
        button.bar:SetWidth(3)
        button.text = NewText(button, 13)
        button.text:SetPoint("LEFT", 12, 0)
        button.text:SetText(entry.title)
        button:SetScript("OnClick", function() SelectPage(entry.id) end)
        navButtons[entry.id] = button
    end

    frame:SetScript("OnShow", function()
        ns.SetPreview("options", true)
        Restyle()
    end)
    frame:SetScript("OnHide", function()
        ns.SetPreview("options", false)
    end)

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
    local text = NewText(panel, 13)
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetText("Felwatch has its own options window.")
    local open = Push(panel, "Open Felwatch options", function() Options.Toggle() end, 200)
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
