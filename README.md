# London on Explore

**Play it:** <https://mccarthyah.github.io/london-on-explore/>

An explorable 3D model of **London, Ontario** — the Forest City — built in
Godot 4.8 and exported to the web. Fly over the Forks at dusk, land on Richmond
Row, or walk the river trail. The whole city from the Greenbelt to Fanshawe
Lake is generated procedurally from a hand-authored geographic skeleton, so the
download is half a megabyte instead of a gigabyte.

![London from above: the Thames, the Forks, and the downtown grid](previews/downtown-river.png)

## Running it

**Play it in a browser** — <https://mccarthyah.github.io/london-on-explore/>.
First load pulls a 32 MB wasm engine plus a 469 KB pack, so give it a few seconds.

**Run it locally** (no engine needed):

```bash
bash tools/publish_pages.sh     # export -> build/web -> docs/
bash tools/serve_web.sh 8060    # serve over http:// — file:// will not work
```

The export preset has `variant/thread_support=false`, so any static host works:
no COOP/COEP headers, no service-worker requirements. GitHub Pages, `python3 -m
http.server`, nginx — all fine.

**Editor:** open `project.godot` in Godot 4.8 and press F5. Main scene is
`scenes/main.tscn`.

## Controls

| Key | Action |
| --- | --- |
| `W` `A` `S` `D` | move |
| mouse | look (click to capture pointer) |
| `Shift` | boost |
| `E` / `Q` | ascend / descend (drone) · jump (street) |
| `M` | toggle **drone** ⇄ **street** mode |
| `T` | automatic river tour |
| `G` | teleport to downtown |
| `P` | place finder list |
| `[` / `]` | time of day, half-hour steps |
| `H` | hide the HUD |
| `J` | toggle the on-screen touch controls |
| `Esc` | release the pointer |

**Touch / mobile.** On a phone or tablet the HUD switches to on-screen controls
automatically. Detection asks the browser for `navigator.maxTouchPoints` and
`(pointer: coarse)` rather than trusting `DisplayServer.is_touchscreen_available()`
alone, because iPadOS Safari reports itself as a Macintosh and answers "no
touchscreen" — which is precisely the device this gets tested on: a thumb stick at the
bottom left that re-centres wherever you land it, drag anywhere else on the
canvas to look, and a right-hand cluster — `UP`/`JUMP`, `DOWN`, `BOOST`, `MODE`.
The pad also reports its own state as a green line at the top-left — `rect`,
`gui` (touches that reached it through normal GUI picking), `raw` (touches handled by
the fallback), `src` (which detector decided this is a touch device) and `touch`.
That exists because a phone screenshot is the only way to debug a device I cannot
reach: an empty hit rect makes the pad *render* correctly while receiving no input at
all, which looks identical to "the controls are missing" unless the page tells you.

The minimap moves to the top-right and the clock/reload panel moves to the **left
edge** (bottom-centre is iOS's home-indicator swipe zone). Layout is portrait-aware:
sizes scale off the narrow axis, buttons stack in a column when the phone is upright,
and explicit gaps stop a tap on BOOST firing UP. Press `J` on a desktop to preview it.

The pad lays out from `get_window()` / `DisplayServer` when its anchored `size`
reports zero, because an anchored Control under a CanvasLayer can be (0, 0) for the
first frames - which draws the whole pad off-screen and silently turns every touch
into a camera drag.

Street mode gets gravity, collision with buildings, and wading through the
river. Drone mode is free-flight and is what you want for seeing the whole
shape of the place at once. Press `[` twice and the window lights and street
lamps come on.

## Publishing to GitHub Pages

Pages is set to *Deploy from a GitHub Actions*, and `.github/workflows/pages.yml`
publishes `docs/` to the `github-pages` environment. `docs/` is a committed build
artifact (32 MB, of which the wasm engine is essentially all of it) — CI does not
re-export, because that would mean downloading ~1.4 GB of export templates on
every push and the engine binary is deliberately not in the repo.

So after changing any script or shader:

```bash
bash tools/publish_pages.sh && git add docs && git commit && git push
```

The push deploys. Watch it with `gh run watch`. `docs/` is generated — never
hand-edit it; `tools/publish_pages.sh` wipes and rewrites it.

### Cache-busting (iPhone testing)

There is no service worker in this build — Godot only registers one when the
preset asks for it — so the things holding a stale build on an iPhone are the
GitHub Pages CDN (`max-age=600`) and Safari's own cache of the 32 MB wasm.
`tools/publish_pages.sh` therefore rewrites the exported `index.html` to:

* stamp `window.BUILD_ID` with `git-sha + hash(index.pck) + hash(index.wasm)`, so
  the id describes the shipped bytes and appears in the Safari tab title and in
  the in-game readout — you can tell which build you are actually running;
* append `?v=BUILD_ID` to `index.js` at publish time, and patch `fetch`,
  `XMLHttpRequest.open` and `AudioWorklet.addModule` so `.js`/`.wasm`/`.pck`
  requests carry the same query (Godot builds those filenames from the project
  name, so there is no config hook for it). The loader `<script src>` is *not*
  rewritten at runtime — changing a loaded script's `src` re-executes it.

The HUD also has a **Nuke caches + reload** button (web builds only): it clears
`Cache Storage`, unregisters any service workers, and reloads with a fresh
`?nocache=` timestamp. That is the fast path instead of digging through
Settings › Apps › Safari › Advanced › Website Data — which, note, clears data for
every `*.github.io` site you have.

### Am I looking at the new build?

Three independent signals, cheapest first:

1. **The badge.** A small `build <id>` pill sits at the bottom-right of the page,
   above the canvas. A Home Screen web app has no tab title and no address bar, so
   this is the only in-app marker. **No badge at all means you are on a pre-stamp
   build** — the page you loaded predates this script.
2. **The probe.** <https://mccarthyah.github.io/london-on-explore/build.txt> is one
   line: `<commit>-<hash of index.pck>w<hash of index.wasm>`. Because it is plain
   text, it answers "what is the server holding" without any of the game's caching.
3. **The tab title**, when opened in a normal Safari tab rather than the Home Screen
   icon: `London on Explore · <build id>`.

The id's leading commit is the commit the payload was built *from*, so it lags the
deploy commit by one; the `pck`/`wasm` hashes are what identify the shipped bytes.

### Testing on an iPhone

An iOS **Home Screen web app does not revalidate its launch URL** — that, and not
the CDN, is what keeps an update invisible for 20+ minutes. `sw.js` fixes it going
forward (`updateViaCache: 'none'` forces the worker to be re-checked on every load,
and the worker then network-firsts the shell). To get the *first* fresh load:

1. Open it in a normal Safari tab with a query string, which is a cache key the
   device has never seen: `https://mccarthyah.github.io/london-on-explore/?fresh=1`
2. Confirm the badge shows the id from `build.txt`.
3. Only then trust the Home Screen icon: remove it (long-press › Remove Bookmarks),
   and re-add from that tab via Share › Add to Home Screen.

Deploy propagation itself is fast — a fresh `build.txt` fetch returned a
`Last-Modified` 6 seconds after the deployment was marked `success`.

## How it works

Everything is procedural and built in code — there are no mesh assets in the
repo.

```
scripts/geo.gd         projection (lon/lat -> metres), value noise, SurfaceTool emitters
scripts/city_data.gd   the authored skeleton: rivers, roads, parks, POIs, density hubs
scripts/city_masks.gd  rasterises that skeleton into queryable grids
scripts/city_world.gd  chunked streaming generator (500 m merged chunks, vertex-coloured)
scripts/player.gd      drone / street avatar, collision, camera
scripts/hud.gd         readout, live minimap, compass ribbon, place finder (all in code)
shaders/building.gdshader  one material for terrain, roads, foliage and buildings
shaders/water.gdshader     animated rivers and lakes
```

Two ideas carry the whole project:

1. **Masks, not polygons.** `CityMasks` bakes the authored geometry into a 50 m
   water/open-space grid, a 200 m density grid, and a 250 m road-corridor index.
   Every generator then just asks `density_at()`, `river_at()`,
   `road_clearance()` and `open_kind()` — so buildings never poke through a
   park, a runway, or the river.
2. **Vertex-colour alpha is a shader role code.** A 500 m chunk is one merged
   mesh with one material and one draw call. Alpha 0 is bare ground, 0.36 is a
   facade that gets a procedural window grid, 0.66 is curtain glass, and 0.94 is
   a self-lit lamp. Night lighting costs zero lights and zero shadow maps.

Streaming is `CityWorld.RADIUS = 6` chunks around the focus point, 2 chunks per
frame, with three LOD tiers by distance; the far field is a single base plate so
there is always something under the horizon.

## Checks

```bash
GODOT=tools/godot/Godot_v4.8-stable_linux.x86_64
$GODOT --headless --path . --quit-after 150          # boots clean, no errors
$GODOT --headless --path . --script res://tools/dump_preview.gd   # -> build/preview.tsv
python3 tools/render_preview.py                      # -> build/preview-*.png
tools/godot/Godot_v4.8-stable_linux.x86_64 --headless --path . \
  --script res://tools/touch_test.gd                 # 9 assertions on the touch layer
```

`tools/touch_test.gd` feeds synthetic `InputEventScreenTouch` / `ScreenDrag`
events into the on-screen controls and asserts that a real `CityPlayer` gets the
right stick vector, deadzone, climb, boost and yaw — including two fingers doing
stick and look at the same time.

`tools/dump_preview.gd` forces all 1,900 chunks to build and writes every
triangle as TSV; `tools/render_preview.py` rasterises that into the top-down
maps (pure stdlib — no PIL, no numpy, no GPU). It is how the city was verified
without a display.

## Geography checked against OpenStreetMap

The river, freeways, creeks, parks and named places are pinned to OpenStreetMap element
ids recorded in `data/geo/anchors.json`, and `python3 tools/geo_verify.py` re-checks the
authored model against them (47 assertions). The Thames through the city is OSM node
geometry (`493538528` + `814232621`, simplified at 55 m) rather than a hand-drawn line, so
the west approach, the dip past Springbank and the east turn below downtown are the real
channel; the Highway 401 arc south-west of the core is likewise from measured way samples.
See `DATA.md` for the element ids and for what is still authored by hand.

## Street and place labels

Press `L`. `PlaceLabels` in `scripts/hud.gd` projects named roads, avenue and crossrow
name lines, parks, watercourses, places and districts into screen space and draws them
into one Control - not `Label3D`, which would mean a text mesh and font atlas per name on
a phone, and cannot declutter in screen space anyway. Labels are sorted by class priority
then distance, capped at 14 on screen, and a label is skipped if its text box would
overlap one already drawn. Sizes scale with distance and everything fades past its
class's range, so the 401 stays legible from far out while a local street does not shout.

Nothing is invented: the label set is built from the names `CityData` already carries, and
`tools/label_check.gd` fails the build if that table empties out or gains unnamed or
off-world entries. Current inventory: 175 labels (2 motorways, 56 arterials, 22 avenues,
15 parks, 38 places, 30 districts, 7 watercourses).

## Touch safe zone

The thumbstick captures touches out to `1.85 x` the drawn ring radius, and a further
`96 px` annulus beyond that is *claimed but inert*. Without it, a thumb that lands just
outside the stick - extremely common on a 390 px wide phone - started a look drag, so
aiming the stick at the ground spun the view. Buttons are resolved before the inert ring,
otherwise the ring would sit on BOOST and MODE and eat their taps; `tools/touch_test.gd`
asserts both properties.

## Why the ground had no texture

The shader was never the problem. Land colour came from `_ground_base()`, which
returned one grey for every urban cell, so no amount of procedural noise could create
structure that was not in the data. Each chunk now builds a 20 m raster of
"distance to the nearest paved surface" from the exact street geometry it is about to
draw, and ground colour is chosen by surface type - carriageway, sidewalk, lot
frontage, block interior - with the block interior picking one parcel identity
(parking, lawn, gravel, hardstanding) that holds across the whole block. Headless
check: `tools/role_check.gd` measures the albedo standard deviation of the emitted
mesh per chunk (35-54 % with ~48 distinct levels, versus a single value before).

`tools/render_preview.py` mirrors the old flat table and is now knowingly divergent
for ground swatches; treat role_check as authoritative.

## One role band per surface kind, and the invariant that keeps it honest

Everything the city draws shares a single material, so the vertex-colour alpha is a role
code the shader branches on: `0.0` bare terrain, `0.02` baked shadow, `0.04` foliage,
`0.08` paved, `0.10` painted props (cars, sign posts), `0.14` roof, `0.36`/`0.66`
facade and glass, `0.94` lamp. The bands exist so a surface can be audited, and
`tools/role_check.gd` enforces one rule: **no triangle at building height may carry the
terrain role.** A rooftop left on that role is painted in ground colour, which is what
"buildings are just 2 walls and no roof" actually was - the roof was there, drawn in the
same colour as the street around it.

The first pass at fixing that rewrote the *literal* roof colours and missed every roof
held in a variable (`var roof := Color(0.26, 0.27, 0.29, 0.0)` for POI blocks and
houses), so those rooftops stayed invisible - the reason the complaint survived one
round of fixes. Trees and street furniture also used to share the terrain role, which
made the invariant unstatable; they have their own bands now.

## Why buildings used to look wrong up close

Two real bugs, both visible in the phone screenshots. Roofs carried the terrain role,
so every flat rooftop was rendered as dirt with green speckle; they now have their own
role band (`ROOF = 0.14` -> membrane and gravel ballast) and a parapet lip. And the
tower generator reached 160 m tall with podiums 1.75x the tower footprint, which merged
every block into one concrete slab in a city whose tallest building is about 80 m.
Heights, setbacks and per-cell counts now follow that, and `role_check.gd` fails the
build if facade geometry exceeds 92 m.

## Why shadows are baked

The drop shadows under buildings, trees and lamps are dark polygons emitted into
the mesh (shader role `0.02`), not shadow-map output. The web build runs on the GL
Compatibility renderer, where betting the entire sense of depth on a shadow map is
the wrong trade; a baked quad is free, needs no second geometry pass on a phone, and
cannot fail. They are stretched along `SUN_OFF` to match the default 17.2 clock, so
the sun is low and warm and faces separate instead of everything reading as cut-out
paper. `tools/role_check.gd` counts triangles per role band in one chunk to prove the
decals, paved and lamp bands are actually emitted.

## Known limits

* No GPU in this sandbox: the maps above are a software rasterisation of the
  geometry dump, not a render of the shaders. First browser launch is the real
  visual test — if you get a black screen, read the console.
* The look is validated offline, not on a GPU: `tools/render_preview.py` mirrors
  the game's albedo tables and lighting model so a material regression shows up
  as a PNG, but it is an approximation of the shader, not a render of it.
* Trees and buildings are generated from density, not from real footprints
  (see `DATA.md`).
* ~82,000 collision boxes across the city; the phone WebGPU path will be the
  pinch point, not the desktop one.

## Credits

Geographic anchors from OpenStreetMap contributors (ODbL 1.0) — Thames River way
`493538528` and 17 named downtown crossings. See [DATA.md](DATA.md).
Godot Engine 4.8, MIT licensed.
