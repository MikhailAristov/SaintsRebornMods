# Koveras's mods for Saints Reborn

Mods for [Saints Reborn](https://github.com/whompay/SaintsReborn), the PC port
of Saints Row (2006).

These mods contain no game files. You need a working copy of Saints Reborn,
which in turn needs your own copy of the game.

| Mod | In short | Version | Tested in the game |
|---|---|---|---|
| [ActivityRetry](#activityretry) | Retry failed activities | 0.1 | Not yet |
| [CheaperAmmo](#cheaperammo) | Cheap ammo at Friendly Fire | 0.1 | Yes |
| [HitmanRetargeted](#hitmanretargeted) | Hitman hints that are true | 1.0 | Yes |
| [MissionCheckpoints](#missioncheckpoints) | Skip mission drives already made | 0.1 | Not yet |
| [QuitHint](#quithint) | Shows how to quit tagging and safe-cracking | 0.1 | Yes |
| [SkipIntro](#skipintro) | No logo videos | 1.0 | Yes |
| [SR3Controls](#sr3controls) | Saints Row: The Third gamepad layout | 0.6 | Yes |

## Installing

1. Install [Saints Reborn](https://github.com/whompay/SaintsReborn#easy-install)
   and check that the game starts.
2. Download this repository (**Code > Download ZIP**) and unpack it.
3. Copy the folders of the mods you want into `dist\mods` in your Saints Reborn
   folder. Each mod keeps its own folder, so that you get, for example,
   `dist\mods\SkipIntro\mod.ini`.
4. Run `dist\WhompaysModLoader.exe`, tick the mods and press **Play**. New mods
   are off until you tick them. Your choice is remembered, also when you start
   the game without the mod loader.

The mods don't depend on each other; take as many or as few as you like.

**Settings:** open the `mod.ini` in the mod's folder with a text editor, change
the values under `[settings]` and restart the game.

**Updating:** replace the mod's folder with the new one. This resets your
changes to its `mod.ini`. For MissionCheckpoints, keep `reached.txt` if you
want it to remember the drives you have made.

**Removing:** untick the mod in the mod loader, or delete its folder. Your game
files are never changed.

More about mods in general is in the port's
[modding guide](https://github.com/whompay/SaintsReborn/blob/main/modding/README.md).

## The mods

### ActivityRetry

The "failed" screen for activities offers a retry, like missions do. It puts
you back where you started, with the car you were in, and begins the activity
again. After a death or arrest it waits until you are back on your feet. Used
ammo and hospital bills are not given back. Activities you cancel yourself, and
burglaries, are not changed.

### CheaperAmmo

Friendly Fire sells ammo for guns you already own at a fraction of the gun's
price: 10% for five magazines by default. Select a gun you own and buy it as
usual. Price and amount can be set.

### HitmanRetargeted

Corrects wrong and misleading districts in the Hitman hit list, says when a
target only shows up by day or at night, and gives John, Jackie and Bill a hint
instead of "Unknown". Chris, Theresa, Roxanne and Juan appear more often where
the list says, and Alan is less rare. Pinning a target also puts the crosshair
on them if they are already nearby. If a target dies without counting,
the crosshair goes away, and a message says so if it was the wrong weapon.

The [Hitman guide](HITMAN.md) says where and when to find all 24 targets.

### MissionCheckpoints

Once you have made a story mission's drive, you can skip it on later attempts:
press K, or hold both sticks in, and you are about 300 m from the target with
your vehicle and crew. Chases, escapes, races and timed runs can't be skipped,
and fights still start over. Drives are remembered after quitting the game
(in `reached.txt` in the mod's folder) and forgotten once the mission is
passed. The list of drives is in `drives.lua`.

### QuitHint

While you are tagging or cracking a safe, the screen says how to quit: press
D-pad Down twice. The game always allowed this but never told you. The line goes
away when you succeed, quit or are interrupted.

### SkipIntro

Skips the THQ and Volition logo videos when the game starts and goes straight
to the main menu. The menu's background videos still play.

### SR3Controls

The gamepad layout of Saints Row: The Third, on foot and while driving, in two
versions. Choose between them in the game's options under Controls, separately
for On Foot and Driving:

| | Scheme A (default) | Scheme B |
|---|---|---|
| **On foot** | LB kick, RB sprint | LB sprint, RB kick |
| **Driving** | LB and RB shoot | LB shoot, RB nothing |

Everything else is the same in both: on foot A jumps and X reloads or picks up
weapons; while driving RT accelerates, LT brakes, A is the handbrake and X looks
behind. Scheme B is the one closest to Saints Row: The Third. Scheme C is the
game's own and not changed.

Menus, the map, cutscenes and the button combos for tagging and safe-cracking
keep the game's buttons, and keyboard and mouse are not changed. Help texts and
prompts show the buttons of the chosen scheme, but the pictures of the schemes
in the options still show the game's own layouts. F5 switches the layout off and
on, and every button of both schemes can be changed in `mod.ini`.

## Good to know

- Keys in use: F5 (SR3Controls), K (MissionCheckpoints).
- Mods that change gameplay block public online matches while they are on.
- If something goes wrong, look in `dist\mods\wml.log`. ActivityRetry,
  CheaperAmmo, MissionCheckpoints and SR3Controls write more details there with
  `debug = true` in their `mod.ini`.

---

Not affiliated with the makers of Saints Row or the Saints Reborn project.
"Saints Row" is a trademark of its owner.
