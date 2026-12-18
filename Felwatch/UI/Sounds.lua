-- Felwatch: the sounds a proc alert can make.
--
-- Three sets to choose from: Felwatch's own, drawn by tools/make_sounds.py
-- into Media/Sounds; a few of the game's, by sound kit ID; and the sounds
-- other addons share through LibSharedMedia, read each time the list is
-- shown, since those addons may load after this one.
--
-- To add a sound of your own: put an .ogg file in Media/Sounds and give it
-- a line in OWN below. A new file needs the game restarted, not a /reload.
local _, ns = ...

local Sounds = {}
ns.Sounds = Sounds

local FOLDER = "Interface\\AddOns\\" .. ns.name .. "\\Media\\Sounds\\"
-- A saved choice from another addon is its name in SharedMedia after this.
local SHARED = "shared:"

Sounds.DEFAULT = "mapPing"

local OWN = {
    { key = "felChime", name = "Fel chime", file = FOLDER .. "FelChime.ogg" },
    { key = "soulSpark", name = "Soul spark", file = FOLDER .. "SoulSpark.ogg" },
    { key = "crystalPing", name = "Crystal ping", file = FOLDER .. "CrystalPing.ogg" },
    { key = "shadowGong", name = "Shadow gong", file = FOLDER .. "ShadowGong.ogg" },
    { key = "heartbeat", name = "Heartbeat", file = FOLDER .. "Heartbeat.ogg" },
}

-- Sound kits that every client generation has, Forever included.
local GAME = {
    { key = "mapPing", name = "Map ping", kit = 3175 },
    { key = "raidWarning", name = "Raid warning", kit = 8959 },
    { key = "readyCheck", name = "Ready check", kit = 8960 },
    { key = "alarmClock", name = "Alarm clock", kit = 12889 },
    { key = "whisper", name = "Whisper", kit = 3081 },
    { key = "auctionBell", name = "Auction bell", kit = 5274 },
    { key = "questComplete", name = "Quest complete", kit = 878 },
    { key = "levelUp", name = "Level up", kit = 888 },
}

Sounds.own, Sounds.game = OWN, GAME

local byKey = {}
for _, list in ipairs({ OWN, GAME }) do
    for _, sound in ipairs(list) do
        byKey[sound.key] = sound
    end
end

-- LibSharedMedia, when another addon has brought it.
local function SharedMedia()
    local stub = LibStub
    if not stub then
        return nil
    end
    local ok, lib = pcall(stub, "LibSharedMedia-3.0", true)
    if ok and type(lib) == "table" and lib.List and lib.Fetch then
        return lib
    end
    return nil
end

-- The path SharedMedia gives for a name, or nil. Its "None" is not a sound.
local function SharedFile(lib, name)
    local ok, file = pcall(lib.Fetch, lib, "sound", name, true)
    if ok and (type(file) == "string" or (type(file) == "number" and file > 1)) then
        return file
    end
    return nil
end

-- The names of the sounds other addons share, in SharedMedia's order.
local function SharedNames()
    local lib = SharedMedia()
    local names = {}
    if not lib then
        return names
    end
    local ok, list = pcall(lib.List, lib, "sound")
    if ok and type(list) == "table" then
        for _, name in ipairs(list) do
            if type(name) == "string" and name ~= "None" and SharedFile(lib, name) then
                names[#names + 1] = name
            end
        end
    end
    return names
end

-- The sound a saved key stands for, or nil when there is none: a sound
-- from an addon that is no longer loaded, or a key from a later version.
function Sounds.Find(key)
    if type(key) ~= "string" then
        return nil
    end
    if key:sub(1, #SHARED) == SHARED then
        local name = key:sub(#SHARED + 1)
        local lib = SharedMedia()
        local file = lib and SharedFile(lib, name)
        return file and { key = key, name = name, file = file } or nil
    end
    return byKey[key]
end

-- The key of the proc sound in use: the saved one while it can be played,
-- otherwise the default. The saved one is kept, so a sound from an addon
-- that is switched off for now comes back with it.
function Sounds.Current()
    local key = ns.cfg and ns.cfg.procSound
    if Sounds.Find(key) then
        return key
    end
    return Sounds.DEFAULT
end

-- Plays a sound by key, through the master channel so it is heard with
-- the game's sound effects turned down.
function Sounds.Play(key)
    local sound = Sounds.Find(key) or byKey[Sounds.DEFAULT]
    if sound.kit then
        if PlaySound then
            pcall(PlaySound, sound.kit, "Master")
        end
    elseif PlaySoundFile then
        pcall(PlaySoundFile, sound.file, "Master")
    end
end

-- Everything that can be chosen, in sets, for a dropdown: a { header = }
-- entry starts each set, then { key, name } for each sound in it.
function Sounds.Choices()
    local choices = {}
    local function Set(title, list)
        if #list == 0 then
            return
        end
        choices[#choices + 1] = { header = title }
        for _, sound in ipairs(list) do
            choices[#choices + 1] = { sound.key, sound.name }
        end
    end
    Set("Felwatch", OWN)
    Set("Game", GAME)
    local shared = {}
    for _, name in ipairs(SharedNames()) do
        shared[#shared + 1] = { key = SHARED .. name, name = name }
    end
    Set("From your other addons", shared)
    return choices
end

-- The sound for something Felwatch announces, when sound is on.
function ns.PlaySound(kind)
    if kind == "proc" and ns.cfg and ns.cfg.sound then
        Sounds.Play(Sounds.Current())
    end
end
