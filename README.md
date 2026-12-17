# Felwatch

A Warlock addon for **World of Warcraft: Forever** (client 1.60, interface `16001`).

Felwatch keeps the things a Warlock has to maintain in view: armor, demon, stones, Soul Shards, the curses and damage-over-time effects on your target, and the procs you should react to. It shows what is missing or running out and stays quiet about the rest.

It was built for the combat addon restrictions of the modern client, so it keeps working in combat, in battlegrounds and in the open world. See [How it works in combat](#how-it-works-in-combat).

> **Status: 0.1.0, not yet tested in the game.** The logic is covered by automated tests that run the addon against a simulated client, but nobody has run this version in WoW: Forever yet. Expect rough edges, and please report them with the output of `/fw debug`.

## What it tracks

| Group | Shows | Trackers |
| --- | --- | --- |
| **Reminders** | Only when something is missing or about to run out | Demon Armor / Demon Skin, Soul Link, Healthstone, Soulstone, Spellstone or Firestone on your weapon |
| **Target** | While you have an enemy targeted | Corruption, Immolate, your Bane (Agony, Doom, Havoc), your Curse (Elements, Recklessness, Weakness, Tongues, Exhaustion), Siphon Life |
| **Procs** | Only while the effect is up, with a flash and a sound | Shadow Trance (Nightfall), Decimation, Amplify Curse, Fel Domination |
| **Status** | Always | Soul Shard count, your demon and its health |

Only spells your character has learned are tracked, so a level 12 Warlock and a level 60 one each see what applies to them. Every tracker can be switched off.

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

Felwatch answers every question from two sources:

1. **A direct reading**, whenever the game allows it. This is exact and always wins.
2. **Its own estimate**, while the game hides the real thing. The estimate starts from the last direct reading and is kept up to date by your own casts and the known durations: cast Corruption and an 18 second timer starts, cast a different Bane and the old one is replaced, die and every buff is cleared.

Estimated timers are marked with a tilde (`~12`), so you can tell them apart. When Felwatch has neither a reading nor an estimate for one of your own buffs, for example right after logging in inside a battleground, it shows no reminder for it rather than guess.

### Known limits of the estimate

These apply only while the game is hiding aura data:

- A spell that is resisted, or a buff that an enemy dispels, is not noticed until the next direct reading.
- An enemy with nothing on record is assumed to be clean, so its trackers show as missing. That is wrong for an enemy you already afflicted and then lost track of, see the next point.
- Enemies are told apart by their GUID, or by their nameplate where the game hides the GUID too. With enemy nameplates switched off in that situation, a record lasts only while the enemy stays targeted.
- Shadow Trance is inferred from Shadow Bolt becoming instant. Decimation cannot be inferred and shows only when it can be read.
- Your demon's health is drawn as a bar without the addon ever reading the number, so there is no low-health warning.

Other limits in this version:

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
  UI/Groups.lua       the four movable groups
  UI/Options.lua      the options window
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

## Sources

Spell data and API behaviour were taken from the [Warcraft Wiki](https://warcraft.wiki.gg/wiki/World_of_Warcraft:_Forever) and from Blizzard's interface source as mirrored at [Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source/tree/forever).

## License

[MIT](LICENSE)
