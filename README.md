# The Knight's Horse

You are Pudding, the horse. Sir Osric the Unhesitating rides on your back and charges at
anything that looks like a monster. Get him to Lower Puddle alive and let him take the credit.

A 3D game for Windows PC, made with the Godot engine (4.7) in GDScript. Everything in it is
made in code: the models and animation are built from simple shapes at start-up, and the sound
and music are synthesised by a script, so there is no art or audio to license.

## Play

The game is not included in this repository as a ready-made `.exe`; build it (see below) or
run it from the Godot editor.

- F11 or Alt+Enter switches fullscreen.
- Settings and progress are saved per Windows user
  (`%APPDATA%\Godot\app_userdata\The Knight's Horse`).

## Controls (all rebindable in Settings > Controls)

| Key | Action |
| --- | --- |
| W A S D / arrows | Move (relative to the camera) |
| Shift | Gallop (uses stamina) |
| C | Walk quietly |
| Space | Jump |
| F / left click | Kick (behind you) |
| E | Eat / drink |
| Q | Whinny (hurries Sir Osric back, startles brigands) |
| B (hold) | Buck him off |
| Right mouse drag, wheel | Look around, zoom |
| Esc / P | Pause |

Gamepads work too: left stick move, right stick look, A jump, X kick, Y eat, B whinny,
RT gallop, LT walk, LB buck, Start pause.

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
- `icon.png` is drawn by `tools\make_icon.gd`.

## Test tools

A bot plays the game through the same input actions a player uses and logs what happens:

```
"$G" --path . --windowed --resolution 1600x900 -- --windowed --ephemeral --bot=full --shots=D:/some/folder
```

Scenarios: `full` (the whole chapter), `misc` (eat, buck, remount, pause), `windmill` (lose to
it), `river` (the swim), `bridge`, `idle`, `boot` (starts fullscreen, switches to a window and
back; run it without `--windowed`). `--ephemeral` keeps a test run away from your saved
settings and progress.

`test\*.tscn` are per-module tests (`audio_test` prints how loud every sound is in the final
mix). The `test\*_ref.json` files hold reference numbers recorded from the first prototype of
the game; the tests check the horse, player, camera and world against them.

## Status

One playable chapter. Still to rework: the camera, the gameplay feel, and the river.
