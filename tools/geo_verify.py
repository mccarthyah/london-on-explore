#!/usr/bin/env python3
"""Check the authored geography against OSM-verified anchors.

The map's vectors are hand-authored, which is how a freeway ended up on the wrong side of the
city and how a Toronto street name ("Yonge Street") got into London. This pins every feature we
have actually measured against OpenStreetMap so a future edit cannot silently move it back.
Reads data/geo/anchors.json (OSM element ids recorded there); nothing here is a judgement call.
"""
import json
import re
import sys

SRC = 'scripts/city_data.gd'
PT = re.compile(r'(-?\d+\.\d+),\s*(-?\d+\.\d+)')
DEG_KM = 111.0


def line_points(src, marker):
    """Vertices of the authored line that starts at `marker` (one GDScript line)."""
    i = src.index(marker)
    j = src.index('\n', i)
    seg = src[i:j]
    return [(float(a), float(b)) for a, b in PT.findall(seg[seg.index('['):])]


def dist_pt(lon, lat, pts):
    return min(((lon - a) ** 2 + ((lat - b) * DEG_KM) ** 2) ** 0.5 for a, b in pts)


def main():
    anchors = json.load(open('data/geo/anchors.json'))
    src = open(SRC).read()
    fails = []

    def check(name, ok, detail, expect=''):
        print('%-22s %s  %s' % (name, 'ok  ' if ok else 'FAIL', detail))
        if not ok:
            fails.append('%s: %s%s' % (name, detail, (' | ' + expect) if expect else ''))

    # ---- freeways: every OSM sample must sit near an authored vertex ----
    for key, marker, west in [
            ('highway_401', '_roads_motor("Highway 401"', -81.28),
            ('highway_402', '_roads_motor("Highway 402"', -81.38)]:
        pts = line_points(src, marker)
        want = anchors[key]['points']
        worst_km = max(dist_pt(lo, la, pts) for lo, la in want)
        # latitude window is measured from the verified portion only: the line may run off the
        # map edge, but it may not wander north/south of what OSM shows inside the city.
        inside = [b for a, b in pts if a >= west]
        wlo, whi = min(b for _, b in want), max(b for _, b in want)
        lat_ok = (wlo - 0.02) <= min(inside) and max(inside) <= (whi + 0.02)
        check(key, worst_km < 1.2 and lat_ok,
              'worst OSM sample %.2f km from an authored vertex, core lat %.4f..%.4f'
              % (worst_km, min(inside), max(inside)),
              'expected lat %.4f..%.4f from %s' % (wlo, whi, anchors[key]['source']))

    # ---- rivers and creeks ----
    nt = anchors['north_thames_river']['bbox']
    nt_pts = line_points(src, 'water.append({"name": "North Thames River"')
    lats = [b for _, b in nt_pts]
    check('north_thames', min(lats) >= nt[0] - 0.002 and max(lats) <= nt[1] + 0.002,
          'authored lat %.4f..%.4f' % (min(lats), max(lats)),
          'OSM 533822752 + 40382171 span %.4f..%.4f' % (nt[0], nt[1]))

    conf = anchors['thames_confluence']
    river = line_points(src, 'water.append({"name": "Thames River"')
    dconf = dist_pt(conf['lon'], conf['lat'], river)
    dnorth = dist_pt(conf['lon'], conf['lat'], nt_pts)
    check('confluence', dconf < 0.15 and dnorth < 0.15,
          'thames %.2f km / north %.2f km from node 1855162312' % (dconf, dnorth),
          'the two branches must meet where OSM says they do')

    reach = anchors['thames_reach']
    for tag, (lo, la) in [('west_end', reach['west_end']), ('east_end', reach['east_end'])]:
        check('thames_' + tag, dist_pt(lo, la, river) < 0.20,
              '%.2f km from the authored line' % dist_pt(lo, la, river),
              'OSM 493538528/814232621 endpoint')
    worst = max(dist_pt(lo, la, river) for lo, la in reach['samples'])
    check('thames_samples', worst < 0.20, 'worst OSM vertex %.2f km off the line' % worst,
          'the authored river must pass through the real channel')

    for key, marker in [('stoney_creek', 'water.append({"name": "Stoney Creek"'),
                        ('snake_creek', 'water.append({"name": "Snake Creek"'),
                        ('pottersburg_creek', 'water.append({"name": "Pottersburg Creek"')]:
        pts = line_points(src, marker)
        worst = max(dist_pt(lo, la, pts) for lo, la in anchors[key]['points'])
        check(key, worst < 1.0, 'worst OSM sample %.2f km' % worst,
              'from %s' % anchors[key]['source'])

    c = anchors['springbank_park']['centre']
    river = line_points(src, 'water.append({"name": "Thames River"')
    near = min(river, key=lambda p: abs(p[0] - c[0]))
    check('thames@springbank', abs(near[1] - c[1]) * DEG_KM < 2.0,
          'river at lon %.4f is lat %.4f, park centre lat %.4f (%.2f km)'
          % (near[0], near[1], c[1], abs(near[1] - c[1]) * DEG_KM),
          'OSM way 28039083 must be crossed by the river')

    for nm, pk in anchors.get('parks', {}).items():
        m = re.search(r'_rect\("park", "%s", (-?[\d.]+), (-?[\d.]+), (-?[\d.]+), (-?[\d.]+)'
                      % re.escape(nm), src)
        if not m:
            check('park:%s' % nm, False, 'no authored rect', 'OSM way %s' % pk['osm_way'])
            continue
        w, so, e, no = (float(g) for g in m.groups())
        ok = abs(w - pk['bbox'][2]) < 1e-3 and abs(so - pk['bbox'][0]) < 1e-3 \
            and abs(e - pk['bbox'][3]) < 1e-3 and abs(no - pk['bbox'][1]) < 1e-3
        check('park:%s' % nm, ok, 'authored %.5f,%.5f..%.5f,%.5f' % (w, so, e, no),
              'OSM way %s bbox %.5f,%.5f..%.5f,%.5f' % (pk['osm_way'], pk['bbox'][2],
                                                        pk['bbox'][0], pk['bbox'][3], pk['bbox'][1]))

    for nm in anchors['creeks_in_city']['names']:
        check('name:%s' % nm, '"%s"' % nm in src, 'present in authored water',
              'OSM names this watercourse inside the mapped bbox')

    # ---- named places: authored districts must sit on the OSM place node ----
    for n in anchors['neighbourhoods']:
        m = re.search(r'_district\("%s", (-?\d+\.\d+), (-?\d+\.\d+)' % re.escape(n['name']), src)
        if not m:
            check('place:%s' % n['name'], False, 'no authored _district',
                  'OSM node %d at %.4f,%.4f' % (n['osm_node'], n['lon'], n['lat']))
            continue
        dlon = abs(float(m.group(1)) - n['lon']) * DEG_KM * 0.75
        dlat = abs(float(m.group(2)) - n['lat']) * DEG_KM
        check('place:%s' % n['name'], max(dlon, dlat) < 0.30,
              'authored %.4f,%.4f (%.2f km from node)' % (float(m.group(1)), float(m.group(2)),
                                                          (dlon ** 2 + dlat ** 2) ** 0.5),
              'OSM node %d' % n['osm_node'])

    # ---- street names: proven-absent names must not come back ----
    for bad in ['Yonge Street', 'Fanshewe Street', 'Adelade Street', 'Blackfrials Street']:
        check('absent:%s' % bad, bad not in src, 'not authored',
              'no such street in London ON per OSM/Nominatim')
    for nm in ['Adelaide Street South', 'Stanley Street', 'Thames Street']:
        check('road:%s' % nm, '"%s"' % nm in src, 'authored arterial',
              'OSM %s' % anchors['street_name_corrections']['verified_arterials'].get(nm, '?'))
    check('osm_copyright', 'OpenStreetMap' in open('DATA.md').read() or
          'OSM' in src, 'provenance recorded', '')

    print('\nGEO VERIFY %s (%d failures)' % ('PASS' if not fails else 'FAIL', len(fails)))
    for f in fails:
        print(' - ' + f)
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
