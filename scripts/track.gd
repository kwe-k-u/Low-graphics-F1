class_name Track
extends Node3D
## Builds a closed circuit (road, kerbs, lines, collision) from a Curve3D.
## Later: load different layouts per circuit as Resources.

const WIDTH := 16.0
const STEP := 4.0
const CORNER_RADIUS := 165.0   # anything tighter than this is a numbered corner

# Pit lane: runs parallel to the start/finish straight on the right-hand side.
const PIT_ENTRY_BACK := 26     # entry is this many samples before the line
const PIT_LEN := 60            # samples from entry to exit
const PIT_BOX_FIRST := 10
const PIT_BOX_GAP := 4         # 16 m between boxes
const PIT_LIMIT := 22.0        # m/s (~80 km/h)
const PIT_LATERAL := 13.5      # fast lane
const PIT_BOX_LATERAL := 17.5  # working bay

var _centre := Vector3.ZERO
var circuit_idx := 0          # which entry of Circuits.LIST to build (set before adding to the tree)

var curve := Curve3D.new()
var samples: PackedVector3Array
var curvature: PackedFloat32Array  # per sample, rad/m (absolute)
var curv_signed: PackedFloat32Array # + = right-hand turn
# Off-track surfaces. Gravel and sand traps sit on the outside of the tighter corners; everywhere else beyond the kerb is grass.
enum Surface { TRACK, KERB, GRASS, GRAVEL, SAND }
const SURF_NAMES: Array[String] = ["track", "kerb", "grass", "gravel", "sand"]
const SURF_GRIP: Array[float] = [1.0, 0.96, 0.5, 0.30, 0.20]       # share of the tyres' grip the surface leaves
const SURF_DRAG: Array[float] = [0.0, 0.0, 0.18, 0.75, 1.5]        # per second: how hard the surface slows the car
const SURF_WEAR: Array[float] = [1.0, 1.1, 1.4, 1.9, 2.4]          # tyre load multiplier
var trap_kind := PackedInt32Array()      # per sample: 0 none, 1 gravel, 2 sand
var trap_side := PackedInt32Array()      # which side of the road (+1 right, -1 left)
var trap_width := PackedFloat32Array()   # metres of trap beyond the run-off strip
var corners: Array[Dictionary] = [] # {number, start, apex, end, dir (+1 right), radius}
var road_material: StandardMaterial3D


func _ready() -> void:
	_build_curve()
	_compute_curvature()
	_detect_corners()
	_compute_traps()
	_build_meshes()
	_build_pit_lane()
	_build_ground()


func _build_curve() -> void:
	var pts: Array[Vector3] = []
	for p in Circuits.points(circuit_idx):
		pts.append(Vector3(p.x, 0, p.y))
	var n := pts.size()
	for i in n + 1:
		var idx := i % n
		var t := (pts[(idx + 1) % n] - pts[(idx - 1 + n) % n]) * 0.2
		curve.add_point(pts[idx], -t, t)
	curve.bake_interval = 1.0
	# Godot's baked points are NOT evenly spaced (extra points on curves), and everything downstream assumes
	# STEP metres between samples, so resample the curve at exactly even distances.
	var length := curve.get_baked_length()
	var count := int(round(length / STEP))
	samples = PackedVector3Array()
	for i in count:
		samples.append(curve.sample_baked(float(i) / count * length, true))

func right_at(i: int) -> Vector3:
	var n := samples.size()
	var tangent := (samples[(i + 1) % n] - samples[(i - 1 + n) % n]).normalized()
	return tangent.cross(Vector3.UP).normalized()


func tangent_at(i: int) -> Vector3:
	var n := samples.size()
	return (samples[(i + 1) % n] - samples[(i - 1 + n) % n]).normalized()


func nearest_index(pos: Vector3) -> int:
	var best := 0
	var best_d := INF
	for i in samples.size():
		var d := samples[i].distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best = i
	return best


## Cheap progress tracking: search only +-radius samples around a known index.
func nearest_index_near(pos: Vector3, hint: int, radius := 12) -> int:
	var n := samples.size()
	var best := hint
	var best_d := INF
	for o in range(-radius, radius + 1):
		var i := (hint + o + n) % n
		var d := samples[i].distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best = i
	return best


func lateral_distance(pos: Vector3, idx: int) -> float:
	var p := samples[idx]
	return Vector2(pos.x - p.x, pos.z - p.z).length()


func _compute_curvature() -> void:
	var n := samples.size()
	curvature.resize(n)
	curv_signed.resize(n)
	for i in n:
		var a := tangent_at((i - 1 + n) % n)
		var b := tangent_at((i + 1) % n)
		curvature[i] = a.angle_to(b) / (2.0 * STEP)  # rad per metre
		curv_signed[i] = -signf(a.cross(b).y) * curvature[i]   # viewed from above, clockwise = right turn


## Group the curvature profile into numbered corners (R < CORNER_RADIUS), splitting at direction changes.
func _detect_corners() -> void:
	var n := samples.size()
	var sm := PackedFloat32Array()
	sm.resize(n)
	for i in n:
		var acc := 0.0
		for o in range(-2, 3):
			acc += curv_signed[(i + o + n) % n]
		sm[i] = acc / 5.0
	var thr := 1.0 / CORNER_RADIUS
	var run_start := -1
	var last_in := -100
	var dir := 0
	var runs: Array[Vector3i] = []     # start, end, dir
	for i in n:
		var inside := absf(sm[i]) > thr
		var d := 1 if sm[i] > 0.0 else -1
		if inside:
			if run_start >= 0 and d != dir and i - last_in <= 1:
				runs.append(Vector3i(run_start, last_in, dir))   # direction flipped: close and reopen
				run_start = i
			elif run_start < 0:
				run_start = i
			dir = d
			last_in = i
		elif run_start >= 0 and i - last_in > 3:
			runs.append(Vector3i(run_start, last_in, dir))
			run_start = -1
	if run_start >= 0:
		runs.append(Vector3i(run_start, last_in, dir))
	# Long sweepers: cut at the deepest dip in curvature so each bend gets its own number.
	var split: Array[Vector3i] = []
	for r in runs:
		var stack: Array[Vector3i] = [r]
		while not stack.is_empty():
			var cur: Vector3i = stack.pop_back()
			if cur.y - cur.x < 36:
				split.append(cur)
				continue
			var peak := 0.0
			for i in range(cur.x, cur.y + 1):
				peak = maxf(peak, absf(sm[i]))
			var cut := -1
			var cut_k := peak * 0.72
			for i in range(cur.x + 10, cur.y - 9):
				if absf(sm[i]) < cut_k:
					cut = i
					cut_k = absf(sm[i])
			if cut < 0:
				split.append(cur)
			else:
				stack.append(Vector3i(cur.x, cut - 1, cur.z))
				stack.append(Vector3i(cut + 1, cur.y, cur.z))
	split.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return a.x < b.x)
	corners.clear()
	for r in split:
		if r.y - r.x < 3:
			continue
		var apex := r.x
		var kmax := 0.0
		for i in range(r.x, r.y + 1):
			if absf(sm[i]) > kmax:
				kmax = absf(sm[i])
				apex = i
		corners.append({"number": corners.size() + 1, "start": r.x, "apex": apex, "end": r.y,
			"dir": r.z, "radius": 1.0 / maxf(kmax, 0.0001)})


## The corner the car is in or approaching next: {corner, distance (m, 0 if inside)}.
func next_corner(idx: int) -> Dictionary:
	var n := samples.size()
	var best := {}
	var best_d := 1 << 30
	for c in corners:
		var ahead: int = (int(c["start"]) - idx + n) % n
		var inside: bool = (idx - int(c["start"]) + n) % n <= (int(c["end"]) - int(c["start"]))
		var d := 0 if inside else ahead
		if d < best_d:
			best_d = d
			best = {"corner": c, "distance": float(d) * STEP, "inside": inside}
	return best


func distance_from_centre(pos: Vector3) -> float:
	var p := samples[nearest_index(pos)]
	return Vector2(pos.x - p.x, pos.z - p.z).length()


## Which surface is under `pos` (idx = the car's nearest track sample).
func surface_at(pos: Vector3, idx: int) -> int:
	var lat := (pos - samples[idx]).dot(right_at(idx))
	var a := absf(lat)
	var h := WIDTH * 0.5
	if a <= h + 0.5:
		return Surface.TRACK
	if a <= h + 1.6:
		return Surface.KERB
	var k := trap_kind[idx]
	if k > 0 and (lat > 0.0) == (trap_side[idx] > 0) and a >= h + 3.0 and a <= h + 3.0 + trap_width[idx]:
		return Surface.GRAVEL if k == 1 else Surface.SAND
	return Surface.GRASS


## Traps go on the outside of every corner tighter than R160 m: gravel, and sand for the slowest ones.
func _compute_traps() -> void:
	var n := samples.size()
	trap_kind.resize(n)
	trap_side.resize(n)
	trap_width.resize(n)
	trap_kind.fill(0)
	trap_width.fill(0.0)
	trap_side.fill(1)
	for c in corners:
		var rad: float = c["radius"]
		if rad >= 160.0:
			continue
		var kind := 2 if rad < 70.0 else 1
		var first: int = int(c["start"]) - 6
		var last: int = int(c["end"]) + 18
		var span := last - first
		for k in range(0, span + 1):
			var i := ((first + k) % n + n) % n
			var edge := minf(float(k), float(span - k)) / 6.0
			var w := (12.0 if kind == 1 else 10.0) * clampf(edge, 0.0, 1.0)
			if w > trap_width[i]:
				trap_kind[i] = kind
				trap_side[i] = -int(c["dir"])        # the outside of the bend
				trap_width[i] = w


func is_on_track(pos: Vector3) -> bool:
	return distance_from_centre(pos) < WIDTH * 0.5 + 0.5


func set_wetness(w: float) -> void:
	road_material.roughness = lerpf(0.9, 0.25, w)


func _strip(st: SurfaceTool, a: float, b: float, y: float, c1: Color, c2: Color, step := 1) -> void:
	var n := samples.size()
	for i in n:
		var j := (i + 1) % n
		var col := c1 if (i / step) % 2 == 0 else c2
		var a0 := samples[i] + right_at(i) * a + Vector3(0, y, 0)
		var b0 := samples[i] + right_at(i) * b + Vector3(0, y, 0)
		var a1 := samples[j] + right_at(j) * a + Vector3(0, y, 0)
		var b1 := samples[j] + right_at(j) * b + Vector3(0, y, 0)
		for v in [a0, a1, b1, a0, b1, b0]:
			st.set_normal(Vector3.UP)
			st.set_color(col)
			st.add_vertex(v)


func _hash(i: int, k: int) -> float:
	return fposmod(sin(float(i) * 12.9898 + float(k) * 78.233) * 43758.5453, 1.0)


## Visual road: ten lateral strips with a slight crown, per-patch tarmac noise and darker rubbered-in racing lanes.
func _road_hi() -> ArrayMesh:
	var n := samples.size()
	var h := WIDTH * 0.5
	var ns := 10
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var j := (i + 1) % n
		for s in ns:
			var u0 := lerpf(-h, h, float(s) / float(ns))
			var u1 := lerpf(-h, h, float(s + 1) / float(ns))
			var um := (u0 + u1) * 0.5
			var base := 0.175 + (_hash(i, s) - 0.5) * 0.035 + (_hash(i / 6, s + 50) - 0.5) * 0.02
			var lane := exp(-pow((absf(um) - 2.6) / 1.1, 2.0))            # rubber in the two racing lanes
			var col := Color(base, base, base * 1.08).darkened(0.18 * lane)
			var y0 := 0.014 * (1.0 - pow(u0 / h, 2.0))
			var y1 := 0.014 * (1.0 - pow(u1 / h, 2.0))
			var a0 := samples[i] + right_at(i) * u0 + Vector3(0, y0, 0)
			var b0 := samples[i] + right_at(i) * u1 + Vector3(0, y1, 0)
			var a1 := samples[j] + right_at(j) * u0 + Vector3(0, y0, 0)
			var b1 := samples[j] + right_at(j) * u1 + Vector3(0, y1, 0)
			for v in [a0, a1, b1, a0, b1, b0]:
				st.set_normal(Vector3.UP)
				st.set_color(col)
				st.add_vertex(v)
	return st.commit()


## Raised kerbs: a flat red/white rumble strip with a sloped outer edge, both sides.
func _kerbs() -> ArrayMesh:
	var n := samples.size()
	var h := WIDTH * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		for i in n:
			var j := (i + 1) % n
			var col := Color(0.82, 0.05, 0.06) if (i / 2) % 2 == 0 else Color(0.95, 0.95, 0.95)
			var rows := [[h, 0.0], [h + 0.04, 0.045], [h + 0.9, 0.045], [h + 1.5, 0.0]]
			for r in 3:
				var ua: float = rows[r][0] * side
				var ub: float = rows[r + 1][0] * side
				var ya: float = rows[r][1]
				var yb: float = rows[r + 1][1]
				var shade := col.darkened(0.25) if r != 1 else col
				_quad(st, i, j, ua, ub, ya, shade, yb)
	return st.commit()


## Mown grass bands beside the road, plus the gravel and sand traps with speckled colour.
func _surfaces() -> ArrayMesh:
	var n := samples.size()
	var h := WIDTH * 0.5
	var ground: Color = Circuits.get_circuit(circuit_idx).get("ground", Color(0.12, 0.35, 0.12))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		for i in n:
			var j := (i + 1) % n
			var band := ground.lightened(0.07) if (i / 7) % 2 == 0 else ground.darkened(0.05)
			_quad(st, i, j, (h + 1.5) * side, (h + 30.0) * side, 0.006, band)
			var k := trap_kind[i]
			if k > 0 and (trap_side[i] > 0) == (side > 0.0) and trap_width[i] > 0.5:
				var w := trap_width[i]
				var sub := 4
				for s in sub:
					var u0 := h + 3.0 + w * float(s) / float(sub)
					var u1 := h + 3.0 + w * float(s + 1) / float(sub)
					var base := Color(0.62, 0.50, 0.36) if k == 1 else Color(0.92, 0.75, 0.40)
					var tone := base.lightened((_hash(i, s + 9) - 0.5) * 0.22)
					_quad(st, i, j, u0 * side, u1 * side, 0.02, tone)
				_quad(st, i, j, (h + 1.5) * side, (h + 3.0) * side, 0.018, Color(0.2, 0.2, 0.22))      # paved run-off before the trap
	return st.commit()


func _quad(st: SurfaceTool, i: int, j: int, ua: float, ub: float, ya: float, col: Color, yb := -99.0) -> void:
	var y2 := ya if yb < -90.0 else yb
	var a0 := samples[i] + right_at(i) * ua + Vector3(0, ya, 0)
	var b0 := samples[i] + right_at(i) * ub + Vector3(0, y2, 0)
	var a1 := samples[j] + right_at(j) * ua + Vector3(0, ya, 0)
	var b1 := samples[j] + right_at(j) * ub + Vector3(0, y2, 0)
	for v in [a0, a1, b1, a0, b1, b0]:
		st.set_normal(Vector3.UP)
		st.set_color(col)
		st.add_vertex(v)


func _build_meshes() -> void:
	var h := WIDTH * 0.5
	var asphalt := Color(0.18, 0.18, 0.2)
	var white := Color.WHITE
	var red := Color(0.8, 0.05, 0.05)

	road_material = StandardMaterial3D.new()
	road_material.vertex_color_use_as_albedo = true
	road_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	road_material.roughness = 0.9

	# Road surface (also used for collision).
	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	_strip(road, -h, h, 0.0, asphalt, asphalt)
	var road_mesh := road.commit()

	# Details: edge lines and kerbs.
	var det := SurfaceTool.new()
	det.begin(Mesh.PRIMITIVE_TRIANGLES)
	_strip(det, -h + 0.3, -h + 0.6, 0.05, white, white)
	_strip(det, h - 0.6, h - 0.3, 0.05, white, white)
	var det_mesh := det.commit()

	for m in [_road_hi(), det_mesh, _kerbs(), _surfaces()]:        # the simple road mesh is kept for collision only
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = road_material
		add_child(mi)

	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = road_mesh.create_trimesh_shape()
	body.add_child(cs)
	add_child(body)

	# Start/finish line.
	var sf := MeshInstance3D.new()
	var q := BoxMesh.new()
	q.size = Vector3(WIDTH, 0.02, 1.5)
	sf.mesh = q
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color.WHITE
	sf.material_override = sm
	sf.position = samples[0] + Vector3(0, 0.06, 0)
	sf.look_at_from_position(sf.position, sf.position + tangent_at(0), Vector3.UP)
	add_child(sf)


func _build_ground() -> void:
	var lo := Vector3(INF, 0, INF)
	var hi := Vector3(-INF, 0, -INF)
	for pt in samples:
		lo = Vector3(minf(lo.x, pt.x), 0, minf(lo.z, pt.z))
		hi = Vector3(maxf(hi.x, pt.x), 0, maxf(hi.z, pt.z))
	_centre = (lo + hi) * 0.5
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3000, 1, 3000)
	cs.shape = box
	body.add_child(cs)
	body.position = Vector3(_centre.x, -0.54, _centre.z)   # top at -0.04: a 15 cm lip would trip sliding cars
	add_child(body)

	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3000, 3000)
	mi.mesh = plane
	var m := StandardMaterial3D.new()
	m.albedo_color = Circuits.get_circuit(circuit_idx).get("ground", Color(0.12, 0.35, 0.12))
	m.roughness = 1.0
	mi.material_override = m
	mi.position = Vector3(_centre.x, -0.04, _centre.z)
	add_child(mi)


# ---------------------------------------------------------------- pit lane

func pit_entry_index() -> int:
	return (samples.size() - PIT_ENTRY_BACK) % samples.size()


func pit_box_path_index(box: int) -> int:
	return PIT_BOX_FIRST + box * PIT_BOX_GAP


## 0 on the track edge, 1 on the pit lane proper (smooth ramps at both ends).
func _pit_ramp(i: int) -> float:
	var r_in := smoothstep(0.0, 5.0, float(i))
	var r_out := 1.0 - smoothstep(float(PIT_LEN - 7), float(PIT_LEN - 1), float(i))
	return r_in * r_out


## Lateral offset (from the track centre line) of the driving path at pit index i for a given box.
func pit_lateral(i: int, box: int) -> float:
	var bi := pit_box_path_index(box)
	var lat := PIT_LATERAL
	if i >= bi - 3 and i <= bi:
		lat = lerpf(PIT_LATERAL, PIT_BOX_LATERAL, smoothstep(float(bi - 3), float(bi), float(i)))
	elif i > bi and i <= bi + 3:
		lat = lerpf(PIT_BOX_LATERAL, PIT_LATERAL, smoothstep(float(bi), float(bi + 3), float(i)))
	if i < 6:
		lat = lerpf(7.0, lat, smoothstep(0.0, 5.0, float(i)))
	elif i > PIT_LEN - 7:
		lat = lerpf(lat, 7.0, smoothstep(float(PIT_LEN - 7), float(PIT_LEN - 1), float(i)))
	return lat


## The driving line through the pit lane for one box, ordered entry -> exit.
func pit_path(box: int) -> PackedVector3Array:
	var n := samples.size()
	var e0 := pit_entry_index()
	var pts := PackedVector3Array()
	for i in PIT_LEN:
		var k := (e0 + i) % n
		pts.append(samples[k] + right_at(k) * pit_lateral(i, box) + Vector3(0, 0.03, 0))
	return pts


func _build_pit_lane() -> void:
	var n := samples.size()
	var e0 := pit_entry_index()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col := Color(0.3, 0.3, 0.33)
	for i in PIT_LEN - 1:
		var ka := (e0 + i) % n
		var kb := (e0 + i + 1) % n
		var ra := _pit_ramp(i)
		var rb := _pit_ramp(i + 1)
		var a0 := samples[ka] + right_at(ka) * lerpf(6.0, 11.0, ra) + Vector3(0, 0.03, 0)
		var b0 := samples[ka] + right_at(ka) * lerpf(9.0, 20.0, ra) + Vector3(0, 0.03, 0)
		var a1 := samples[kb] + right_at(kb) * lerpf(6.0, 11.0, rb) + Vector3(0, 0.03, 0)
		var b1 := samples[kb] + right_at(kb) * lerpf(9.0, 20.0, rb) + Vector3(0, 0.03, 0)
		for v in [a0, a1, b1, a0, b1, b0]:
			st.set_normal(Vector3.UP)
			st.set_color(col)
			st.add_vertex(v)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = road_material
	add_child(mi)

	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	body.add_child(cs)
	add_child(body)


## Coloured service pad and garage for one team's box.
func add_pit_box(box: int, color: Color) -> void:
	var n := samples.size()
	var k := (pit_entry_index() + pit_box_path_index(box)) % n
	var tangent := tangent_at(k)
	var pad := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(5.0, 0.02, 3.0)
	pad.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	pad.material_override = mat
	var p := samples[k] + right_at(k) * PIT_BOX_LATERAL + Vector3(0, 0.06, 0)
	add_child(pad)
	pad.look_at_from_position(p, p + tangent, Vector3.UP)

	var garage := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(7.0, 4.5, 14.0)
	garage.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = color.darkened(0.45)
	garage.material_override = gmat
	var gp := samples[k] + right_at(k) * 26.0 + Vector3(0, 2.25, 0)
	add_child(garage)
	garage.look_at_from_position(gp, gp + tangent, Vector3.UP)
