-- Felwatch: the minimap button. Left-click opens the options, right-click
-- unlocks or locks the frames, and dragging moves it round the minimap.
-- Where it sits and whether it shows are kept for the account, apart from
-- the profiles.
local _, ns = ...

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local SIZE = 31
local EDGE = 5             -- how far the button's centre sits outside the minimap
local DEFAULT_ANGLE = 210  -- lower left, clear of the clock and the mail icon
local ICON = "Interface\\Icons\\INV_Misc_Gem_Amethyst_02"  -- the addon list's icon too
local button

local function Saved()
    local saved = ns.db.minimap
    if type(saved) ~= "table" then
        saved = {}
        ns.db.minimap = saved
    end
    if type(saved.angle) ~= "number" then
        saved.angle = DEFAULT_ANGLE
    end
    return saved
end

function MinimapButton.IsEnabled()
    return not Saved().hide
end

function MinimapButton.SetEnabled(on)
    Saved().hide = not on
end

-- Round minimaps keep the button on a circle, square ones (some UI suites
-- square the minimap) on the edge of the square. Only while the button is
-- on the minimap: UI suites that gather minimap buttons (EllesmereUI puts
-- them in a drawer) take it over, and it must stay where they put it.
local function Place()
    if button:GetParent() ~= Minimap then
        return
    end
    local angle = math.rad(Saved().angle)
    local x, y = math.cos(angle), math.sin(angle)
    local shape = type(GetMinimapShape) == "function" and GetMinimapShape() or "ROUND"
    if shape ~= "ROUND" then
        local edge = math.max(math.abs(x), math.abs(y))
        x, y = x / edge, y / edge
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER",
        x * (Minimap:GetWidth() / 2 + EDGE), y * (Minimap:GetHeight() / 2 + EDGE))
end

local function CursorAngle()
    local centerX, centerY = Minimap:GetCenter()
    local cursorX, cursorY = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    if not (centerX and cursorX) then
        return nil
    end
    return math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX)) % 360
end

local function ShowTooltip()
    if not GameTooltip then
        return
    end
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    GameTooltip:AddLine("|cff8eff3fFel|r|cffffffffwatch|r")
    GameTooltip:AddLine("|cffffffffClick|r  open the options", 0.75, 0.75, 0.78)
    GameTooltip:AddLine(("|cffffffffRight-click|r  %s the frames"):format(ns.cfg.locked and "unlock" or "lock"),
        0.75, 0.75, 0.78)
    GameTooltip:AddLine("|cffffffffDrag|r  move this button", 0.75, 0.75, 0.78)
    GameTooltip:Show()
end

-- Built like every other minimap button (the layout LibDBIcon made
-- standard): a round tracking border, a dark backing disc and the icon in
-- the middle. UI suites that gather minimap buttons, EllesmereUI among
-- them, recognise these textures, strip the border and show the icon.
local function Build()
    button = CreateFrame("Button", "FelwatchMinimapButton", Minimap)
    button:SetSize(SIZE, SIZE)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    button.icon = icon
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", 0, 0)

    -- Pressed: the icon shows its full square, as if pushed in.
    button:SetScript("OnMouseDown", function() icon:SetTexCoord(0, 1, 0, 1) end)
    button:SetScript("OnMouseUp", function() icon:SetTexCoord(0.05, 0.95, 0.05, 0.95) end)

    button:SetScript("OnEnter", function()
        ShowTooltip()
    end)
    button:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            ns.SetLocked(not ns.cfg.locked)
            ns.Print(ns.cfg.locked and "frames locked." or "frames unlocked. Drag them, then right-click again to lock.")
        else
            ns.Options.Toggle()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        if GameTooltip then
            GameTooltip:Hide()
        end
        self:SetScript("OnUpdate", function()
            local angle = CursorAngle()
            if angle then
                Saved().angle = angle
                Place()
            end
        end)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
end

-- Shows or hides the button when its setting changes, and only then.
-- Settings change all the time (a right-click on the button locks the
-- frames); touching the button on each of those would pull it out of a UI
-- suite's drawer, or show it while the drawer is shut.
local applied

function MinimapButton.Apply()
    if not (ns.isWarlock and Minimap) then
        return
    end
    local enabled = MinimapButton.IsEnabled()
    if enabled == applied then
        return
    end
    applied = enabled
    if not enabled then
        if button then
            button:Hide()
        end
        return
    end
    if not button then
        Build()
        Place()
        -- Keep its place when a UI suite resizes the minimap.
        Minimap:HookScript("OnSizeChanged", Place)
    end
    button:Show()
end

ns:On("PLAYER_LOGIN", function()
    MinimapButton.Apply()
end)

ns:Listen("SETTINGS_CHANGED", function()
    if ns.db then
        MinimapButton.Apply()
    end
end)
