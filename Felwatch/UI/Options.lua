-- Felwatch: the options window.
--
-- The cover carries the title, a sidebar of pages in two sets (Felwatch
-- itself, and one page per frame) with the active profile under them, and
-- a status line along the bottom. The page on the right is parchment: a
-- title, a line about it, and its settings in sections over two columns
-- that scroll when they run long. The first page is an overview: figures
-- at a glance, the frames with what each is set to, and the things done
-- most often. Built from the parts in UI/Kit.lua.
local _, ns = ...

local Kit = ns.Kit
local C = Kit.C

local Options = {}
ns.Options = Options

local WIDTH, HEIGHT = 900, 620
local HEADER, FOOTER, SIDEBAR = Kit.HEADER, 28, 196
-- The parchment, inside the cover.
local PAGE_LEFT, PAGE_TOP = SIDEBAR + 6, HEADER + 10
local PAGE_WIDTH, PAGE_HEIGHT = WIDTH - PAGE_LEFT - 14, HEIGHT - PAGE_TOP - FOOTER - 8
-- What is written on it.
local PAD, COLUMN_GAP, CARD_GAP = 26, 24, 18
local CONTENT_WIDTH = PAGE_WIDTH - PAD * 2
local COLUMN_WIDTH = (CONTENT_WIDTH - COLUMN_GAP) / 2
local SCROLL_TOP, SCROLL_BOTTOM = 92, 18
local TILE_HEIGHT, TILE_GAP = 66, 10

-- The sidebar's two sets of pages.
local NAV = {
    { title = "Felwatch", pages = { "overview", "general", "profiles" } },
    { title = "Frames", pages = { "reminders", "target", "procs", "status", "channel", "summons" } },
}

local frame
local pages, navButtons = {}, {}
local currentPage
local profileName

local function SpellIcon(key)
    local spell = ns.Spells[key]
    return spell and spell.icon or ns.Media.question
end

local SelectPage

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local function NewPage(id, title, description, icon)
    local page = CreateFrame("Frame", nil, frame)
    -- Above the parchment, whatever order the client draws siblings in.
    page:SetFrameLevel(frame.paper:GetFrameLevel() + 1)
    page:SetPoint("TOPLEFT", PAGE_LEFT + PAD, -PAGE_TOP)
    page:SetSize(CONTENT_WIDTH, PAGE_HEIGHT)
    page:Hide()
    page.title, page.icon = title, icon
    page.felwatchSurface = "paper"

    local heading = Kit.Text(page, 24, "title", C.ink)
    heading:SetPoint("TOPLEFT", 0, -20)
    heading:SetText(title)
    local about = Kit.Text(page, 12, "regular", C.inkDim)
    about:SetPoint("TOPLEFT", 1, -52)
    about:SetWidth(CONTENT_WIDTH - 60)
    about:SetWordWrap(false)
    about:SetText(description)
    local emblem = Kit.RingIcon(page, 44)
    emblem:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -18)
    emblem.SetIcon(icon)
    local divider = Kit.Divider(page, 10)
    divider:SetPoint("TOPLEFT", 0, -74)
    divider:SetPoint("TOPRIGHT", 0, -74)
    divider.Paint(C.bronze, 0.7, C.bronze[1], C.bronze[2], C.bronze[3])

    page.scroll = Kit.Scroll(page, CONTENT_WIDTH, PAGE_HEIGHT - SCROLL_TOP - SCROLL_BOTTOM)
    page.scroll:SetPoint("TOPLEFT", 0, -SCROLL_TOP)
    page.columns = { {}, {} }
    page.cards = {}
    page.top = 0

    -- A block across both columns, above them.
    function page:Wide(block)
        block:ClearAllPoints()
        block:SetPoint("TOPLEFT", self.scroll.child, "TOPLEFT", 0, -self.top)
        self.top = self.top + block:GetHeight() + CARD_GAP
        self.cards[#self.cards + 1] = block
        return block
    end

    -- A section in one of the two columns.
    function page:Card(cardTitle, column)
        local card = Kit.Card(self.scroll.child, cardTitle, COLUMN_WIDTH)
        local list = self.columns[column]
        list[#list + 1] = card
        self.cards[#self.cards + 1] = card
        return card
    end

    -- Stacks the sections of each column; the scroll area takes the taller.
    function page:Layout()
        local tallest = 0
        for column, list in ipairs(self.columns) do
            local y = self.top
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

local STYLE_CHOICES = { { "icons", "Icons" }, { "orbs", "Orbs" }, { "bars", "Bars" }, { "text", "Text" } }
local SHOW_CHOICES = { { "always", "Always" }, { "combat", "Combat" }, { "nocombat", "No combat" } }
-- When a reminder may show: with whom, and in or out of combat.
local WHEN_SETS = {
    { { "solo", "Solo", 56 }, { "party", "Party", 56 }, { "raid", "Raid", 56 } },
    { { "combat", "In combat", 84 }, { "nocombat", "Out of combat", 104 } },
}
local GROW_CHOICES = {
    { "CENTER", "Centre" }, { "RIGHT", "Right" }, { "LEFT", "Left" }, { "DOWN", "Down" }, { "UP", "Up" },
}
local GROUP_ICONS = { reminders = "demonArmor", target = "corruption", procs = "shadowTrance" }

-- The channel bar's icon: Wrack once it is learned, Drain Life before.
local function ChannelIcon()
    return SpellIcon(ns.Sense.IsKnown("wrack") and "wrack" or "drainLife")
end

local function GroupIcon(id)
    if id == "channel" then
        return ChannelIcon()
    elseif id == "summons" then
        return SpellIcon("ritualOfSummoning")
    end
    return id == "status" and ns.Sense.ShardIcon() or SpellIcon(GROUP_ICONS[id])
end

local DIRECTION_CHOICES = { { "drain", "Drain" }, { "fill", "Fill" } }

-- How many of the channel bar's channels are switched on, and how many.
local function CountChannels()
    local on = 0
    for _, def in ipairs(ns.ChannelDefs) do
        if ns.cfg.channel.spells[def.key] ~= false then
            on = on + 1
        end
    end
    return on, #ns.ChannelDefs
end

local function Named(choices, value)
    for _, choice in ipairs(choices) do
        if choice[1] == value then
            return choice[2]
        end
    end
    return tostring(value)
end

-- How many of a group's trackers are switched on, and how many it has.
-- Without a group: of all of them.
local function CountTrackers(groupId)
    local on, total = 0, 0
    for _, def in ipairs(ns.TrackerDefs) do
        if not groupId or def.group == groupId then
            total = total + 1
            if ns.cfg.trackers[def.id] ~= false then
                on = on + 1
            end
        end
    end
    return on, total
end

---------------------------------------------------------------------------
-- Overview
---------------------------------------------------------------------------
local SHOWN_WHEN = { always = "always shown", combat = "in combat", nocombat = "out of combat" }

-- One of the frames: what it is set to, and a way to its page.
local function FrameRow(parent, id)
    local channel, summons = id == "channel", id == "summons"
    local info = channel and ns.ChannelInfo or summons and ns.SummonsInfo or ns.GroupInfo[id]
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(44)
    row.label = "Open " .. info.title
    local wash = Kit.RowHover(row)
    local icon = Kit.RingIcon(row, 32)
    icon:SetPoint("LEFT", row, "LEFT", 0, 0)
    local title = Kit.Text(row, 13, "bold", C.ink)
    title:SetPoint("TOPLEFT", 42, -7)
    title:SetText(info.title)
    local summary = Kit.Text(row, 11, "regular", C.inkDim)
    summary:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    summary:SetWordWrap(false)
    -- Chevron: two short bars meeting at a point, towards the page.
    local chevron = {}
    for index, angle in ipairs({ -45, 45 }) do
        local bar = row:CreateTexture(nil, "ARTWORK")
        bar:SetTexture(ns.Media.flat)
        bar:SetSize(7, 1.6)
        bar:SetPoint("RIGHT", row, "RIGHT", -4, index == 1 and 2.2 or -2.2)
        bar:SetRotation(math.rad(angle))
        chevron[index] = bar
    end

    function row.Fit(width)
        summary:SetWidth(width - 42 - 22)
    end

    function row.Sync()
        local cfg = channel and ns.cfg.channel or summons and ns.cfg.summons or ns.cfg.groups[id]
        local on, total
        if channel then
            on, total = CountChannels()
        elseif summons then
            on, total = 1, 1
        else
            on, total = CountTrackers(id)
        end
        icon.SetIcon(GroupIcon(id))
        icon.SetOn(cfg.enabled and on > 0)
        if not cfg.enabled then
            summary:SetText("Switched off")
        elseif channel then
            summary:SetText(("%s, while you channel, %d of %d on"):format(Named(DIRECTION_CHOICES, cfg.direction),
                on, total))
        elseif summons then
            summary:SetText("Whoever types 123, out of combat")
        else
            summary:SetText(("%s, %s, %d of %d on"):format(Named(STYLE_CHOICES, cfg.style),
                SHOWN_WHEN[cfg.show] or cfg.show, on, total))
        end
        Kit.Color(title, cfg.enabled and C.ink or C.inkDim)
        for _, bar in ipairs(chevron) do
            bar:SetVertexColor(C.bronze[1], C.bronze[2], C.bronze[3], 0.9)
        end
    end

    row:SetScript("OnEnter", function() wash.Set(true) end)
    row:SetScript("OnLeave", function() wash.Set(false) end)
    row:SetScript("OnClick", function() SelectPage(id, true) end)
    return row
end

local function BuildOverview()
    local page = NewPage("overview", "Overview", "What Felwatch is watching on this character, and where to change it.",
        Kit.ICON)

    -- Figures at a glance.
    local row = CreateFrame("Frame", nil, page.scroll.child)
    row:SetSize(CONTENT_WIDTH, TILE_HEIGHT)
    local tileWidth = (CONTENT_WIDTH - 3 * TILE_GAP) / 4
    local tiles = {}
    for index = 1, 4 do
        tiles[index] = Kit.Tile(row, tileWidth, TILE_HEIGHT)
        tiles[index]:SetPoint("TOPLEFT", (index - 1) * (tileWidth + TILE_GAP), 0)
    end
    function row:Sync()
        local shards = ns.Sense.Shards()
        tiles[1].Set(ns.Sense.ShardIcon(), "Soul Shards", tostring(shards), "in your bags")
        local on, total = CountTrackers()
        tiles[2].Set(SpellIcon("corruption"), "Trackers", ("%d / %d"):format(on, total), "switched on")
        local shown = (ns.cfg.channel.enabled and 1 or 0) + (ns.cfg.summons.enabled and 1 or 0)
        for _, id in ipairs(ns.GroupOrder) do
            if ns.cfg.groups[id].enabled then
                shown = shown + 1
            end
        end
        tiles[3].Set(SpellIcon("demonArmor"), "Frames", ("%d / %d"):format(shown, #ns.GroupOrder + 2), "switched on")
        tiles[4].Set("Interface\\Icons\\INV_Misc_Note_01", "Profile", ns.profileName or "", "in use", true)
    end
    page:Wide(row)
    -- Soul Shards come and go while the window is open.
    local since = 0
    page:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since >= 1 then
            since = 0
            row:Sync()
        end
    end)

    local frames = page:Card("Frames", 1)
    for _, id in ipairs(ns.GroupOrder) do
        frames:Add(FrameRow(frames, id), 2)
    end
    frames:Add(FrameRow(frames, "channel"), 2)
    frames:Add(FrameRow(frames, "summons"), 2)

    local arrange = page:Card("Arrange", 2)
    arrange:Add(Kit.Note(arrange, "While this window is open every frame is outlined on screen with samples in it. "
        .. "Drag one to move it."))
    arrange:Add(Kit.ButtonRow(arrange, {
        { "Quick setup", function() ns.Setup.Open() end, { primary = true } },
        { "Reset positions", function() ns.ResetPositions() end },
    }), 6)

    local commands = page:Card("Commands", 2)
    for _, entry in ipairs({
        { "/fw", "Open or close this window." },
        { "/fw setup", "Choose which features are on." },
        { "/fw unlock", "Show the frames and drag them." },
        { "/fw lock", "Lock the frames in place." },
        { "/fw shards", "Delete a Soul Shard over your limit." },
        { "/fw debug", "Report what the game lets Felwatch see." },
    }) do
        commands:Add(Kit.Pair(commands, entry[1], entry[2]), 0)
    end

    page:Layout()
end

---------------------------------------------------------------------------
-- General
---------------------------------------------------------------------------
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
    end, Percent))

    local look = page:Card("Look", 1)
    local themes = {}
    for _, key in ipairs(ns.ThemeOrder) do
        local theme = ns.Themes[key]
        themes[#themes + 1] = { key, theme.name, theme.accent[1], theme.accent[2], theme.accent[3] }
    end
    look:Add(Kit.Swatches(look, "Colour theme", themes, function() return cfg().theme end, function(value)
        ns.cfg.theme = value
    end))

    local sound = page:Card("Sound", 1)
    sound:Add(Kit.Toggle(sound, "Sound on proc alerts", function() return cfg().sound end, function(value)
        ns.cfg.sound = value
    end))
    sound:Add(Kit.Dropdown(sound, "Proc sound", ns.Sounds.Choices, ns.Sounds.Current, function(value)
        ns.cfg.procSound = value
    end, { preview = ns.Sounds.Play }), 8)
    sound:Add(Kit.Note(sound, "Picking a sound plays it. Sounds that your other addons share are at the end "
        .. "of the list."))

    local behaviour = page:Card("Behaviour", 2)
    behaviour:Add(Kit.Toggle(behaviour, "Hide reminders while resting", function() return cfg().hideResting end,
        function(value) ns.cfg.hideResting = value end, { hint = "In cities and inns, out of combat." }))
    behaviour:Add(Kit.Toggle(behaviour, "Target trackers only in combat", function() return cfg().targetCombatOnly end,
        function(value) ns.cfg.targetCombatOnly = value end))
    behaviour:Add(Kit.Slider(behaviour, "Buff counts as running out at", 30, 600, 30,
        function() return cfg().expiringBuff end, function(value) ns.cfg.expiringBuff = value end, Seconds), 8)
    behaviour:Add(Kit.Slider(behaviour, "Target effect running out at", 1, 10, 0.5,
        function() return cfg().expiringDot end, function(value) ns.cfg.expiringDot = value end, Seconds), 8)
    behaviour:Add(Kit.Segmented(behaviour, "Remind me to use a Soulstone", {
        { "never", "Never" }, { "group", "In a group" }, { "always", "Always" },
    }, function() return cfg().soulstoneApply end, function(value) ns.cfg.soulstoneApply = value end))

    page:Layout()
end

---------------------------------------------------------------------------
-- One page per frame
---------------------------------------------------------------------------
local function BuildGroup(id)
    local info = ns.GroupInfo[id]
    local page = NewPage(id, info.title, info.hint, GroupIcon(id))
    local cfg = function() return ns.cfg.groups[id] end

    if id == "reminders" then
        local when = Kit.Card(page.scroll.child, "When to show", CONTENT_WIDTH)
        when:Add(Kit.Note(when, "Click to switch each one on or off. A reminder shows when both who you are with "
            .. "and your combat state are lit."))
        for _, def in ipairs(ns.TrackerDefs) do
            if def.group == id then
                local trackerId = def.id
                when:Add(Kit.Switches(when, def.title, WHEN_SETS,
                    function(value) return ns.cfg.when[trackerId][value] ~= false end,
                    function(value, on) ns.cfg.when[trackerId][value] = on end,
                    { icon = function() return ns.Trackers.IconFor(def) end }))
            end
        end
        page:Wide(when)
    end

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
    end, { hint = "The word that says what to do: Missing, Create, Apply." }))
    display:Add(Kit.Toggle(display, "Timers", function() return cfg().timers end, function(value)
        cfg().timers = value
    end))
    -- A proc is never missing, so it has nothing to sparkle for.
    if id ~= "procs" then
        display:Add(Kit.Toggle(display, "Sparkle when missing", function() return cfg().sparkle end, function(value)
            cfg().sparkle = value
        end))
    end

    display:Add(Kit.Toggle(display, "Icons beside text", function() return cfg().textIcons ~= false end,
        function(value) cfg().textIcons = value end,
        { hint = "In the Text style. Off shows the words alone." }))

    -- The user's own words for each tracker in this group.
    local wording = page:Card("Wording", 1)
    wording:Add(Kit.Note(wording, "Your own words for a tracker, in place of its name on a line or a bar. "
        .. "Leave one empty for the usual name."))
    for _, def in ipairs(ns.TrackerDefs) do
        if def.group == id then
            local trackerId = def.id
            wording:Add(Kit.Input(wording, def.title, function() return ns.Phrase(trackerId) or "" end,
                function(value) ns.SetPhrase(trackerId, value) end,
                { placeholder = function() return def.title end }), 2)
        end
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

    -- One tick box per tracker in this group, with its icon.
    local spells = page:Card(id == "status" and "Trackers" or "Spells", 2)
    for _, def in ipairs(ns.TrackerDefs) do
        if def.group == id then
            local trackerId = def.id
            spells:Add(Kit.Toggle(spells, def.title, function() return ns.cfg.trackers[trackerId] ~= false end,
                function(value) ns.cfg.trackers[trackerId] = value end,
                { icon = function() return ns.Trackers.IconFor(def) end }))
        end
    end

    -- Everything to do with Soul Shards is on the Status page, with their
    -- count. These settings are not the frame's: they work with it off.
    if id == "status" then
        local shards = page:Card("Soul Shards", 2)
        shards:Add(Kit.Slider(shards, "Warn at this many Soul Shards", 0, 10, 1,
            function() return ns.cfg.shardWarn end, function(value) ns.cfg.shardWarn = value end), 8)
        shards:Add(Kit.Toggle(shards, "Delete Soul Shards over a limit", function() return ns.cfg.deleteExtraShards end,
            function(value)
                ns.cfg.deleteExtraShards = value
                if value then
                    ns.Shards.AllowInput()
                end
            end, { hint = "In every bag. Shards in a soul bag go last." }))
        shards:Add(Kit.Slider(shards, "Most Soul Shards to keep", 1, 40, 1,
            function() return ns.cfg.keepShards end, function(value) ns.cfg.keepShards = value end), 8)
        shards:Add(Kit.Note(shards, "The game lets an addon delete one item per key press or click, so each one "
            .. "you make out of combat deletes a shard over the limit. A key of its own is under Key Bindings, "
            .. "AddOns, and /fw shards does the same. This works with the Status frame switched off too."))
    end

    page:Layout()
end

---------------------------------------------------------------------------
-- The channel bar
---------------------------------------------------------------------------
local function BuildChannel()
    local info = ns.ChannelInfo
    local page = NewPage("channel", info.title, info.hint, ChannelIcon())
    local cfg = function() return ns.cfg.channel end

    local display = page:Card("Display", 1)
    display:Add(Kit.Toggle(display, "Enabled", function() return cfg().enabled end, function(value)
        cfg().enabled = value
    end))
    display:Add(Kit.Segmented(display, "Direction", DIRECTION_CHOICES, function() return cfg().direction end,
        function(value) cfg().direction = value end), 8)
    display:Add(Kit.Toggle(display, "Spell icon", function() return cfg().icon end, function(value)
        cfg().icon = value
    end))
    display:Add(Kit.Toggle(display, "Spell name", function() return cfg().name end, function(value)
        cfg().name = value
    end))
    display:Add(Kit.Toggle(display, "Time left", function() return cfg().time end, function(value)
        cfg().time = value
    end))
    display:Add(Kit.Toggle(display, "Tick marks", function() return cfg().ticks end, function(value)
        cfg().ticks = value
    end, { hint = "On Wrack with your DoTs under it: their bonus ticks, in violet." }))

    local globals = page:Card("Globals", 1)
    globals:Add(Kit.Toggle(globals, "Blue where a global fits", function() return cfg().windows end,
        function(value) cfg().windows = value end,
        { hint = "A lane along the bottom. Spend a global there and you lose nothing. A blue frame lights up while you can." }))
    globals:Add(Kit.Toggle(globals, "Wrack: what to cast", function() return cfg().advice end,
        function(value) cfg().advice = value end,
        { hint = "An icon over each window: a DoT that is missing or running out, or Shadow Bolt while Nightfall is up." }))
    globals:Add(Kit.Note(globals, "Drain Life and the other channels: the lane starts at each tick once your "
        .. "global is over, and fades towards the next tick. Stop right on a tick and nothing is wasted."), 6)
    globals:Add(Kit.Note(globals, "Wrack: your Corruption, Bane of Agony and Siphon Life tick again halfway "
        .. "between their usual ticks while it runs, marked in violet. The lane marks the gaps between those bonus "
        .. "ticks that a global fits in, up to the last moment you can start one and have Wrack going again for the "
        .. "next bonus tick. There, Wrack is only dealing its own damage."))
    globals:Add(Kit.Note(globals, "What to cast: first a DoT of yours missing from the target, then one running out "
        .. "(in the last window before it does), then Shadow Bolt while Nightfall is up, edged in gold. A window "
        .. "with no icon is for staying in Wrack. Wrack's own icon at the end: cast it again a moment early, to "
        .. "catch a bonus tick due just after it ends."))

    local size = page:Card("Size", 2)
    size:Add(Kit.Slider(size, "Width", 120, 420, 10, function() return cfg().width end, function(value)
        cfg().width = value
    end), 8)
    size:Add(Kit.Slider(size, "Height", 10, 40, 1, function() return cfg().height end, function(value)
        cfg().height = value
    end), 8)
    size:Add(Kit.Slider(size, "Opacity", 0.2, 1, 0.05, function() return cfg().alpha end, function(value)
        cfg().alpha = value
    end, Percent))

    -- One tick box per channel, with its icon.
    local spells = page:Card("Spells", 2)
    for _, def in ipairs(ns.ChannelDefs) do
        local key = def.key
        local spell = ns.Spells[key]
        spells:Add(Kit.Toggle(spells, spell.en, function() return cfg().spells[key] ~= false end,
            function(value) cfg().spells[key] = value end,
            { icon = function() return SpellIcon(key) end }))
    end

    page:Layout()
end

---------------------------------------------------------------------------
-- The summon list
---------------------------------------------------------------------------
local function BuildSummons()
    local info = ns.SummonsInfo
    local page = NewPage("summons", info.title, info.hint, GroupIcon("summons"))
    local cfg = function() return ns.cfg.summons end

    local display = page:Card("Display", 1)
    display:Add(Kit.Toggle(display, "Enabled", function() return cfg().enabled end, function(value)
        cfg().enabled = value
    end, { hint = "Once you have learned Ritual of Summoning." }))

    local how = page:Card("How it works", 1)
    how:Add(Kit.Note(how, "Anyone who types 123 in party or raid chat goes on the list. Click a name to target "
        .. "them and cast Ritual of Summoning. They leave the list once the ritual has started; a cast that is "
        .. "interrupted keeps them on it."))
    how:Add(Kit.Note(how, "The cross beside a name takes that person off, and Clear all empties the list. Someone "
        .. "who leaves the group, is summoned by another Warlock or makes it to you goes by themselves."))
    how:Add(Kit.Note(how, "This list is never locked. Whenever it is on screen, drag its header to move it, and the "
        .. "grip under its bottom right corner to size it."))
    how:Add(Kit.Note(how, "The list is put away in combat, when nobody can be summoned, and comes back after the "
        .. "fight."))

    local range = ns.SummonList
    local size = page:Card("Size", 2)
    size:Add(Kit.Slider(size, "Width", range.WIDTH[1], range.WIDTH[2], 10, function() return cfg().width end, function(value)
        cfg().width = value
    end), 8)
    size:Add(Kit.Slider(size, "Row height", range.SIZE[1], range.SIZE[2], 1, function() return cfg().size end, function(value)
        cfg().size = value
    end), 8)
    size:Add(Kit.Slider(size, "Opacity", 0.2, 1, 0.05, function() return cfg().alpha end, function(value)
        cfg().alpha = value
    end, Percent))

    page:Layout()
end

---------------------------------------------------------------------------
-- Profiles
---------------------------------------------------------------------------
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

function SelectPage(id, animate)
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
    frame.Paint()
    profileName:SetText(ns.profileName or "")
    for _, button in pairs(navButtons) do
        button.Sync()
    end
    if currentPage then
        SelectPage(currentPage)
    end
end

local function BuildSidebar()
    -- A shade over the hide, and a hairline where the sidebar ends.
    local shade = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    shade:SetTexture(ns.Media.flat)
    shade:SetPoint("TOPLEFT", 5, -(HEADER + 1))
    shade:SetPoint("BOTTOMLEFT", 5, FOOTER)
    shade:SetWidth(SIDEBAR - 5)
    shade:SetVertexColor(0, 0, 0, 0.26)

    local y = HEADER + 14
    for _, set in ipairs(NAV) do
        local label = Kit.NavLabel(frame, set.title, SIDEBAR)
        label:SetPoint("TOPLEFT", 0, -y)
        y = y + 24
        for _, id in ipairs(set.pages) do
            local page = pages[id]
            local button = Kit.NavItem(frame, page.title, page.icon, SIDEBAR)
            button:SetPoint("TOPLEFT", 0, -y)
            button:SetScript("OnClick", function() SelectPage(id, true) end)
            navButtons[id] = button
            y = y + 34
        end
        y = y + 10
    end

    -- The active profile, at the foot of the sidebar.
    local profileLabel = Kit.NavLabel(frame, "Profile", SIDEBAR)
    profileLabel:SetPoint("BOTTOMLEFT", 0, FOOTER + 34)
    profileName = Kit.Text(frame, 13, "bold", C.cream)
    profileName:SetPoint("BOTTOMLEFT", 18, FOOTER + 12)
    profileName:SetWidth(SIDEBAR - 36)
    profileName:SetWordWrap(false)
end

-- The status line along the bottom of the cover.
local function BuildFooter()
    local line = Kit.Rule(frame, { C.goldDim[1], C.goldDim[2], C.goldDim[3], 0.4 })
    line:SetPoint("BOTTOMLEFT", 10, FOOTER)
    line:SetPoint("BOTTOMRIGHT", -10, FOOTER)
    local version = Kit.Text(frame, 11, "regular", C.creamFaint)
    version:SetPoint("BOTTOMLEFT", 18, 10)
    version:SetText("Felwatch " .. ns.version)
    local hint = Kit.Text(frame, 11, "regular", C.creamDim)
    hint:SetPoint("BOTTOM", frame, "BOTTOM", 40, 10)
    hint:SetJustifyH("CENTER")
    hint:SetText("Drag the outlined frames on screen to move them")
    local saved = Kit.Text(frame, 11, "regular", C.creamFaint)
    saved:SetPoint("BOTTOMRIGHT", -18, 10)
    saved:SetJustifyH("RIGHT")
    saved:SetText("Changes are saved as you make them")
end

local function Build()
    frame = Kit.Window("FelwatchOptions", WIDTH, HEIGHT, {
        title = ns.title,
        subtitle = "Warlock upkeep at a glance",
    })
    PlaceWindow()
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveWindowPosition()
    end)

    frame.paper = Kit.Page(frame)
    frame.paper:SetPoint("TOPLEFT", PAGE_LEFT, -PAGE_TOP)
    frame.paper:SetSize(PAGE_WIDTH, PAGE_HEIGHT)

    BuildOverview()
    BuildGeneral()
    for _, id in ipairs(ns.GroupOrder) do
        BuildGroup(id)
    end
    BuildChannel()
    BuildSummons()
    BuildProfiles()
    BuildSidebar()
    BuildFooter()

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
    currentPage = "overview"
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

local function Refresh()
    if frame and frame:IsShown() then
        Restyle()
    end
end
ns:Listen("SETTINGS_CHANGED", Refresh)
ns:Listen("SUMMONS_RESIZED", Refresh)

---------------------------------------------------------------------------
-- Entry in the game's own AddOns settings list, and the addon compartment.
---------------------------------------------------------------------------
local function RegisterWithGame()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
        return
    end
    local panel = CreateFrame("Frame")
    local text = Kit.Text(panel, 14, "regular", C.cream)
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
