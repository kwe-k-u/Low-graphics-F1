class_name TrackScenery
extends Node3D
## Per-circuit scenery. Each prop type is ONE MultiMeshInstance3D (a single draw call, no shadows, no collision), so a few
## hundred trees/rocks/containers/buildings cost almost nothing on a weak GPU. Props are scattered around the circuit,
## kept clear of every part of the track and of the pit lane / garages.
##
## Style (from Circuits): [{"prop": "pine"|"rock"|"container"|"building"|"grandstand", "count": n, "min": m, "max": m,
##                         "size": Vector2(lo, hi), "colors": [Color, ...]}, ...]

var track: Track
var styles: Array = []


func build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024 + track.circuit_idx * 97
	var n := track.samples.size()
	for st: Dictionary in styles:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _mesh_for(String(st["prop"]))
		var xforms: Array[Transform3D] = []
		var cols: Array[Color] = []
		var want: int = st["count"]
		var tries := 0
		while xforms.size() < want and tries < want * 12:
			tries += 1
			var i := rng.randi() % n
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var dist := rng.randf_range(float(st["min"]), float(st["max"]))
			var pos := track.samples[i] + track.right_at(i) * side * dist
			var rel := ((i + n / 2) % n) - n / 2                   # signed samples from the start line
			if absi(rel) < 40 and side > 0.0 and dist < 52.0:      # pit lane + garages live here
				continue
			var sz: Vector2 = st["size"]
			var k := rng.randf_range(sz.x, sz.y)
			# Big props need their whole footprint clear of the road, not just their centre.
			var half := 0.0
			match String(st["prop"]):
				"building": half = k * 1.4 * 0.75
				"grandstand": half = k * 21.0
				"container": half = k * 6.5
			var need := maxf(float(st["min"]) - 2.0, Track.WIDTH * 0.5 + half + 8.0)
			if _distance_to_track(pos) < need:
				continue
			if absi(rel) < 60 and side > 0.0 and dist < 52.0 + half:
				continue
			var yaw := rng.randf() * TAU
			var b := Basis(Vector3.UP, yaw)
			var y := 0.0
			match String(st["prop"]):
				"pine":
					b = b.scaled(Vector3(k * 0.7, k, k * 0.7))
					y = 4.5 * k - 0.04
				"rock":
					b = b.scaled(Vector3(k * rng.randf_range(0.8, 1.6), k * rng.randf_range(0.5, 0.9), k * rng.randf_range(0.8, 1.4)))
					y = 0.4 * k
				"container":
					yaw = round(yaw / (PI / 2.0)) * (PI / 2.0)                # stacks line up square
					b = Basis(Vector3.UP, yaw).scaled(Vector3(k, k, k))
					y = 1.3 * k + (2.6 * k if rng.randf() < 0.35 else 0.0)
				"building":
					var hr: Vector2 = st.get("h", Vector2(1.0, 3.2))
					var h := k * rng.randf_range(hr.x, hr.y)
					b = Basis(Vector3.UP, round(yaw / (PI / 2.0)) * (PI / 2.0)).scaled(Vector3(k * rng.randf_range(0.8, 1.4), h, k * rng.randf_range(0.8, 1.4)))
					y = h * 0.5
				"grandstand":
					var tg := track.tangent_at(i)                           # long side runs along the track
					b = Basis(Vector3.UP, atan2(-tg.z, tg.x)).scaled(Vector3(k, k, k))
					y = 3.0 * k
			xforms.append(Transform3D(b, Vector3(pos.x, y, pos.z)))
			var palette: Array = st["colors"]
			cols.append(palette[rng.randi() % palette.size()])
		mm.instance_count = xforms.size()
		for j in xforms.size():
			mm.set_instance_transform(j, xforms[j])
			mm.set_instance_color(j, cols[j])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = 1.0
		mi.material_override = mat
		add_child(mi)


func _distance_to_track(p: Vector3) -> float:
	var best := INF
	for s in track.samples:
		var d := (s.x - p.x) * (s.x - p.x) + (s.z - p.z) * (s.z - p.z)
		if d < best:
			best = d
	return sqrt(best)


func _mesh_for(prop: String) -> Mesh:
	match prop:
		"pine":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 2.4
			c.height = 9.0
			c.radial_segments = 6
			c.rings = 1
			return c
		"rock":
			var sph := SphereMesh.new()
			sph.radius = 1.6
			sph.height = 2.6
			sph.radial_segments = 8
			sph.rings = 4
			return sph
		"container":
			var b := BoxMesh.new()
			b.size = Vector3(12.0, 2.6, 2.5)
			return b
		"grandstand":
			var g := BoxMesh.new()
			g.size = Vector3(40.0, 6.0, 9.0)
			return g
		_:
			var bx := BoxMesh.new()
			bx.size = Vector3(1.0, 1.0, 1.0)
			return bx
