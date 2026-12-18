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

The Windows and Linux builds are for PC VR: run them with a headset connected
through SteamVR, Quest Link / Air Link or any other OpenXR runtime, and you're in
VR. With no headset they start in a mouse-and-keyboard mode instead, which is
handy for trying things out (and is what the automated tests use).

### Steam Frame

There are two Steam Frame builds, both running on the headset itself (no PC
needed), with the Frame's controllers mapped:

- **Steam Frame Linux ARM64** (`quest-suwayomi-steamframe-linux`): a native
  build, the way Valve recommends. Turn on Developer Mode on the Frame and copy
  it over with the SteamOS Devkit Client (or over SSH), then run
  `QuestSuwayomi.arm64`.
- **Steam Frame APK** (`quest-suwayomi-steamframe-apk`): the Android build with
  the standard Khronos OpenXR loader in place of Meta's, for the Frame's
  Android support. Sideload it over ADB in Developer Mode.

You can also stream the Windows build to the Frame from a PC through SteamVR,
like any PC VR app.

## First run

1. Put the headset on: a **Connect to Suwayomi** panel appears.
2. Press **Find my server** to scan your Wi-Fi, or type the address
   (e.g. `192.168.1.50`; port 4567 is added for you). Username and password are
   only needed if your server has a login turned on. The app works out which
   kind by itself, the way Suwayomi's auth modes work: UI login (it signs in and
   keeps a token, signing in again when it runs out), simple login (a session
   cookie) or basic auth.
3. **Connect**. Your shelves fill with your library.

## Controls

| | Quest | Desktop |
|---|---|---|
| Take a book off the shelf | Point + grip (it flies to your hand), or reach out and grip it anywhere (it stays just where you took it) | Aim dot + right mouse (hold) |
| Pass a book to the other hand | Grip it with the other hand, let go with the first | |
| Open / next page | Trigger | Left mouse |
| Open it with both hands | Hold the book, grip its other cover with your free hand and pull your hands apart | |
| Previous page | A / X | F |
| Close | B / Y | R |
| Turn pages | Stick left/right on the book hand | Q / E |
| Resize the open book | Stick up/down on the book hand | Mouse wheel |
| Leave an open book floating | Let go of grip | Release right mouse |
| Put it back | Let go of a closed book | Release right mouse |
| Wrist menu (server, reload, reading direction, spreads, lighting, covers, spine style, comfort) | Left menu button | Tab |
| Move / turn | Left stick / right stick, click left stick to teleport | WASD, middle-drag to look |
| Sit in a chair, sofa or stool | Point at the seat (it says "Sit") + trigger | Aim dot + left mouse |
| Get up | Move the left stick, or press the seat again | WASD, or click the seat again |

Books open and close like real ones: the covers fold out round the spine and fold shut again, and the pages are split between the two halves by how far you've read: a series you're 80% through falls open with most of its thickness on the front cover's side (the right, as manga read right to left), a new one with it all on the back cover's side. Long series feel thick in your hands. Turning a page bends it like paper, with the outer corner leading and the top curling a little ahead of the bottom. Pulling a book open with both hands follows your hands; let go past halfway and it opens the rest of the way, before that and it falls shut.

Everything in the rooms and stores is solid in its own shape: a dropped book lands on a seat cushion, a table top or a bookcase shelf, and falls between chair legs, and you can't walk through furniture or walls (on the desktop too, where you slide along a wall you walk into). Leafy plants, too detailed to be worth it, are solid as a box.

Reading position is saved to Suwayomi as you go, and books open where you left off.

## Development

```sh
node tests/mock_suwayomi.mjs 4599 &                        # stand-in server
godot --headless --path . res://tests/test_api.tscn       # data-layer tests
godot --path . res://tests/screenshots.tscn -- /tmp/shots # renders the app
```

## Picking up books

Reach out and touch a book with your hand, then squeeze grip to take it: your fingers close round its page edge until they meet the covers, the spine faces out, and the book moves exactly with your hand; point the laser and squeeze grip to take one from across the room. Let go of a closed book and it drops: it falls, tumbles and stays where it lands, and a swing throws it. Books weigh what their size suggests (a slim volume about 300 g, a fat one nearly a kilo). Let go of a book next to its own slot and it slides back in; "Put books away" on the wrist menu tidies everything. An open book stays in the air where you leave it, for reading.

### Moving a series to another category

Carry a book to another category's bookcase and let go of it gently in front of the shelves (a throw still flies): it goes on the end of that bookcase, the books it left close up, and the series moves to that category on your Suwayomi server. The Library bookcase doesn't take books from other categories (the book goes back to its own shelf). Other categories the series is in are kept. If the server says no, the book goes back where it came from and the bookcase shows why.

## Bookstores

Each source installed in your Suwayomi server is a bookstore. Press "Bookstores" on the wrist menu to open the store list, and pick one to go there. Adult (NSFW) stores are hidden until you press "Adult: shown" on that list. Many sources come in a dozen languages or more: press "Languages" to see every language your stores use and tap the ones you don't read to hide them ("Hide all" then tapping your own is quickest). The choice is saved.

Every store has the same layout, with its name over the back wall, but not the same look. There are five:

- **Classic:** walnut shelves, parquet and a green rug.
- **Comic shop:** pop-art halftone walls, a checkerboard floor, comic-panel murals, a starburst behind the name, and a high table with bar stools.
- **Tokyo manga:** marble and oak, red banners and noren over the door, paper lanterns, and a low table with stools.
- **Modern:** concrete, white plaster, industrial lamps, LED strips and lounge chairs.
- **Antique:** brick walls, dark wood, chandeliers, a red rug, armchairs and a grandfather clock.

Each store keeps its own look (picked from its name). To see every store in one look, press "Look" on the store list until it shows the one you want; "Each its own" goes back.



- **Bestsellers wall:** the source's Popular list, face-out on ledges.
- **New Arrivals table:** its Latest list, lying cover-up. Stores without a Latest list say so on the table.
- **Restock:** puts the next lot of books out, fetching more from the source as needed. After the last lot it starts again from the top.
- **Search:** type a title on the catalogue's keyboard (by the left wall) and press Enter: what the store finds goes face-out on the Search Results wall. "More results" shows the next lot; "Clear" takes them down.
- **Pick a book up:** its blurb is fetched and printed on the back cover.
- **Open a book:** reads a sample of the first chapter. Nothing is marked as read.
- **Register:** put a book down on the counter to buy it, then pick the category it goes in, or "No category" for the Library bookcase. Buying adds the series to your Suwayomi library in that category, and it appears on that bookcase at home straight away. Series you already have carry an "In your library" sticker, and the register won't sell them twice.

To leave, use the stand by the door ("Back to my library", "Other stores") or "My library" on the wrist menu. Bookstore covers go in the page cache, which is pruned, not in the covers folder that is kept.

Opening a series whose chapters the server hasn't fetched yet (one you just bought, for example) asks the server to fetch its chapter list first.

## The room

There are four library rooms. Press "Room" on the wrist menu to move between them; your bookcases come with you.

- **Study:** the original: parquet, panelled walls, beams and a chandelier, with casement windows onto a walled garden.
- **Penthouse:** marble and white walls, a sofa facing a wall of glass with a city far below. The glass door slides open onto a terrace with a glass balustrade, and you can walk out.
- **Treehouse:** two floors of plank walls built round a living trunk, high in a forest. Downstairs is the library, with a slate fireplace (its flames sway and its light flickers), a rocking chair turned to the fire and a lantern on a little table. A ladder against the wall goes up through a hatch, and you really climb it. In VR, grab the rails or rungs (grip) and pull yourself up hand over hand. The railing round the hatch is a handhold too, so you can grab it from the ladder and haul yourself up onto the landing. Near the top, let go and you step off onto the landing. To go down, reach over the hatch, grab the ladder and lower yourself. On the desktop, walk up to the ladder and hold W to climb. At the top, walk into the hatch and hold W to climb down. Upstairs are a bedroom (a carved bed between nightstands, a dresser with a mirror, a cabinet), a den with a wooden sofa and a barrel stove, and a landing with a bookshelf and floor cushions, with a door out onto a small balcony (its railing is a handhold in VR too). The tree grows on up through the roof. Upstairs has three bookcases of its own, two in the bedroom and one in the den. Point at a bookcase's name board and press (trigger, or click on the desktop) to put one of your categories on it; press again for the next category, and after the last it's empty again. That category's books move up from the library downstairs. The den's bookcase holds roughly 160 to 400 series and each bedroom one 80 to 200, depending on how long the series are. A category too big for its bookcase fills it, and the rest stays downstairs, with the parts numbered ("Manga (1)" upstairs, "Manga (2)" downstairs). To bring more of it up, pick the same category on another upstairs bookcase; the picker offers it again while some is still downstairs. Your choices are saved. Only the floor you're on is lit, which keeps it cheap for the Quest. The front door opens onto a deck with a rope ladder down.
- **Suburban house:** sash windows over a front lawn, a picket fence and a street of houses, with a tiled stove in the corner.

Point at a window and pull the trigger (click on desktop) to open it, and again to close it. Casements swing out, sashes slide up, and doors open.

Each room has its own sounds. The garden has birdsong and a breeze, the street has cars going by, the forest has wind in the leaves and birds, and the penthouse has the city below. They follow the season and the light: no birds in winter, crickets on warm nights and an owl in the woods at night. With the windows shut the outside is quiet and muffled, and opening one lets it in. The treehouse fireplace and stove and the suburban heater crackle. "Sounds" on the wrist menu sets them to Normal, Low or Off. The sounds are made in code by `tools/make_ambience.py` (no recordings).

The view outside changes with the light ("Light" on the wrist menu): day, evening, or night with lit windows and street lamps. It also changes with the season. "Season: Auto" follows today's date (northern hemisphere); press it to pick spring (blossom and drifting petals), summer (deep green, fireflies on summer nights), autumn (orange leaves falling) or winter (bare trees, snow on the ground and roofs, and snow falling). The skies are Poly Haven panoramas. The trees, houses and towers are low-poly, with their light baked in, and each view is merged into a few meshes so it costs the Quest little.

The furniture (reading chair, footstool, side table, oil lamp, chandelier, painting, plants) uses CC0 models from Poly Haven. The floor, walls, ceiling, panelling and bookcases use Poly Haven PBR textures (colour, normal and roughness maps at 1k), compressed for the headset. The bookcases are built in code so they can fit any number of books. They have a plinth, a stepped cornice, a face frame and shelf aprons, and each bookcase is merged into a couple of meshes to keep draw calls low on the Quest. See `assets/CREDITS.md`; `tools/fetch_assets.py` downloads the files again.

The bookstores get the same treatment: a bestsellers wall, table and counter built in code, a cash register, pendant lamps, a sofa and table in the reading nook, a grandfather clock and plants. The Quest renders without real-time shadows, so soft contact shadows under furniture and bookcases keep them sitting on the floor. The woven medallion rugs are drawn by `tools/make_rugs.py`, with the Poly Haven fabric's weave baked in. Bookcases leave room in the corners so their cornices never meet.

## Spine styles

Spines are drawn from each book's cover, with no extra images. Switch between the two styles on the wrist menu ("Spines: …"):

- **Edge wrap**: the cover's edge strip carries round onto the spine, with a soft dark band behind an uppercase sans title.
- **Blurred art**: a blurred, darkened slice of the cover, two thin white rules, a serif title and the volume number at the foot.

Fonts: Oswald and Noto Serif Display, both under the SIL Open Font License (see `assets/fonts/`).
