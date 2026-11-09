class_name CarModel
extends RefCounted
## Builds the visual model of a single-seater: a lofted monocoque and sidepods (smooth superellipse sections), multi-element
## wings with end plates, a halo, airbox, suspension arms, a helmet with a visor, and lathe-turned tyres with spoked rims.
## About 5 000 triangles per car. Meshes are built once and shared; only the materials differ per team colour.

static var _meshes := {}
static var _mats := {}


## Smooth lofted body. Each station: {z, w (half width), h (half height), y (centre height), x (centre offset), p (squareness)}.
static func loft(stations: Array, seg := 18) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := stations.size()
	for s in stations:
		for k in seg:
			var a := TAU * float(k) / float(seg)
			var ca := cos(a)
			var sa := sin(a)
			var p: float = s.get("p", 2.4)
			var x := float(s["w"]) * signf(ca) * pow(absf(ca), 2.0 / p) + float(s.get("x", 0.0))
			var y := float(s["h"]) * signf(sa) * pow(absf(sa), 2.0 / p) + float(s["y"])
			st.add_vertex(Vector3(x, y, float(s["z"])))
	for r in rings - 1:
		for k in seg:
			var a0 := r * seg + k
			var a1 := r * seg + (k + 1) % seg
			var b0 := (r + 1) * seg + k
			var b1 := (r + 1) * seg + (k + 1) % seg
			for i in [a0, b0, a1, a1, b0, b1]:
				st.add_index(i)
	# Close both ends with fans.
	for end in [0, rings - 1]:
		var base: int = end * seg
		for k in range(1, seg - 1):
			if end == 0:
				for i in [base, base + k + 1, base + k]:
					st.add_index(i)
			else:
				for i in [base, base + k, base + k + 1]:
					st.add_index(i)
	st.generate_normals()
	return st.commit()


## A lathe around the X axis: profile = [(radius, x), ...].
static func lathe(profile: Array, seg := 28) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for pr in profile:
		for k in seg:
			var a := TAU * float(k) / float(seg)
			st.add_vertex(Vector3(float(pr[1]), float(pr[0]) * cos(a), float(pr[0]) * sin(a)))
	for j in profile.size() - 1:
		for k in seg:
			var a0 := j * seg + k
			var a1 := j * seg + (k + 1) % seg
			var b0 := (j + 1) * seg + k
			var b1 := (j + 1) * seg + (k + 1) % seg
			for i in [a0, a1, b0, a1, b1, b0]:
				st.add_index(i)
	st.generate_normals()
	return st.commit()


static func _mat(key: String, c: Color, rough: float, metal := 0.0, clearcoat := false) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if clearcoat:
		m.clearcoat_enabled = true
		m.clearcoat = 0.7
		m.clearcoat_roughness = 0.15
	_mats[key] = m
	return m


static func _mesh(key: String, build: Callable) -> Mesh:
	if not _meshes.has(key):
		_meshes[key] = build.call()
	return _meshes[key]


static func _add(parent: Node3D, mesh: Mesh, mat: Material, pos := Vector3.ZERO, rot := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.rotation = rot
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(m)
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> void:
	var key := "box%s" % [size]
	var mesh := _mesh(key, func() -> Mesh:
		var b := BoxMesh.new()
		b.size = size
		return b)
	_add(parent, mesh, mat, pos, rot)


## A thin round rod between two points (suspension arms, halo).
static func _rod(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> void:
	var length := a.distance_to(b)
	var key := "rod%.2f_%.3f" % [length, r]
	var mesh := _mesh(key, func() -> Mesh:
		var c := CylinderMesh.new()
		c.top_radius = r
		c.bottom_radius = r
		c.height = length
		c.radial_segments = 8
		c.rings = 1
		return c)
	var m := _add(parent, mesh, mat, (a + b) * 0.5)
	var up := (b - a).normalized()
	var axis := Vector3.UP.cross(up)
	if axis.length() > 0.0001:
		m.basis = Basis(axis.normalized(), Vector3.UP.angle_to(up))


## Fills `car` with the model. Returns {helmet, wheels: [4 Node3D]} (wheel order: front right/left, rear right/left).
static func build(car: Node3D, color: Color, wheel_pos: Array[Vector3]) -> Dictionary:
	var body := _mat("body_" + color.to_html(false), color, 0.4, 0.12, true)
	var carbon := _mat("carbon", Color(0.05, 0.055, 0.06), 0.45, 0.2)
	var steel := _mat("steel", Color(0.55, 0.56, 0.6), 0.35, 0.9)
	var tyre_mat := _mat("tyre", Color(0.04, 0.04, 0.045), 0.92)
	var stripe := _mat("stripe", Color(0.9, 0.9, 0.9), 0.6)
	var accent := _mat("accent_" + color.to_html(false), color.lightened(0.45), 0.35, 0.2)

	var tub := _mesh("tub", func() -> Mesh:
		return loft([
			{"z": -2.05, "w": 0.26, "h": 0.17, "y": 0.10, "p": 2.8},
			{"z": -1.75, "w": 0.40, "h": 0.26, "y": 0.13, "p": 2.6},
			{"z": -1.1, "w": 0.52, "h": 0.34, "y": 0.19, "p": 2.4},
			{"z": -0.4, "w": 0.50, "h": 0.28, "y": 0.13, "p": 2.4},
			{"z": 0.3, "w": 0.43, "h": 0.22, "y": 0.09, "p": 2.4},
			{"z": 1.2, "w": 0.34, "h": 0.17, "y": 0.06, "p": 2.3},
			{"z": 2.1, "w": 0.24, "h": 0.12, "y": 0.04, "p": 2.2},
			{"z": 2.7, "w": 0.13, "h": 0.09, "y": 0.02, "p": 2.2},
			{"z": 3.05, "w": 0.06, "h": 0.06, "y": 0.0, "p": 2.0},
		], 20))
	_add(car, tub, body)
	for sgn in [-1.0, 1.0]:
		var pod := _mesh("pod" + str(sgn), func() -> Mesh:
			return loft([
				{"z": -1.35, "w": 0.10, "h": 0.12, "y": 0.04, "x": sgn * 0.52, "p": 2.4},
				{"z": -0.75, "w": 0.22, "h": 0.2, "y": 0.02, "x": sgn * 0.70, "p": 2.4},
				{"z": -0.05, "w": 0.25, "h": 0.2, "y": 0.0, "x": sgn * 0.74, "p": 2.4},
				{"z": 0.55, "w": 0.19, "h": 0.16, "y": 0.0, "x": sgn * 0.70, "p": 2.4},
				{"z": 0.95, "w": 0.09, "h": 0.09, "y": 0.0, "x": sgn * 0.62, "p": 2.2},
			], 14))
		_add(car, pod, body)
		# Sidepod inlet dark slot and a mirror stalk.
		_box(car, Vector3(0.04, 0.12, 0.35), Vector3(sgn * 0.93, 0.02, 0.62), carbon)
		_box(car, Vector3(0.18, 0.07, 0.10), Vector3(sgn * 0.50, 0.46, 0.55), accent)
	_box(car, Vector3(1.9, 0.035, 3.7), Vector3(0, -0.17, -0.05), carbon)               # floor
	_box(car, Vector3(1.1, 0.06, 0.55), Vector3(0, -0.14, -2.0), carbon, Vector3(0.28, 0, 0))   # diffuser

	# Airbox and engine cover fin.
	var airbox := _mesh("airbox", func() -> Mesh:
		return loft([{"z": -0.25, "w": 0.15, "h": 0.12, "y": 0.52, "p": 2.4}, {"z": -0.75, "w": 0.2, "h": 0.17, "y": 0.50, "p": 2.4},
			{"z": -1.5, "w": 0.1, "h": 0.1, "y": 0.38, "p": 2.4}], 12))
	_add(car, airbox, body)
	_box(car, Vector3(0.03, 0.3, 1.0), Vector3(0, 0.56, -1.35), body)

	# Front wing: main plane, flap and end plates, with a nose pillar.
	_box(car, Vector3(2.12, 0.03, 0.42), Vector3(0, -0.15, 3.0), carbon)
	_box(car, Vector3(2.0, 0.03, 0.26), Vector3(0, -0.09, 2.82), body, Vector3(-0.12, 0, 0))
	_box(car, Vector3(1.8, 0.025, 0.18), Vector3(0, -0.04, 2.7), carbon, Vector3(-0.2, 0, 0))
	for sgn in [-1.0, 1.0]:
		_box(car, Vector3(0.03, 0.24, 0.62), Vector3(sgn * 1.07, -0.06, 2.95), accent)
		_box(car, Vector3(0.05, 0.12, 0.05), Vector3(sgn * 0.18, -0.08, 2.7), carbon)

	# Rear wing: two planes, end plates and a central pillar, plus a beam wing.
	_box(car, Vector3(1.5, 0.035, 0.42), Vector3(0, 0.80, -2.1), carbon)
	_box(car, Vector3(1.5, 0.03, 0.26), Vector3(0, 0.93, -2.18), body, Vector3(0.22, 0, 0))
	_box(car, Vector3(1.2, 0.03, 0.2), Vector3(0, 0.42, -2.2), carbon)
	for sgn in [-1.0, 1.0]:
		_box(car, Vector3(0.03, 0.62, 0.62), Vector3(sgn * 0.76, 0.66, -2.12), accent)
	_box(car, Vector3(0.08, 0.5, 0.12), Vector3(0, 0.5, -2.0), carbon)

	# Halo, helmet and visor.
	var halo_a := Vector3(0, 0.34, 0.62)
	var halo_b := Vector3(0, 0.56, 0.2)
	_rod(car, halo_a, halo_b, 0.022, carbon)
	for sgn in [-1.0, 1.0]:
		_rod(car, halo_b, Vector3(sgn * 0.26, 0.38, -0.15), 0.02, carbon)
		_rod(car, halo_a, Vector3(sgn * 0.2, 0.30, 0.45), 0.018, carbon)
	var helmet := MeshInstance3D.new()
	var hm := _mesh("helmet", func() -> Mesh:
		var s := SphereMesh.new()
		s.radius = 0.16
		s.height = 0.3
		s.radial_segments = 20
		s.rings = 10
		return s)
	helmet.mesh = hm
	helmet.material_override = _mat("helmet_" + color.to_html(false), color.lightened(0.55), 0.3, 0.1, true)
	helmet.position = Vector3(0, 0.50, 0.0)
	car.add_child(helmet)
	_box(helmet, Vector3(0.24, 0.07, 0.12), Vector3(0, 0.02, 0.12), _mat("visor", Color(0.02, 0.02, 0.03), 0.1, 0.8))

	# Suspension arms.
	for i in 4:
		var wp := wheel_pos[i]
		var sgn := signf(wp.x)
		_rod(car, Vector3(sgn * 0.42, 0.14, wp.z + 0.25), Vector3(sgn * 0.82, 0.02, wp.z), 0.016, steel)
		_rod(car, Vector3(sgn * 0.42, -0.06, wp.z - 0.25), Vector3(sgn * 0.82, -0.04, wp.z), 0.016, steel)

	# Wheels: lathe tyre with a rounded shoulder, a steel rim and five spokes (so the spin shows).
	var wheels: Array[Node3D] = []
	for i in 4:
		var w := Node3D.new()
		car.add_child(w)
		var half := 0.18 if i < 2 else 0.21
		var tyre := _mesh("tyre%.2f" % half, func() -> Mesh:
			return lathe([[0.19, -half], [0.28, -half], [0.335, -half * 0.8], [0.35, -half * 0.45], [0.352, 0.0], [0.35, half * 0.45], [0.335, half * 0.8],
				[0.28, half], [0.19, half], [0.19, -half]], 28))
		_add(w, tyre, tyre_mat)
		var rim := _mesh("rim%.2f" % half, func() -> Mesh:
			return lathe([[0.0, -half * 0.9], [0.2, -half * 0.9], [0.21, -half * 0.55], [0.2, half * 0.55], [0.21, half * 0.9], [0.0, half * 0.9]], 20))
		_add(w, rim, steel)
		for k in 5:
			var ang := TAU * float(k) / 5.0
			var spoke := _mesh("spoke%.2f" % half, func() -> Mesh:
				var b := BoxMesh.new()
				b.size = Vector3(half * 1.9, 0.045, 0.2)
				return b)
			var sp := _add(w, spoke, stripe if k == 0 else carbon, Vector3(0, cos(ang) * 0.1, sin(ang) * 0.1))
			sp.rotation = Vector3(ang, 0, 0)
		wheels.append(w)
	return {"helmet": helmet, "wheels": wheels}
