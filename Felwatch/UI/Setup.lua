-- Felwatch: the quick setup shown on a first install.
--
-- A new user starts with a short list of features switched on and sees
-- one window that names every feature in a line, each with its icon and a
-- tick box. Ticking one shows a sample of it on screen straight away.
-- Everything else stays in /fw.
local _, ns = ...

local Setup = { rows = {} }
ns.Setup = Setup

local WIDTH, PAD, ROW_GAP = 500, 20, 2
local INTRO = "Each choice shows a sample on screen right away, and all of it can be changed later."
local frame
local due = false  -- a first install that still has to be shown the window
local hiddenAt     -- GetTime() when the window last went away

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

-- The icon that stands for a feature: that of its first tracker.
local function ModuleIcon(module)
    for _, def in ipairs(ns.TrackerDefs) do
        if def.id == module.trackers[1] then
            return ns.Trackers.IconFor(def)
        end
    end
    return ns.Media.question
end

local function Sync()
    frame.Paint()
    for _, row in pairs(Setup.rows) do
        row.Sync()
    end
    Setup.done.Sync()
    Setup.more.Sync()
end

local function Build()
    local Kit, C = ns.Kit, ns.Kit.C
    frame = Kit.Window("FelwatchSetup", WIDTH, 400, {
        title = "Welcome to Felwatch",
        subtitle = "Quick setup: choose what you want on screen",
    })
    -- Off to the left, so the samples in the middle of the screen stay visible.
    frame:SetPoint("LEFT", UIParent, "LEFT", 20, 0)
    frame.close:SetScript("OnClick", function() Setup.Close() end)

    -- The features are listed on a page of parchment, like the options.
    local pageWidth = WIDTH - 28
    local inner = pageWidth - PAD * 2
    local paper = Kit.Page(frame)
    paper:SetPoint("TOPLEFT", 14, -(Kit.HEADER + 10))
    paper:SetWidth(pageWidth)
    local intro = Kit.Text(paper, 12, "regular", C.inkDim)
    intro:SetPoint("TOPLEFT", PAD, -16)
    intro:SetWidth(inner)
    intro:SetWordWrap(true)
    intro:SetText(INTRO)
    local y = 16 + Kit.WrappedHeight(intro, INTRO, inner, 12) + 8
    local divider = Kit.Divider(paper, 10)
    divider:SetPoint("TOPLEFT", PAD, -y)
    divider:SetPoint("TOPRIGHT", -PAD, -y)
    divider.Paint(C.bronze, 0.7, C.bronze[1], C.bronze[2], C.bronze[3])
    y = y + 18

    -- Rows as tall as their wrapped descriptions; the window fits them.
    for _, module in ipairs(ns.Modules) do
        local row = Kit.Toggle(paper, module.title, function()
            return ModuleOn(module)
        end, function(value)
            SetModule(module, value)
        end, { hint = module.text, icon = function() return ModuleIcon(module) end })
        row:SetPoint("TOPLEFT", PAD, -y)
        row:SetWidth(inner)
        row.Fit(inner)
        y = y + row:GetHeight() + ROW_GAP
        Setup.rows[module.id] = row
    end
    local pageHeight = y + 12
    paper:SetHeight(pageHeight)
    frame:SetHeight(Kit.HEADER + 10 + pageHeight + 58)

    Setup.done = Kit.Button(frame, "Done", function() Setup.Close() end, { width = 130, primary = true })
    Setup.done:SetPoint("BOTTOMLEFT", 16, 16)
    Setup.more = Kit.Button(frame, "All options", function()
        Setup.Close()
        ns.Options.Open()
    end, { width = 130 })
    Setup.more:SetPoint("LEFT", Setup.done, "RIGHT", 10, 0)
    local again = Kit.Text(frame, 11, "regular", C.creamFaint)
    again:SetPoint("BOTTOMRIGHT", -18, 24)
    again:SetJustifyH("RIGHT")
    again:SetText("/fw setup opens this again")

    frame.onShow = function()
        ns.SetPreview("setup", true)
        Sync()
    end
    frame.onHide = function()
        hiddenAt = GetTime()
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
    due = false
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

---------------------------------------------------------------------------
-- First install
--
-- The window cannot simply be opened at login. The game closes every window
-- that Escape closes as you enter the world, which comes right after, and
-- again when you lose control of your character or the interface comes back
-- from being hidden, as it is for a new character's intro. So the window
-- opens a frame after the world is entered, and an unfinished one that the
-- game closed comes back. One put away with Escape waits for the next login.
---------------------------------------------------------------------------

-- Hidden and shown with the whole interface, and its OnUpdate rests while
-- it is hidden, so nothing opens behind a cinematic.
local watcher = CreateFrame("Frame", nil, UIParent)

-- Opens the window on the first frame outside a fight.
local function OpenWhenClear()
    if due and ns.Sense.ctx.combat then
        return
    end
    watcher:SetScript("OnUpdate", nil)
    if due then
        Setup.Open()
    end
end

-- Runs as the game closes windows, which may be just before or just after.
local function OnGameClosesWindows()
    if not ns.db or ns.db.setupDone then
        return
    end
    if frame and (frame:IsShown() or hiddenAt == GetTime()) then
        due = true
    end
    if due then
        watcher:SetScript("OnUpdate", OpenWhenClear)
    end
end

ns:On("PLAYER_ENTERING_WORLD", OnGameClosesWindows)
ns:On("PLAYER_CONTROL_LOST", OnGameClosesWindows)
watcher:SetScript("OnHide", OnGameClosesWindows)

-- Called once at login, before the world is entered.
function Setup.MaybeStart()
    if ns.db.setupDone or not ns.isWarlock then
        return
    end
    if not ns.db.setupSeeded then
        SeedStarterSet()
    end
    due = true
end

ns:Listen("SETTINGS_CHANGED", function()
    if frame and frame:IsShown() then
        Sync()
    end
end)
