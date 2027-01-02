@tool
class_name Geo
extends RefCounted

## Tangent-plane projection for London, Ontario. 1 Godot unit = 1 metre.
## +X is east, -Z is north (Godot convention), origin sits on the river bend
## in front of Victoria Park so the downtown core lands near world origin.

const LAT0 := 42.9840
const LON0 := -81.2485
const M_PER_DEG_LAT := 111132.0
const M_PER_DEG_LON := 81489.0


static func project(lon: float, lat: float) -> Vector3:
	return Vector3((lon - LON0) * M_PER_DEG_LON, 0.0, -(lat - LAT0) * M_PER_DEG_LAT)


static func project_xz(lon: float, lat: float) -> Vector2:
	return Vector2((lon - LON0) * M_PER_DEG_LON, -(lat - LAT0) * M_PER_DEG_LAT)


static func unproject_xz(p: Vector2) -> Vector2:
	return Vector2(LON0 + p.x / M_PER_DEG_LON, LAT0 - p.y / M_PER_DEG_LAT)


## Decode a flat [lon, lat, lon, lat, ...] list into world-space XZ points.
static func line_from_flat(flat: PackedFloat64Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var i := 0
	while i + 1 < flat.size():
		out.append(project_xz(float(flat[i]), float(flat[i + 1])))
		i += 2
	return out


static func hash2(xi: int, zi: int, seed: int) -> float:
	var n := (xi * 73856093) ^ (zi * 19349663) ^ (seed * 83492791)
	n = (n << 13) ^ n
	n = (n * (n * n * 15731 + 789221) + 1376312589) & 0x7fffffff
	return float(n) / 2147483647.0


static func noise(x: float, z: float, scale: float, seed: int) -> float:
	var fx := x / scale
	var fz := z / scale
	var x0 := int(floor(fx))
	var z0 := int(floor(fz))
	var tx := fx - float(x0)
	var tz := fz - float(z0)
	tx = tx * tx * (3.0 - 2.0 * tx)
	tz = tz * tz * (3.0 - 2.0 * tz)
	var a := hash2(x0, z0, seed)
	var b := hash2(x0 + 1, z0, seed)
	var c := hash2(x0, z0 + 1, seed)
	var d := hash2(x0 + 1, z0 + 1, seed)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz) * 2.0 - 1.0


static func fbm(x: float, z: float, seed: int) -> float:
	return noise(x, z, 1400.0, seed) * 0.6 + noise(x, z, 420.0, seed + 7) * 0.3 + noise(x, z, 120.0, seed + 19) * 0.1


static func seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 <= 0.000001:
		return a.distance_to(p)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return (a + ab * t).distance_to(p)


static func poly_dist(p: Vector2, pts: PackedVector2Array) -> float:
	var best := INF
	for i in range(pts.size() - 1):
		best = minf(best, seg_dist(p, pts[i], pts[i + 1]))
	return best


## Evenly space a polyline, keeping both endpoints.
static func resample(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.size() < 2:
		return pts.duplicate()
	out.append(pts[0])
	var carry := 0.0
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var seg := a.distance_to(b)
		if seg <= 0.0001:
			continue
		var dir := (b - a) / seg
		var pos := step - carry
		while pos <= seg:
			out.append(a + dir * pos)
			pos += step
		carry = seg - (pos - step)
	out.append(pts[pts.size() - 1])
	return out


static func smooth(pts: PackedVector2Array, iterations: int = 1) -> PackedVector2Array:
	var cur := pts.duplicate()
	for _k in range(iterations):
		var nxt := PackedVector2Array()
		nxt.append(cur[0])
		for i in range(1, cur.size() - 1):
			nxt.append((cur[i - 1] + cur[i] * 2.0 + cur[i + 1]) * 0.25)
		nxt.append(cur[cur.size() - 1])
		cur = nxt
	return cur


## ---- mesh emission (everything writes into one SurfaceTool) ----

## Godot renders clockwise faces. Keep the lighting normal on that same side.
static func emit_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 0.000001:
		return
	n = n.normalized()
	for p in [a, b, c]:
		st.set_normal(n)
		st.set_color(col)
		st.add_vertex(p)


static func emit_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	# Drape horizontal surfaces face up. Vertical walls keep the caller's order.
	var n := (d - a).cross(b - a)
	if n.length_squared() < 0.000001:
		return
	if n.y < 0.0:
		emit_tri(st, a, d, c, col)
		emit_tri(st, a, c, b, col)
	else:
		emit_tri(st, a, b, c, col)
		emit_tri(st, a, c, d, col)


## Flat ribbon of varying half-width following a polyline, draped on `elev`.
static func emit_ribbon(st: SurfaceTool, pts: PackedVector2Array, elev: Callable, half_w: float, y_off: float, col: Color, taper: bool = false) -> void:
	if pts.size() < 2:
		return
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var d := b - a
		var l := d.length()
		if l <= 0.001:
			continue
		var nrm := Vector2(-d.y, d.x) / l
		var hw_a := half_w
		var hw_b := half_w
		if taper:
			var t := float(i) / float(pts.size() - 2)
			hw_a = half_w * lerpf(0.55, 1.0, minf(t * 6.0, 1.0))
			hw_b = half_w * lerpf(0.55, 1.0, minf((t + 1.0 / float(pts.size() - 2)) * 6.0, 1.0))
		var ya := float(elev.call(a))
		var yb := float(elev.call(b))
		var va0 := Vector3((a - nrm * hw_a).x, ya + y_off, (a - nrm * hw_a).y)
		var va1 := Vector3((a + nrm * hw_a).x, ya + y_off, (a + nrm * hw_a).y)
		var vb1 := Vector3((b + nrm * hw_b).x, yb + y_off, (b + nrm * hw_b).y)
		var vb0 := Vector3((b - nrm * hw_b).x, yb + y_off, (b - nrm * hw_b).y)
		emit_quad(st, va0, va1, vb1, vb0, col)


static func emit_box(st: SurfaceTool, cx: float, cz: float, y0: float, y1: float, w: float, d: float, wall: Color, roof: Color, rot: float = 0.0) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var cs := cos(rot)
	var sn := sin(rot)
	var c := [
		Vector2(-hw, -hd), Vector2(hw, -hd), Vector2(hw, hd), Vector2(-hw, hd),
	]
	var p0 := Vector3(cx, y0, cz)
	var b0 := p0 + Vector3(c[0].x * cs - c[0].y * sn, 0.0, c[0].x * sn + c[0].y * cs)
	var b1 := p0 + Vector3(c[1].x * cs - c[1].y * sn, 0.0, c[1].x * sn + c[1].y * cs)
	var b2 := p0 + Vector3(c[2].x * cs - c[2].y * sn, 0.0, c[2].x * sn + c[2].y * cs)
	var b3 := p0 + Vector3(c[3].x * cs - c[3].y * sn, 0.0, c[3].x * sn + c[3].y * cs)
	var t0 := b0 + Vector3(0.0, y1 - y0, 0.0)
	var t1 := b1 + Vector3(0.0, y1 - y0, 0.0)
	var t2 := b2 + Vector3(0.0, y1 - y0, 0.0)
	var t3 := b3 + Vector3(0.0, y1 - y0, 0.0)
	emit_quad(st, b0, b1, t1, t0, wall)
	emit_quad(st, b1, b2, t2, t1, wall)
	emit_quad(st, b2, b3, t3, t2, wall)
	emit_quad(st, b3, b0, t0, t3, wall)
	emit_quad(st, t0, t1, t2, t3, roof)


static func emit_prism(st: SurfaceTool, cx: float, cz: float, y0: float, y1: float, w: float, d: float, col: Color, with_base: bool = true) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var apex := Vector3(cx, y1, cz)
	var a := Vector3(cx - hw, y0, cz - hd)
	var b := Vector3(cx + hw, y0, cz - hd)
	var c := Vector3(cx + hw, y0, cz + hd)
	var e := Vector3(cx - hw, y0, cz + hd)
	emit_tri(st, a, b, apex, col)
	emit_tri(st, b, c, apex, col)
	emit_tri(st, c, e, apex, col)
	emit_tri(st, e, a, apex, col)
	if with_base:
		emit_tri(st, a, e, c, col)
		emit_tri(st, a, c, b, col)


static func emit_cone(st: SurfaceTool, cx: float, cz: float, y0: float, h: float, r: float, col: Color, seg: int = 6) -> void:
	var tip := Vector3(cx, y0 + h, cz)
	var base := Vector3(cx, y0, cz)
	for i in range(seg):
		var a1 := TAU * float(i) / float(seg)
		var a2 := TAU * float(i + 1) / float(seg)
		var p1 := Vector3(cx + cos(a1) * r, y0, cz + sin(a1) * r)
		var p2 := Vector3(cx + cos(a2) * r, y0, cz + sin(a2) * r)
		emit_tri(st, p1, p2, tip, col)
		emit_tri(st, p2, p1, base, col)


static func shade(c: Color, f: float) -> Color:
	return Color(clampf(c.r * f, 0.0, 1.0), clampf(c.g * f, 0.0, 1.0), clampf(c.b * f, 0.0, 1.0), c.a)
