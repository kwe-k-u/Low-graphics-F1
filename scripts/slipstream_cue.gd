class_name SlipstreamCue
extends MeshInstance3D
## Shows where the slipstream starts: a faint chevron-streaked strip on the road behind the car you're catching.
## The far end (where it fades in) is where the wake begins to help; it brightens once you're inside it.

var race: RaceManager

var _mat := StandardMaterial3D.new()
var _len := RaceManager.TOW_MAX


func _ready() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 1.7
	var seg := 8
	for i in seg:
		var z0 := -3.0 - _len * float(i) / seg
		var z1 := -3.0 - _len * float(i + 1) / seg
		var a0 := 0.85 * (1.0 - float(i) / seg)
		var a1 := 0.85 * (1.0 - float(i + 1) / seg)
		# Chevron stripes: every other segment is a slimmer, brighter arrow-head
		var ww0 := w * (1.0 - 0.5 * float(i) / seg)
		var ww1 := w * (1.0 - 0.5 * float(i + 1) / seg)
		var quad := [Vector3(-ww0, 0, z0), Vector3(ww0, 0, z0), Vector3(ww1, 0, z1), Vector3(-ww0, 0, z0), Vector3(ww1, 0, z1), Vector3(-ww1, 0, z1)]
		var alphas := [a0, a0, a1, a0, a1, a1]
		for k in 6:
			st.set_color(Color(0.55, 0.9, 1.0, alphas[k] * (0.55 if i % 2 == 0 else 1.0)))
			st.set_normal(Vector3.UP)
			st.add_vertex(quad[k])
	mesh = st.commit()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.vertex_color_use_as_albedo = true
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.albedo_color = Color(1, 1, 1, 0.5)
	_mat.disable_receive_shadows = true
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


func _process(_delta: float) -> void:
	if race == null or not race.is_racing():
		visible = false
		return
	var p := race.player
	var o := p.tow_target
	if o == null or p.tow_dist > 130.0 or p.in_pit_sequence() or p.finished:
		visible = false
		return
	var f := o.car.global_basis.z
	f.y = 0.0
	f = f.normalized()
	global_transform = Transform3D(Car.facing(f), Vector3(o.car.global_position.x, 0.12, o.car.global_position.z))
	_mat.albedo_color.a = 1.0 if p.tow > 0.05 else 0.55
	visible = true
