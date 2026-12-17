# Quest Suwayomi

A VR manga library for Meta Quest (and PC VR / desktop) that reads from your
[Suwayomi](https://github.com/Suwayomi/Suwayomi-Server) server. Your library
is a room: each category is a bookcase, each series is a physical book you
pull off the shelf, turn over to read the back, and open in your hands.

Built with Godot 4.6 + OpenXR + Godot XR Tools.

## Getting it

Every push to `main` builds a Quest APK plus Windows and Linux builds. Grab them
from the latest run under **Actions → Build → Artifacts**, then sideload the APK
(e.g. with SideQuest or `adb install`).

## First run

1. Put the headset on: a **Connect to Suwayomi** panel appears.
2. Press **Find my server** to scan your Wi-Fi, or type the address
   (e.g. `192.168.1.50`; port 4567 is added for you). Username and password are
   only needed if your server has basic auth on.
3. **Connect**. Your shelves fill with your library.

## Controls

| | Quest | Desktop |
|---|---|---|
| Take a book off the shelf | Point + grip | Aim dot + right mouse (hold) |
| Open / next page | Trigger | Left mouse |
| Previous page | A / X | F |
| Close | B / Y | R |
| Turn pages | Stick left/right on the book hand | Q / E |
| Resize the open book | Stick up/down on the book hand | Mouse wheel |
| Leave an open book floating | Let go of grip | Release right mouse |
| Put it back | Let go of a closed book | Release right mouse |
| Wrist menu (server, reload, reading direction, spreads, lighting, comfort) | Left menu button | Tab |
| Move / turn | Left stick / right stick, click left stick to teleport | WASD, middle-drag to look |

Reading position is saved to Suwayomi as you go, and books open where you left off.

## Development

```sh
node tests/mock_suwayomi.mjs 4599 &                        # stand-in server
godot --headless --path . res://tests/test_api.tscn       # data-layer tests
godot --path . res://tests/screenshots.tscn -- /tmp/shots # renders the app
```
