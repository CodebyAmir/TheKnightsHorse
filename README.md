# The Knight's Horse

You are Pudding, the horse. Sir Osric the Unhesitating rides on your back and charges at
anything that looks like a monster. Get him to Lower Puddle alive and let him take the credit.

A 3D game for Windows PC, made with the Godot engine (4.7) in GDScript. Everything in it is
made in code: the characters and animation are built from simple shapes at start-up, the
buildings and props are written as small model scripts, and the sound and music are
synthesised by a script, so there is no art or audio to license.

## Play

The game is not included in this repository as a ready-made `.exe`; build it (see below) or
run it from the Godot editor.

- F11 or Alt+Enter switches fullscreen.
- Settings and progress are saved per Windows user
  (`%APPDATA%\Godot\app_userdata\The Knight's Horse`).

## Controls

The keys say where to go as seen from the camera (as in Red Dead or The Witcher); the mouse
works the camera the way it does in World of Warcraft. Keys can be changed in
Settings > Controls.

| Input | Action |
| --- | --- |
| W | Go forward (away from the camera) |
| A / D | Head to the left / right of the view; the camera follows round gently |
| S | Slow down, then back up. With A or D: turn round |
| Left mouse drag | Look around; the horse carries on |
| Right mouse drag | Steer: the horse turns to face where you look. A / D sidestep |
| Both mouse buttons | Walk on |
| Mouse wheel | Zoom |
| NumLock or R | Keep going (toggle) |
| Shift | Gallop (uses stamina; swims harder in deep water) |
| C | Walk quietly |
| Space | Jump (a clean jump over a fence or rock earns a little Glory) |
| F | Kick: front hooves or back, whichever end is nearer the target |
| Ctrl / V | Dodge: a quick hop the way you are steering (backwards if you are not); gamepad RB |
| E | Eat / drink |
| Q | Whinny (hurries Sir Osric back, startles brigands) |
| B (hold) | Buck him off |
| Esc / P | Pause |

Gamepad: left stick moves (relative to the camera), right stick looks, A jump, X kick, Y eat,
B whinny, RT gallop, LT walk, LB buck, L3 keep going, Start pause.

The river has a current (it runs towards the ford). The horse wades, then swims; with Sir
Osric aboard a bar fills while it swims, and he goes under if it fills. Cross by the bridge,
the ford, or a hard swim.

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

- `scripts\world` terrain, props, the chapter's level; `scripts\actors` horse, knight,
  villagers, brigands, chickens; `scripts\game` rules, story beats, dialogue, camera, player;
  `scripts\ui` HUD and menus; `scripts\core` input, audio, settings, window;
  `scripts\gfx` mesh builder, sky and lighting, particles.
- All dialogue is in `scripts\game\lines.gd`.
- `audio\*.wav` are generated. To change a sound, edit `tools\bake_audio.gd`, then run
  `"$G" --headless --path . --script res://tools/bake_audio.gd` and `"$G" --headless --path . --import`.
  The music is ambient: for each mood (calm, tense, triumph) a few long loops of different
  lengths, `audio\music_*.wav`, which `scripts\core\audio.gd` plays together and cross-fades.
  Add `-- --skip-music` to the bake to leave them alone, or `-- --only-music` to bake only them.
- `icon.png` is drawn by `tools\make_icon.gd`.
- `models\*.glb` (windmill, bridge, houses, stable, town gate, well, market stalls and other
  props) are generated from the text sources in `models_src\*.sculta` with
  [Sculta](https://github.com/wrong-nebula/sculta). You only need Sculta and Node.js to change
  a model, not to play or build the game: install the `sculta-3d` package somewhere outside
  this folder, set the environment variable `SCULTA` to the path of its `bin/sculta.mjs`, then
  run `"$G" --headless --path . --script res://tools/build_models.gd` and
  `"$G" --headless --path . --import`. `scripts\gfx\models.gd` loads the results into the level.
- The river is `scripts\world\river.gd` (rocks, foam, lilies, fish, splashes) and
  `shaders\water*.gdshader`; the flow and depth come from `scripts\world\terrain.gd`.

## Test tools

A bot plays the game through the same input actions a player uses and logs what happens:

```
"$G" --path . --windowed --resolution 1600x900 -- --windowed --ephemeral --bot=full --shots=D:/some/folder
```

Scenarios: `full` (the whole chapter), `misc` (eat, buck, remount, pause), `windmill` (lose to
it), `river` (sink, swim across, ford), `mouse` (camera and mouse controls, with pretend mouse
events), `strike` (front and back kicks, jump reward), `bridge`, `idle`, `boot` (starts
fullscreen, switches to a window and back; run it without `--windowed`). `--ephemeral` keeps a test run away from your saved
settings and progress.

`test\*.tscn` are per-module tests (`audio_test` prints how loud every sound is in the final
mix; `music_test` measures the music loops and the changes of mood). The `test\*_ref.json` files hold reference numbers recorded from the first prototype of
the game; the tests check the horse and the world against them.

## Status

One playable chapter. The camera and controls, the river and the buildings have been reworked
since the first version; all of it still needs playing by people other than the test bot.
