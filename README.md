# Felwatch

A Warlock addon for **World of Warcraft: Forever** (client 1.60, interface `16001`).

Felwatch keeps the things a Warlock has to maintain in view: armor, demon, stones, Soul Shards, the curses and damage-over-time effects on your target, and the procs you should react to. It shows what is missing or running out and stays quiet about the rest.

It was built for the combat addon restrictions of the modern client, so it keeps working in combat, in battlegrounds and in the open world. See [How it works in combat](#how-it-works-in-combat).

> **Status: 0.8.0, an early release.** Felwatch runs in WoW: Forever, and its logic is covered by automated tests against a simulated client. It has seen little real play so far, especially in combat. Expect rough edges, and please report them with the output of `/fw debug`.

## What it tracks

| Group | Shows | Trackers |
| --- | --- | --- |
| **Reminders** | Only when something is missing or about to run out | Demon Armor / Demon Skin, Soul Link, your demon (missing or dead), Healthstone, Soulstone, Spellstone or Firestone on your weapon |
| **Target** | While you have an enemy targeted | Corruption, Immolate, your Bane (Agony, Doom, Havoc), your Curse (Elements, Recklessness, Weakness, Tongues, Exhaustion), Siphon Life |
| **Procs** | Only while the effect is up, with a glow and a sound | Shadow Trance (Nightfall), Decimation, Amplify Curse, Fel Domination |
| **Status** | Always | Soul Shard count |

Felwatch can also keep your Soul Shards at or under a number you choose, deleting the extras. It is off to begin with. See [Soul Shard limit](#soul-shard-limit).

A **channel bar** shows your Drain Life, Drain Soul, Wrack, Health Funnel, Rain of Fire and Hellfire, and marks in blue where you can spend a global cooldown without losing a tick. See [Channel bar](#channel-bar).

A **summon list** collects everyone who types 123 in party or raid chat; click a name to target them and cast Ritual of Summoning. See [Summon list](#summon-list).

The demon reminder stays away while you are mounted, on a flight path, or after a Demonic Sacrifice. Only spells your character has learned are tracked, so a level 12 Warlock and a level 60 one each see what applies to them. Every tracker can be switched off.

## First run

The first time a Warlock logs in with Felwatch installed, a quick setup window opens. It lists the features in plain words, each with a tick box:

| Feature | On to begin with |
| --- | --- |
| Buff reminders (Demon Armor, Soul Link) | Yes |
| Stone reminders (Healthstone, Soulstone, weapon stone) | Yes |
| Soul Shards | Yes |
| Demon | Yes |
| Damage over time (Corruption, Immolate, Siphon Life) | No |
| Curses and Banes | No |
| Proc alerts | No |

Ticking a feature shows a sample of it on screen straight away, so you can see what you are choosing. **Done** saves your choices and the window does not come back. Pressing Escape only postpones it until the next login, and if you log in during a fight it waits until the fight is over.

`/fw setup` opens the same window again at any time. For finer control, every spell has its own tick box on its frame's page of the options (Reminders, Target, Procs, Status), next to that frame's look.

## Look and feel

Each of the four groups is its own frame with its own settings.

- **Styles:** Icons (square, with a pulsing glow), Orbs (round, in a thin ring, with a soft glowing halo), Bars (icon, name and a draining timer bar) or Text (one compact line per tracker).
- **Themes:** Fel, Shadow, Ember, Soul and Mono.
- **Layout:** size, bar width, spacing, opacity, grow direction, captions and timers per group, plus an overall scale.
- **Words alone:** in the Text style a group can leave its icons out and show only the words.
- **Your own wording:** every tracker can be given your own words in place of its name, on its frame's page: "Armor up!" for Demon Armor, say. They show on a line of text and on a bar. The word that follows a name (Missing, Create, Apply) is a caption; with captions off, your words stand alone, with the time when there is one.
- **Visibility:** each group can be shown always, only in combat or only out of combat.
- **When each reminder shows:** on the Reminders page, every reminder has its own switches for Solo, Party, Raid, In combat and Out of combat. It shows when both the company you are in and your combat state are switched on. All are on to begin with. The settings for the whole group, such as **Show** and **Hide reminders while resting**, still apply on top.
- **Profiles:** settings and positions are stored in profiles; each character remembers which one it uses.

On screen the trackers are drawn as plainly as the game's own buttons, in the manner of WeakAuras and EverAuras: the spell icon with a thin black edge and its time in the game's font, large and outlined. A tracker that is fine carries no colour. Colour means it wants you, and it goes behind the icon, never over it, so the icon itself stays clear: a band of colour round the icon, a glow and the time in amber for running out; the band and the glow in red for missing; the theme's colour for a proc. Rings and bars are always in the status colour (the theme's for healthy, amber, red, grey for idle), and bars use the game's own bar texture.

The options window (`/fw`) is a grimoire:
- a cover of dark hide in a gilded frame, with the title in the game's own lettering;
- a parchment page inside it, written in ink, with its settings in sections over two columns;
- a sidebar of pages in two sets, Felwatch itself and one page per frame, with spell icons in gilded rings;
- tick boxes, sliders with a cut stone for a thumb, and segmented choices, each in a dark well so the theme's colour reads on the page;
- a cut stone per theme that you click, and a tick box with its spell icon for every tracker, on the page of the frame it belongs to;
- a status line along the bottom.

It opens on an **Overview**: your Soul Shards, how many trackers and frames are on and the active profile at a glance, each frame (the four groups, the channel bar and the summon list) with what it is set to (click one to open its page), the quick setup and the slash commands.

The theme tints the windows as well as the trackers: the hide of the cover, the stone in the header, the ticks and the sliders all take its colour.

Titles use the game's own font; the rest of the text in Felwatch uses the Barlow typeface.

Anything missing also sparkles: small stars run round its icon until it is dealt with. Sparkles are on for Reminders and Status. They are off for Target, where effects are missing on every new enemy. Each frame's page has a tick box for it.

## Channel bar

While you channel, a bar drains like the game's own and marks, in a thin blue lane along its bottom, the windows where a global cooldown fits: where you can cast something else and come back without losing anything. While you are in one, a blue frame lights up round the bar. It follows Drain Life, Drain Soul, Wrack, Health Funnel, Rain of Fire and Hellfire; each can be left out on its page of the options.

- **A plain channel** (Drain Life and the rest): each tick lands on its own beat, so the time to stop is just after a tick. Once your global from starting the channel is over, a window opens after each tick and fades toward the next one: the later in it you stop, the more channelling goes for nothing.
- **Wrack:** while you channel it, your Corruption, Siphon Life and Bane of Agony on its target tick an extra time, halfway between their usual ticks. These bonus ticks only land while you channel, so the windows are the gaps between them that are at least a global long: stop anywhere in one for a Shadow Bolt from Nightfall or a DoT recast, recast Wrack, and you are back before the next bonus tick. A window closes at its point of no return, a global before that tick. On Wrack the tick marks are these bonus ticks, in violet, in place of Wrack's own.

**What to cast during Wrack.** An icon over each window says what to spend it on, in this order:

1. A DoT of yours that is missing from the target, in the first window left. Bane of Agony is left out while another Bane of yours is on it.
2. A DoT that runs out before your next Wrack's global is over, in the last window that opens before it does.
3. Shadow Bolt while Nightfall is up, in a gold edge, in the first window left.

A window with no icon is for staying in Wrack. When a bonus tick is due less than half a second after Wrack ends, Wrack's own icon in a blue edge sits over the end: cast it again a moment early, giving up its own last tick, or you will miss that bonus tick. The next icon is bright and later ones dimmer, and each goes once its window has passed. If Nightfall comes up part of the way through a Wrack, the icons are worked out again.

Felwatch knows Nightfall is up from the Shadow Trance buff whenever the game shows your buffs. In a fight, when it can hide them, any one of four other signs will do: Shadow Bolt's cast time reading 0 (trusted only once it has been seen above 0), the game showing Felwatch's own Shadow Trance timer (only while the Shadow Trance tracker is on), the game's proc art for Shadow Trance, or the glow on Shadow Bolt's button. Which of these Forever gives in a fight is not yet known, so `/fw debug` lists the ones it has seen since you logged in.

The bar can fill from the left instead of draining. Each thing is drawn once: the first window opens as the global from starting the channel ends, so that global has no mark of its own, and a DoT running out under Wrack has its icon of what to cast. The spell icon, its name, the time left and the tick marks can each be switched off, as can the lane and the icons for what to cast, and the bar has its own width, height and opacity. While you arrange the frames, its label sits under it, clear of the icons. It is on to begin with and moves like the other frames.

The Wrack timings (the bonus tick halfway between a DoT's usual ticks, its beat not moving, a recast starting it over) were measured in game by the author of Warlock Kit; see [Sources and credits](#sources-and-credits).

## Summon list

When someone in your group types `123` in party or raid chat, their name goes on a list on your screen, in their class colour and in the order they asked.

- **Click a name** to target that person and cast Ritual of Summoning on them. They leave the list once the ritual has started. If the cast is interrupted or refused, they stay on it, so you can click again. A summon you cast on them from your own action bar counts too.
- **The cross** beside a name takes that one person off, and **Clear all** in the header empties the list.
- **Summoned by someone else?** They are taken off as soon as the game asks them to accept the summon, so two Warlocks can work through the same requests.
- **Already with you?** Someone who has been near you for three seconds is taken off too. Near is about 40 yards; in instances, where the game can hide that from addons, it is anyone in view, about 100 yards.
- Someone who leaves the group is taken off by themselves. Someone who asks twice is listed once, and anyone can ask again after their summon.

The message has to start with 123 as a number of its own: `123`, `123 pls` and `+123` count, while `1234` and "type 123 for a summon" do not. Your own messages are ignored. With more than ten people waiting, the list shows the first ten and counts the rest.

The list is for use out of combat. It is put away for a fight and comes back after it, with whoever asked in the meantime. During a boss fight and in PvP the game can hide chat from addons, and a 123 typed then is missed: that person has to type it again.

Felwatch knows that the ritual has started, not whether it was finished. If nobody helps at the portal and it fails, the person has to type 123 again. A summon by another Warlock is only noticed once it reaches the person, not while it is still being cast.

It is on to begin with, once you have learned Ritual of Summoning. Its page in the options switches it off and sets its width, row height and opacity.

**Moving and sizing it.** The list is never locked, unlike the other frames. Whenever it is on screen:

- drag its header ("Summons") to move it;
- drag the grip under its bottom right corner to size it: across for the width, down for the height of the rows and their text.

It stays where you put it, at the size you made it.

## Soul Shard limit

Felwatch can delete the Soul Shards you have over a number you choose. Switch it on under **Status → Soul Shards** in the options, next to the Soul Shard count, with **Delete Soul Shards over a limit**, and set **Most Soul Shards to keep** (1 to 40, 20 to begin with).

- It counts the shards in every bag you carry, a soul bag (Soul Pouch, Felcloth Bag, Core Felcloth Bag) included. The bank is left alone.
- The shards in your ordinary bags go first. If you are still over the limit after that, the soul bag gives up its own. Within a bag, the last slots go first.
- Only an item the game confirms is a Soul Shard is ever deleted. If something else lands on the cursor, it goes straight back.

**On your next key press.** The game lets an addon delete an item only while it handles a key press or a click of yours, and only one item for each, so a shard over the limit is not deleted the moment it arrives. Felwatch deletes it on your next input instead:
- every key you press out of combat (moving, casting, anything) deletes one shard over the limit, so in practice they are gone a moment after the fight;
- so does every click on the game world;
- a key you bind to **Delete an extra Soul Shard** (the game's Key Bindings, under AddOns, Felwatch) deletes one per press, and `/fw shards` does the same and says how many are still over.

Every key still goes on to the game as usual: Felwatch only looks at it on the way. The game lets an addon set that up only out of combat, so if you switch the limit on or log in during a fight, it starts when the fight ends. Felwatch takes the keyboard only after the game confirms the keys will go on; if it will not, Felwatch leaves the keyboard alone and uses world clicks only. With the limit off, it does not look at your keys at all.

Nothing is deleted while you are dragging an item, so a key press never takes something off your cursor. The first deletion of a session is reported in the chat.

If the game turns down a deletion on a key press or click, the shard goes back in its slot and Felwatch tells you in the chat, then stops trying on them with that version of the game client, so it is not turned down every time. The key binding and `/fw shards` still work. Switching the limit off and on again lets key presses and clicks try once more, and so does an update of the game client. `/fw debug` shows the limit, how many shards are over it and whether key presses are being used.

## Sound

A proc alert plays a sound as it appears. Choose which one under **General → Sound** in the options. Picking a sound plays it, and the speaker button beside the list plays it again.

- **Felwatch's own:** Fel chime, Soul spark, Crystal ping, Shadow gong and Heartbeat, made for Felwatch.
- **The game's:** Map ping (the default), Raid warning, Ready check, Alarm clock, Whisper, Auction bell, Quest complete and Level up.
- **Your other addons':** any sound another addon shares through LibSharedMedia is listed at the end, while that addon is loaded. If that addon is switched off later, the map ping plays until it is back, and your choice is kept.

Sounds play through the master channel, so you hear them even with the game's sound effects turned down. **Sound on proc alerts** turns them off.

## Moving the frames

Open the options window with `/fw`. While it is open, every group is outlined and labelled and carries sample content for all of its trackers, so you see each one at its full size. The channel bar plays sample channels, a Wrack and a Drain Life in turn, and the summon list shows three made-up names. Drag each one where you want it, and close the window when you are done.

Trackers and groups that are switched off stay out of sight, here too. The samples disappear when the window closes. The window opens at the left edge and remembers where you drag it.

You can also move the frames without the window:

```
/fw unlock
```

Every group appears with sample content and a labelled outline. Drag each one where you want it, then:

```
/fw lock
```

`/fw reset` puts every frame back in its default position.

The [summon list](#summon-list) needs none of this: it can be moved and sized whenever it is on screen.

## Commands

| Command | What it does |
| --- | --- |
| `/fw` or `/felwatch` | Open the options window. While it is open, every frame is outlined and can be dragged |
| `/fw setup` | Open the quick setup: choose which features are on |
| `/fw unlock` | Show the frames with sample content and make them draggable |
| `/fw lock` | Lock the frames in place |
| `/fw reset` | Reset all frame positions |
| `/fw minimap` | Show or hide the minimap button |
| `/fw shards` | Delete one Soul Shard over your limit (see [Soul Shard limit](#soul-shard-limit)) |
| `/fw debug` | Print what the game lets the addon see right now, and the state of every tracker |

The options are also reachable from the minimap button, the game's AddOns settings list and the addon compartment button. The minimap button opens the options on a click and unlocks or locks the frames on a right-click. Drag it to move it round the minimap. It can be switched off on the General page or with `/fw minimap`.

## Installing

1. Download this repository (green **Code** button, then **Download ZIP**) and unpack it.
2. Copy the inner `Felwatch` folder, the one that contains `Felwatch.toc`, into your Forever AddOns folder:
   `World of Warcraft/_forever_/Interface/AddOns/`
3. Start the game, or type `/reload` if it is already running, and make sure Felwatch is ticked in the AddOns list.

Felwatch does nothing on characters that are not Warlocks.

## How it works in combat

WoW: Forever runs on the modern game client, and with it come the addon restrictions introduced in *Midnight*: while you are in combat, in a battleground or in an instance, the game can hide aura data from addons. A lookup then does not say "the buff is gone", it says nothing at all. An addon that ignores this either breaks or raises false alarms the moment a fight starts.

Felwatch has three ways to answer, and uses the best one available at each moment:

1. **A direct reading**, whenever the game allows it, which is most of the time out of combat. This is exact, and it is what drives the display then.
2. **Displays drawn by the game itself**, while the game hides auras. The client ships an aura container for addons: Felwatch tells it which unit and which spells to watch and hands it an icon, a timer and a bar, and the game fills them in and shows or hides them on its own. Felwatch never learns the answer, but you see it. This is how a Demon Armor that is dispelled in the middle of a fight still brings up its reminder, and how the timers on your target stay exact in combat.
3. **Its own estimate**, only where the game's container is not available or cannot be set up for a tracker. The estimate starts from the last direct reading and is kept up to date by your own casts and the known durations. Estimated timers are marked with a tilde (`~12`).

`/fw debug` shows which of the three each tracker is using right now.

### What the game draws for Felwatch

| Tracker | While auras are hidden |
| --- | --- |
| Demon Armor / Demon Skin, Soul Link | The reminder appears while the buff is missing |
| Corruption, Immolate, Siphon Life, your Bane, your Curse | Icon and timer while it is on the target, the "missing" look while it is not |
| Shadow Trance, Decimation, Amplify Curse, Fel Domination | Shown while the buff is up |

Soul Shards, stones in your bags and your demon are not auras and are never hidden, so they work the same everywhere.

### Limits while the game is drawing

- A proc is handed to the game only once Felwatch has seen it at least once out of combat, because the game picks auras by spell ID and the ID of a proc is learned by seeing it. The same goes for a spell rank that is not in Felwatch's lists. Until then the estimate is used.
- The reminders keep a fixed place each while the game draws them, so a row can have a gap where a buff that is up would be.
- The "running out" colour and the armor reminder's early warning need the remaining time, which only the game knows. In combat a timer keeps the normal colour and the armor reminder appears when the buff is gone, not before.
- Proc alerts make no sound while the game draws them.
- Changing a style or theme in the middle of a fight rebuilds these displays on the spot. It is safer to do that out of combat.

### The channel bar in combat

While the game hides your casts, it also hides the channel's own details and the global cooldown's timing. The bar still knows which channel it is, by asking the game whether each of your channels is the one being cast, a question it answers. It then times the channel from when it started and for as long as that spell lasts, and uses the global as it last read it out of combat (1.5 seconds if it never could). Haste and pushback then go unnoticed. Wrack's bonus ticks, and which of your DoTs are missing or running out, come from your DoTs as Felwatch knows them, from the game or from its estimate. Nightfall comes from the signs above. `/fw debug` shows where the last channel's times came from, what it said to cast, and which signs of Nightfall it has seen.

### Limits of the estimate

These apply only where the estimate is in use:

- A spell that is resisted is not noticed until the next direct reading.
- A buff of yours that is removed mid-fight is caught by asking the game whether that exact buff still exists. This only covers a buff that was up before the game started hiding auras, and only if the game answers that question at all.
- An enemy with nothing on record is assumed to be clean, so its trackers show as missing.
- Enemies are told apart by their GUID, or by their nameplate where the game hides the GUID too.
- Shadow Trance is inferred from Shadow Bolt becoming instant. Decimation cannot be inferred.

Other limits in this version:

- The weapon stone reminder only checks that your main hand has *a* temporary enchant. It cannot yet tell a Spellstone from a weapon oil.
- The interface text is English. Spell names come from the game and follow your client's language.

## Development

The addon is plain Lua with no libraries of its own. It reads LibSharedMedia only when another addon has loaded it, to offer that addon's sounds. Layout:

```
Felwatch/
  Felwatch.toc
  Bindings.xml        the key binding for deleting a Soul Shard over the limit
  Core/Init.lua       secret-value helpers, events, refresh loop
  Core/Database.lua   settings and profiles
  Core/Data.lua       spells, items and the tracker list
  Core/Sense.lua      reads the game: direct readings and estimates
  Core/Trackers.lua   turns that into one display state per tracker
  Core/Nightfall.lua  whether Nightfall is up, from the buff or four other signs
  Core/Channel.lua    your channels: ticks, Wrack's bonus ticks, where a global fits, what to cast
  Core/Shards.lua     the Soul Shard limit: deletes the extras, one per key press or click
  Core/Summons.lua    who asked for a summon with 123, and when they have had it
  Core/Commands.lua   slash commands
  UI/Theme.lua        themes, fonts and shared media
  UI/Sounds.lua       the sounds a proc alert can make
  UI/Kit.lua          the parts the windows are built from: cover, page, controls
  UI/Effects.lua      animations
  UI/Widget.lua       one tracker on screen, in any style
  UI/Engine.lua       displays the game draws while it hides auras
  UI/Groups.lua       the four movable groups
  UI/ChannelBar.lua   the channel bar
  UI/SummonList.lua   the summon list, a click on a name summons
  UI/Options.lua      the options window
  UI/Setup.lua        the quick setup shown on a first install
  UI/Minimap.lua      the minimap button
  Media/              interface artwork (TGA) and the Barlow fonts
  Media/Sounds/       Felwatch's own alert sounds (Ogg Vorbis)
tests/
  wowmock.lua         a stand-in for the game client
  run.lua             the test scenarios
tools/
  make_media.py       draws the interface artwork in Media/
  make_sounds.py      makes the alert sounds in Media/Sounds/
  font_metrics.py     measures the fonts for the text-fit test
```

The artwork in `Felwatch/Media` is original to Felwatch and is drawn by a script rather than by hand, with no image library, so the files come out the same on every machine. Some pieces are white shapes that the addon tints (the cut stone, the tick, the plate of a button, a fine metal outline); the rest are painted (the parchment, the gilded window frame, the ring round an icon, the well a control sits in, the corner ornament). After changing one, run the script again from the repository root:

```bash
python3 tools/make_media.py
```

The sounds in `Felwatch/Media/Sounds` are original too. A script builds each one from plain tones (bells, plucks, a heartbeat) and needs ffmpeg with libvorbis to write them:

```bash
python3 tools/make_sounds.py
```

To add a sound of your own, put an `.ogg` file in `Felwatch/Media/Sounds` and give it a line in the `OWN` list at the top of `UI/Sounds.lua`. The game has to be restarted, not just reloaded, before it finds a new file.

The windows use two palettes: gold and cream on the cover, ink on the page. A test fails if pale text ends up on the parchment or dark text on the cover, in any theme; another checks that every texture and font the addon draws with is in the addon folder.

A test checks that no single-line text in Felwatch's windows is cut off. It measures each text with Barlow's real character widths, kept in `tests/fontmetrics.lua`. If the fonts change, regenerate that file (it needs Pillow):

```bash
python3 tools/font_metrics.py
```

Animations change only position and transparency. A Scale animation on a frame holding masked textures blew a proc's glow up to the size of the screen in the Forever client. A test fails if one is ever created.

Adding a tracker for an existing kind of thing is usually a matter of adding the spell to `Core/Data.lua` and a line to `ns.TrackerDefs`.

### Branches

```
main  <-  development  <-  feature branches
```

- `development` is the default branch. Work is done on a feature branch and reaches `development` through a pull request.
- `main` holds what has been released. It is only updated by a pull request from `development`; a required check fails any pull request into `main` that comes from another branch.
- Both branches are protected: nobody pushes to them directly, the repository owner included, and the tests have to pass before a pull request can be merged.

### Running the tests

The tests need only Lua 5.1, the version the game uses:

```bash
lua5.1 tests/run.lua
```

They load the addon into a mock client and walk it through real situations, including combat with aura data hidden, battlegrounds, death, target swaps and every display style. The mock checks widget method names per widget type and reports any global the addon reads that does not exist, which catches most typos. It cannot prove the addon behaves in the real client, so changes still need a look in game.

### Releasing

Pushing a version tag publishes the addon to CurseForge and as a GitHub release:

```bash
# after the commit that sets ## Version: 0.8.0 in Felwatch/Felwatch.toc has reached main
git switch main && git pull
git tag v0.8.0
git push origin v0.8.0
```

The Release workflow (`.github/workflows/release.yml`) does the rest, in this order:
1. Checks that the tag matches the TOC's `## Version`.
2. Runs the tests.
3. Builds the zip with the [BigWigs packager](https://github.com/BigWigsMods/packager), following `.pkgmeta`.
4. Uploads the zip to the CurseForge project named by `## X-Curse-Project-ID`.

It needs a CurseForge API token in the repository secret `CF_API_TOKEN`. A tag with `alpha` or `beta` in it, such as `v0.5.0-beta1`, goes out as a beta file. The changelog lists the commits since the previous tag.

## Sources and credits

Spell data and API behaviour were taken from the [Warcraft Wiki](https://warcraft.wiki.gg/wiki/World_of_Warcraft:_Forever) and from Blizzard's interface source as mirrored at [Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source/tree/forever).

The way Felwatch keeps working while auras are hidden, by handing the display to Blizzard's aura container, and in particular the layout trick that shows a *missing* aura, comes from [EverAuras](https://github.com/Hackblarvest/EverAuras) by Hackblarvest (GPL-2.0), a fork of [WeakAuras 2](https://github.com/WeakAuras/WeakAuras2) by way of [M33kAuras](https://github.com/m33shoq/M33kAuras). EverAuras proved the approach in the game; Felwatch's implementation of it is in `UI/Engine.lua`.

How Wrack works with your DoTs, the idea of marking the gaps between its bonus ticks on the cast bar, and the four signs of Nightfall in a fight come from [Warlock Kit](https://www.curseforge.com/wow/addons/warlock-kit) by Shuklock, who measured those timings in the game. Warlock Kit is not open source; Felwatch uses none of its code, only what it documents, in an implementation of its own in `Core/Channel.lua` and `Core/Nightfall.lua`.

The plain look of the on-screen trackers (a thin black edge, the time in the game's font, colour only for what wants attention) follows WeakAuras and EverAuras.

The Barlow typeface is by Jeremy Tribby and the Barlow Project Authors, under the SIL Open Font License 1.1 (`Felwatch/Media/Fonts/OFL.txt`). The fonts ship unmodified.

## License

Copyright (C) 2026 sayex.

Felwatch is free software: you can redistribute it and/or modify it under the terms of the [GNU General Public License, version 2](LICENSE). It comes with no warranty.

Version 0.1.0 was published under the MIT license. From 0.2.0 on Felwatch is GPL, so that it can build on other GPL addons.
