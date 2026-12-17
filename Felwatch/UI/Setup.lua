-- Felwatch: the quick setup shown on a first install.
--
-- A new user starts with a short list of features switched on and sees
-- one window that names every feature in a line. Ticking one shows a
-- sample of it on screen straight away. Everything else stays in /fw.
local _, ns = ...

local Setup = { rows = {} }
ns.Setup = Setup

local WIDTH, ROWS_TOP, PAD, ROW_GAP = 470, 112, 24, 4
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
    local r, g, b = ns.Kit.Accent()
    frame.eyebrow:SetTextColor(r, g, b, 1)
    frame.rule:SetGradient("HORIZONTAL", CreateColor(r, g, b, 0.7), CreateColor(r, g, b, 0))
    for _, row in pairs(Setup.rows) do
        row.Sync()
    end
    Setup.done.Sync()
    Setup.more.Sync()
end

local function Build()
    local Kit, C = ns.Kit, ns.Kit.C
    frame = Kit.Window("FelwatchSetup", WIDTH, 400)
    -- Off to the left, so the samples in the middle of the screen stay visible.
    frame:SetPoint("LEFT", UIParent, "LEFT", 20, 0)
    frame.close:SetScript("OnClick", function() Setup.Close() end)

    frame.eyebrow = Kit.Text(frame, 11, "bold")
    frame.eyebrow:SetPoint("TOPLEFT", PAD, -22)
    frame.eyebrow:SetText("QUICK SETUP")
    local title = Kit.Text(frame, 28, "heading", C.text)
    title:SetPoint("TOPLEFT", PAD, -38)
    title:SetText("WELCOME TO FELWATCH")
    local intro = Kit.Text(frame, 12, "regular", C.dim)
    intro:SetPoint("TOPLEFT", PAD, -74)
    intro:SetWidth(WIDTH - PAD * 2)
    intro:SetText("Choose what you want on screen. Each choice shows a sample right away, and all of it can be changed later.")
    frame.rule = Kit.Shape(frame, ns.Media.flat, "ARTWORK", 0)
    frame.rule:SetPoint("TOPLEFT", PAD, -ROWS_TOP + 10)
    frame.rule:SetSize(WIDTH - PAD * 2, 1)

    -- Rows as tall as their wrapped descriptions; the window fits them.
    local y = ROWS_TOP
    for _, module in ipairs(ns.Modules) do
        local row = Kit.Toggle(frame, module.title, function()
            return ModuleOn(module)
        end, function(value)
            SetModule(module, value)
        end, { hint = module.text })
        row:SetPoint("TOPLEFT", PAD, -y)
        row:SetWidth(WIDTH - PAD * 2)
        row.Fit(WIDTH - PAD * 2)
        y = y + row:GetHeight() + ROW_GAP
        Setup.rows[module.id] = row
    end
    frame:SetHeight(y + 70)

    Setup.done = Kit.Button(frame, "Done", function() Setup.Close() end, { width = 130, primary = true })
    Setup.done:SetPoint("BOTTOMLEFT", PAD, 20)
    Setup.more = Kit.Button(frame, "All options", function()
        Setup.Close()
        ns.Options.Open()
    end, { width = 130 })
    Setup.more:SetPoint("LEFT", Setup.done, "RIGHT", 10, 0)

    frame.onShow = function()
        ns.SetPreview("setup", true)
        Sync()
    end
    frame.onHide = function()
        ns.SetPreview("setup", false)
    end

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
        ns.Print("setup saved. |cffffffff/fw|r has every option and lets you move the frames, "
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
