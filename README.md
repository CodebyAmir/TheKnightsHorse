# The Knight's Horse

A squire, a horse, and a great deal of firewood.

Sir Osric the Unhesitating has been granted some land for services to the realm (or for
leaving it, depending on who you ask). He has retired to a meadow. You are Wren, his squire,
and somebody has to keep him alive. Pudding, the horse, is on your side, mostly.

Gather wood, stone and fibre in the wilds and carry them home; craft tools; build a camp and
grow it into a homestead with walls, a stable and a forge. Eat, drink and sleep. Wolves, boars,
bears and brigands have their own plans for the place, and every so often they come to visit.

A single-player survival game in 3D for Windows PC, made with the Godot engine (4.7) in
GDScript. Everything in it is made in code: the people, creatures, trees and rocks are
sculpted by scripts, and the sound and music are synthesised by a script, so there is no art
or audio to license.

## Play

The game is not included in this repository as a ready-made `.exe`; build it (see below),
take one from Releases, or run it from the Godot editor.

- F11 or Alt+Enter switches fullscreen.
- Settings and saves are kept per Windows user
  (`%APPDATA%\Godot\app_userdata\The Knight's Horse`).
- The very first start takes a few seconds longer: the land is worked out once and kept there.

## The world

- **Home Meadow**: open grass and flowers, a few oaks and birches, deer. The camp goes here.
- **The Greenwood**: oak, birch and pine; berries, sticks and stone; wolves and boars.
- **Mirefen Marsh**: dead trees, reeds, clay, herbs and mushrooms, and a lot of mud.
- **Brokenback Hills**: pine, stone, flint, iron and coal; a river and cliffs; brigand camps.
- **The Deep Wood**: giant trees, sunfruit, mushrooms; wolf packs and bears.

A day and a night take 20 minutes together. Nights are dark, wolves are bolder, and a torch
helps.

## Your squire

New Game opens the character creator: a small lamplit tent with your squire on a turntable.
Start from one of eight faces (Wren, Rowan, Hob, Tamsin, Bram, Elsie, Corin, Fen) or roll the
dice, then shape the rest:

- **Head**: width, height, depth, face length, forehead, brow ridge, cheekbones, cheeks, jaw,
  chin, ears (pointed if you like), and the years on the face.
- **Eyes & brows**: colour, iris and pupil, size, spacing, height, tilt, depth; four brow
  shapes with thickness, height and colour; eyeliner and eye shadow.
- **Nose & mouth**: length, width, height, bridge, tip; mouth width, lips, height, lip colour.
- **Hair**: eight styles (bare included), sixteen colours, four beards, stubble.
- **Skin & paint**: twelve skin tones, freckles, blush, six kinds of face paint, five scars.
- **Outfit**: a dagged cowl, a plain one, the hood up (it hides the hair) or a bare neck; dyes
  for the jacket, the cowl and hood, the trousers (sixteen cloth colours) and the leather (eight).
- **Height**, on the Start tab.

Drag the squire to turn them round, use the wheel to look closer (right stick on a pad);
PageUp/PageDown or the shoulder buttons change tab. The look is kept in the save, and
"Change Your Look" in the pause menu opens the creator again in the middle of a life.

## Fighting

It is a fight of posture, not of breath (nothing in a fight costs stamina). Everyone, the
squire included, has a posture bar that fills with blows and drains when left alone; the more
hurt someone is, the slower it drains. When it is full it breaks.

- **Deflect**: raise the guard just as a blow lands. No harm to you, and the attacker's posture
  takes it. Mashing the key shortens the window; deflecting in rhythm does not. Everything
  stops for a breath on a deflect (you too), longest on the last blow of a string.
- **Strings**: most things attack in strings of two to four blows, each from the other side
  (a brigand's three cuts, the last held a beat late; a club's bash then the big one or a
  sweep; the bear's two paws, sometimes a sweep to finish; a wolf's second snap). Each deflect
  in a row costs the attacker more posture; the last throws it off balance, and a string
  deflected from first to last nearly always breaks a brigand.
- **Guard**: holding it stops the blow but fills your own posture. Full, your guard breaks.
- **Deathblow**: a broken enemy shows a red mark; attack to finish it. Something that has not
  noticed you can be finished the same way from behind. The bear takes two.
- **Being seen**: nothing notices you all at once. A "?" fills over its head as it catches on,
  faster the closer you are, and faster if you run, sprint or ride; slower if you walk, at
  night, or if it is dozing at a camp. Half full, it stops and stares your way. Full, a red
  "!" and a sting, and its pack hears about it. A sprint or a gallop can be heard a long way
  off. Walking up behind something is how you get a deathblow on it.
- **Down, but not out**: felled in a fight, you can get back up once a day (attack, within a
  few seconds of falling) with half your health and a moment in which nothing touches you.
  Whatever felled you thinks you are done for and wanders off without healing, and you can
  deathblow it from behind as it goes. The chance comes back each morning and after you wake
  at home. Starving, thirst and the like get no second chance.
- **Perilous moves** (a red warning over the head) cannot be guarded: dodge into a thrust or a
  boar's charge to stamp it down, jump a sweep, and get out of the way of a grab.
- Brigands guard too, and a brigand who has taken three blows on its guard deflects the third
  and hits back. Mix in a heavy blow.

## Controls

The keys move you as seen from the camera. The mouse turns the view; hold Alt for a pointer.
Every key can be changed in Settings > Controls (there is also a "classic" camera that you
drag with the mouse buttons).

| Input | Action |
| --- | --- |
| W A S D | Move (forward, left, back, right of the view) |
| Mouse | Look around |
| Left mouse | Attack / use the tool in hand (hold for a heavy blow); deathblow on a red mark |
| Right mouse | Guard (raise it just as a blow lands to deflect it) |
| Middle mouse or T | Lock on to an enemy |
| Ctrl or V | Dodge: a quick step when locked on, a roll when not; into a thrust, the counter |
| Space | Jump |
| Shift | Sprint, or gallop in the saddle (uses stamina) |
| Z | Walk |
| R or NumLock | Keep going (toggle) |
| E | Use, pick up, talk, gather by hand |
| F | Get on or off Pudding |
| H | Whistle for Pudding |
| G | Horse kick (in the saddle) |
| Q | Whinny (in the saddle) |
| X | Put away / draw what is in your hand |
| 1 to 8 | Hotbar |
| Tab or I | Inventory (and Pudding's saddlebags when she is near) |
| C | Crafting |
| B | Build |
| M | Map |
| Mouse wheel | Zoom |
| Esc or P | Pause |

Gamepad: left stick moves, right stick looks, RB attack, LB block (kick in the saddle),
A jump, B dodge, X use, Y mount, RT sprint, LT next hotbar slot, R3 lock on, L3 keep going,
D-pad up map, down whistle, left build, right craft, Back inventory, Start pause.

## Run and build

You need Godot 4.7 (standard version, not .NET). To build the `.exe` you also need its export
templates (in the editor: Editor > Manage Export Templates).

In the editor: choose Import, pick `project.godot`, then press F5 to play.

From a terminal, with `G` set to the Godot console executable and this folder as the current
directory:

```
"$G" --path .                                   # play
"$G" --path . -- --windowed                     # play in a window
"$G" --headless --path . --import               # first time after cloning: import the assets
"$G" --headless --path . --export-release "Windows Desktop" build/TheKnightsHorse.exe   # build the .exe
```

The result is a single file, `build\TheKnightsHorse.exe`, that can be copied anywhere.

## Where things are

- `survival.tscn` starts the game (`scripts\survival_boot.gd`, then
  `scripts\survival\main_game.gd`, which joins the rest together).
- `scripts\survival\world`: the land, its regions, rivers and paths (`land.gd`); the ground,
  water and sky; where trees, rocks and plants grow (`nodes.gd`), how they are drawn and how a
  tree falls (`nature.gd`); the grass (`grass.gd`).
- `scripts\survival\hero`: Wren, Pudding and the camera, and how the squire looks
  (`looks.gd`: the creator's palettes, presets and choices). `scripts\survival\ui\creator.gd`
  is the character creator. `scripts\survival\combat`: blows, blocks and dodges, the
  creatures, their AI, spawning, camps and raids.
- The people are sculpted in code by `scripts\actors\hero_model.gd` and kept in
  `models\chars\*.res`; the creator's squire comes in pieces (body, a head with 26 shape
  keys, each hairstyle, beard and cowl) and is painted by `shaders\hero.gdshader` (eyes, brows,
  make-up, freckles, paint, scars, and the clothes' dyes, which find each garment by its baked
  colour and height). After changing the model file, run
  `"$G" --headless --path . --script res://tools/build_chars.gd -- --only=hero`.
- `scripts\survival`: items, inventory, gathering, crafting, building, needs, saves, and Sir
  Osric's lines at home (`lines_home.gd`). `scripts\survival\ui`: HUD, menus and screens.
- `scripts\core`: input, audio, settings, window. `scripts\gfx`: the sculpting tools and
  models, sky and lighting, particles. `shaders\`: the painted look of the ground, plants,
  grass, water and people. The people's shaders read two shader globals, `world_sky` and
  `world_day` (declared in `project.godot`, set every frame by `world.gd`), so their rim
  and bounce light follow the sky and go out at night.
- The trees, rocks and plants are sculpted by `scripts\gfx\nature_models.gd` and kept in
  `models\env\*.res`. After changing that file, run
  `"$G" --headless --path . --script res://tools/build_nature.gd`
  (add `-- --only=tree_oak,rock` to rebuild only some).
- `audio\*.wav` are generated. To change a sound, edit `tools\bake_audio.gd`, then run
  `"$G" --headless --path . --script res://tools/bake_audio.gd` and `"$G" --headless --path . --import`.
  The music is ambient: for each mood a few long loops of different lengths, which
  `scripts\core\audio.gd` plays together and cross-fades. Add `-- --skip-music` to the bake to
  leave them alone, or `-- --only-music` to bake only them.
- `icon.png` is drawn by `tools\make_icon.gd`.
- `models\*.glb` (buildings and props) are generated from the text sources in
  `models_src\*.sculta` with [Sculta](https://github.com/wrong-nebula/sculta). You only need
  Sculta and Node.js to change one of those models, not to play or build the game: install the
  `sculta-3d` package somewhere outside this folder, set the environment variable `SCULTA` to
  the path of its `bin/sculta.mjs`, then run
  `"$G" --headless --path . --script res://tools/build_models.gd` and `"$G" --headless --path . --import`.

## Test tools

Scripted checks start a new game and report what they find. They never touch your own saves
or settings:

```
"$G" --path . --windowed --resolution 1600x900 res://survival.tscn -- --ephemeral --check=look --shots=D:/some/folder/
```

- `look`: pictures of every region, and one at night.
- `spot --at=x,z --hour=h`: pictures all round one place.
- `fps --at=x,z`: the frame rate all round one place (add `--set=shadows:false` or
  `--set=quality:medium` to compare).
- `fight`: one of each creature round Wren in the Greenwood; prints what each does, then Wren
  fights.
- `strings`: two brigands, a wolf and a bear attack one at a time while Wren deflects every
  blow perfectly (perilous thrusts are left alone: those are for dodging); prints the longest
  string each managed and how many blows were turned. Runs with `--headless` too.
- `stealth`: how long a wolf takes to spot Wren from 14 m, and whether a brigand with its
  back turned can be finished (with `--shots=`, a picture of the "?" and the "!").
- `ride`: Wren gets on Pudding and rides straight; prints how far her head turns (should be 0).
- `down`: a brigand fells Wren, Wren gets back up on the second wind, then is felled again
  for good.
- `title`: a picture of the title screen.
- `creator`: pictures of the character creator on a few faces and tabs, then the squire at home.

Developer switches for a normal run: `--perf` prints the frame rate every few seconds,
`--no-grass` and `--perf-bare` leave out the grass or all the plants, and
`--nature-only=tree_birch` draws only the models whose names start with that.

## The first version

The game started as a story chapter in which you are the horse and carry Sir Osric to Lower
Puddle. It is still here (`main.tscn`, with `scripts\world`, `scripts\actors`, `scripts\game`
and `scripts\ui`). Its test bot is started with:

```
"$G" --path . --windowed --resolution 1600x900 res://main.tscn -- --windowed --ephemeral --bot=full --shots=D:/some/folder
```

## Status

Early days. Gathering, crafting, building, needs, day and night, creatures and raids are all
in, across five regions. It needs playing by people: tell us what is too hard, too easy, or
broken.
