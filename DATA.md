# Data & provenance

Everything in the build is derived from a small amount of real OpenStreetMap
geography plus procedural generation. Nothing is downloaded at runtime, so the
web build is a single 520 KB pack plus the Godot wasm.

## Licensing

OSM data here is © OpenStreetMap contributors, made available under the **ODbL
1.0** (<https://www.openstreetmap.org/copyright>). If you redistribute a build
that shows this map, credit OpenStreetMap.

## Anchors taken from OpenStreetMap

| Feature | Source |
| --- | --- |
| City extent / centre | Nominatim: London, Ontario → relation `7485368`, centre `42.9836747, -81.2496068`, bbox lat `42.8245667–43.0730461`, lon `-81.3906556 → -81.1070784` |
| Thames River centreline | OSM way **`493538528`** (fetched 2026-12-31, `timestamp_osm_base 2026-12-31T21:13:21Z`), downtown reach in `scripts/city_data.gd` |
| River crossings used to orient the model | 17 named bridges, `out center` from Overpass bbox `42.9700,-81.3000,43.0150,-81.2000` (2026-12-31T21:18:20Z) |

Bridge anchors (lat, lon) — these are what make the bend at the Forks, Victoria
Park and the west end line up:

| Crossing | lat, lon |
| --- | --- |
| Wonderland Rd N / Hwy 4 | `42.99257, -81.29722` |
| Wonderland Rd | `42.97095, -81.29215` |
| Oxford St W | `42.99316, -81.26078` |
| Blackfriars St (maxheight 3.3 m) | `42.98898, -81.25723` |
| Riverside Dr | `42.98232, -81.25666` |
| Riverside Dr (west) | `42.97932, -81.28159` |
| York St (former Hwy 4) | `42.97929, -81.25605` |
| Victoria Bridge | `42.97665, -81.25103` |
| Richmond St | `42.97594, -81.24575` |
| Adelaide St | `42.97525, -81.22580` |
| Adelaide St N | `42.98565, -81.23045` |
| Quebec St | `42.99896, -81.22212` |
| Thompson Rd | `42.97374, -81.20971` |
| Highbury Ave N (under construction) | `42.99898, -81.20483` |
| Glenmore Dr | `43.01355, -81.27997` |
| Richmond St / old Hwy 2 | `43.01447, -81.26827` |

All are `layer=1`, source tag `Geobase_Import_2009`.

## What is authored vs. generated

Authored in `scripts/city_data.gd` (coordinates as lon/lat literals):

* Lower Thames (OSM geometry + aligned downtown reach), Medway Creek, the North
  Branch, Sunners Creek, Petrolia Line canal, Fanshawe Lake + Lake Victoria.
* Highway 401, the 402/west corridor, 34 arterial roads, named local streets,
  two rail corridors, and the YXU runway/taxiway polylines.
* 13 park/campus/airfield/golf polygons, 38 points of interest, 15 density
  hubs, 30 district labels, 22 avenue + 15 cross-row street-name indexes.

Generated at runtime:

* **Terrain** — `Geo.fbm` long-wavelength relief over a slope to Fanshawe Lake,
  with the river valley carved from the distance field in `CityMasks`.
* **Everything else** — blocks, houses, towers, roofs, trees, street lamps and
  cars are placed from a coarse density grid (`CityMasks.density_at`) so the
  city grows outward from the hubs and stops at the Greenbelt.

## Optional GeoJSON overlay

`CityData.load_city("res://data/geo/osm.geojson")` merges a real OSM extract on
top of the authored layer. It is optional and must not be present for the game
to run. To get a proper extract on your own machine (the sandbox has no network
egress):

```bash
# any of these:
# Blosm (https://github.com/qpv-research-group/OSM2World) or Overpass turbo:
curl -G https://overpass-api.de/api/interpreter \
  --data-urlencode "data=[out:json];way[waterway](42.91,-81.42,43.08,-81.12);out geom;"
# or grab a regional extract:
curl -O https://download.geofabrik.de/north-america/canada/ontario-latest.osm.pbf
```

## Not represented

Building footprints are synthetic (correct density pattern, invented lots),
elevations are stylised rather than surveyed LiDAR, and the rail corridors are
approximate. Named POIs are placed at their real coordinates; massing is
interpretation, not measurement.

## What the running build actually loads

`CityData.load_city()` authors the vectors above, then merges `data/geo/osm.geojson`
**if that file exists**. It is not in the repository and `tools/fetch_osm.py` (named in
the `city_data.gd` header) is not either, so today's build is the authored model alone:
48 named roads, 22 avenue/crossrow name lines, 15 parks, 38 places, 30 districts, 7
named watercourses - and every building generated from density hubs. That is the reason
the city looks empty: there is no footprint data to place, not a rendering fault.

To make it real, two pieces are needed and both are outside the game:

1. A GeoJSON with `kind: "building"` polygons (plus `height`/`levels`), which is what an
   Overpass or Geofabrik extract yields. The sandbox this project is built in can only
   reach github.com, codeload, api.github.com, npmjs and pypi, so Overpass and
   Geofabrik cannot be fetched from here - the file has to be dropped into
   `data/geo/osm.geojson` from outside.
2. `_merge_geojson()` currently ingests water, roads, parks and POIs only. A building
   branch plus a footprint emitter that replaces the procedural lots inside the polygon
   envelope is the work on this side, and it is small once a sample file exists.

## Labels

HUD street/place labels are projected in screen space from the same named data (see
`PlaceLabels` in `scripts/hud.gd`) rather than authored separately, so a label cannot
appear for something the map does not actually name. `tools/label_check.gd` asserts the
table stays populated and every entry is named and finite.
