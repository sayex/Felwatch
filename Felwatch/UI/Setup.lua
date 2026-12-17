-- Felwatch: the quick setup shown on a first install.
--
-- A new user starts with a short list of features switched on and sees
-- one window that names every feature in a line. Ticking one shows a
-- sample of it on screen straight away. Everything else stays in /fw.
local _, ns = ...

local Setup = { rows = {} }
ns.Setup = Setup

local WIDTH, ROW_HEIGHT, ROWS_TOP = 380, 50, 104
local frame
local waitingForCombat = false

-- A module counts as on while any of its trackers is on.
local function ModuleOn(module)
    local trackers = ns.cfg.trackers
    for _, id in ipairs(module.trackers) do
        if trackers[id] ~= false then
            return true
        end
    end
    return false
end

local function SetModule(module, on)
    local trackers = ns.cfg.trackers
    for _, id in ipairs(module.trackers) do
        trackers[id] = on and true or false
    end
end

-- First install: begin with the short list rather than everything at once.
local function SeedStarterSet()
    for _, module in ipairs(ns.Modules) do
        SetModule(module, module.starter == true)
    end
    ns.db.setupSeeded = true
    ns:Fire("SETTINGS_CHANGED")
end

local function Sync()
    local r, g, b = ns.Controls.Accent()
    ns.ColorBorder(frame.edges, r, g, b, 0.7)
    frame.title:SetTextColor(r, g, b)
    for _, row in pairs(Setup.rows) do
        row.Sync()
    end
end

local function Build()
    local Controls = ns.Controls
    frame = CreateFrame("Frame", "FelwatchSetup", UIParent)
    frame:SetSize(WIDTH, ROWS_TOP + #ns.Modules * ROW_HEIGHT + 56)
    -- Off to the left, so the samples in the middle of the screen stay visible.
    frame:SetPoint("LEFT", UIParent, "LEFT", 20, 0)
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

    frame.title = Controls.Text(frame, 18)
    frame.title:SetPoint("TOPLEFT", 18, -16)
    frame.title:SetText("Welcome to Felwatch")

    local intro = Controls.Text(frame, 12, 0.78, 0.78, 0.8)
    intro:SetPoint("TOPLEFT", 18, -44)
    intro:SetWidth(WIDTH - 36)
    intro:SetText("Choose what you want on screen. A sample of each choice shows right away, and you can change all of it later.")

    local close = Controls.Arrow(frame, "x")
    close:SetPoint("TOPRIGHT", -10, -10)
    close:SetScript("OnClick", function() Setup.Close() end)

    for index, module in ipairs(ns.Modules) do
        local check = Controls.Check(frame, module.title, function()
            return ModuleOn(module)
        end, function(value)
            SetModule(module, value)
        end)
        check:SetWidth(WIDTH - 36)
        check:SetPoint("TOPLEFT", 18, -ROWS_TOP - (index - 1) * ROW_HEIGHT)
        local text = Controls.Text(frame, 11, 0.62, 0.62, 0.65)
        text:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 24, -1)
        text:SetWidth(WIDTH - 60)
        text:SetText(module.text)
        Setup.rows[module.id] = check
    end

    Setup.done = Controls.Push(frame, "Done", function() Setup.Close() end, 120)
    Setup.done:SetPoint("BOTTOMLEFT", 18, 16)
    Setup.more = Controls.Push(frame, "All options", function()
        Setup.Close()
        ns.Options.Open()
    end, 120)
    Setup.more:SetPoint("LEFT", Setup.done, "RIGHT", 8, 0)

    frame:SetScript("OnShow", function()
        ns.SetPreview("setup", true)
        Sync()
    end)
    frame:SetScript("OnHide", function()
        ns.SetPreview("setup", false)
    end)

    -- Escape hides the window without finishing: it returns at next login.
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "FelwatchSetup")
    end
end

function Setup.Open()
    if not ns.isWarlock then
        ns.Print("this character is not a Warlock, so there is nothing to set up.")
        return
    end
    if not frame then
        Build()
    end
    frame:Show()
end

function Setup.IsOpen()
    return frame ~= nil and frame:IsShown()
end

-- Done, All options and the close button all finish the setup for good.
function Setup.Close()
    if not ns.db.setupDone then
        ns.db.setupDone = true
        ns.Print("setup saved. |cffffffff/fw unlock|r moves the frames, |cffffffff/fw|r has every option, "
            .. "|cffffffff/fw setup|r brings this back.")
    end
    if frame then
        frame:Hide()
    end
end

-- Called once at login. Opens the setup on a first install, after combat
-- if the character happens to log in fighting.
function Setup.MaybeStart()
    if ns.db.setupDone or not ns.isWarlock then
        return
    end
    if not ns.db.setupSeeded then
        SeedStarterSet()
    end
    if ns.Sense.ctx.combat then
        waitingForCombat = true
        return
    end
    Setup.Open()
end

ns:On("PLAYER_REGEN_ENABLED", function()
    if waitingForCombat then
        waitingForCombat = false
        if not ns.db.setupDone then
            Setup.Open()
        end
    end
end)

ns:Listen("SETTINGS_CHANGED", function()
    if frame and frame:IsShown() then
        Sync()
    end
end)
