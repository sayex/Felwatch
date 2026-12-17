# Felwatch

A Warlock addon for **World of Warcraft: Forever** (client 1.60, interface `16001`).

Felwatch keeps the things a Warlock has to maintain in view: armor, demon, stones, Soul Shards, the curses and damage-over-time effects on your target, and the procs you should react to. It shows what is missing or running out and stays quiet about the rest.

It was built for the combat addon restrictions of the modern client, so it keeps working in combat, in battlegrounds and in the open world. See [How it works in combat](#how-it-works-in-combat).

> **Status: 0.3.0, not yet tested in the game.** The logic is covered by automated tests that run the addon against a simulated client, but nobody has run this version in WoW: Forever yet. Expect rough edges, and please report them with the output of `/fw debug`.

## What it tracks

| Group | Shows | Trackers |
| --- | --- | --- |
| **Reminders** | Only when something is missing or about to run out | Demon Armor / Demon Skin, Soul Link, Healthstone, Soulstone, Spellstone or Firestone on your weapon |
| **Target** | While you have an enemy targeted | Corruption, Immolate, your Bane (Agony, Doom, Havoc), your Curse (Elements, Recklessness, Weakness, Tongues, Exhaustion), Siphon Life |
| **Procs** | Only while the effect is up, with a flash and a sound | Shadow Trance (Nightfall), Decimation, Amplify Curse, Fel Domination |
| **Status** | Always | Soul Shard count, your demon and its health |

Only spells your character has learned are tracked, so a level 12 Warlock and a level 60 one each see what applies to them. Every tracker can be switched off.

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

`/fw setup` opens the same window again at any time. For finer control, every single tracker has its own switch on the Trackers page of the options.

## Look and feel

Each of the four groups is its own frame with its own settings.

- **Styles:** Icons (square, with a pulsing glow), Orbs (round, with a radar ping), Bars (icon, name and a draining timer bar) or Text (one compact line per tracker).
- **Themes:** Fel, Shadow, Ember, Soul and Mono.
- **Layout:** size, bar width, spacing, opacity, grow direction, captions and timers per group, plus an overall scale.
- **Visibility:** each group can be shown always, only in combat or only out of combat.
- **Profiles:** settings and positions are stored in profiles; each character remembers which one it uses.

Colours carry the meaning everywhere: the theme's accent colour for healthy, amber for running out, red for missing, grey for idle.

## Moving the frames

```
/fw unlock
```

Every group appears with sample content and a labelled handle. Drag each one where you want it, then:

```
/fw lock
```

`/fw reset` puts all four back to their default positions.

## Commands

| Command | What it does |
| --- | --- |
| `/fw` or `/felwatch` | Open the options window |
| `/fw setup` | Open the quick setup: choose which features are on |
| `/fw unlock` | Show the frames with sample content and make them draggable |
| `/fw lock` | Lock the frames in place |
| `/fw reset` | Reset all frame positions |
| `/fw debug` | Print what the game lets the addon see right now, and the state of every tracker |

The options are also reachable from the game's AddOns settings list and the addon compartment button.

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

### Limits of the estimate

These apply only where the estimate is in use:

- A spell that is resisted is not noticed until the next direct reading.
- A buff of yours that is removed mid-fight is caught by asking the game whether that exact buff still exists. This only covers a buff that was up before the game started hiding auras, and only if the game answers that question at all.
- An enemy with nothing on record is assumed to be clean, so its trackers show as missing.
- Enemies are told apart by their GUID, or by their nameplate where the game hides the GUID too.
- Shadow Trance is inferred from Shadow Bolt becoming instant. Decimation cannot be inferred.

Other limits in this version:

- Your demon's health is drawn as a bar without the addon ever reading the number, so there is no low-health warning.
- The weapon stone reminder only checks that your main hand has *a* temporary enchant. It cannot yet tell a Spellstone from a weapon oil.
- The interface text is English. Spell names come from the game and follow your client's language.

## Development

The addon is plain Lua with no libraries. Layout:

```
Felwatch/
  Felwatch.toc
  Core/Init.lua       secret-value helpers, events, refresh loop
  Core/Database.lua   settings and profiles
  Core/Data.lua       spells, items and the tracker list
  Core/Sense.lua      reads the game: direct readings and estimates
  Core/Trackers.lua   turns that into one display state per tracker
  Core/Commands.lua   slash commands
  UI/Theme.lua        themes and shared media
  UI/Effects.lua      animations
  UI/Widget.lua       one tracker on screen, in any style
  UI/Engine.lua       displays the game draws while it hides auras
  UI/Groups.lua       the four movable groups
  UI/Options.lua      the options window
  UI/Setup.lua        the quick setup shown on a first install
tests/
  wowmock.lua         a stand-in for the game client
  run.lua             the test scenarios
```

Adding a tracker for an existing kind of thing is usually a matter of adding the spell to `Core/Data.lua` and a line to `ns.TrackerDefs`.

### Running the tests

The tests need only Lua 5.1, the version the game uses:

```bash
lua5.1 tests/run.lua
```

They load the addon into a mock client and walk it through real situations, including combat with aura data hidden, battlegrounds, death, target swaps and every display style. The mock checks widget method names per widget type and reports any global the addon reads that does not exist, which catches most typos. It cannot prove the addon behaves in the real client, so changes still need a look in game.

## Sources and credits

Spell data and API behaviour were taken from the [Warcraft Wiki](https://warcraft.wiki.gg/wiki/World_of_Warcraft:_Forever) and from Blizzard's interface source as mirrored at [Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source/tree/forever).

The way Felwatch keeps working while auras are hidden, by handing the display to Blizzard's aura container, and in particular the layout trick that shows a *missing* aura, comes from [EverAuras](https://github.com/Hackblarvest/EverAuras) by Hackblarvest (GPL-2.0), a fork of [WeakAuras 2](https://github.com/WeakAuras/WeakAuras2) by way of [M33kAuras](https://github.com/m33shoq/M33kAuras). EverAuras proved the approach in the game; Felwatch's implementation of it is in `UI/Engine.lua`.

## License

Copyright (C) 2026 sayex.

Felwatch is free software: you can redistribute it and/or modify it under the terms of the [GNU General Public License, version 2](LICENSE). It comes with no warranty.

Version 0.1.0 was published under the MIT license. From 0.2.0 on Felwatch is GPL, so that it can build on other GPL addons.
