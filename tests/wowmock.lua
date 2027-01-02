-- A small stand-in for the WoW client, enough to load Felwatch and drive it
-- through game situations from plain Lua 5.1.
--
-- It models the parts that matter for the addon's logic: frames and their
-- scripts, events, time, auras, bags, the demon, and the "secret value"
-- restrictions that hide aura data in combat. Widget methods are checked
-- against a list per widget type, so a misspelled or misplaced call fails
-- the tests instead of passing silently.

local Mock = {}

---------------------------------------------------------------------------
-- Secret values: opaque boxes that raise on any attempt to use them.
---------------------------------------------------------------------------
local function forbidden()
    error("attempt to use a secret value", 2)
end

local SECRET = {
    __index = forbidden, __newindex = forbidden, __call = forbidden, __concat = forbidden,
    __add = forbidden, __sub = forbidden, __mul = forbidden, __div = forbidden, __mod = forbidden,
    __unm = forbidden, __lt = forbidden, __le = forbidden,
}

function Mock.Secret(value)
    return setmetatable({ secret = value }, SECRET)
end

local function IsSecret(value)
    return type(value) == "table" and getmetatable(value) == SECRET
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
local function set(list, base)
    local result = {}
    if base then
        for name in pairs(base) do
            result[name] = true
        end
    end
    for name in list:gmatch("%S+") do
        result[name] = true
    end
    return result
end

-- Methods that are accepted and ignored, per widget type.
local REGION = set [[
    SetPoint ClearAllPoints SetAllPoints SetSize SetWidth SetHeight GetWidth GetHeight GetSize
    Show Hide SetShown IsShown IsVisible SetAlpha GetAlpha SetParent GetParent GetName
    CreateAnimationGroup GetCenter GetEffectiveScale SetScale GetScale GetTop GetBottom
]]
local VALID = {}
VALID.Frame = set([[
    SetScript GetScript HookScript RegisterEvent RegisterUnitEvent UnregisterEvent UnregisterAllEvents
    CreateTexture CreateFontString CreateMaskTexture SetFrameLevel GetFrameLevel SetFrameStrata
    SetToplevel EnableMouse SetMovable SetClampedToScreen RegisterForDrag StartMoving
    StopMovingOrSizing SetID SetClipsChildren EnableMouseWheel SetClampRectInsets SetHitRectInsets
    EnableKeyboard IsKeyboardEnabled SetPropagateKeyboardInput GetPropagateKeyboardInput
    SetAttribute GetAttribute
]], REGION)
-- Blizzard_AuraContainer: displays the game fills in by itself.
VALID.AuraContainer = set([[
    SetUnit AddAuraSlot AddAuraGroup SetAuraSlotCandidateFilters SetAuraGroupCandidateFilters
    SetAuraGroupLayout SetAuraGroupEnabled SetAuraSlotEnabled
]], VALID.Frame)
VALID.AuraButton = set([[
    SetIcon SetDurationCooldown SetDurationText SetDurationBar SetSpellName SetApplicationCount
    AddAuraShownAnimation SetMouseClickEnabled EnableMouseMotion SetHideTooltipInCombat
]], VALID.Frame)
VALID.Button = set("Click RegisterForClicks Enable Disable SetHighlightTexture GetHighlightTexture", VALID.Frame)
VALID.ScrollFrame = set("SetScrollChild GetScrollChild SetVerticalScroll GetVerticalScroll", VALID.Frame)
VALID.StatusBar = set("SetStatusBarTexture SetStatusBarColor SetMinMaxValues SetValue GetValue", VALID.Frame)
VALID.Slider = set([[
    SetOrientation SetMinMaxValues SetValueStep SetObeyStepOnDrag SetThumbTexture SetValue GetValue
]], VALID.Frame)
VALID.EditBox = set([[
    SetText GetText SetFont GetFont SetTextColor SetJustifyH SetAutoFocus SetMaxLetters SetTextInsets
    SetFocus ClearFocus HasFocus SetCursorPosition HighlightText
]], VALID.Frame)
VALID.Cooldown = set([[
    SetCooldown Clear SetHideCountdownNumbers SetDrawEdge SetDrawBling SetReverse SetSwipeColor
    SetSwipeTexture SetUseCircularEdge
]], VALID.Frame)
VALID.Texture = set([[
    SetTexture GetTexture SetColorTexture SetVertexColor SetTexCoord SetBlendMode SetDesaturated
    IsDesaturated AddMaskTexture RemoveMaskTexture SetDrawLayer SetTextureSliceMargins
    SetTextureSliceMode SetGradient SetRotation
]], REGION)
VALID.MaskTexture = set("SetTexture", REGION)
VALID.FontString = set([[
    SetFont GetFont SetText GetText SetTextColor SetJustifyH SetJustifyV SetWordWrap GetStringWidth
    GetStringHeight SetShadowOffset SetShadowColor
]], REGION)
VALID.AnimationGroup = set("SetLooping CreateAnimation Play Stop IsPlaying SetScript SetToFinalAlpha")
VALID.Animation = set([[
    SetDuration SetSmoothing SetFromAlpha SetToAlpha SetScaleFrom SetScaleTo SetOrder SetStartDelay SetOffset
    SetDegrees SetOrigin
]])

local Methods = {}

local function noop() end

local ObjectMeta = {}
ObjectMeta.__index = function(object, key)
    local method = Methods[key]
    local valid = VALID[rawget(object, "kind")]
    if valid and valid[key] then
        return method or noop
    end
    return nil
end

local function NewObject(kind, parent, name)
    local object = setmetatable({
        kind = kind, parent = parent, name = name, shown = true, scripts = {},
        alpha = 1, scale = 1, width = 0, height = 0, level = 0, points = {},
    }, ObjectMeta)
    if parent and rawget(parent, "level") then
        object.level = parent.level + 1
    end
    return object
end

function Methods:Show() self.shown = true; local f = self.scripts.OnShow; if f then f(self) end end
function Methods:Hide()
    local was = self.shown
    self.shown = false
    local f = self.scripts.OnHide
    if was and f then f(self) end
end
function Methods:SetShown(shown)
    if shown then
        if not self.shown then Methods.Show(self) end
    elseif self.shown then
        Methods.Hide(self)
    end
end
function Methods:IsShown() return self.shown end
function Methods:IsVisible()
    local object = self
    while object do
        if not object.shown then return false end
        object = rawget(object, "parent")
    end
    return true
end
function Methods:SetAlpha(alpha) assert(type(alpha) == "number", "SetAlpha needs a number"); self.alpha = alpha end
function Methods:GetAlpha() return self.alpha end
function Methods:SetParent(parent) self.parent = parent end
function Methods:GetParent() return self.parent end
function Methods:GetName() return self.name end
function Methods:SetSize(width, height)
    assert(type(width) == "number" and type(height) == "number", "SetSize needs two numbers")
    self.width, self.height = width, height
end
function Methods:SetWidth(width) assert(type(width) == "number", "SetWidth needs a number"); self.width = width end
function Methods:SetHeight(height) assert(type(height) == "number", "SetHeight needs a number"); self.height = height end
function Methods:GetWidth() return self.width end
function Methods:GetHeight() return self.height end
function Methods:GetSize() return self.width, self.height end
function Methods:SetScale(scale) assert(type(scale) == "number" and scale > 0, "bad scale"); self.scale = scale end
function Methods:GetScale() return self.scale end
function Methods:GetEffectiveScale()
    local scale, object = 1, self
    while object do
        scale = scale * (rawget(object, "scale") or 1)
        object = rawget(object, "parent")
    end
    return scale
end
function Methods:ClearAllPoints() self.points = {} end
function Methods:SetPoint(point, ...)
    assert(type(point) == "string", "SetPoint needs a point name")
    local args = { ... }
    local record = { point = point }
    local index = 1
    if type(args[index]) == "table" or args[index] == nil and #args > 1 then
        record.relativeTo = args[index]
        index = index + 1
    end
    if type(args[index]) == "string" then
        record.relativePoint = args[index]
        index = index + 1
    end
    record.x, record.y = args[index] or 0, args[index + 1] or 0
    assert(type(record.x) == "number" and type(record.y) == "number", "SetPoint offsets must be numbers")
    self.points[#self.points + 1] = record
    self.dragged = nil
end
function Methods:SetAllPoints(target) self.points = { { point = "ALL", relativeTo = target } } end
-- Screen is 1366x768 at scale 1. Only what the addon needs: a frame
-- anchored by its centre to the screen centre, or one that was dragged.
function Methods:GetCenter()
    local scale = Methods.GetEffectiveScale(self)
    if self.dragged then
        return self.dragged[1] / scale, self.dragged[2] / scale
    end
    if self == UIParent then
        return 683, 384
    end
    local record = self.points[1]
    if record and record.point == "CENTER" then
        return 683 / scale + record.x, 384 / scale + record.y
    end
    return nil
end
function Methods:SetFrameLevel(level) assert(type(level) == "number", "bad frame level"); self.level = level end
function Methods:GetFrameLevel() return self.level end
function Methods:SetScript(name, handler)
    assert(handler == nil or type(handler) == "function", "SetScript needs a function for " .. tostring(name))
    self.scripts[name] = handler
    -- The client may take the keyboard for a frame as soon as it has a key
    -- script, so the mock always does.
    if handler and (name == "OnKeyDown" or name == "OnKeyUp") then
        self.keyboard = true
    end
end
function Methods:HookScript(name, handler)
    assert(type(handler) == "function", "HookScript needs a function for " .. tostring(name))
    local hooks = rawget(self, "hooks") or {}
    self.hooks = hooks
    hooks[name] = hooks[name] or {}
    table.insert(hooks[name], handler)
end
function Methods:EnableKeyboard(enable) self.keyboard = enable == true end
function Methods:IsKeyboardEnabled() return rawget(self, "keyboard") == true end
-- Passing keys on can only be changed out of combat; in combat the call is
-- blocked and changes nothing.
function Methods:SetPropagateKeyboardInput(propagate)
    if Mock.world.combat or Mock.world.propagateRefused then
        Mock.blocked[#Mock.blocked + 1] = "SetPropagateKeyboardInput"
        return
    end
    self.propagate = propagate == true
end
function Methods:GetPropagateKeyboardInput() return rawget(self, "propagate") == true end
function Methods:GetScript(name) return self.scripts[name] end
function Methods:RegisterEvent(event)
    if not Mock.knownEvents[event] then
        error("Attempt to register unknown event \"" .. tostring(event) .. "\"", 2)
    end
    Mock.registered[event] = Mock.registered[event] or {}
    Mock.registered[event][self] = true
end
function Methods:RegisterUnitEvent(event, unit1, unit2)
    if not Mock.knownEvents[event] then
        error("Attempt to register unknown event \"" .. tostring(event) .. "\"", 2)
    end
    Mock.registered[event] = Mock.registered[event] or {}
    Mock.registered[event][self] = { [unit1] = true, [unit2 or unit1] = true }
end
function Methods:CreateTexture(_, layer, _, subLevel)
    local texture = NewObject("Texture", self)
    texture.drawLayer, texture.subLevel = layer or "ARTWORK", subLevel or 0
    Mock.textures[#Mock.textures + 1] = texture
    return texture
end
function Methods:CreateFontString(_, layer)
    local text = NewObject("FontString", self)
    text.drawLayer = layer or "ARTWORK"
    Mock.fontStrings[#Mock.fontStrings + 1] = text
    return text
end
function Methods:SetWordWrap(on) self.wordWrap = on and true or false end
function Methods:CreateMaskTexture() return NewObject("MaskTexture", self) end
function Methods:CreateAnimationGroup() return NewObject("AnimationGroup", self) end
function Methods:CreateAnimation(kind)
    assert(kind == "Alpha" or kind == "Scale" or kind == "Rotation" or kind == "Translation", "unknown animation type")
    Mock.animationKinds[kind] = (Mock.animationKinds[kind] or 0) + 1
    return NewObject("Animation", self)
end
function Methods:SetOffset(x, y)
    assert(type(x) == "number" and type(y) == "number", "SetOffset needs two numbers")
    self.offset = { x, y }
end
function Methods:SetScrollChild(child) self.scrollChild = child end
function Methods:GetScrollChild() return self.scrollChild end
function Methods:SetVerticalScroll(offset)
    assert(type(offset) == "number", "SetVerticalScroll needs a number")
    self.verticalScroll = offset
end
function Methods:GetVerticalScroll() return self.verticalScroll or 0 end
function Methods:SetTextureSliceMargins(left, top, right, bottom)
    assert(type(left) == "number" and type(top) == "number" and type(right) == "number" and type(bottom) == "number",
        "SetTextureSliceMargins needs four numbers")
    self.sliceMargins = { left, top, right, bottom }
end
function Methods:SetGradient(orientation, minColor, maxColor)
    assert(orientation == "HORIZONTAL" or orientation == "VERTICAL", "bad gradient orientation")
    assert(type(minColor) == "table" and type(maxColor) == "table", "SetGradient needs two colours")
    self.gradient = { orientation, minColor, maxColor }
end
function Methods:Play() self.playing = true end
function Methods:Stop() self.playing = false end
function Methods:IsPlaying() return self.playing == true end
function Methods:SetFont(font, size)
    assert(type(font) == "string" and type(size) == "number", "SetFont needs a path and a size")
    self.font, self.fontSize = font, size
    return true
end
local function owned(object, what)
    if rawget(object, "engineOwned") then
        error(what .. " on a region that was handed to the aura container", 3)
    end
end

function Methods:GetFont() return self.font end
function Methods:SetText(text)
    owned(self, "SetText")
    assert(self.font, "SetText before SetFont")
    assert(text == nil or type(text) == "string" or type(text) == "number", "SetText needs a string")
    self.text = text and tostring(text) or ""
    if self.kind == "EditBox" then
        if self.maxLetters and #self.text > self.maxLetters then
            self.text = self.text:sub(1, self.maxLetters)
        end
        local handler = self.scripts.OnTextChanged
        if handler then handler(self, false) end
    end
end
function Methods:GetText() return self.text end
-- An edit box: one of them at most has the keyboard.
function Methods:SetMaxLetters(count)
    assert(type(count) == "number", "SetMaxLetters needs a number")
    self.maxLetters = count
end
function Methods:SetFocus()
    if Mock.focus and Mock.focus ~= self then
        Methods.ClearFocus(Mock.focus)
    end
    Mock.focus = self
    local handler = self.scripts.OnEditFocusGained
    if handler then handler(self) end
end
function Methods:ClearFocus()
    if Mock.focus == self then
        Mock.focus = nil
        local handler = self.scripts.OnEditFocusLost
        if handler then handler(self) end
    end
end
function Methods:HasFocus() return Mock.focus == self end
function Methods:SetTexture(texture) owned(self, "SetTexture"); self.texture = texture end
function Methods:GetTexture() return self.texture end
function Methods:SetDesaturated(on) self.desaturated = on and true or false end
function Methods:IsDesaturated() return self.desaturated == true end
function Methods:SetVertexColor(r, g, b, a)
    assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetVertexColor needs numbers")
    assert(a == nil or type(a) == "number", "SetVertexColor alpha must be a number")
    self.color = { r, g, b, a }
    self.gradient = nil
end
-- Recorded so a test can tell how something is drawn, not only where.
function Methods:SetTextColor(r, g, b, a)
    assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetTextColor needs numbers")
    self.textColor = { r, g, b, a }
end
function Methods:SetTexCoord(...) self.texCoord = { ... } end
function Methods:SetJustifyH(justify) self.justifyH = justify end
function Methods:SetRotation(radians)
    assert(type(radians) == "number", "SetRotation needs a number")
    self.rotation = radians
end
function Methods:SetDrawLayer(layer, subLevel) self.drawLayer, self.subLevel = layer, subLevel or 0 end
function Methods:AddMaskTexture(mask) self.maskTexture = mask end
function Methods:RemoveMaskTexture() self.maskTexture = nil end
function Methods:SetThumbTexture(texture) self.thumbTexture = texture end
function Methods:SetFrameStrata(strata) self.strata = strata end
function Methods:SetColorTexture(r, g, b)
    assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetColorTexture needs numbers")
    self.color = { r, g, b }
end
function Methods:SetStatusBarColor(r, g, b, a)
    assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetStatusBarColor needs numbers")
    self.color = { r, g, b, a }
end
function Methods:SetMinMaxValues(low, high) owned(self, "SetMinMaxValues"); self.minValue, self.maxValue = low, high end
function Methods:SetValue(value)
    owned(self, "SetValue")
    self.value = value
    if self.kind == "Slider" then
        local handler = self.scripts.OnValueChanged
        if handler then handler(self, value, false) end
    end
end
function Methods:GetValue() return self.value end
function Methods:SetCooldown(start, duration)
    owned(self, "SetCooldown")
    assert(type(start) == "number" and type(duration) == "number", "SetCooldown needs numbers")
    self.cooldown = { start, duration }
end
function Methods:Clear() owned(self, "Clear"); self.cooldown = nil end

-- Aura container ----------------------------------------------------------
local function isInside(object, ancestor)
    while object do
        if object == ancestor then return true end
        object = rawget(object, "parent")
    end
    return false
end

local function newAuraButton(container, initializeFrame)
    local button = setmetatable({
        kind = "AuraButton", parent = container, shown = false, scripts = {},
        alpha = 1, scale = 1, width = 0, height = 0, level = container.level + 1, points = {},
    }, getmetatable(container))
    Mock.frames[#Mock.frames + 1] = button
    if initializeFrame then
        initializeFrame(button)
    end
    return button
end

local function checkFilters(filter, options)
    assert(type(filter) == "string" and (filter:find("HELPFUL", 1, true) or filter:find("HARMFUL", 1, true)),
        "bad aura filter string")
    assert(type(options) == "table", "options must be a table")
    local filters = options.candidateFilters
    assert(type(filters) == "table" and type(filters.includeSpellIDs) == "table", "candidateFilters.includeSpellIDs must be a table")
    for id, value in pairs(filters.includeSpellIDs) do
        assert(type(id) == "number" and value == true, "includeSpellIDs is a map of spell ID to true")
    end
    return filters.includeSpellIDs
end

function Methods:SetUnit(unit)
    assert(unit == "player" or unit == "target" or unit == "pet", "unsupported unit for an aura container")
    self.unit = unit
end

function Methods:AddAuraSlot(key, filter, options)
    assert(type(key) == "string" and key ~= "", "slot key must be a non-empty string")
    local ids = checkFilters(filter, options)
    self.slots = rawget(self, "slots") or {}
    assert(not self.slots[key], "aura slot already exists")
    local button = newAuraButton(self, options.initializeFrame)
    self.slots[key] = { filter = filter, ids = ids, button = button }
    Mock.UpdateContainers()
    return button
end

function Methods:AddAuraGroup(key, filter, options)
    assert(type(key) == "string" and key ~= "", "group key must be a non-empty string")
    local ids = checkFilters(filter, options)
    assert(options.maxFrameCount == 1, "the mock supports groups of one frame")
    assert(type(options.layout) == "table" and type(options.layout.elementWidth) == "number"
        and type(options.layout.elementHeight) == "number", "group layout needs element sizes")
    self.groups = rawget(self, "groups") or {}
    assert(not self.groups[key], "aura group already exists")
    newAuraButton(self, options.initializeFrame)
    self.groups[key] = { filter = filter, ids = ids, elementWidth = options.layout.elementWidth }
    Mock.UpdateContainers()
end

-- A region given to a button must live inside it; afterwards it is the game's.
local function handOver(button, region, kind)
    assert(type(region) == "table" and rawget(region, "kind") == kind, "expected a " .. kind)
    assert(isInside(region, button), kind .. " must be inside the aura button")
    region.engineOwned = true
end
function Methods:SetIcon(texture) handOver(self, texture, "Texture") end
function Methods:SetDurationCooldown(cooldown) handOver(self, cooldown, "Cooldown") end
function Methods:SetDurationText(fontString) handOver(self, fontString, "FontString") end
function Methods:SetSpellName(fontString) handOver(self, fontString, "FontString") end
function Methods:SetDurationBar(statusBar, options)
    assert(options == nil or type(options) == "table", "bar options must be a table or nil")
    handOver(self, statusBar, "StatusBar")
end
function Methods:AddAuraShownAnimation(group)
    assert(type(group) == "table" and rawget(group, "kind") == "AnimationGroup", "expected an animation group")
end
function Methods:StartMoving() self.moving = true end
function Methods:StopMovingOrSizing() self.moving = false end
function Methods:SetAttribute(name, value)
    assert(type(name) == "string", "SetAttribute needs a name")
    assert(not IsSecret(value), "a secret value cannot be an attribute here")
    self.attributes = rawget(self, "attributes") or {}
    self.attributes[name] = value
end
function Methods:GetAttribute(name)
    local attributes = rawget(self, "attributes")
    return attributes and attributes[name]
end
function Methods:SetClampRectInsets(left, right, top, bottom)
    assert(type(left) == "number" and type(right) == "number" and type(top) == "number" and type(bottom) == "number",
        "SetClampRectInsets needs four numbers")
    self.clampInsets = { left, right, top, bottom }
end
-- A click of the left button, as it is let go.
function Methods:Click()
    for _, name in ipairs({ "PreClick", "OnClick", "PostClick" }) do
        local handler = self.scripts[name]
        if handler then handler(self, "LeftButton", false) end
    end
end

-- The game running a macro for the player: only what Felwatch uses of it.
local function runMacro(text)
    local world = Mock.world
    for line in text:gmatch("[^\n]+") do
        local unit = line:match("^/target %[@(%w+)%]$")
        local spell = line:match("^/cast (.+)$")
        if unit then
            local member = Mock.Member(unit)
            assert(member, "/target on a unit that is not there: " .. unit)
            Mock.SetTarget({ guid = member.guid, hostile = false, auras = {} })
        elseif spell then
            Mock.casts[#Mock.casts + 1] = { spell = spell, target = world.target and world.target.guid }
        else
            error("the mock does not know the macro line " .. line)
        end
    end
end

local TEMPLATES = {
    CooldownFrameTemplate = true, CustomAuraContainerTemplate = true,
    DisableUntrustedLayoutScriptsTemplate = true,
    -- Blizzard_FrameXML/SecureTemplates.xml and .lua: acts out of combat
    -- only, and on key down or up by an attribute or else by the player's
    -- setting (on key down, unless they changed it).
    InsecureActionButtonTemplate = function(button)
        button.scripts.OnClick = function(self, _, down)
            if Mock.world.combat then
                return
            end
            local onDown = Methods.GetAttribute(self, "useOnKeyDown")
            if onDown == nil then
                onDown = Mock.world.actOnKeyDown
            end
            if down ~= onDown then
                return
            end
            assert(Methods.GetAttribute(self, "type") == "macro", "the mock's action buttons only run macros")
            local text = Methods.GetAttribute(self, "macrotext")
            if text then
                runMacro(text)
            end
        end
    end,
}

local function CreateFrame(kind, name, parent, template)
    assert(VALID[kind], "unknown frame type " .. tostring(kind))
    if template and not TEMPLATES[template] then
        error("unknown template " .. tostring(template), 2)
    end
    if kind == "AuraContainer" then
        if not Mock.world.auraContainer then
            error("unknown frame type AuraContainer", 2)
        end
        assert(template == "CustomAuraContainerTemplate", "an addon's aura container needs the custom template")
    end
    local frame = NewObject(kind, parent, name)
    Mock.frames[#Mock.frames + 1] = frame
    if name then
        _G[name] = frame
    end
    if type(TEMPLATES[template]) == "function" then
        TEMPLATES[template](frame)
    end
    return frame
end

---------------------------------------------------------------------------
-- World state and the game API on top of it
---------------------------------------------------------------------------
local EVENTS = set [[
    PLAYER_LOGIN PLAYER_ENTERING_WORLD PLAYER_TARGET_CHANGED PLAYER_DEAD PLAYER_ALIVE PLAYER_UNGHOST
    PLAYER_REGEN_DISABLED PLAYER_REGEN_ENABLED ZONE_CHANGED_NEW_AREA PLAYER_UPDATE_RESTING
    PLAYER_MOUNT_DISPLAY_CHANGED PLAYER_EQUIPMENT_CHANGED GROUP_ROSTER_UPDATE SPELLS_CHANGED
    BAG_UPDATE_DELAYED UNIT_AURA UNIT_PET UNIT_HEALTH UNIT_MAXHEALTH UNIT_INVENTORY_CHANGED
    UNIT_SPELLCAST_SUCCEEDED NAME_PLATE_UNIT_ADDED NAME_PLATE_UNIT_REMOVED
    ADDON_RESTRICTION_STATE_CHANGED SPELL_ACTIVATION_OVERLAY_GLOW_SHOW SPELL_ACTIVATION_OVERLAY_GLOW_HIDE
    UNIT_SPELLCAST_CHANNEL_START UNIT_SPELLCAST_CHANNEL_UPDATE UNIT_SPELLCAST_CHANNEL_STOP
    SPELL_ACTIVATION_OVERLAY_SHOW SPELL_ACTIVATION_OVERLAY_HIDE
    CHAT_MSG_PARTY CHAT_MSG_PARTY_LEADER CHAT_MSG_RAID CHAT_MSG_RAID_LEADER UNIT_SPELLCAST_START
    INCOMING_SUMMON_CHANGED PLAYER_CONTROL_LOST
]]

local function NewWorld()
    return {
        class = "WARLOCK",
        cursor = { 0, 0 },      -- mouse position, in screen pixels
        restricted = false,     -- addon restrictions active: aura data is hidden
        hideIdentity = false,   -- enemy GUIDs are secret
        neverSecret = {},       -- spell IDs whose aura stays readable
        -- What asking after one aura instance does while auras are hidden.
        -- Nobody has confirmed which of these the real client does:
        --   "errors"  the call raises
        --   "blind"   the call returns nothing, whether or not the aura is there
        --   "works"   an opaque aura while it exists, nothing once it is gone
        instanceLookup = "errors",
        auraContainer = false,  -- the client offers Blizzard_AuraContainer to addons
        castsHidden = false,    -- the player's channel and cooldowns are secret
        castTimesHidden = false, -- spells' cast times are secret
        channel = nil,          -- { spellId, start, finish } while the player channels
        gcd = nil,              -- { start, duration } of the global cooldown
        combat = false, dead = false, mounted = false, taxi = false, resting = false, grouped = false, raid = false,
        members = {},           -- the others in the group: { guid, name, surname, class }
        chatHidden = false,     -- chat messages are secret
        actOnKeyDown = true,    -- the player's setting for action buttons
        instanceType = "none",
        spellNames = {}, knownSpells = {}, castTimes = {},
        auras = { player = {}, target = {} },
        target = nil,           -- { guid, hostile, dead, plate }
        pet = nil,              -- { family, dead, health, maxHealth }
        bags = { [0] = {} },
        bagSizes = {},          -- slots per bag (16 unless set)
        bagFamily = {},         -- bag family flags per bag: 4 holds only Soul Shards
        held = nil,             -- the item on the cursor: { bag, slot, id, count }
        -- Input. The game lets an addon delete an item only while it handles
        -- a click or a key press of the player's, one item per press.
        hardware = false,       -- a click or key press is being handled right now
        hardwareUsed = false,   -- and it has already been spent on a deletion
        inputCounts = true,     -- key presses and clicks on the world count as the player's own
        wrongPickup = nil,      -- picking up a slot puts this item ID on the cursor instead
        propagateRefused = false, -- the game will not let a frame pass keys on, even out of combat
        bagUpdatePending = false,
        mainHand = 12345, weaponEnchant = nil,
    }
end

local function unitAuras(unit)
    local world = Mock.world
    world.auras[unit] = world.auras[unit] or {}
    return world.auras[unit]
end

-- The group member a unit stands for, or nil. You are the first of the raid
-- units and none of the party units.
function Mock.Member(unit)
    local world = Mock.world
    local kind, index = unit:match("^(%a+)(%d+)$")
    index = tonumber(index)
    if kind == "party" and world.grouped and not world.raid then
        return index <= 4 and world.members[index] or nil
    elseif kind == "raid" and world.raid then
        if index == 1 then
            return { guid = "Player-1-00000001", name = "Tester", class = "WARLOCK" }
        end
        return world.members[index - 1]
    end
    return nil
end

local function install()
    local world = Mock.world

    _G.issecretvalue = IsSecret
    _G.CreateFrame = CreateFrame
    _G.UIParent = NewObject("Frame", nil, "UIParent")
    _G.WorldFrame = NewObject("Frame", nil, "WorldFrame")
    _G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
    _G.UISpecialFrames = {}
    _G.SlashCmdList = {}
    _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
    _G.FelwatchDB = Mock.savedVariables
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) Mock.chat[#Mock.chat + 1] = text end }
    _G.geterrorhandler = function()
        return function(err) Mock.errors[#Mock.errors + 1] = tostring(err) end
    end
    _G.GetTime = function() return Mock.time end
    _G.time = function() return 1700000000 + math.floor(Mock.time) end
    _G.GetBuildInfo = function() return "1.60.1", "71427", "Dec 10 2026", 16001 end
    _G.PlaySound = function(id, channel)
        Mock.sounds[#Mock.sounds + 1] = id
        Mock.soundChannel = channel
        return true
    end
    _G.PlaySoundFile = function(file, channel)
        assert(type(file) == "string" or type(file) == "number", "PlaySoundFile needs a path or a file ID")
        Mock.sounds[#Mock.sounds + 1] = file
        Mock.soundChannel = channel
        return true
    end
    _G.Enum = { UITextureSliceMode = { Stretched = 0, Tiled = 1 } }
    _G.GetLocale = function() return "enUS" end
    _G.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
    _G.Minimap = NewObject("Frame", UIParent, "Minimap")
    Minimap:SetSize(140, 140)
    Minimap:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    _G.GetCursorPosition = function() return world.cursor[1], world.cursor[2] end
    -- Tooltip: records what it was asked to show.
    Mock.tooltip = { lines = {}, shown = false }
    _G.GameTooltip = {
        SetOwner = function(_, owner) Mock.tooltip = { owner = owner, lines = {}, shown = false } end,
        AddLine = function(_, text) Mock.tooltip.lines[#Mock.tooltip.lines + 1] = text end,
        Show = function() Mock.tooltip.shown = true end,
        Hide = function() Mock.tooltip.shown = false end,
    }
    _G.Settings = {
        RegisterCanvasLayoutCategory = function(_, name) return { name = name } end,
        RegisterAddOnCategory = function() end,
    }

    _G.UnitClass = function(unit)
        local member = Mock.Member(unit)
        if member then return member.class, member.class, 0 end
        return "Warlock", world.class, 9
    end
    _G.UnitName = function(unit)
        local member = Mock.Member(unit)
        if member then return member.name, member.surname end
        return unit == "player" and "Tester" or nil
    end
    _G.RAID_CLASS_COLORS = {
        WARLOCK = { r = 0.53, g = 0.53, b = 0.93 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 },
        PRIEST = { r = 1, g = 1, b = 1 }, WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
    }
    _G.UnitGUID = function(unit)
        if unit == "player" then return "Player-1-00000001" end
        local member = Mock.Member(unit)
        if member then return member.guid end
        if unit == "target" and world.target then
            if world.hideIdentity then return Mock.Secret(world.target.guid) end
            return world.target.guid
        end
        return nil
    end
    _G.UnitExists = function(unit)
        if unit == "player" then return true end
        if unit == "pet" then return world.pet ~= nil end
        if unit == "target" then return world.target ~= nil end
        return false
    end
    _G.UnitIsDead = function(unit)
        if unit == "pet" then return world.pet ~= nil and world.pet.dead == true end
        if unit == "target" then return world.target ~= nil and world.target.dead == true end
        return false
    end
    _G.UnitIsDeadOrGhost = function() return world.dead end
    _G.UnitCanAttack = function(_, unit) return unit == "target" and world.target ~= nil and world.target.hostile ~= false end
    _G.UnitIsUnit = function(a, b)
        local plate = world.target and world.target.plate
        return a == "target" and plate ~= nil and b == "nameplate" .. plate
    end
    _G.UnitAffectingCombat = function() return world.combat end
    _G.InCombatLockdown = function() return world.combat end
    _G.IsInInstance = function() return world.instanceType ~= "none", world.instanceType end
    _G.IsMounted = function() return world.mounted end
    _G.UnitOnTaxi = function() return world.taxi end
    _G.IsResting = function() return world.resting end
    -- How far group members are from you: "near", "view" or out of sight.
    _G.UnitInRange = function(unit)
        local guid = UnitGUID(unit)
        local near = world.distance ~= nil and world.distance[guid] == "near"
        if world.rangeHidden then return Mock.Secret(near), Mock.Secret(true) end
        return near, guid ~= nil
    end
    _G.UnitIsVisible = function(unit)
        return world.distance ~= nil and world.distance[UnitGUID(unit)] ~= nil
    end
    -- 0 none, 1 waiting for an answer, 2 accepted, 3 declined.
    _G.C_IncomingSummon = {
        IncomingSummonStatus = function(unit)
            local guid = UnitGUID(unit)
            return guid and world.summonStatus and world.summonStatus[guid] or 0
        end,
    }
    _G.IsInGroup = function() return world.grouped or world.raid end
    _G.IsInRaid = function() return world.raid end
    _G.GetNumGroupMembers = function()
        return (world.grouped or world.raid) and (world.memberCount or #world.members + 1) or 0
    end
    _G.UnitCreatureFamily = function(unit)
        if unit == "pet" and world.pet then return "Demon", world.pet.family end
        return nil
    end
    -- Health is always secret for addons, as in the real client.
    _G.UnitHealth = function(unit)
        if unit == "pet" and world.pet then return Mock.Secret(world.pet.health or 100) end
        if unit == "player" then return Mock.Secret(100) end
        return nil
    end
    _G.UnitHealthMax = function(unit)
        if unit == "pet" and world.pet then return world.pet.maxHealth or 100 end
        if unit == "player" then return 100 end
        return nil
    end
    _G.GetInventoryItemID = function(_, slot) return slot == 16 and world.mainHand or nil end

    _G.C_PaperDollInfo = {
        GetTemporaryEnchantmentInfo = function(slot)
            if slot ~= 16 then return nil end
            if world.restricted and world.weaponEnchant then return Mock.Secret(world.weaponEnchant) end
            return world.weaponEnchant
        end,
    }

    _G.C_Spell = {
        GetSpellName = function(id) return world.spellNames[id] end,
        GetSpellTexture = function(id) return world.spellNames[id] and (136000 + id % 1000) or nil end,
        GetSpellInfo = function(identifier)
            local id = identifier
            if type(identifier) == "string" then
                id = nil
                for spellId in pairs(world.knownSpells) do
                    if world.spellNames[spellId] == identifier then id = spellId end
                end
            end
            if not id or not world.spellNames[id] then return nil end
            return {
                name = world.spellNames[id], spellID = id, iconID = 136000 + id % 1000,
                castTime = (world.castTimesHidden and Mock.Secret or function(v) return v end)(
                    world.castTimes[world.spellNames[id]] or 0),
            }
        end,
    }
    -- The global cooldown, read through its stand-in spell.
    C_Spell.GetSpellCooldown = function(id)
        assert(type(id) == "number", "GetSpellCooldown needs a spell ID here")
        if id ~= 61304 then return nil end
        local gcd = world.gcd
        local active = gcd ~= nil and Mock.time < gcd.start + gcd.duration
        local info = {
            startTime = active and gcd.start or 0, duration = active and gcd.duration or 0,
            isEnabled = true, isActive = active, modRate = 1,
        }
        if world.castsHidden then
            info.startTime, info.duration = Mock.Secret(info.startTime), Mock.Secret(info.duration)
        end
        return info
    end
    C_Spell.IsCurrentSpell = function(id)
        assert(type(id) == "number", "IsCurrentSpell needs a spell ID here")
        local channel = world.channel
        return channel ~= nil and Mock.time < channel.finish and channel.spellId == id
    end
    _G.UnitChannelInfo = function(unit)
        local channel = world.channel
        if unit ~= "player" or not channel or Mock.time >= channel.finish then return nil end
        local name = world.spellNames[channel.spellId]
        local values = { name, name, 136000 + channel.spellId % 1000, channel.start * 1000, channel.finish * 1000,
            false, false, channel.spellId }
        if world.castsHidden then
            for _, index in ipairs({ 1, 2, 3, 4, 5, 8 }) do values[index] = Mock.Secret(values[index]) end
        end
        return unpack(values, 1, 8)
    end
    _G.C_SpellBook = {
        IsSpellKnownOrInSpellBook = function(id) return world.knownSpells[id] == true end,
    }

    local function hidden(spellId)
        return world.restricted and not world.neverSecret[spellId]
    end
    _G.C_Secrets = {
        HasSecretRestrictions = function() return true end,
        ShouldAurasBeSecret = function() return world.restricted end,
        ShouldSpellAuraBeSecret = function(id) return hidden(id) end,
    }
    _G.C_UnitAuras = {
        GetAuraDataBySpellName = function(unit, name, filter)
            assert(type(unit) == "string" and type(name) == "string", "bad arguments to GetAuraDataBySpellName")
            local harmful = filter ~= nil and filter:find("HARMFUL", 1, true) ~= nil
            local mineOnly = filter ~= nil and filter:find("PLAYER", 1, true) ~= nil
            for _, aura in ipairs(unitAuras(unit)) do
                if aura.name == name and (aura.harmful == true) == harmful and (not mineOnly or aura.mine) then
                    if aura.expirationTime > 0 and aura.expirationTime <= Mock.time then
                        return nil
                    end
                    if hidden(aura.spellId) then
                        return nil
                    end
                    return {
                        name = aura.name, spellId = aura.spellId, icon = 136000 + aura.spellId % 1000,
                        expirationTime = aura.expirationTime, duration = aura.duration,
                        applications = 0, sourceUnit = aura.mine and "player" or nil,
                        auraInstanceID = aura.instance,
                    }
                end
            end
            return nil
        end,
        GetAuraDataByAuraInstanceID = function(unit, instance)
            assert(type(unit) == "string" and type(instance) == "number", "bad arguments to GetAuraDataByAuraInstanceID")
            local found
            for _, aura in ipairs(unitAuras(unit)) do
                if aura.instance == instance then found = aura end
            end
            if world.restricted then
                if world.instanceLookup == "errors" then error("aura data is restricted") end
                if world.instanceLookup == "blind" then return nil end
                return found and Mock.Secret(found) or nil
            end
            return found and { name = found.name, spellId = found.spellId, auraInstanceID = found.instance } or nil
        end,
        GetAuraDuration = function(unit, instance)
            assert(type(unit) == "string" and type(instance) == "number", "bad arguments to GetAuraDuration")
            if world.restricted and world.instanceLookup == "errors" then error("aura data is restricted") end
            if world.restricted and world.instanceLookup == "blind" then return nil end
            for _, aura in ipairs(unitAuras(unit)) do
                if aura.instance == instance then return { duration = true } end
            end
            return nil
        end,
    }
    _G.C_CombatLog = {
        IsCombatLogRestricted = function() return world.restricted end,
    }

    local function itemAt(bag, slot)
        return world.bags[bag] and world.bags[bag][slot] or nil
    end
    local function pickUp(bag, slot, count)
        assert(world.held == nil, "an item was picked up while the cursor already held one")
        local item = itemAt(bag, slot)
        if not item or item.locked then
            return
        end
        item.locked = true
        world.held = { bag = bag, slot = slot, id = world.wrongPickup or item.id, count = count or item.count or 1 }
    end
    _G.C_Container = {
        GetContainerNumSlots = function(bag) return world.bags[bag] and (world.bagSizes[bag] or 16) or 0 end,
        GetContainerItemInfo = function(bag, slot)
            local item = itemAt(bag, slot)
            if not item then return nil end
            return { itemID = item.id, stackCount = item.count or 1, isLocked = item.locked == true }
        end,
        GetContainerNumFreeSlots = function(bag)
            local free = 0
            for slot = 1, (world.bagSizes[bag] or 16) do
                if not itemAt(bag, slot) then free = free + 1 end
            end
            return free, world.bagFamily[bag] or 0
        end,
        PickupContainerItem = function(bag, slot) pickUp(bag, slot) end,
        SplitContainerItem = function(bag, slot, amount)
            local item = itemAt(bag, slot)
            assert(item and amount >= 1 and amount < (item.count or 1), "split needs fewer than the whole stack")
            pickUp(bag, slot, amount)
        end,
    }
    _G.GetCursorInfo = function()
        local held = world.held
        if not held then return nil end
        return "item", held.id, "|Hitem:" .. held.id .. "|h[item]|h"
    end
    _G.ClearCursor = function()
        local held = world.held
        if held then
            local item = itemAt(held.bag, held.slot)
            if item then item.locked = nil end
            world.held = nil
        end
    end
    _G.DeleteCursorItem = function()
        local held = world.held
        if not held then return end
        if not world.hardware or world.hardwareUsed then
            -- Blocked: ADDON_ACTION_BLOCKED, and the item stays on the cursor.
            Mock.blocked[#Mock.blocked + 1] = "DeleteCursorItem"
            return
        end
        world.hardwareUsed = true
        local item = itemAt(held.bag, held.slot)
        item.locked = nil
        local left = (item.count or 1) - held.count
        if left > 0 then
            item.count = left
        else
            world.bags[held.bag][held.slot] = nil
        end
        world.held = nil
        Mock.deleted[#Mock.deleted + 1] = held.id
        world.bagUpdatePending = true
    end
    _G.C_Item = {
        GetItemIconByID = function(id) return 130000 + id end,
    }
end

---------------------------------------------------------------------------
-- Driving the mock
---------------------------------------------------------------------------
-- Every global the addon reads that does not exist, and every global it
-- creates, across all runs. A misspelled API name shows up in the first
-- list; a leaked variable in the second.
Mock.undefinedReads = {}
Mock.globalWrites = {}

function Mock.Reset()
    setmetatable(_G, nil)
    -- Another addon's library, put there by Mock.ShareSounds.
    rawset(_G, "LibStub", nil)
    for name in pairs(Mock.globalWrites) do
        rawset(_G, name, nil)
    end
    Mock.time = 1000
    Mock.frames = {}
    Mock.fontStrings = {}
    Mock.textures = {}
    Mock.focus = nil
    Mock.animationKinds = {}
    Mock.registered = {}
    Mock.knownEvents = EVENTS
    Mock.chat, Mock.sounds, Mock.errors = {}, {}, {}
    Mock.deleted, Mock.blocked, Mock.casts = {}, {}, {}
    Mock.keysToGame, Mock.swallowed = {}, {}
    Mock.world = NewWorld()
    install()
    setmetatable(_G, {
        __index = function(_, name)
            Mock.undefinedReads[name] = true
            return nil
        end,
        __newindex = function(globals, name, value)
            Mock.globalWrites[name] = true
            rawset(globals, name, value)
        end,
    })
end

-- Another addon has brought LibSharedMedia and shares these sounds
-- (name -> path). LibSharedMedia always lists its silent "None".
function Mock.ShareSounds(sounds)
    local names, media = { "None" }, { None = 1 }
    for name, path in pairs(sounds) do
        names[#names + 1] = name
        media[name] = path
    end
    table.sort(names)
    local lib = {}
    function lib:List(kind)
        assert(kind == "sound", "only sounds are shared here")
        return names
    end
    function lib:Fetch(kind, name, noDefault)
        assert(kind == "sound", "only sounds are shared here")
        local value = media[name]
        if value == nil and not noDefault then
            return media.None
        end
        return value
    end
    rawset(_G, "LibStub", setmetatable({}, {
        __call = function(_, major, silent)
            if major == "LibSharedMedia-3.0" then
                return lib
            end
            if not silent then
                error("Cannot find a library instance of " .. tostring(major))
            end
        end,
    }))
end

-- What the game does on its own: shows a slot's button while a matching
-- aura is on the unit, and sizes a container with a group to one pixel
-- while there is none. Hidden auras make no difference to it.
local function matchingAura(unit, filter, ids)
    local world = Mock.world
    if unit == "target" and not world.target then
        return nil
    end
    local harmful = filter:find("HARMFUL", 1, true) ~= nil
    local mineOnly = filter:find("PLAYER", 1, true) ~= nil
    for _, aura in ipairs(unitAuras(unit)) do
        local live = aura.expirationTime == 0 or aura.expirationTime > Mock.time
        if live and ids[aura.spellId] and (aura.harmful == true) == harmful and (not mineOnly or aura.mine) then
            return aura
        end
    end
    return nil
end

function Mock.UpdateContainers()
    for index = 1, #Mock.frames do
        local frame = Mock.frames[index]
        if frame.kind == "AuraContainer" and rawget(frame, "unit") then
            for _, slot in pairs(rawget(frame, "slots") or {}) do
                slot.button.shown = matchingAura(frame.unit, slot.filter, slot.ids) ~= nil
            end
            for _, group in pairs(rawget(frame, "groups") or {}) do
                frame.width = matchingAura(frame.unit, group.filter, group.ids) and group.elementWidth or 1
            end
        end
    end
end

-- What a player would see of one game-drawn display: "found" (the aura's
-- icon and timer), "missing" (the reminder inside the clip), "nothing", or
-- nil when the display is not on screen at all.
function Mock.Drawn(region)
    if not region or not Methods.IsVisible(region) then
        return nil
    end
    for index = 1, #Mock.frames do
        local frame = Mock.frames[index]
        if frame.kind == "AuraContainer" and isInside(frame, region) then
            for _, slot in pairs(rawget(frame, "slots") or {}) do
                if slot.button.shown then return "found" end
            end
            if rawget(frame, "groups") and next(frame.groups) and frame.width == 1 then
                return "missing"
            end
            return "nothing"
        end
    end
    return nil
end

-- The game closing every window that Escape closes (its CloseAllWindows).
local function closeSpecialWindows()
    for _, name in ipairs(UISpecialFrames) do
        local frame = rawget(_G, name)
        if frame and frame:IsShown() then
            frame:Hide()
        end
    end
end

-- On these events the game's own interface closes those windows. Which of
-- it and the addon hears an event first is not promised, so the mock closes
-- them both before and after the addon.
local CLOSES_WINDOWS = set "PLAYER_ENTERING_WORLD PLAYER_CONTROL_LOST"

local function fire(event, ...)
    local listeners = Mock.registered[event]
    if not listeners then
        return
    end
    local unit = ...
    local snapshot = {}
    for frame, filter in pairs(listeners) do
        snapshot[#snapshot + 1] = { frame, filter }
    end
    for _, entry in ipairs(snapshot) do
        local frame, filter = entry[1], entry[2]
        if filter == true or filter[unit] then
            local handler = frame.scripts.OnEvent
            if handler then
                handler(frame, event, ...)
            end
        end
    end
end

function Mock.Fire(event, ...)
    if CLOSES_WINDOWS[event] then closeSpecialWindows() end
    fire(event, ...)
    if CLOSES_WINDOWS[event] then closeSpecialWindows() end
end

-- The player presses Escape.
function Mock.Escape()
    closeSpecialWindows()
end

-- Hides or shows the whole interface. Everything that was visible in it
-- hears that it is hidden or shown, though its own IsShown does not change,
-- and the game closes the Escape windows as the interface comes back.
function Mock.ShowInterface(shown)
    local affected = {}
    if shown then UIParent.shown = true end
    for _, frame in ipairs(Mock.frames) do
        if frame ~= UIParent and Methods.IsVisible(frame) then
            local object = frame
            while object and object ~= UIParent do object = rawget(object, "parent") end
            if object then affected[#affected + 1] = frame end
        end
    end
    UIParent.shown = shown
    for _, frame in ipairs(affected) do
        local handler = frame.scripts[shown and "OnShow" or "OnHide"]
        if handler then handler(frame) end
    end
    if shown then closeSpecialWindows() end
end

-- A cinematic starts or ends. It is a full-screen panel: the game closes
-- the Escape windows, then hides the interface until it is over.
function Mock.Cinematic(playing)
    if playing then closeSpecialWindows() end
    Mock.ShowInterface(not playing)
end

-- Lets game time pass, running OnUpdate scripts as the client would.
function Mock.Advance(seconds, step)
    step = step or 0.05
    -- An item deleted since the last frame: the bags say so now.
    if Mock.world.bagUpdatePending then
        Mock.world.bagUpdatePending = false
        Mock.Fire("BAG_UPDATE_DELAYED")
    end
    local remaining = seconds
    while remaining > 1e-9 do
        local delta = math.min(step, remaining)
        remaining = remaining - delta
        Mock.time = Mock.time + delta
        Mock.UpdateContainers()
        for index = 1, #Mock.frames do
            local frame = Mock.frames[index]
            local handler = frame.scripts.OnUpdate
            if handler and Methods.IsVisible(frame) then
                handler(frame, delta)
            end
        end
    end
end

-- The player starts channelling a spell for `seconds`, which sets off the
-- global cooldown (1.5 seconds unless `gcd` says otherwise).
function Mock.Channel(spellId, seconds, gcd)
    local world = Mock.world
    world.channel = { spellId = spellId, start = Mock.time, finish = Mock.time + seconds }
    world.gcd = { start = Mock.time, duration = gcd or 1.5 }
    local id = world.castsHidden and Mock.Secret(spellId) or spellId
    Mock.Fire("UNIT_SPELLCAST_CHANNEL_START", "player", "Cast-0-1", id)
end

-- Damage taken pushes the end of the channel back by `seconds`.
function Mock.PushChannel(seconds)
    local channel = assert(Mock.world.channel, "no channel to push")
    channel.finish = channel.finish - seconds
    Mock.Fire("UNIT_SPELLCAST_CHANNEL_UPDATE", "player", "Cast-0-1", channel.spellId)
end

function Mock.StopChannel()
    local channel = Mock.world.channel
    Mock.world.channel = nil
    Mock.Fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "Cast-0-1", channel and channel.spellId or 0)
end

function Mock.AddAura(unit, spellId, options)
    options = options or {}
    local name = assert(Mock.world.spellNames[spellId], "no name for spell " .. tostring(spellId))
    Mock.RemoveAura(unit, name)
    local duration = options.duration or 0
    Mock.nextInstance = (Mock.nextInstance or 100) + 1
    table.insert(unitAuras(unit), {
        instance = Mock.nextInstance,
        name = name, spellId = spellId, duration = duration,
        expirationTime = duration > 0 and (Mock.time + duration) or 0,
        harmful = options.harmful == true, mine = options.mine ~= false,
    })
    Mock.Fire("UNIT_AURA", unit, {})
end

function Mock.RemoveAura(unit, name)
    local list = unitAuras(unit)
    for index = #list, 1, -1 do
        if list[index].name == name then
            table.remove(list, index)
        end
    end
    Mock.Fire("UNIT_AURA", unit, {})
end

function Mock.Cast(spellId)
    Mock.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-0-0", spellId)
end

-- A cast with a cast time begins.
function Mock.StartCast(spellId)
    Mock.Fire("UNIT_SPELLCAST_START", "player", "Cast-0-0", spellId)
end

-- The player's group: "party" or "raid" and the others in it, or nothing.
function Mock.SetGroup(kind, members)
    local world = Mock.world
    world.grouped, world.raid = kind ~= nil, kind == "raid"
    world.members = members or {}
    Mock.Fire("GROUP_ROSTER_UPDATE")
end

-- A summon for a group member, from anyone: 1 waiting, 2 accepted, 3 declined.
function Mock.SetSummon(unit, status)
    local world = Mock.world
    world.summonStatus = world.summonStatus or {}
    world.summonStatus[UnitGUID(unit)] = status
    Mock.Fire("INCOMING_SUMMON_CHANGED", unit)
end

-- Someone says something in party or raid chat ("PARTY", "RAID_LEADER").
function Mock.Say(channel, member, text)
    local hide = Mock.world.chatHidden and Mock.Secret or function(value) return value end
    local sender = member.surname and (member.name .. " " .. member.surname) or member.name
    Mock.Fire("CHAT_MSG_" .. channel, hide(text), hide(sender), "", "", hide(sender), "", 0, 0, "", 0, 1,
        hide(member.guid), hide(0), false)
end

function Mock.SetTarget(target)
    Mock.world.target = target
    Mock.world.auras.target = target and target.auras or {}
    Mock.Fire("PLAYER_TARGET_CHANGED")
end

-- items: list of { id = itemID, count = n }
function Mock.SetBag(items)
    Mock.world.bags[0] = items
    Mock.Fire("BAG_UPDATE_DELAYED")
end

-- Runs fn as the game runs code behind a click or key press of the
-- player's: allowed one deletion.
function Mock.Hardware(fn, ...)
    local world = Mock.world
    world.hardware, world.hardwareUsed = true, false
    local ok, err = pcall(fn, ...)
    world.hardware = false
    if not ok then
        error(err, 0)
    end
end

-- Runs a frame's script and then whatever was hooked onto it.
local function runScript(object, name, ...)
    local handler = object.scripts[name]
    if handler then
        handler(object, ...)
    end
    local hooks = rawget(object, "hooks")
    for _, hook in ipairs(hooks and hooks[name] or {}) do
        hook(object, ...)
    end
end

local function asInput(fn)
    if Mock.world.inputCounts then
        Mock.Hardware(fn)
    else
        fn()
    end
end

-- The player clicks on the game world: a mouse button goes down.
function Mock.Click(button)
    asInput(function()
        runScript(WorldFrame, "OnMouseDown", button or "LeftButton")
    end)
end

-- The player presses a key. Every shown frame that takes the keyboard sees
-- it; one that does not pass keys on keeps it from the game.
function Mock.PressKey(key)
    asInput(function()
        for index = 1, #Mock.frames do
            local frame = Mock.frames[index]
            if rawget(frame, "keyboard") and Methods.IsVisible(frame) then
                runScript(frame, "OnKeyDown", key)
                if not rawget(frame, "propagate") then
                    Mock.swallowed[#Mock.swallowed + 1] = key
                    return
                end
            end
        end
        Mock.keysToGame[#Mock.keysToGame + 1] = key
    end)
end

-- The player presses the key bound to a binding in Bindings.xml.
function Mock.PressBinding(body)
    Mock.Hardware(assert(loadstring(body)))
end

function Mock.SetPet(pet)
    Mock.world.pet = pet
    Mock.Fire("UNIT_PET", "player")
end

function Mock.SetCombat(inCombat, restricted)
    Mock.world.combat = inCombat
    if restricted ~= nil then
        Mock.world.restricted = restricted
    end
    Mock.Fire(inCombat and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
end

Mock.IsSecret = IsSecret
return Mock
